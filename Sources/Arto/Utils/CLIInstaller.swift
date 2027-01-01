import Darwin
import Dispatch
import Foundation

enum CLIInstallStatus: Equatable, Sendable {
    case notInstalled(linkPath: String)
    case installed(linkPath: String, destination: String)
    case pointingElsewhere(linkPath: String, currentDestination: String, expectedDestination: String)
    case conflict(linkPath: String)

    var linkPath: String {
        switch self {
        case .notInstalled(let linkPath),
             .installed(let linkPath, _),
             .pointingElsewhere(let linkPath, _, _),
             .conflict(let linkPath):
            return linkPath
        }
    }
}

enum CLIInstallerError: LocalizedError, Sendable {
    case executablePathUnavailable
    case conflict(String)
    case cancelled
    case operationFailed(String)

    var errorDescription: String? {
        switch self {
        case .executablePathUnavailable:
            return "Could not determine the path to the Arto executable."
        case .conflict(let path):
            return "A non-Arto file already exists at \(path)."
        case .cancelled:
            return "Operation cancelled."
        case .operationFailed(let detail):
            return detail
        }
    }
}

struct CLIInstaller: Sendable {
    static let defaultLinkPath = "/usr/local/bin/arto"
    static let defaultSearchPaths = [
        "/opt/homebrew/bin/arto",
        "/usr/local/bin/arto",
    ]

    let searchPaths: [String]
    let preferredInstallPath: String
    let executablePath: String

    var linkPath: String { preferredInstallPath }

    init(
        linkPath: String,
        executablePath: String = CLIInstaller.currentExecutablePath()
    ) {
        let normalized = URL(fileURLWithPath: linkPath).standardizedFileURL.path
        self.searchPaths = [normalized]
        self.preferredInstallPath = normalized
        self.executablePath = executablePath.isEmpty
            ? ""
            : URL(fileURLWithPath: executablePath).standardizedFileURL.path
    }

    init(
        searchPaths: [String] = CLIInstaller.defaultSearchPaths,
        preferredInstallPath: String? = nil,
        executablePath: String = CLIInstaller.currentExecutablePath()
    ) {
        let normalizedPaths = searchPaths.map { URL(fileURLWithPath: $0).standardizedFileURL.path }
        let effectiveSearchPaths = normalizedPaths.isEmpty ? [CLIInstaller.defaultLinkPath] : normalizedPaths
        self.searchPaths = effectiveSearchPaths

        if let preferredInstallPath {
            self.preferredInstallPath = URL(fileURLWithPath: preferredInstallPath).standardizedFileURL.path
        } else {
            let fm = FileManager.default
            let existingCandidate = effectiveSearchPaths.first { path in
                let parentDir = URL(fileURLWithPath: path).deletingLastPathComponent().path
                var isDir: ObjCBool = false
                return fm.fileExists(atPath: parentDir, isDirectory: &isDir) && isDir.boolValue
            }
            self.preferredInstallPath = existingCandidate ?? effectiveSearchPaths.last ?? CLIInstaller.defaultLinkPath
        }

        self.executablePath = executablePath.isEmpty
            ? ""
            : URL(fileURLWithPath: executablePath).standardizedFileURL.path
    }

    static func currentExecutablePath() -> String {
        if let url = Bundle.main.executableURL {
            return url.resolvingSymlinksInPath().standardizedFileURL.path
        }
        return URL(fileURLWithPath: CommandLine.arguments[0])
            .resolvingSymlinksInPath()
            .standardizedFileURL
            .path
    }

    var isRunningFromApplications: Bool {
        executablePath.hasPrefix("/Applications/")
    }

    static func isArtoTarget(_ destination: String) -> Bool {
        if destination.hasSuffix("/Contents/MacOS/Arto") {
            return true
        }
        return URL(fileURLWithPath: destination).lastPathComponent == "Arto"
    }

    func status() -> CLIInstallStatus {
        let statuses = searchPaths.map { status(at: $0) }

        if let installed = statuses.first(where: {
            if case .installed = $0 { return true }
            return false
        }) {
            return installed
        }

        if let pointingElsewhere = statuses.first(where: {
            if case .pointingElsewhere = $0 { return true }
            return false
        }) {
            return pointingElsewhere
        }

        if let conflict = statuses.first(where: {
            if case .conflict = $0 { return true }
            return false
        }) {
            return conflict
        }

        return .notInstalled(linkPath: preferredInstallPath)
    }

    private func status(at path: String) -> CLIInstallStatus {
        let fm = FileManager.default
        guard let attributes = try? fm.attributesOfItem(atPath: path) else {
            return .notInstalled(linkPath: path)
        }

        guard let fileType = attributes[.type] as? FileAttributeType,
              fileType == .typeSymbolicLink else {
            return .conflict(linkPath: path)
        }

        guard let rawDestination = try? fm.destinationOfSymbolicLink(atPath: path) else {
            return .conflict(linkPath: path)
        }

        let resolvedDestination = resolveDestination(rawDestination, relativeTo: path)
        guard Self.isArtoTarget(resolvedDestination) else {
            return .conflict(linkPath: path)
        }

        if Self.canonicalPath(resolvedDestination) == Self.canonicalPath(executablePath) {
            return .installed(linkPath: path, destination: resolvedDestination)
        }

        return .pointingElsewhere(
            linkPath: path,
            currentDestination: resolvedDestination,
            expectedDestination: executablePath
        )
    }

    @discardableResult
    func installOrUpdate() throws -> String {
        guard !executablePath.isEmpty else {
            throw CLIInstallerError.executablePathUnavailable
        }

        let currentStatus = status()
        let targetLinkPath = currentStatus.linkPath
        if case .conflict = currentStatus {
            throw CLIInstallerError.conflict(targetLinkPath)
        }

        let fm = FileManager.default
        let parentDir = URL(fileURLWithPath: targetLinkPath).deletingLastPathComponent().path

        if canWriteDirectly(parentDir: parentDir, fileManager: fm) {
            do {
                if !fm.fileExists(atPath: parentDir) {
                    try fm.createDirectory(atPath: parentDir, withIntermediateDirectories: true)
                }
                if (try? fm.attributesOfItem(atPath: targetLinkPath)) != nil {
                    try fm.removeItem(atPath: targetLinkPath)
                }
                try fm.createSymbolicLink(atPath: targetLinkPath, withDestinationPath: executablePath)
                return targetLinkPath
            } catch {
                // Fall back to administrator privileges if direct write fails unexpectedly.
            }
        }

        let command = "mkdir -p \(shellQuote(parentDir)) && ln -sfn \(shellQuote(executablePath)) \(shellQuote(targetLinkPath))"
        try runWithAdministratorPrivileges(shellCommand: command)
        return targetLinkPath
    }

    @discardableResult
    func remove() throws -> [String] {
        let statuses = searchPaths.map { status(at: $0) }
        var removablePaths: [String] = []
        var firstConflictPath: String?

        for entry in statuses {
            switch entry {
            case .installed(let path, _), .pointingElsewhere(let path, _, _):
                removablePaths.append(path)
            case .conflict(let conflictPath):
                if firstConflictPath == nil {
                    firstConflictPath = conflictPath
                }
            case .notInstalled:
                break
            }
        }

        guard !removablePaths.isEmpty else {
            if let firstConflictPath {
                throw CLIInstallerError.conflict(firstConflictPath)
            }
            return []
        }

        let fm = FileManager.default
        var privilegedPaths: [String] = []

        for path in removablePaths {
            let parentDir = URL(fileURLWithPath: path).deletingLastPathComponent().path
            if canWriteDirectly(parentDir: parentDir, fileManager: fm) {
                do {
                    try fm.removeItem(atPath: path)
                    continue
                } catch {
                    // Fall back to administrator privileges if direct removal fails unexpectedly.
                }
            }
            privilegedPaths.append(path)
        }

        if !privilegedPaths.isEmpty {
            let command = "rm -f " + privilegedPaths.map { shellQuote($0) }.joined(separator: " ")
            try runWithAdministratorPrivileges(shellCommand: command)
        }

        return removablePaths
    }

    private static func canonicalPath(_ path: String) -> String {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
    }

    private func resolveDestination(_ rawDestination: String, relativeTo linkPath: String) -> String {
        if rawDestination.hasPrefix("/") {
            return URL(fileURLWithPath: rawDestination).standardizedFileURL.path
        }
        let parentURL = URL(fileURLWithPath: linkPath).deletingLastPathComponent()
        return parentURL.appendingPathComponent(rawDestination).standardizedFileURL.path
    }

    private func canWriteDirectly(parentDir: String, fileManager: FileManager) -> Bool {
        if fileManager.fileExists(atPath: parentDir) {
            return fileManager.isWritableFile(atPath: parentDir)
        }
        let grandParent = URL(fileURLWithPath: parentDir).deletingLastPathComponent().path
        return fileManager.isWritableFile(atPath: grandParent)
    }

    private func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private func appleScriptStringLiteral(_ value: String) -> String {
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    private func runWithAdministratorPrivileges(shellCommand: String) throws {
        let script = "do shell script \(appleScriptStringLiteral(shellCommand)) with administrator privileges"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]

        let stderrPipe = Pipe()
        process.standardOutput = Pipe()
        process.standardError = stderrPipe

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            throw CLIInstallerError.operationFailed(error.localizedDescription)
        }

        if process.terminationStatus == 0 {
            return
        }

        let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if errText.contains("(-128)") || errText.localizedCaseInsensitiveContains("User canceled") {
            throw CLIInstallerError.cancelled
        }
        throw CLIInstallerError.operationFailed(errText.isEmpty ? "osascript exited with code \(process.terminationStatus)." : errText)
    }
}

final class CLIPathWatcher: @unchecked Sendable {
    private let lock = NSLock()
    private var sources: [DispatchSourceFileSystemObject] = []

    deinit {
        stop()
    }

    func start(
        watchingPaths paths: [String],
        onChange: @escaping @MainActor @Sendable () -> Void
    ) {
        stop()

        var seen = Set<String>()
        var directories: [String] = []
        for path in paths {
            let dir = URL(fileURLWithPath: path).deletingLastPathComponent().standardizedFileURL.path
            if seen.insert(dir).inserted {
                directories.append(dir)
            }
        }

        var created: [DispatchSourceFileSystemObject] = []
        for dir in directories {
            let fd = Darwin.open(dir, O_EVTONLY)
            guard fd >= 0 else { continue }

            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd,
                eventMask: [.write, .delete, .rename, .link],
                queue: .main
            )
            source.setEventHandler {
                Task { @MainActor in
                    onChange()
                }
            }
            source.setCancelHandler {
                Darwin.close(fd)
            }
            source.resume()
            created.append(source)
        }

        lock.lock()
        sources = created
        lock.unlock()
    }

    func stop() {
        lock.lock()
        let active = sources
        sources.removeAll()
        lock.unlock()

        for source in active {
            source.cancel()
        }
    }
}
