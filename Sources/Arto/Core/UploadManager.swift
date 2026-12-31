import AppKit
import Foundation
import Observation

@MainActor
@Observable
final class UploadManager {
    private struct LoadedUploadItem: Sendable {
        let data: Data
        let fileExtension: String?
    }

    var config: R2Config
    var credentials: R2Credentials
    let historyStore: HistoryStore
    let configStore: R2ConfigStore

    private(set) var isUploading = false
    private(set) var isTestingConnection = false
    private(set) var statusMessage: String?
    private(set) var lastError: String?
    private(set) var testResultMessage: String?
    private(set) var testSucceeded: Bool?
    private(set) var deletingItemIDs: Set<UUID> = []

    var onUploadStateChanged: ((Bool) -> Void)?
    var onLanguageChanged: ((AppLanguage) -> Void)?

    var l10n: L10n {
        L10n(language: config.language)
    }

    var cwebpPath: String? {
        ImageProcessor.findCwebpPath()
    }

    init(
        configStore: R2ConfigStore = R2ConfigStore(),
        historyStore: HistoryStore = HistoryStore()
    ) {
        self.configStore = configStore
        self.historyStore = historyStore
        self.config = configStore.loadConfig()
        self.credentials = (try? configStore.loadCredentials()) ?? R2Credentials()
    }

    func updateOutputFormat(_ format: OutputFormat) {
        config.outputFormat = format
        configStore.saveOutputFormat(format)
    }

    func updateLanguage(_ language: AppLanguage) {
        config.language = language
        configStore.saveLanguage(language)
        onLanguageChanged?(language)
    }

    func saveSettings(config newConfig: R2Config, credentials newCredentials: R2Credentials) throws {
        let languageChanged = newConfig.language != config.language
        configStore.saveConfig(newConfig)
        try configStore.saveCredentials(newCredentials)
        config = configStore.loadConfig()
        credentials = newCredentials
        lastError = nil
        statusMessage = l10n.settingsSaved
        if languageChanged {
            onLanguageChanged?(config.language)
        }
    }

    func testConnection(config testConfig: R2Config, credentials testCredentials: R2Credentials) async {
        isTestingConnection = true
        testResultMessage = nil
        testSucceeded = nil
        defer { isTestingConnection = false }

        do {
            let client = R2Client(config: testConfig, credentials: testCredentials)
            try await client.testConnection()
            testSucceeded = true
            testResultMessage = l10n.testConnectionSucceeded
        } catch {
            testSucceeded = false
            testResultMessage = error.localizedDescription
        }
    }

    func handleDroppedURLs(_ urls: [URL]) {
        let imageURLs = urls.filter { PasteboardHelper.isSupportedImageURL($0) }
        guard !imageURLs.isEmpty else {
            lastError = l10n.noSupportedImages
            statusMessage = nil
            return
        }

        var loaded: [LoadedUploadItem] = []
        for url in imageURLs {
            if let data = try? Data(contentsOf: url), !data.isEmpty {
                loaded.append(LoadedUploadItem(data: data, fileExtension: url.pathExtension))
            }
        }

        guard !loaded.isEmpty else {
            lastError = l10n.couldNotReadImage
            statusMessage = nil
            return
        }

        Task {
            await performUploadBatch(loaded)
        }
    }

    func handleDroppedData(_ data: Data, fileExtension: String) {
        guard !data.isEmpty else {
            lastError = l10n.droppedDataEmpty
            statusMessage = nil
            return
        }
        Task {
            await performUploadBatch([LoadedUploadItem(data: data, fileExtension: fileExtension)])
        }
    }

    func uploadFromClipboard() {
        guard let input = PasteboardHelper.readImageInput() else {
            lastError = l10n.clipboardNoImage
            statusMessage = nil
            return
        }
        switch input {
        case .fileURLs(let urls):
            handleDroppedURLs(urls)
        case .imageData(let data, let ext):
            handleDroppedData(data, fileExtension: ext)
        }
    }

    func copyHistoryItem(_ item: HistoryItem) {
        PasteboardHelper.copyFormattedURL(item.publicURL, format: config.outputFormat)
        statusMessage = l10n.copiedFormatLink(config.outputFormat.displayName)
        lastError = nil
    }

    func deleteHistoryItem(_ item: HistoryItem) {
        guard !deletingItemIDs.contains(item.id) else { return }
        deletingItemIDs.insert(item.id)
        lastError = nil

        let currentConfig = config
        let currentCredentials = credentials

        Task {
            defer { deletingItemIDs.remove(item.id) }
            do {
                let client = R2Client(config: currentConfig, credentials: currentCredentials)
                try await client.deleteObject(key: item.key)
                historyStore.remove(id: item.id)
                statusMessage = l10n.deletedObject(item.key)
            } catch {
                lastError = l10n.deleteFailed(error.localizedDescription)
            }
        }
    }

    func clearStatus() {
        statusMessage = nil
        lastError = nil
    }

    private func performUploadBatch(_ items: [LoadedUploadItem]) async {
        guard !isUploading else {
            lastError = l10n.uploadAlreadyInProgress
            return
        }

        guard config.isConfigured else {
            lastError = R2Error.missingConfiguration.localizedDescription
            statusMessage = nil
            NotificationHelper.post(title: "Arto", body: l10n.notifyConfigureR2)
            return
        }

        guard credentials.isComplete else {
            lastError = R2Error.missingCredentials.localizedDescription
            statusMessage = nil
            NotificationHelper.post(title: "Arto", body: l10n.notifyAddCredentials)
            return
        }

        setUploading(true)
        lastError = nil
        statusMessage = items.count == 1 ? l10n.processingAndUploading : l10n.uploadingMultiple(items.count)
        defer { setUploading(false) }

        let currentConfig = config
        let currentCredentials = credentials
        let detectedCwebp = ImageProcessor.findCwebpPath()

        var uploadedItems: [HistoryItem] = []
        var firstFailure: String?

        for item in items {
            do {
                let (processed, key) = try await Task.detached(priority: .userInitiated) {
                    let processor = ImageProcessor()
                    let processed = try processor.process(
                        data: item.data,
                        fileExtension: item.fileExtension,
                        config: currentConfig,
                        cwebpPath: detectedCwebp
                    )
                    let key = ImageProcessor.generateObjectKey(
                        processed: processed,
                        prefix: currentConfig.trimmedPathPrefix
                    )
                    return (processed, key)
                }.value

                let client = R2Client(config: currentConfig, credentials: currentCredentials)
                let publicURL = try await client.putObject(
                    data: processed.data,
                    key: key,
                    contentType: processed.mimeType
                )

                let historyItem = HistoryItem(
                    key: key,
                    publicURL: publicURL,
                    sizeBytes: processed.data.count,
                    mimeType: processed.mimeType
                )
                historyStore.add(historyItem)
                uploadedItems.append(historyItem)
            } catch {
                if firstFailure == nil {
                    firstFailure = error.localizedDescription
                }
            }
        }

        if !uploadedItems.isEmpty {
            let formatted = uploadedItems
                .map { currentConfig.outputFormat.format(url: $0.publicURL) }
                .joined(separator: "\n")
            PasteboardHelper.copyString(formatted)

            if uploadedItems.count == 1 {
                statusMessage = l10n.uploadedSingleStatus(currentConfig.outputFormat.displayName)
                NotificationHelper.post(
                    title: l10n.notifyUploadedTitle,
                    body: l10n.notifyUploadedSingleBody(uploadedItems[0].key)
                )
            } else {
                statusMessage = l10n.uploadedMultipleStatus(uploadedItems.count)
                NotificationHelper.post(
                    title: l10n.notifyUploadedMultipleTitle(uploadedItems.count),
                    body: l10n.notifyUploadedMultipleBody
                )
            }
        }

        if let firstFailure {
            lastError = firstFailure
            if uploadedItems.isEmpty {
                statusMessage = nil
                NotificationHelper.post(title: l10n.notifyUploadFailedTitle, body: firstFailure)
            }
        }
    }

    private func setUploading(_ uploading: Bool) {
        isUploading = uploading
        onUploadStateChanged?(uploading)
    }
}
