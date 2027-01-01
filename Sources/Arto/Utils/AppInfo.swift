import Foundation

enum AppInfo {
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.1"
    }

    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "2"
    }

    static var shortVersion: String {
        "v\(version)"
    }

    static func formatDisplayVersion(version: String, build: String) -> String {
        let trimmedBuild = build.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedBuild.isEmpty {
            return "v\(version)"
        }
        return "v\(version) (\(trimmedBuild))"
    }

    static var displayVersion: String {
        formatDisplayVersion(version: version, build: build)
    }

    static let repositoryURL = URL(string: "https://github.com/mrasong/arto")!
    static let releasesURL = URL(string: "https://github.com/mrasong/arto/releases")!
    static let copyright = "MIT License · © 2026 mrasong"
}
