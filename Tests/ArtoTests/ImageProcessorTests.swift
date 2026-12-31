import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Arto

@Suite("ImageProcessor Pipeline & Naming")
struct ImageProcessorTests {
    private func makeImageWithMetadata(width: Int, height: Int, alpha: Bool) throws -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo: UInt32 = alpha
            ? CGImageAlphaInfo.premultipliedLast.rawValue
            : CGImageAlphaInfo.noneSkipLast.rawValue

        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            throw ImageProcessingError.encodeFailed
        }

        context.setFillColor(red: 0.85, green: 0.32, blue: 0.12, alpha: alpha ? 0.8 : 1.0)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))

        guard let cgImage = context.makeImage() else {
            throw ImageProcessingError.encodeFailed
        }

        let output = NSMutableData()
        let utType: UTType = alpha ? .png : .jpeg
        guard let dest = CGImageDestinationCreateWithData(output, utType.identifier as CFString, 1, nil) else {
            throw ImageProcessingError.encodeFailed
        }

        let metadata: [CFString: Any] = [
            kCGImagePropertyExifDictionary: [
                kCGImagePropertyExifUserComment: "SensitiveCameraSerial123"
            ],
            kCGImagePropertyGPSDictionary: [
                kCGImagePropertyGPSLatitude: 31.2304,
                kCGImagePropertyGPSLongitude: 121.4737
            ],
            kCGImagePropertyTIFFDictionary: [
                kCGImagePropertyTIFFSoftware: "TestCameraFirmware"
            ]
        ]

        CGImageDestinationAddImage(dest, cgImage, metadata as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw ImageProcessingError.encodeFailed
        }
        return output as Data
    }

    @Test("Downscales oversized image and strips EXIF/GPS metadata on fallback JPEG")
    func testResizeAndStripMetadataFallbackJPEG() throws {
        let input = try makeImageWithMetadata(width: 3000, height: 1500, alpha: false)
        let config = R2Config(maxDimension: 2048, enableWebP: false, webpQuality: 82)
        let processor = ImageProcessor()

        let processed = try processor.process(
            data: input,
            fileExtension: "jpg",
            config: config,
            cwebpPath: nil
        )

        #expect(processed.fileExtension == "jpg")
        #expect(processed.mimeType == "image/jpeg")
        #expect(processed.width == 2048)
        #expect(processed.height == 1024)
        #expect(processed.contentHash.count == 16)
        #expect(processed.contentHash.allSatisfy { ("0"..."9").contains($0) || ("a"..."z").contains($0) })

        let source = try #require(CGImageSourceCreateWithData(processed.data as CFData, nil))
        let props = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        #expect(props[kCGImagePropertyGPSDictionary] == nil)
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]
        #expect(exif?[kCGImagePropertyExifUserComment] == nil)
    }

    @Test("Falls back to stripped PNG when image has alpha and cwebp is missing")
    func testAlphaFallbackPNG() throws {
        let input = try makeImageWithMetadata(width: 2400, height: 1200, alpha: true)
        let config = R2Config(maxDimension: 2048, enableWebP: true, webpQuality: 82)
        let processor = ImageProcessor()

        let processed = try processor.process(
            data: input,
            fileExtension: "png",
            config: config,
            cwebpPath: nil
        )

        #expect(processed.fileExtension == "png")
        #expect(processed.mimeType == "image/png")
        #expect(processed.width == 2048)
        #expect(processed.height == 1024)
    }

    @Test("Generates deterministic 16-char Base36 flat object key and supports custom slug")
    func testObjectKeyNaming() throws {
        let sample = Data("deterministic-payload".utf8)
        let otherSample = Data("different-payload".utf8)
        let hash = ImageProcessor.base36Hash(sample)
        let hashAgain = ImageProcessor.base36Hash(sample)
        let otherHash = ImageProcessor.base36Hash(otherSample)

        #expect(hash.count == 16)
        #expect(hash == hashAgain)
        #expect(hash != otherHash)
        #expect(hash.allSatisfy { ("0"..."9").contains($0) || ("a"..."z").contains($0) })

        let processed = ProcessedImage(
            data: sample,
            fileExtension: "webp",
            mimeType: "image/webp",
            contentHash: hash,
            width: 100,
            height: 100
        )

        #expect(ImageProcessor.generateObjectKey(processed: processed, prefix: "") == "\(hash).webp")
        #expect(ImageProcessor.generateObjectKey(processed: processed, prefix: "/blog/assets/") == "blog/assets/\(hash).webp")
        #expect(ImageProcessor.generateObjectKey(processed: processed, prefix: "t") == "t/\(hash).webp")
        #expect(ImageProcessor.generateObjectKey(processed: processed, prefix: "", customSlug: "Arto Cover!") == "arto-cover.webp")
        #expect(ImageProcessor.generateObjectKey(processed: processed, prefix: "t", customSlug: "Demo Shot") == "t/demo-shot.webp")
        #expect(ImageProcessor.sanitizeSlug("!!!") == nil)
    }

    @Test("GIF passthrough preserves original bytes")
    func testGIFPassthrough() throws {
        let gifBytes = Data("GIF89a\u{01}\u{00}\u{01}\u{00}\u{00}\u{00}\u{00};".utf8)
        let config = R2Config(maxDimension: 512, enableWebP: true, webpQuality: 82)
        let processed = try ImageProcessor().process(data: gifBytes, fileExtension: "gif", config: config)

        #expect(processed.fileExtension == "gif")
        #expect(processed.mimeType == "image/gif")
        #expect(processed.data == gifBytes)
    }

    @Test("Converts to WebP when cwebp is installed")
    func testWebPConversionIfInstalled() throws {
        guard let cwebpPath = ImageProcessor.findCwebpPath() else {
            return
        }
        let input = try makeImageWithMetadata(width: 2400, height: 1200, alpha: false)
        let config = R2Config(maxDimension: 2048, enableWebP: true, webpQuality: 82)
        let processed = try ImageProcessor().process(
            data: input,
            fileExtension: "jpg",
            config: config,
            cwebpPath: cwebpPath
        )

        #expect(processed.fileExtension == "webp")
        #expect(processed.mimeType == "image/webp")
        #expect(processed.width == 2048)
        #expect(processed.height == 1024)
        #expect(processed.data.prefix(4) == Data("RIFF".utf8))
    }
}
