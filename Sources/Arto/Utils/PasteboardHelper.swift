import AppKit
import Foundation
import UniformTypeIdentifiers

enum ClipboardImageInput: Sendable {
    case fileURLs([URL])
    case imageData(Data, fileExtension: String)
}

@MainActor
enum PasteboardHelper {
    /// Reads image input from the given pasteboard with priority:
    /// 1. Finder file URLs (`urlReadingFileURLsOnly`)
    /// 2. Raw PNG data
    /// 3. TIFF data (macOS screenshots) converted to PNG via `NSBitmapImageRep`
    static func readImageInput(from pasteboard: NSPasteboard = .general) -> ClipboardImageInput? {
        // 1. File URLs copied from Finder
        let urlOptions: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true
        ]
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: urlOptions) as? [URL] {
            let imageURLs = urls.filter { isSupportedImageURL($0) }
            if !imageURLs.isEmpty {
                return .fileURLs(imageURLs)
            }
        }

        // 2. Raw PNG data
        if let pngData = pasteboard.data(forType: .png), !pngData.isEmpty {
            return .imageData(pngData, fileExtension: "png")
        }

        // 3. TIFF data (e.g. macOS screenshots) -> PNG
        if let tiffData = pasteboard.data(forType: .tiff),
           let bitmap = NSBitmapImageRep(data: tiffData),
           let pngData = bitmap.representation(using: .png, properties: [:]),
           !pngData.isEmpty {
            return .imageData(pngData, fileExtension: "png")
        }

        return nil
    }

    static func readDroppedImageInput(from info: NSDraggingInfo) -> ClipboardImageInput? {
        readImageInput(from: info.draggingPasteboard)
    }

    static func isSupportedImageURL(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if ImageProcessor.supportedExtensions.contains(ext) {
            return true
        }
        if let values = try? url.resourceValues(forKeys: [.contentTypeKey]),
           let type = values.contentType {
            return type.conforms(to: .image)
        }
        return false
    }

    static func copyString(_ string: String, to pasteboard: NSPasteboard = .general) {
        pasteboard.clearContents()
        pasteboard.setString(string, forType: .string)
    }

    static func copyFormattedURL(_ url: URL, format: OutputFormat, to pasteboard: NSPasteboard = .general) {
        copyString(format.format(url: url), to: pasteboard)
    }
}
