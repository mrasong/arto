import Foundation
import Testing
@testable import Arto

@Suite("Arto CLI & Installer")
struct ArtoCLITests {
    @Test("Filters macOS LaunchServices arguments while preserving CLI args")
    func testFilterLaunchArguments() {
        let guiArgs = ["Arto", "-psn_0_12345", "-NSDocumentRevisionsDebugMode", "YES"]
        #expect(ArtoCLI.filterLaunchArguments(guiArgs).isEmpty)

        let cliArgs = ["arto", "-psn_0_999", "upload", "a.png", "--format", "url"]
        #expect(ArtoCLI.filterLaunchArguments(cliArgs) == ["upload", "a.png", "--format", "url"])

        let helpArgs = ["arto", "--help"]
        #expect(ArtoCLI.filterLaunchArguments(helpArgs) == ["--help"])
    }

    @Test("Parses CLI subcommands, aliases, and flags")
    func testParseCommands() throws {
        let upload = try ArtoCLI.parse(arguments: [
            "upload", "a.png", "b.jpg", "--format", "html", "--prefix", "blog", "--no-webp", "--no-copy", "--json"
        ])
        #expect(upload == .upload(
            files: ["a.png", "b.jpg"],
            format: .html,
            prefix: "blog",
            slug: nil,
            disableWebP: true,
            copyToClipboard: false,
            json: true
        ))

        let defaultUpload = try ArtoCLI.parse(arguments: ["upload", "shot.png"])
        #expect(defaultUpload == .upload(
            files: ["shot.png"],
            format: nil,
            prefix: nil,
            slug: nil,
            disableWebP: false,
            copyToClipboard: true,
            json: false
        ))

        // -t / --tmp overrides --prefix
        let tmpUpload = try ArtoCLI.parse(arguments: ["upload", "cover.png", "--prefix", "blog", "-t", "--slug", "Arto Cover"])
        #expect(tmpUpload == .upload(
            files: ["cover.png"],
            format: nil,
            prefix: "t",
            slug: "arto-cover",
            disableWebP: false,
            copyToClipboard: true,
            json: false
        ))

        #expect(try ArtoCLI.parse(arguments: ["clip", "-f", "url"]) == .clipboard(format: .url, prefix: nil, copyToClipboard: true, json: false))
        #expect(try ArtoCLI.parse(arguments: ["clip", "--prefix", "blog", "--tmp"]) == .clipboard(format: nil, prefix: "t", copyToClipboard: true, json: false))
        #expect(try ArtoCLI.parse(arguments: ["rm", "abc.webp", "--json"]) == .delete(keys: ["abc.webp"], json: true))
        #expect(try ArtoCLI.parse(arguments: ["ls", "-n", "5"]) == .history(limit: 5, json: false))
        #expect(try ArtoCLI.parse(arguments: ["test"]) == .test)
        #expect(try ArtoCLI.parse(arguments: ["config", "--json"]) == .config(json: true))
        #expect(try ArtoCLI.parse(arguments: ["--help"]) == .help)
        #expect(try ArtoCLI.parse(arguments: ["-v"]) == .version)
    }

    @Test("Rejects invalid CLI arguments")
    func testParseErrors() {
        #expect(throws: CLIParseError.unknownCommand("bogus")) {
            _ = try ArtoCLI.parse(arguments: ["bogus"])
        }
        #expect(throws: CLIParseError.missingArguments("Usage: arto upload <file...> [options]")) {
            _ = try ArtoCLI.parse(arguments: ["upload"])
        }
        #expect(throws: CLIParseError.missingArguments("--slug can only be used when uploading a single file.")) {
            _ = try ArtoCLI.parse(arguments: ["upload", "a.png", "b.png", "--slug", "shared"])
        }
        #expect(throws: CLIParseError.invalidValue(flag: "--slug", value: "!!!")) {
            _ = try ArtoCLI.parse(arguments: ["upload", "a.png", "--slug", "!!!"])
        }
        #expect(throws: CLIParseError.invalidValue(flag: "--format", value: "yaml")) {
            _ = try ArtoCLI.parse(arguments: ["clip", "--format", "yaml"])
        }
    }

    @Test("CLIInstaller handles install, pointingElsewhere, update, remove, and conflicts")
    func testCLIInstallerLifecycle() throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("arto-cli-test-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let linkPath = tempDir.appendingPathComponent("arto").path
        let execA = tempDir.appendingPathComponent("A.app/Contents/MacOS/Arto").path
        let execB = tempDir.appendingPathComponent("B.app/Contents/MacOS/Arto").path
        let otherTool = tempDir.appendingPathComponent("other-tool").path

        let installerA = CLIInstaller(linkPath: linkPath, executablePath: execA)
        let installerB = CLIInstaller(linkPath: linkPath, executablePath: execB)

        // Initially not installed
        #expect(installerA.status() == .notInstalled(linkPath: linkPath))

        // Install A
        try installerA.installOrUpdate()
        #expect(installerA.status() == .installed(linkPath: linkPath, destination: execA))

        // Viewed from B, points elsewhere
        #expect(installerB.status() == .pointingElsewhere(
            linkPath: linkPath,
            currentDestination: execA,
            expectedDestination: execB
        ))

        // Update to B
        try installerB.installOrUpdate()
        #expect(installerB.status() == .installed(linkPath: linkPath, destination: execB))

        // Remove
        try installerB.remove()
        #expect(installerB.status() == .notInstalled(linkPath: linkPath))

        // Regular file conflict protection
        try Data("not-arto".utf8).write(to: URL(fileURLWithPath: linkPath))
        #expect(installerA.status() == .conflict(linkPath: linkPath))
        #expect(throws: CLIInstallerError.self) {
            try installerA.installOrUpdate()
        }
        #expect(throws: CLIInstallerError.self) {
            try installerA.remove()
        }
        try fm.removeItem(atPath: linkPath)

        // Symlink to unrelated tool conflict protection
        try fm.createSymbolicLink(atPath: linkPath, withDestinationPath: otherTool)
        #expect(installerA.status() == .conflict(linkPath: linkPath))
        #expect(throws: CLIInstallerError.self) {
            try installerA.remove()
        }
    }

    @Test("CLIInstaller detects Homebrew and /usr/local/bin paths with priority")
    func testCLIInstallerMultiPathDetection() throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("arto-cli-multi-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let homebrewBin = tempDir.appendingPathComponent("opt/homebrew/bin", isDirectory: true)
        let usrLocalBin = tempDir.appendingPathComponent("usr/local/bin", isDirectory: true)
        try fm.createDirectory(at: usrLocalBin, withIntermediateDirectories: true)

        let homebrewLink = homebrewBin.appendingPathComponent("arto").path
        let usrLocalLink = usrLocalBin.appendingPathComponent("arto").path
        let execA = tempDir.appendingPathComponent("A.app/Contents/MacOS/Arto").path
        let execB = tempDir.appendingPathComponent("B.app/Contents/MacOS/Arto").path

        // When only usr/local/bin exists, preferredInstallPath selects it.
        let installerOnlyUsrLocal = CLIInstaller(
            searchPaths: [homebrewLink, usrLocalLink],
            executablePath: execA
        )
        #expect(installerOnlyUsrLocal.preferredInstallPath == usrLocalLink)
        #expect(installerOnlyUsrLocal.status() == .notInstalled(linkPath: usrLocalLink))

        // When opt/homebrew/bin also exists, preferredInstallPath selects it first.
        try fm.createDirectory(at: homebrewBin, withIntermediateDirectories: true)
        let installer = CLIInstaller(
            searchPaths: [homebrewLink, usrLocalLink],
            executablePath: execA
        )
        #expect(installer.preferredInstallPath == homebrewLink)
        #expect(installer.status() == .notInstalled(linkPath: homebrewLink))

        // Only Homebrew link exists pointing to execA.
        try fm.createSymbolicLink(atPath: homebrewLink, withDestinationPath: execA)
        #expect(installer.status() == .installed(linkPath: homebrewLink, destination: execA))

        // Only /usr/local/bin link exists pointing to execA.
        try fm.removeItem(atPath: homebrewLink)
        try fm.createSymbolicLink(atPath: usrLocalLink, withDestinationPath: execA)
        #expect(installer.status() == .installed(linkPath: usrLocalLink, destination: execA))

        // Priority: .installed wins over .pointingElsewhere.
        try fm.createSymbolicLink(atPath: homebrewLink, withDestinationPath: execB)
        #expect(installer.status() == .installed(linkPath: usrLocalLink, destination: execA))

        // Updating a .pointingElsewhere Homebrew link updates it in place without creating usrLocalLink.
        try fm.removeItem(atPath: usrLocalLink)
        #expect(installer.status() == .pointingElsewhere(
            linkPath: homebrewLink,
            currentDestination: execB,
            expectedDestination: execA
        ))
        let updatedPath = try installer.installOrUpdate()
        #expect(updatedPath == homebrewLink)
        #expect(installer.status() == .installed(linkPath: homebrewLink, destination: execA))
        #expect(!fm.fileExists(atPath: usrLocalLink))

        // Removing deletes the active Homebrew link.
        let removedPaths = try installer.remove()
        #expect(removedPaths == [homebrewLink])
        #expect(!fm.fileExists(atPath: homebrewLink))
        #expect(installer.status() == .notInstalled(linkPath: homebrewLink))

        // Removing when both Homebrew and /usr/local/bin Arto links exist deletes both in one call.
        try fm.createSymbolicLink(atPath: homebrewLink, withDestinationPath: execA)
        try fm.createSymbolicLink(atPath: usrLocalLink, withDestinationPath: execB)
        let removedBoth = try installer.remove()
        #expect(removedBoth == [homebrewLink, usrLocalLink])
        #expect(!fm.fileExists(atPath: homebrewLink))
        #expect(!fm.fileExists(atPath: usrLocalLink))
        #expect(installer.status() == .notInstalled(linkPath: homebrewLink))

        // Removing removes valid Arto links while leaving non-Arto conflict files untouched.
        try fm.createSymbolicLink(atPath: homebrewLink, withDestinationPath: execA)
        try Data("not-arto".utf8).write(to: URL(fileURLWithPath: usrLocalLink))
        let removedSafe = try installer.remove()
        #expect(removedSafe == [homebrewLink])
        #expect(!fm.fileExists(atPath: homebrewLink))
        #expect(fm.fileExists(atPath: usrLocalLink))
        #expect(installer.status() == .conflict(linkPath: usrLocalLink))
    }

    @Test("CLIPathWatcher notifies on symlink creation and removal")
    func testCLIPathWatcherNotifies() async throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("arto-cli-watch-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let linkPath = tempDir.appendingPathComponent("arto").path
        let targetPath = tempDir.appendingPathComponent("Arto.app/Contents/MacOS/Arto").path

        let watcher = CLIPathWatcher()
        defer { watcher.stop() }

        let stream = AsyncStream<Void> { continuation in
            watcher.start(watchingPaths: [linkPath]) {
                continuation.yield()
            }
        }

        try fm.createSymbolicLink(atPath: linkPath, withDestinationPath: targetPath)

        let notified = await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                var iterator = stream.makeAsyncIterator()
                _ = await iterator.next()
                return true
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(3))
                return false
            }
            let first = await group.next() ?? false
            group.cancelAll()
            return first
        }
        #expect(notified)
    }
}
