import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum ImageProcessingError: LocalizedError, Sendable {
    case emptyData
    case decodeFailed
    case encodeFailed

    var errorDescription: String? {
        switch self {
        case .emptyData:
            return "The image data is empty."
        case .decodeFailed:
            return "Could not decode the image data."
        case .encodeFailed:
            return "Could not re-encode the processed image."
        }
    }
}

struct ProcessedImage: Sendable {
    let data: Data
    let fileExtension: String
    let mimeType: String
    let contentHash: String
    let width: Int?
    let height: Int?
}

struct ImageProcessor: Sendable {
    static let cwebpSearchPaths = [
        "/opt/homebrew/bin/cwebp",
        "/usr/local/bin/cwebp",
        "/usr/bin/cwebp"
    ]

    static let webpPassthroughLimitBytes = 500 * 1024
    static let supportedExtensions: Set<String> = [
        "png", "jpg", "jpeg", "webp", "gif", "svg", "heic", "heif", "tiff", "tif", "bmp"
    ]

    static func findCwebpPath(searchPaths: [String] = cwebpSearchPaths) -> String? {
        let fileManager = FileManager.default
        for path in searchPaths where fileManager.isExecutableFile(atPath: path) {
            return path
        }
        return nil
    }

    static func generateObjectKey(
        processed: ProcessedImage,
        prefix: String,
        customSlug: String? = nil
    ) -> String {
        let cleanPrefix = prefix
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        let stem = customSlug.flatMap(sanitizeSlug) ?? processed.contentHash
        let filename = "\(stem).\(processed.fileExtension)"
        if cleanPrefix.isEmpty {
            return filename
        }
        return "\(cleanPrefix)/\(filename)"
    }

    static func sanitizeSlug(_ raw: String) -> String? {
        let lowered = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard !lowered.isEmpty else { return nil }

        var output = ""
        output.reserveCapacity(lowered.count)
        var lastWasDash = false

        for scalar in lowered.unicodeScalars {
            if ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) || scalar == "_" {
                output.unicodeScalars.append(scalar)
                lastWasDash = false
            } else if scalar == "-" || scalar == " " {
                if !lastWasDash && !output.isEmpty {
                    output.append("-")
                    lastWasDash = true
                }
            }
        }

        let trimmed = output.trimmingCharacters(in: CharacterSet(charactersIn: "-_."))
        return trimmed.isEmpty ? nil : trimmed
    }

    static func base36Hash(_ data: Data, length: Int = 16) -> String {
        let targetLength = max(1, length)
        let alphabet = Array("0123456789abcdefghijklmnopqrstuvwxyz")
        var bytes = Array(SHA256.hash(data: data))
        var digits: [Character] = []
        digits.reserveCapacity(64)

        while bytes.contains(where: { $0 != 0 }) {
            var remainder = 0
            for index in bytes.indices {
                let value = (remainder << 8) | Int(bytes[index])
                bytes[index] = UInt8(value / 36)
                remainder = value % 36
            }
            digits.append(alphabet[remainder])
        }

        if digits.isEmpty {
            digits.append("0")
        }

        let full = String(digits.reversed())
        if full.count >= targetLength {
            return String(full.suffix(targetLength))
        }
        return String(repeating: "0", count: targetLength - full.count) + full
    }

    func process(
        data: Data,
        fileExtension: String? = nil,
        config: R2Config,
        cwebpPath: String? = ImageProcessor.findCwebpPath()
    ) throws -> ProcessedImage {
        guard !data.isEmpty else {
            throw ImageProcessingError.emptyData
        }

        let normalizedExt = normalizeExtension(fileExtension)

        // 1. Passthrough formats: .gif, .svg, and already-small .webp (< 500 KB).
        if let passthrough = passthroughIfEligible(data: data, fileExtension: normalizedExt) {
            return passthrough
        }

        // 2. Decode & resize (always baking EXIF orientation before stripping metadata).
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            throw ImageProcessingError.decodeFailed
        }

        let sourceProperties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let pixelWidth = (sourceProperties?[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
        let pixelHeight = (sourceProperties?[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
        let maxSourceDimension = max(pixelWidth, pixelHeight)
        let targetLimit = max(256, config.maxDimension)

        let cgImage: CGImage
        if maxSourceDimension > targetLimit {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: targetLimit
            ]
            guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                throw ImageProcessingError.decodeFailed
            }
            cgImage = thumbnail
        } else {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: max(maxSourceDimension, 1)
            ]
            if let oriented = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
                cgImage = oriented
            } else if let direct = CGImageSourceCreateImageAtIndex(source, 0, nil) {
                cgImage = direct
            } else {
                throw ImageProcessingError.decodeFailed
            }
        }

        let hasAlpha = imageHasAlpha(cgImage)

        // 3. Re-encode as stripped PNG first (no metadata dictionary -> removes EXIF/GPS/software tags).
        let strippedPNG = try encodeStrippedImage(cgImage, type: UTType.png, quality: nil)

        // 4. WebP encoding via cwebp when enabled and available.
        if config.enableWebP, let cwebpPath {
            let clampedQuality = max(1, min(100, config.webpQuality))
            if let webpData = encodeWebP(
                inputPNG: strippedPNG,
                cwebpPath: cwebpPath,
                quality: clampedQuality
            ) {
                return ProcessedImage(
                    data: webpData,
                    fileExtension: "webp",
                    mimeType: "image/webp",
                    contentHash: Self.base36Hash(webpData),
                    width: cgImage.width,
                    height: cgImage.height
                )
            }
        }

        // Graceful fallback: stripped PNG (if alpha) or JPEG (0.85 quality).
        if hasAlpha {
            return ProcessedImage(
                data: strippedPNG,
                fileExtension: "png",
                mimeType: "image/png",
                contentHash: Self.base36Hash(strippedPNG),
                width: cgImage.width,
                height: cgImage.height
            )
        }

        let strippedJPEG = try encodeStrippedImage(cgImage, type: UTType.jpeg, quality: 0.85)
        return ProcessedImage(
            data: strippedJPEG,
            fileExtension: "jpg",
            mimeType: "image/jpeg",
            contentHash: Self.base36Hash(strippedJPEG),
            width: cgImage.width,
            height: cgImage.height
        )
    }

    private func passthroughIfEligible(data: Data, fileExtension: String?) -> ProcessedImage? {
        let detected = detectFormat(data: data, fileExtension: fileExtension)
        switch detected {
        case "gif":
            return ProcessedImage(
                data: data,
                fileExtension: "gif",
                mimeType: "image/gif",
                contentHash: Self.base36Hash(data),
                width: nil,
                height: nil
            )
        case "svg":
            return ProcessedImage(
                data: data,
                fileExtension: "svg",
                mimeType: "image/svg+xml",
                contentHash: Self.base36Hash(data),
                width: nil,
                height: nil
            )
        case "webp" where data.count < Self.webpPassthroughLimitBytes:
            return ProcessedImage(
                data: data,
                fileExtension: "webp",
                mimeType: "image/webp",
                contentHash: Self.base36Hash(data),
                width: nil,
                height: nil
            )
        default:
            return nil
        }
    }

    private func detectFormat(data: Data, fileExtension: String?) -> String? {
        if fileExtension == "gif" || startsWithASCII(data, "GIF87a") || startsWithASCII(data, "GIF89a") {
            return "gif"
        }
        if fileExtension == "svg" || looksLikeSVG(data) {
            return "svg"
        }
        if fileExtension == "webp" || looksLikeWebP(data) {
            return "webp"
        }
        return fileExtension
    }

    private func startsWithASCII(_ data: Data, _ prefix: String) -> Bool {
        let bytes = Array(prefix.utf8)
        guard data.count >= bytes.count else { return false }
        return Array(data.prefix(bytes.count)) == bytes
    }

    private func looksLikeWebP(_ data: Data) -> Bool {
        guard data.count >= 12 else { return false }
        let header = Array(data.prefix(12))
        return header[0...3] == Array("RIFF".utf8)[...] &&
               header[8...11] == Array("WEBP".utf8)[...]
    }

    private func looksLikeSVG(_ data: Data) -> Bool {
        let sample = data.prefix(512)
        guard let text = String(data: sample, encoding: .utf8)?.lowercased() else {
            return false
        }
        return text.contains("<svg")
    }

    private func normalizeExtension(_ ext: String?) -> String? {
        guard let ext else { return nil }
        let cleaned = ext
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
            .lowercased()
        return cleaned.isEmpty ? nil : cleaned
    }

    private func imageHasAlpha(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .alphaOnly, .first, .last, .premultipliedFirst, .premultipliedLast:
            return true
        case .none, .noneSkipFirst, .noneSkipLast:
            return false
        @unknown default:
            return false
        }
    }

    private func encodeStrippedImage(_ image: CGImage, type: UTType, quality: Double?) throws -> Data {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output,
            type.identifier as CFString,
            1,
            nil
        ) else {
            throw ImageProcessingError.encodeFailed
        }

        // Explicitly omit EXIF, GPS, IPTC, and software metadata dictionaries.
        var properties: [CFString: Any] = [:]
        if let quality {
            properties[kCGImageDestinationLossyCompressionQuality] = quality
        }

        CGImageDestinationAddImage(destination, image, properties.isEmpty ? nil : properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw ImageProcessingError.encodeFailed
        }
        return output as Data
    }

    private func encodeWebP(inputPNG: Data, cwebpPath: String, quality: Int) -> Data? {
        let fileManager = FileManager.default
        let tempDir = fileManager.temporaryDirectory
            .appendingPathComponent("arto-\(UUID().uuidString)", isDirectory: true)

        do {
            try fileManager.createDirectory(at: tempDir, withIntermediateDirectories: true)
        } catch {
            return nil
        }

        defer {
            try? fileManager.removeItem(at: tempDir)
        }

        let inputURL = tempDir.appendingPathComponent("in.png")
        let outputURL = tempDir.appendingPathComponent("out.webp")

        do {
            try inputPNG.write(to: inputURL, options: .atomic)
        } catch {
            return nil
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: cwebpPath)
        process.arguments = [
            "-q", String(quality),
            "-mt",
            "-o", outputURL.path,
            inputURL.path
        ]
        process.standardOutput = Pipe()
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return nil
        }

        guard process.terminationStatus == 0,
              let webpData = try? Data(contentsOf: outputURL),
              !webpData.isEmpty else {
            return nil
        }
        return webpData
    }
}
