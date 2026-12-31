import Foundation

enum CLICommand: Equatable, Sendable {
    case upload(
        files: [String],
        format: OutputFormat?,
        prefix: String?,
        slug: String?,
        disableWebP: Bool,
        copyToClipboard: Bool,
        json: Bool
    )
    case clipboard(
        format: OutputFormat?,
        prefix: String?,
        copyToClipboard: Bool,
        json: Bool
    )
    case delete(keys: [String], json: Bool)
    case history(limit: Int, json: Bool)
    case test
    case config(json: Bool)
    case help
    case version
}

enum CLIParseError: LocalizedError, Equatable, Sendable {
    case unknownCommand(String)
    case unknownFlag(String)
    case missingValue(String)
    case invalidValue(flag: String, value: String)
    case missingArguments(String)

    var errorDescription: String? {
        switch self {
        case .unknownCommand(let command):
            return "Unknown command: \(command)"
        case .unknownFlag(let flag):
            return "Unknown option: \(flag)"
        case .missingValue(let flag):
            return "Missing value for option: \(flag)"
        case .invalidValue(let flag, let value):
            return "Invalid value '\(value)' for option \(flag)"
        case .missingArguments(let message):
            return message
        }
    }
}

private struct CLIUploadResult: Codable, Sendable {
    let key: String
    let url: String
    let formatted: String
    let sizeBytes: Int
    let mimeType: String
}

private struct CLIDeleteResult: Codable, Sendable {
    let key: String
    let deleted: Bool
}

private struct CLIConfigOutput: Codable, Sendable {
    let accountId: String
    let bucket: String
    let customDomain: String
    let pathPrefix: String
    let maxDimension: Int
    let enableWebP: Bool
    let webpQuality: Int
    let outputFormat: String
    let language: String
    let credentials: String
    let cwebp: String?
}

enum ArtoCLI {
    static let helpText = """
    Arto — macOS Cloudflare R2 Image Host CLI

    Usage:
      arto upload <file...> [options]     Upload one or more image files
      arto clipboard [options]            Upload image from clipboard (alias: clip)
      arto delete <key...> [--json]       Delete object(s) from R2 (alias: rm)
      arto history [--limit N] [--json]   List recent uploads (alias: ls)
      arto test                           Test R2 connection (.arto-probe)
      arto config [--json]                Show non-secret config & credential status
      arto help                           Show this help message (-h, --help)
      arto version                        Show version (-v, --version)

    Options:
      -f, --format <url|markdown|html>    Override output format
          --prefix <path>                 Override object key prefix (upload/clipboard)
      -t, --tmp                           Upload under 't/' prefix (overrides --prefix)
          --slug <name>                   Custom filename slug (single-file upload)
          --no-webp                       Skip WebP conversion (upload)
          --no-copy                       Do not copy result to clipboard
      -n, --limit <N>                     Max history items to display (default: 10)
          --json                          Output machine-readable JSON

    Run `arto` with no arguments to launch the menubar app.
    """

    static var versionString: String {
        AppInfo.version
    }

    /// Drops `argv[0]` and macOS LaunchServices arguments (`-psn_*`, `-NS*`) so GUI launches
    /// are never misclassified as CLI invocations.
    static func filterLaunchArguments(_ arguments: [String]) -> [String] {
        let raw = Array(arguments.dropFirst())
        var filtered: [String] = []
        var index = 0

        while index < raw.count {
            let arg = raw[index]
            if arg.hasPrefix("-psn_") {
                index += 1
                continue
            }
            if arg.hasPrefix("-NS") {
                index += 1
                if index < raw.count && !raw[index].hasPrefix("-") {
                    index += 1
                }
                continue
            }
            filtered.append(arg)
            index += 1
        }
        return filtered
    }

    static func parse(arguments: [String]) throws -> CLICommand {
        guard let subcommand = arguments.first else {
            return .help
        }
        let rest = Array(arguments.dropFirst())

        switch subcommand {
        case "help", "-h", "--help":
            return .help
        case "version", "-v", "--version":
            return .version
        case "test":
            guard rest.isEmpty else { throw CLIParseError.unknownFlag(rest[0]) }
            return .test
        case "config":
            return try parseConfig(rest)
        case "history", "ls":
            return try parseHistory(rest)
        case "delete", "rm":
            return try parseDelete(rest)
        case "clipboard", "clip":
            return try parseClipboard(rest)
        case "upload":
            return try parseUpload(rest)
        default:
            throw CLIParseError.unknownCommand(subcommand)
        }
    }

    @MainActor
    static func run(arguments: [String]) async -> Int32 {
        let command: CLICommand
        do {
            command = try parse(arguments: arguments)
        } catch {
            writeStderr("\(error.localizedDescription)\n\n\(helpText)\n")
            return 2
        }

        switch command {
        case .help:
            writeStdout("\(helpText)\n")
            return 0
        case .version:
            writeStdout("arto \(versionString)\n")
            return 0
        case .config(let json):
            return runConfig(json: json)
        case .history(let limit, let json):
            return runHistory(limit: limit, json: json)
        case .test:
            return await runTest()
        case .delete(let keys, let json):
            return await runDelete(keys: keys, json: json)
        case .clipboard(let format, let prefix, let copyToClipboard, let json):
            return await runClipboard(
                format: format,
                prefix: prefix,
                copyToClipboard: copyToClipboard,
                json: json
            )
        case .upload(let files, let format, let prefix, let slug, let disableWebP, let copyToClipboard, let json):
            return await runUpload(
                files: files,
                format: format,
                prefix: prefix,
                slug: slug,
                disableWebP: disableWebP,
                copyToClipboard: copyToClipboard,
                json: json
            )
        }
    }

    // MARK: - Subcommand Parsers

    private static func parseConfig(_ args: [String]) throws -> CLICommand {
        var json = false
        for arg in args {
            if arg == "--json" {
                json = true
            } else {
                throw CLIParseError.unknownFlag(arg)
            }
        }
        return .config(json: json)
    }

    private static func parseHistory(_ args: [String]) throws -> CLICommand {
        var limit = 10
        var json = false
        var index = 0

        while index < args.count {
            let arg = args[index]
            switch arg {
            case "--json":
                json = true
            case "-n", "--limit":
                index += 1
                guard index < args.count else { throw CLIParseError.missingValue(arg) }
                guard let parsed = Int(args[index]), parsed > 0 else {
                    throw CLIParseError.invalidValue(flag: arg, value: args[index])
                }
                limit = parsed
            default:
                throw CLIParseError.unknownFlag(arg)
            }
            index += 1
        }
        return .history(limit: limit, json: json)
    }

    private static func parseDelete(_ args: [String]) throws -> CLICommand {
        var keys: [String] = []
        var json = false

        for arg in args {
            if arg == "--json" {
                json = true
            } else if arg.hasPrefix("-") {
                throw CLIParseError.unknownFlag(arg)
            } else {
                keys.append(arg)
            }
        }

        guard !keys.isEmpty else {
            throw CLIParseError.missingArguments("Usage: arto delete <key...> [--json]")
        }
        return .delete(keys: keys, json: json)
    }

    private static func parseClipboard(_ args: [String]) throws -> CLICommand {
        var format: OutputFormat?
        var prefix: String?
        var useTmp = false
        var copyToClipboard = true
        var json = false
        var index = 0

        while index < args.count {
            let arg = args[index]
            switch arg {
            case "-f", "--format":
                index += 1
                guard index < args.count else { throw CLIParseError.missingValue(arg) }
                guard let parsed = OutputFormat(rawValue: args[index].lowercased()) else {
                    throw CLIParseError.invalidValue(flag: arg, value: args[index])
                }
                format = parsed
            case "--prefix":
                index += 1
                guard index < args.count else { throw CLIParseError.missingValue(arg) }
                prefix = args[index]
            case "-t", "--tmp":
                useTmp = true
            case "--no-copy":
                copyToClipboard = false
            case "--json":
                json = true
            default:
                throw CLIParseError.unknownFlag(arg)
            }
            index += 1
        }
        if useTmp {
            prefix = "t"
        }
        return .clipboard(format: format, prefix: prefix, copyToClipboard: copyToClipboard, json: json)
    }

    private static func parseUpload(_ args: [String]) throws -> CLICommand {
        var files: [String] = []
        var format: OutputFormat?
        var prefix: String?
        var useTmp = false
        var slug: String?
        var disableWebP = false
        var copyToClipboard = true
        var json = false
        var parseFlags = true
        var index = 0

        while index < args.count {
            let arg = args[index]
            if parseFlags && arg == "--" {
                parseFlags = false
                index += 1
                continue
            }

            if parseFlags && arg.hasPrefix("-") {
                switch arg {
                case "-f", "--format":
                    index += 1
                    guard index < args.count else { throw CLIParseError.missingValue(arg) }
                    guard let parsed = OutputFormat(rawValue: args[index].lowercased()) else {
                        throw CLIParseError.invalidValue(flag: arg, value: args[index])
                    }
                    format = parsed
                case "--prefix":
                    index += 1
                    guard index < args.count else { throw CLIParseError.missingValue(arg) }
                    prefix = args[index]
                case "-t", "--tmp":
                    useTmp = true
                case "--slug":
                    index += 1
                    guard index < args.count else { throw CLIParseError.missingValue(arg) }
                    guard let sanitized = ImageProcessor.sanitizeSlug(args[index]) else {
                        throw CLIParseError.invalidValue(flag: arg, value: args[index])
                    }
                    slug = sanitized
                case "--no-webp":
                    disableWebP = true
                case "--no-copy":
                    copyToClipboard = false
                case "--json":
                    json = true
                default:
                    throw CLIParseError.unknownFlag(arg)
                }
            } else {
                files.append(arg)
            }
            index += 1
        }

        guard !files.isEmpty else {
            throw CLIParseError.missingArguments("Usage: arto upload <file...> [options]")
        }
        if slug != nil && files.count > 1 {
            throw CLIParseError.missingArguments("--slug can only be used when uploading a single file.")
        }
        if useTmp {
            prefix = "t"
        }

        return .upload(
            files: files,
            format: format,
            prefix: prefix,
            slug: slug,
            disableWebP: disableWebP,
            copyToClipboard: copyToClipboard,
            json: json
        )
    }

    // MARK: - Subcommand Runners

    private static func runConfig(json: Bool) -> Int32 {
        let store = R2ConfigStore()
        let config = store.loadConfig()
        let credentials = (try? store.loadCredentials()) ?? R2Credentials()
        let credStatus = credentials.isComplete ? "configured" : "missing"
        let cwebpPath = ImageProcessor.findCwebpPath()

        if json {
            let output = CLIConfigOutput(
                accountId: config.accountId,
                bucket: config.bucket,
                customDomain: config.customDomain,
                pathPrefix: config.pathPrefix,
                maxDimension: config.maxDimension,
                enableWebP: config.enableWebP,
                webpQuality: config.webpQuality,
                outputFormat: config.outputFormat.rawValue,
                language: config.language.rawValue,
                credentials: credStatus,
                cwebp: cwebpPath
            )
            writeJSON(output)
            return 0
        }

        writeStdout("""
        account_id:    \(config.accountId.isEmpty ? "(unset)" : config.accountId)
        bucket:        \(config.bucket.isEmpty ? "(unset)" : config.bucket)
        custom_domain: \(config.customDomain.isEmpty ? "(unset)" : config.customDomain)
        path_prefix:   \(config.pathPrefix.isEmpty ? "(none)" : config.pathPrefix)
        max_dimension: \(config.maxDimension)
        enable_webp:   \(config.enableWebP)
        webp_quality:  \(config.webpQuality)
        output_format: \(config.outputFormat.rawValue)
        language:      \(config.language.rawValue)
        credentials:   \(credStatus) (Keychain: \(KeychainStore.defaultService))
        cwebp:         \(cwebpPath ?? "not found (PNG/JPEG fallback)")
        \n
        """)
        return 0
    }

    @MainActor
    private static func runHistory(limit: Int, json: Bool) -> Int32 {
        let store = HistoryStore()
        let slice = Array(store.items.prefix(limit))

        if json {
            writeJSON(slice)
            return 0
        }

        if slice.isEmpty {
            writeStdout("No uploads yet.\n")
            return 0
        }

        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"

        for item in slice {
            let size = ByteCountFormatter.string(fromByteCount: Int64(item.sizeBytes), countStyle: .file)
            let timestamp = formatter.string(from: item.createdAt)
            writeStdout("\(timestamp)\t\(size)\t\(item.key)\t\(item.publicURL.absoluteString)\n")
        }
        return 0
    }

    private static func runTest() async -> Int32 {
        let store = R2ConfigStore()
        let config = store.loadConfig()
        guard let credentials = try? store.loadCredentials() else {
            writeStderr("Failed to read credentials from Keychain.\n")
            return 1
        }
        do {
            let client = R2Client(config: config, credentials: credentials)
            try await client.testConnection()
            writeStdout("Connection succeeded (.arto-probe PUT + DELETE passed).\n")
            return 0
        } catch {
            writeStderr("Connection failed: \(error.localizedDescription)\n")
            return 1
        }
    }

    @MainActor
    private static func runDelete(keys: [String], json: Bool) async -> Int32 {
        let store = R2ConfigStore()
        let config = store.loadConfig()
        guard let credentials = try? store.loadCredentials() else {
            writeStderr("Failed to read credentials from Keychain.\n")
            return 1
        }
        let historyStore = HistoryStore()
        let client = R2Client(config: config, credentials: credentials)

        var results: [CLIDeleteResult] = []
        var exitCode: Int32 = 0

        for key in keys {
            do {
                try await client.deleteObject(key: key)
                let matchingIDs = historyStore.items.filter { $0.key == key }.map(\.id)
                for id in matchingIDs {
                    historyStore.remove(id: id)
                }
                results.append(CLIDeleteResult(key: key, deleted: true))
                if !json {
                    writeStdout("Deleted \(key)\n")
                }
            } catch {
                exitCode = 1
                results.append(CLIDeleteResult(key: key, deleted: false))
                writeStderr("Failed to delete \(key): \(error.localizedDescription)\n")
            }
        }

        if json {
            writeJSON(results)
        }
        return exitCode
    }

    @MainActor
    private static func runClipboard(
        format: OutputFormat?,
        prefix: String?,
        copyToClipboard: Bool,
        json: Bool
    ) async -> Int32 {
        guard let input = PasteboardHelper.readImageInput() else {
            writeStderr("Clipboard does not contain an image or image file.\n")
            return 1
        }

        var items: [(Data, String?)] = []
        switch input {
        case .fileURLs(let urls):
            for url in urls {
                if let data = try? Data(contentsOf: url), !data.isEmpty {
                    items.append((data, url.pathExtension))
                }
            }
        case .imageData(let data, let ext):
            items.append((data, ext))
        }

        guard !items.isEmpty else {
            writeStderr("Could not read image data from clipboard.\n")
            return 1
        }

        return await uploadPayloads(
            items,
            formatOverride: format,
            prefixOverride: prefix,
            slugOverride: nil,
            disableWebP: false,
            copyToClipboard: copyToClipboard,
            json: json
        )
    }

    @MainActor
    private static func runUpload(
        files: [String],
        format: OutputFormat?,
        prefix: String?,
        slug: String?,
        disableWebP: Bool,
        copyToClipboard: Bool,
        json: Bool
    ) async -> Int32 {
        var payloads: [(Data, String?)] = []
        for rawPath in files {
            let expanded = (rawPath as NSString).expandingTildeInPath
            let url = URL(fileURLWithPath: expanded)
            guard let data = try? Data(contentsOf: url), !data.isEmpty else {
                writeStderr("Could not read file: \(rawPath)\n")
                return 1
            }
            payloads.append((data, url.pathExtension))
        }

        return await uploadPayloads(
            payloads,
            formatOverride: format,
            prefixOverride: prefix,
            slugOverride: slug,
            disableWebP: disableWebP,
            copyToClipboard: copyToClipboard,
            json: json
        )
    }

    @MainActor
    private static func uploadPayloads(
        _ payloads: [(Data, String?)],
        formatOverride: OutputFormat?,
        prefixOverride: String?,
        slugOverride: String?,
        disableWebP: Bool,
        copyToClipboard: Bool,
        json: Bool
    ) async -> Int32 {
        let store = R2ConfigStore()
        var config = store.loadConfig()
        if let prefixOverride {
            config.pathPrefix = prefixOverride
        }
        if disableWebP {
            config.enableWebP = false
        }
        let outputFormat = formatOverride ?? config.outputFormat

        guard config.isConfigured else {
            writeStderr("\(R2Error.missingConfiguration.localizedDescription)\n")
            return 1
        }

        let credentials: R2Credentials
        do {
            credentials = try store.loadCredentials()
        } catch {
            writeStderr("Failed to read credentials from Keychain: \(error.localizedDescription)\n")
            return 1
        }

        guard credentials.isComplete else {
            writeStderr("\(R2Error.missingCredentials.localizedDescription)\n")
            return 1
        }

        let historyStore = HistoryStore()
        let detectedCwebp = ImageProcessor.findCwebpPath()
        let client = R2Client(config: config, credentials: credentials)

        var results: [CLIUploadResult] = []
        var exitCode: Int32 = 0

        for (data, fileExtension) in payloads {
            do {
                let processingConfig = config
                let (processed, key) = try await Task.detached(priority: .userInitiated) {
                    let processor = ImageProcessor()
                    let processed = try processor.process(
                        data: data,
                        fileExtension: fileExtension,
                        config: processingConfig,
                        cwebpPath: detectedCwebp
                    )
                    let key = ImageProcessor.generateObjectKey(
                        processed: processed,
                        prefix: processingConfig.trimmedPathPrefix,
                        customSlug: slugOverride
                    )
                    return (processed, key)
                }.value

                let publicURL = try await client.putObject(
                    data: processed.data,
                    key: key,
                    contentType: processed.mimeType
                )

                historyStore.add(HistoryItem(
                    key: key,
                    publicURL: publicURL,
                    sizeBytes: processed.data.count,
                    mimeType: processed.mimeType
                ))

                let formatted = outputFormat.format(url: publicURL)
                results.append(CLIUploadResult(
                    key: key,
                    url: publicURL.absoluteString,
                    formatted: formatted,
                    sizeBytes: processed.data.count,
                    mimeType: processed.mimeType
                ))
            } catch {
                exitCode = 1
                writeStderr("Upload failed: \(error.localizedDescription)\n")
            }
        }

        if copyToClipboard && !results.isEmpty {
            let joined = results.map(\.formatted).joined(separator: "\n")
            PasteboardHelper.copyString(joined)
        }

        if json {
            writeJSON(results)
        } else {
            for result in results {
                writeStdout("\(result.formatted)\n")
            }
        }

        return exitCode
    }

    // MARK: - Output Helpers

    private static func writeStdout(_ string: String) {
        if let data = string.data(using: .utf8) {
            FileHandle.standardOutput.write(data)
        }
    }

    private static func writeStderr(_ string: String) {
        if let data = string.data(using: .utf8) {
            FileHandle.standardError.write(data)
        }
    }

    private static func writeJSON<T: Encodable>(_ value: T) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(value) {
            FileHandle.standardOutput.write(data)
            FileHandle.standardOutput.write(Data("\n".utf8))
        }
    }
}
