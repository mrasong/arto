import Foundation
import Testing
@testable import Arto

@Suite("R2 SigV4 Signing & Encoding")
struct R2SigV4Tests {
    @Test("Strict RFC 3986 path encoding preserves unreserved chars and slashes")
    func testEncodeURIPath() {
        let raw = "/my-bucket/2026/12/hello world+test@foo:bar~baz_1.2.webp"
        let encoded = R2Signer.encodeURIPath(raw)
        #expect(encoded == "/my-bucket/2026/12/hello%20world%2Btest%40foo%3Abar~baz_1.2.webp")

        let utf8 = "/bucket/图片 1+2.png"
        #expect(R2Signer.encodeURIPath(utf8) == "/bucket/%E5%9B%BE%E7%89%87%201%2B2.png")
    }

    @Test("Canonical headers are lowercased, trimmed, and lexicographically sorted")
    func testCanonicalHeaders() {
        let headers: [String: String] = [
            "X-Amz-Date": "20261231T040000Z",
            "Host": "acct.r2.cloudflarestorage.com",
            "Content-Type": "  image/webp  ",
            "Cache-Control": "public,   max-age=31536000, immutable",
            "x-amz-content-sha256": "abc123"
        ]

        let result = R2Signer.canonicalHeadersAndSignedHeaders(from: headers)
        let expectedCanonical =
            "cache-control:public, max-age=31536000, immutable\n" +
            "content-type:image/webp\n" +
            "host:acct.r2.cloudflarestorage.com\n" +
            "x-amz-content-sha256:abc123\n" +
            "x-amz-date:20261231T040000Z\n"
        #expect(result.canonical == expectedCanonical)
        #expect(result.signed == "cache-control;content-type;host;x-amz-content-sha256;x-amz-date")
    }

    @Test("SigV4 signature matches deterministic test vector")
    func testSigV4DeterministicVector() throws {
        let url = try #require(URL(string: "https://testaccount.r2.cloudflarestorage.com/images/2026/12/hello%20world+1.webp"))
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.setValue("image/webp", forHTTPHeaderField: "Content-Type")
        request.setValue(R2Client.cacheControlHeader, forHTTPHeaderField: "Cache-Control")

        let payload = Data("arto-sigv4-vector".utf8)
        let credentials = R2Credentials(
            accessKeyId: "AKIAEXAMPLE123",
            secretAccessKey: "SECRETEXAMPLE456"
        )
        let fixedDate = try #require(ISO8601DateFormatter().date(from: "2026-12-31T04:00:00Z"))
        let canonicalPath = "/images/2026/12/hello world+1.webp"

        let signed = try R2Signer.sign(
            request: request,
            canonicalPath: canonicalPath,
            payload: payload,
            credentials: credentials,
            date: fixedDate,
            region: "auto",
            service: "s3"
        )

        let expectedPayloadHash = R2Signer.sha256Hex(payload)
        #expect(signed.value(forHTTPHeaderField: "x-amz-date") == "20261231T040000Z")
        #expect(signed.value(forHTTPHeaderField: "x-amz-content-sha256") == expectedPayloadHash)
        #expect(signed.value(forHTTPHeaderField: "Host") == "testaccount.r2.cloudflarestorage.com")

        // Independently recompute expected signature from the canonical request specification.
        let canonicalRequest = [
            "PUT",
            "/images/2026/12/hello%20world%2B1.webp",
            "",
            "cache-control:public, max-age=31536000, immutable\n" +
            "content-type:image/webp\n" +
            "host:testaccount.r2.cloudflarestorage.com\n" +
            "x-amz-content-sha256:\(expectedPayloadHash)\n" +
            "x-amz-date:20261231T040000Z\n",
            "cache-control;content-type;host;x-amz-content-sha256;x-amz-date",
            expectedPayloadHash
        ].joined(separator: "\n")

        let stringToSign = [
            "AWS4-HMAC-SHA256",
            "20261231T040000Z",
            "20261231/auto/s3/aws4_request",
            R2Signer.sha256Hex(Data(canonicalRequest.utf8))
        ].joined(separator: "\n")

        let signingKey = R2Signer.signingKey(
            secretAccessKey: "SECRETEXAMPLE456",
            dateStamp: "20261231",
            region: "auto",
            service: "s3"
        )
        let expectedSignature = R2Signer.hmacSHA256(key: signingKey, data: Data(stringToSign.utf8))
            .map { String(format: "%02x", $0) }
            .joined()

        let expectedAuth =
            "AWS4-HMAC-SHA256 Credential=AKIAEXAMPLE123/20261231/auto/s3/aws4_request, " +
            "SignedHeaders=cache-control;content-type;host;x-amz-content-sha256;x-amz-date, " +
            "Signature=\(expectedSignature)"

        #expect(signed.value(forHTTPHeaderField: "Authorization") == expectedAuth)
    }

    @Test("OutputFormat formats URL, Markdown, and HTML cleanly")
    func testOutputFormats() throws {
        let url = try #require(URL(string: "https://img.example.com/2026/12/a1b2c3d4e5f6.webp"))
        #expect(OutputFormat.url.format(url: url) == "https://img.example.com/2026/12/a1b2c3d4e5f6.webp")
        #expect(OutputFormat.markdown.format(url: url) == "![](https://img.example.com/2026/12/a1b2c3d4e5f6.webp)")
        #expect(OutputFormat.html.format(url: url) == "<img src=\"https://img.example.com/2026/12/a1b2c3d4e5f6.webp\" alt=\"\" />")
    }

    @Test("Localization switches cleanly between Simplified Chinese and English")
    func testLocalizationSwitching() {
        #expect(AppLanguage.zhHans.resolved == .zhHans)
        #expect(AppLanguage.en.resolved == .en)

        let zh = L10n(language: .zhHans)
        let en = L10n(language: .en)

        #expect(zh.settingsWindowTitle == "Arto 设置")
        #expect(en.settingsWindowTitle == "Arto Settings")
        #expect(zh.menuUploadClipboard == "上传剪贴板")
        #expect(en.menuUploadClipboard == "Upload Clipboard")
        #expect(zh.testConnection == "测试连接")
        #expect(en.testConnection == "Test Connection")
        #expect(AppLanguage.system.displayName(in: .zhHans) == "跟随系统")
        #expect(AppLanguage.system.displayName(in: .en) == "Follow System")
    }

    @Test("Static relativeTime formats seconds, minutes, hours, days, and dates")
    func testRelativeTime() throws {
        let now = try #require(ISO8601DateFormatter().date(from: "2026-12-31T12:00:00Z"))
        let zh = L10n(language: .zhHans)
        let en = L10n(language: .en)

        #expect(zh.relativeTime(from: now.addingTimeInterval(-30), now: now) == "刚刚")
        #expect(en.relativeTime(from: now.addingTimeInterval(-30), now: now) == "Just now")

        #expect(zh.relativeTime(from: now.addingTimeInterval(-180), now: now) == "3 分钟前")
        #expect(en.relativeTime(from: now.addingTimeInterval(-180), now: now) == "3m ago")

        #expect(zh.relativeTime(from: now.addingTimeInterval(-7200), now: now) == "2 小时前")
        #expect(en.relativeTime(from: now.addingTimeInterval(-7200), now: now) == "2h ago")

        #expect(zh.relativeTime(from: now.addingTimeInterval(-3 * 86400), now: now) == "3 天前")
        #expect(en.relativeTime(from: now.addingTimeInterval(-3 * 86400), now: now) == "3d ago")

        #expect(zh.relativeTime(from: now.addingTimeInterval(-10 * 86400), now: now) == "2026-12-21")
        #expect(en.relativeTime(from: now.addingTimeInterval(-10 * 86400), now: now) == "2026-12-21")
    }

    @Test("AppInfo formats version and About strings localize cleanly")
    func testAppInfoAndAboutL10n() {
        #expect(AppInfo.formatDisplayVersion(version: "0.1.0", build: "1") == "v0.1.0 (1)")
        #expect(AppInfo.formatDisplayVersion(version: "0.2.0", build: "") == "v0.2.0")

        let zh = L10n(language: .zhHans)
        let en = L10n(language: .en)
        #expect(zh.aboutWindowTitle == "关于 Arto")
        #expect(en.aboutWindowTitle == "About Arto")
        #expect(zh.menuAbout == "关于 Arto")
        #expect(en.menuAbout == "About Arto")
    }
}
