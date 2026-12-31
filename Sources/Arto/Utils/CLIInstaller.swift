import Foundation

enum CLIInstallStatus: Equatable, Sendable {
    case notInstalled(linkPath: String)
    case installed(linkPath: String, destination: String)
    case pointingElsewhere(linkPath: String, currentDestination: String, expectedDestination: String)
    case conflict(linkPath: String)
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

    let linkPath: String
    let executablePath: String

    init(
        linkPath: String = CLIInstaller.defaultLinkPath,
        executablePath: String = CLIInstaller.currentExecutablePath()
    ) {
        self.linkPath = URL(fileURLWithPath: linkPath).standardizedFileURL.path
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
        let fm = FileManager.default
        guard let attributes = try? fm.attributesOfItem(atPath: linkPath) else {
            return .notInstalled(linkPath: linkPath)
        }

        guard let fileType = attributes[.type] as? FileAttributeType,
              fileType == .typeSymbolicLink else {
            return .conflict(linkPath: linkPath)
        }

        guard let rawDestination = try? fm.destinationOfSymbolicLink(atPath: linkPath) else {
            return .conflict(linkPath: linkPath)
        }

        let resolvedDestination = resolveDestination(rawDestination)
        guard Self.isArtoTarget(resolvedDestination) else {
            return .conflict(linkPath: linkPath)
        }

        if resolvedDestination == executablePath {
            return .installed(linkPath: linkPath, destination: resolvedDestination)
        }

        return .pointingElsewhere(
            linkPath: linkPath,
            currentDestination: resolvedDestination,
            expectedDestination: executablePath
        )
    }

    func installOrUpdate() throws {
        guard !executablePath.isEmpty else {
            throw CLIInstallerError.executablePathUnavailable
        }

        let currentStatus = status()
        if case .conflict = currentStatus {
            throw CLIInstallerError.conflict(linkPath)
        }

        let fm = FileManager.default
        let parentDir = URL(fileURLWithPath: linkPath).deletingLastPathComponent().path

        if canWriteDirectly(parentDir: parentDir, fileManager: fm) {
            do {
                if !fm.fileExists(atPath: parentDir) {
                    try fm.createDirectory(atPath: parentDir, withIntermediateDirectories: true)
                }
                if (try? fm.attributesOfItem(atPath: linkPath)) != nil {
                    try fm.removeItem(atPath: linkPath)
                }
                try fm.createSymbolicLink(atPath: linkPath, withDestinationPath: executablePath)
                return
            } catch {
                // Fall back to administrator privileges if direct write fails unexpectedly.
            }
        }

        let command = "mkdir -p \(shellQuote(parentDir)) && ln -sfn \(shellQuote(executablePath)) \(shellQuote(linkPath))"
        try runWithAdministratorPrivileges(shellCommand: command)
    }

    func remove() throws {
        let currentStatus = status()
        switch currentStatus {
        case .notInstalled:
            return
        case .conflict:
            throw CLIInstallerError.conflict(linkPath)
        case .installed, .pointingElsewhere:
            let fm = FileManager.default
            let parentDir = URL(fileURLWithPath: linkPath).deletingLastPathComponent().path
            if canWriteDirectly(parentDir: parentDir, fileManager: fm) {
                do {
                    try fm.removeItem(atPath: linkPath)
                    return
                } catch {
                    // Fall back to administrator privileges if direct removal fails unexpectedly.
                }
            }
            let command = "rm -f \(shellQuote(linkPath))"
            try runWithAdministratorPrivileges(shellCommand: command)
        }
    }

    private func resolveDestination(_ rawDestination: String) -> String {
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
