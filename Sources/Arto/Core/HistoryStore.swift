import Foundation
import Observation

struct HistoryItem: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let key: String
    let publicURL: URL
    let sizeBytes: Int
    let mimeType: String
    let createdAt: Date

    init(
        id: UUID = UUID(),
        key: String,
        publicURL: URL,
        sizeBytes: Int,
        mimeType: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.key = key
        self.publicURL = publicURL
        self.sizeBytes = sizeBytes
        self.mimeType = mimeType
        self.createdAt = createdAt
    }
}

@MainActor
@Observable
final class HistoryStore {
    static let maxItems = 50

    private(set) var items: [HistoryItem] = []
    let fileURL: URL

    init(fileURL: URL = HistoryStore.defaultFileURL()) {
        self.fileURL = fileURL
        load()
    }

    static func defaultFileURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("Arto", isDirectory: true)
            .appendingPathComponent("history.json", isDirectory: false)
    }

    func add(_ item: HistoryItem) {
        items.removeAll { $0.key == item.key }
        items.insert(item, at: 0)
        if items.count > Self.maxItems {
            items = Array(items.prefix(Self.maxItems))
        }
        save()
    }

    func remove(id: UUID) {
        items.removeAll { $0.id == id }
        save()
    }

    func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            items = []
            return
        }
        do {
            let data = try Data(contentsOf: fileURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let decoded = try decoder.decode([HistoryItem].self, from: data)
            items = Array(decoded.prefix(Self.maxItems))
        } catch {
            items = []
        }
    }

    private func save() {
        do {
            let directory = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(items)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // Silently ignore disk write failures to avoid interrupting uploads.
        }
    }
}
