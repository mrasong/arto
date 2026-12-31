import Foundation

enum OutputFormat: String, CaseIterable, Codable, Sendable, Identifiable {
    case url
    case markdown
    case html

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .url:
            return "URL"
        case .markdown:
            return "Markdown"
        case .html:
            return "HTML"
        }
    }

    func format(url: URL) -> String {
        let raw = url.absoluteString
        switch self {
        case .url:
            return raw
        case .markdown:
            return "![](\(raw))"
        case .html:
            return "<img src=\"\(raw)\" alt=\"\" />"
        }
    }
}

struct R2Credentials: Equatable, Sendable {
    var accessKeyId: String
    var secretAccessKey: String

    init(accessKeyId: String = "", secretAccessKey: String = "") {
        self.accessKeyId = accessKeyId
        self.secretAccessKey = secretAccessKey
    }

    var isComplete: Bool {
        !accessKeyId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !secretAccessKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

struct R2Config: Codable, Equatable, Sendable {
    var accountId: String
    var bucket: String
    var customDomain: String
    var pathPrefix: String
    var maxDimension: Int
    var enableWebP: Bool
    var webpQuality: Int
    var outputFormat: OutputFormat
    var language: AppLanguage

    init(
        accountId: String = "",
        bucket: String = "",
        customDomain: String = "",
        pathPrefix: String = "",
        maxDimension: Int = 2048,
        enableWebP: Bool = true,
        webpQuality: Int = 82,
        outputFormat: OutputFormat = .markdown,
        language: AppLanguage = .system
    ) {
        self.accountId = accountId
        self.bucket = bucket
        self.customDomain = customDomain
        self.pathPrefix = pathPrefix
        self.maxDimension = maxDimension
        self.enableWebP = enableWebP
        self.webpQuality = webpQuality
        self.outputFormat = outputFormat
        self.language = language
    }

    var trimmedAccountId: String {
        accountId.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var trimmedBucket: String {
        bucket.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    var trimmedPathPrefix: String {
        pathPrefix.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    var normalizedDomain: String {
        let trimmed = customDomain.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let withScheme: String
        if trimmed.hasPrefix("https://") || trimmed.hasPrefix("http://") {
            withScheme = trimmed
        } else {
            withScheme = "https://\(trimmed)"
        }
        return withScheme.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    var isConfigured: Bool {
        !trimmedAccountId.isEmpty && !trimmedBucket.isEmpty && !normalizedDomain.isEmpty
    }

    func publicURL(forKey key: String) -> URL? {
        let base = normalizedDomain
        guard !base.isEmpty else { return nil }
        let cleanKey = key.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !cleanKey.isEmpty else { return URL(string: base) }
        let encodedKey = R2Signer.encodeURIPath(cleanKey)
        return URL(string: "\(base)/\(encodedKey)")
    }
}

struct R2ConfigStore: Sendable {
    static let defaultSuiteName = "com.mrasong.arto"

    private enum Keys {
        static let accountId = "arto.accountId"
        static let bucket = "arto.bucket"
        static let customDomain = "arto.customDomain"
        static let pathPrefix = "arto.pathPrefix"
        static let maxDimension = "arto.maxDimension"
        static let enableWebP = "arto.enableWebP"
        static let webpQuality = "arto.webpQuality"
        static let outputFormat = "arto.outputFormat"
        static let language = "arto.language"
    }

    private let suiteName: String?
    let keychain: KeychainStore

    init(suiteName: String? = nil, keychain: KeychainStore = KeychainStore()) {
        self.suiteName = suiteName
        self.keychain = keychain
    }

    private func makeDefaults() -> UserDefaults {
        if let suiteName {
            return UserDefaults(suiteName: suiteName) ?? .standard
        }
        if Bundle.main.bundleIdentifier == Self.defaultSuiteName {
            return .standard
        }
        return UserDefaults(suiteName: Self.defaultSuiteName) ?? .standard
    }

    func loadConfig() -> R2Config {
        let defaults = makeDefaults()
        let maxDimension = defaults.object(forKey: Keys.maxDimension) as? Int ?? 2048
        let enableWebP = defaults.object(forKey: Keys.enableWebP) as? Bool ?? true
        let webpQuality = defaults.object(forKey: Keys.webpQuality) as? Int ?? 82
        let formatRaw = defaults.string(forKey: Keys.outputFormat) ?? OutputFormat.markdown.rawValue
        let format = OutputFormat(rawValue: formatRaw) ?? .markdown
        let languageRaw = defaults.string(forKey: Keys.language) ?? AppLanguage.system.rawValue
        let language = AppLanguage(rawValue: languageRaw) ?? .system

        return R2Config(
            accountId: defaults.string(forKey: Keys.accountId) ?? "",
            bucket: defaults.string(forKey: Keys.bucket) ?? "",
            customDomain: defaults.string(forKey: Keys.customDomain) ?? "",
            pathPrefix: defaults.string(forKey: Keys.pathPrefix) ?? "",
            maxDimension: max(256, min(8192, maxDimension)),
            enableWebP: enableWebP,
            webpQuality: max(1, min(100, webpQuality)),
            outputFormat: format,
            language: language
        )
    }

    func saveConfig(_ config: R2Config) {
        let defaults = makeDefaults()
        defaults.set(config.trimmedAccountId, forKey: Keys.accountId)
        defaults.set(config.trimmedBucket, forKey: Keys.bucket)
        defaults.set(config.customDomain.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.customDomain)
        defaults.set(config.trimmedPathPrefix, forKey: Keys.pathPrefix)
        defaults.set(max(256, min(8192, config.maxDimension)), forKey: Keys.maxDimension)
        defaults.set(config.enableWebP, forKey: Keys.enableWebP)
        defaults.set(max(1, min(100, config.webpQuality)), forKey: Keys.webpQuality)
        defaults.set(config.outputFormat.rawValue, forKey: Keys.outputFormat)
        defaults.set(config.language.rawValue, forKey: Keys.language)
    }

    func saveOutputFormat(_ format: OutputFormat) {
        let defaults = makeDefaults()
        defaults.set(format.rawValue, forKey: Keys.outputFormat)
    }

    func saveLanguage(_ language: AppLanguage) {
        let defaults = makeDefaults()
        defaults.set(language.rawValue, forKey: Keys.language)
    }

    func loadCredentials() throws -> R2Credentials {
        let accessKeyId = try keychain.read(account: KeychainStore.accessKeyIdAccount) ?? ""
        let secretAccessKey = try keychain.read(account: KeychainStore.secretAccessKeyAccount) ?? ""
        return R2Credentials(accessKeyId: accessKeyId, secretAccessKey: secretAccessKey)
    }

    func saveCredentials(_ credentials: R2Credentials) throws {
        try keychain.save(value: credentials.accessKeyId, account: KeychainStore.accessKeyIdAccount)
        try keychain.save(value: credentials.secretAccessKey, account: KeychainStore.secretAccessKeyAccount)
    }
}
