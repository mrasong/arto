import CryptoKit
import Foundation

enum R2Error: LocalizedError, Sendable {
    case missingConfiguration
    case missingCredentials
    case invalidEndpoint
    case invalidPublicURL
    case httpError(statusCode: Int, message: String)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .missingConfiguration:
            return "R2 configuration is incomplete. Please set Account ID, Bucket, and Custom Domain in Settings."
        case .missingCredentials:
            return "R2 credentials are missing. Please enter your Access Key ID and Secret Access Key in Settings."
        case .invalidEndpoint:
            return "Could not construct a valid Cloudflare R2 endpoint URL."
        case .invalidPublicURL:
            return "Could not construct a valid public CDN URL from your Custom Domain."
        case .httpError(let statusCode, let message):
            if message.isEmpty {
                return "R2 request failed with HTTP \(statusCode)."
            }
            return "R2 request failed with HTTP \(statusCode): \(message)"
        case .invalidResponse:
            return "Received an invalid response from Cloudflare R2."
        }
    }
}

enum R2Signer {
    private static let hexDigits = Array("0123456789ABCDEF".utf8)
    private static let lowercaseHexDigits = Array("0123456789abcdef".utf8)

    /// Strict RFC 3986 URI path encoding:
    /// leaves unreserved characters (A-Z a-z 0-9 - _ . ~) and `/` untouched,
    /// percent-encodes every other UTF-8 byte using uppercase hex.
    static func encodeURIPath(_ path: String) -> String {
        var result: [UInt8] = []
        result.reserveCapacity(path.utf8.count)

        for byte in path.utf8 {
            if isUnreserved(byte) || byte == 0x2F /* '/' */ {
                result.append(byte)
            } else {
                result.append(0x25 /* '%' */)
                result.append(hexDigits[Int(byte >> 4)])
                result.append(hexDigits[Int(byte & 0x0F)])
            }
        }
        return String(decoding: result, as: UTF8.self)
    }

    static func sha256Hex(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return hexString(digest)
    }

    static func hmacSHA256(key: Data, data: Data) -> Data {
        let symmetricKey = SymmetricKey(data: key)
        let mac = HMAC<SHA256>.authenticationCode(for: data, using: symmetricKey)
        return Data(mac)
    }

    static func signingKey(
        secretAccessKey: String,
        dateStamp: String,
        region: String = "auto",
        service: String = "s3"
    ) -> Data {
        let kSecret = Data("AWS4\(secretAccessKey)".utf8)
        let kDate = hmacSHA256(key: kSecret, data: Data(dateStamp.utf8))
        let kRegion = hmacSHA256(key: kDate, data: Data(region.utf8))
        let kService = hmacSHA256(key: kRegion, data: Data(service.utf8))
        return hmacSHA256(key: kService, data: Data("aws4_request".utf8))
    }

    static func canonicalHeadersAndSignedHeaders(from headers: [String: String]) -> (canonical: String, signed: String) {
        var normalized: [String: String] = [:]
        normalized.reserveCapacity(headers.count)

        for (key, value) in headers {
            let lowerKey = key.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            let collapsedValue = collapseWhitespace(value)
            normalized[lowerKey] = collapsedValue
        }

        let sortedKeys = normalized.keys.sorted()
        let canonical = sortedKeys
            .map { key in "\(key):\(normalized[key] ?? "")\n" }
            .joined()
        let signed = sortedKeys.joined(separator: ";")
        return (canonical, signed)
    }

    static func sign(
        request: URLRequest,
        canonicalPath: String,
        payload: Data,
        credentials: R2Credentials,
        date: Date = Date(),
        region: String = "auto",
        service: String = "s3"
    ) throws -> URLRequest {
        guard let url = request.url, let host = url.host else {
            throw R2Error.invalidEndpoint
        }
        guard credentials.isComplete else {
            throw R2Error.missingCredentials
        }

        var signedRequest = request
        let accessKey = credentials.accessKeyId.trimmingCharacters(in: .whitespacesAndNewlines)
        let secretKey = credentials.secretAccessKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let method = (request.httpMethod ?? "GET").uppercased()
        let amzDate = formatAmzDate(date)
        let dateStamp = String(amzDate.prefix(8))
        let payloadHash = sha256Hex(payload)

        let hostHeader: String
        if let port = url.port,
           !((url.scheme == "https" && port == 443) || (url.scheme == "http" && port == 80)) {
            hostHeader = "\(host):\(port)"
        } else {
            hostHeader = host
        }

        signedRequest.setValue(hostHeader, forHTTPHeaderField: "Host")
        signedRequest.setValue(amzDate, forHTTPHeaderField: "x-amz-date")
        signedRequest.setValue(payloadHash, forHTTPHeaderField: "x-amz-content-sha256")

        let allHeaders = signedRequest.allHTTPHeaderFields ?? [:]
        let (canonicalHeaders, signedHeaders) = canonicalHeadersAndSignedHeaders(from: allHeaders)

        let encodedPath = encodeURIPath(canonicalPath.hasPrefix("/") ? canonicalPath : "/\(canonicalPath)")
        let canonicalQuery = canonicalQueryString(from: url)

        let canonicalRequest = [
            method,
            encodedPath,
            canonicalQuery,
            canonicalHeaders,
            signedHeaders,
            payloadHash
        ].joined(separator: "\n")

        let credentialScope = "\(dateStamp)/\(region)/\(service)/aws4_request"
        let canonicalRequestHash = sha256Hex(Data(canonicalRequest.utf8))
        let stringToSign = [
            "AWS4-HMAC-SHA256",
            amzDate,
            credentialScope,
            canonicalRequestHash
        ].joined(separator: "\n")

        let key = signingKey(
            secretAccessKey: secretKey,
            dateStamp: dateStamp,
            region: region,
            service: service
        )
        let signatureData = hmacSHA256(key: key, data: Data(stringToSign.utf8))
        let signature = hexString(signatureData)

        let authorization =
            "AWS4-HMAC-SHA256 Credential=\(accessKey)/\(credentialScope), " +
            "SignedHeaders=\(signedHeaders), " +
            "Signature=\(signature)"
        signedRequest.setValue(authorization, forHTTPHeaderField: "Authorization")

        return signedRequest
    }

    static func formatAmzDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        return formatter.string(from: date)
    }

    private static func isUnreserved(_ byte: UInt8) -> Bool {
        switch byte {
        case 0x41...0x5A, // A-Z
             0x61...0x7A, // a-z
             0x30...0x39, // 0-9
             0x2D,        // -
             0x5F,        // _
             0x2E,        // .
             0x7E:        // ~
            return true
        default:
            return false
        }
    }

    private static func collapseWhitespace(_ value: String) -> String {
        value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0 == " " || $0 == "\t" })
            .joined(separator: " ")
    }

    private static func canonicalQueryString(from url: URL) -> String {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let items = components.queryItems,
              !items.isEmpty else {
            return ""
        }
        return items
            .map { item in
                (encodeQueryComponent(item.name), encodeQueryComponent(item.value ?? ""))
            }
            .sorted { lhs, rhs in
                if lhs.0 != rhs.0 { return lhs.0 < rhs.0 }
                return lhs.1 < rhs.1
            }
            .map { "\($0.0)=\($0.1)" }
            .joined(separator: "&")
    }

    private static func encodeQueryComponent(_ value: String) -> String {
        var result: [UInt8] = []
        result.reserveCapacity(value.utf8.count)
        for byte in value.utf8 {
            if isUnreserved(byte) {
                result.append(byte)
            } else {
                result.append(0x25 /* '%' */)
                result.append(hexDigits[Int(byte >> 4)])
                result.append(hexDigits[Int(byte & 0x0F)])
            }
        }
        return String(decoding: result, as: UTF8.self)
    }

    private static func hexString<S: Sequence>(_ bytes: S) -> String where S.Element == UInt8 {
        var output: [UInt8] = []
        for byte in bytes {
            output.append(lowercaseHexDigits[Int(byte >> 4)])
            output.append(lowercaseHexDigits[Int(byte & 0x0F)])
        }
        return String(decoding: output, as: UTF8.self)
    }
}

struct R2Client: Sendable {
    static let cacheControlHeader = "public, max-age=31536000, immutable"
    static let probeObjectKey = ".arto-probe"

    let config: R2Config
    let credentials: R2Credentials
    let session: URLSession

    init(
        config: R2Config,
        credentials: R2Credentials,
        session: URLSession = .shared
    ) {
        self.config = config
        self.credentials = credentials
        self.session = session
    }

    func putObject(data: Data, key: String, contentType: String) async throws -> URL {
        guard config.isConfigured else { throw R2Error.missingConfiguration }
        guard credentials.isComplete else { throw R2Error.missingCredentials }

        let (endpointURL, canonicalPath) = try makeEndpoint(forKey: key)
        var request = URLRequest(url: endpointURL)
        request.httpMethod = "PUT"
        request.httpBody = data
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        request.setValue(Self.cacheControlHeader, forHTTPHeaderField: "Cache-Control")

        let signedRequest = try R2Signer.sign(
            request: request,
            canonicalPath: canonicalPath,
            payload: data,
            credentials: credentials
        )

        let (responseData, response) = try await session.data(for: signedRequest)
        try validate(response: response, body: responseData)

        guard let publicURL = config.publicURL(forKey: key) else {
            throw R2Error.invalidPublicURL
        }
        return publicURL
    }

    func deleteObject(key: String) async throws {
        guard config.isConfigured else { throw R2Error.missingConfiguration }
        guard credentials.isComplete else { throw R2Error.missingCredentials }

        let (endpointURL, canonicalPath) = try makeEndpoint(forKey: key)
        var request = URLRequest(url: endpointURL)
        request.httpMethod = "DELETE"

        let signedRequest = try R2Signer.sign(
            request: request,
            canonicalPath: canonicalPath,
            payload: Data(),
            credentials: credentials
        )

        let (responseData, response) = try await session.data(for: signedRequest)
        try validate(response: response, body: responseData)
    }

    /// Probes R2 with a 0-byte `.arto-probe` PUT followed by DELETE so least-privilege
    /// bucket-scoped Object Read & Write tokens pass without requiring Bucket Admin permissions.
    func testConnection() async throws {
        guard config.isConfigured else { throw R2Error.missingConfiguration }
        guard credentials.isComplete else { throw R2Error.missingCredentials }

        let probeKey = makeProbeKey()
        _ = try await putObject(data: Data(), key: probeKey, contentType: "application/octet-stream")
        try await deleteObject(key: probeKey)
    }

    private func makeProbeKey() -> String {
        let prefix = config.trimmedPathPrefix
        if prefix.isEmpty {
            return Self.probeObjectKey
        }
        return "\(prefix)/\(Self.probeObjectKey)"
    }

    private func makeEndpoint(forKey key: String) throws -> (url: URL, canonicalPath: String) {
        let accountId = config.trimmedAccountId
        let bucket = config.trimmedBucket
        let cleanKey = key.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !accountId.isEmpty, !bucket.isEmpty, !cleanKey.isEmpty else {
            throw R2Error.invalidEndpoint
        }

        let canonicalPath = "/\(bucket)/\(cleanKey)"
        let encodedPath = R2Signer.encodeURIPath(canonicalPath)
        guard let url = URL(string: "https://\(accountId).r2.cloudflarestorage.com\(encodedPath)") else {
            throw R2Error.invalidEndpoint
        }
        return (url, canonicalPath)
    }

    private func validate(response: URLResponse, body: Data) throws {
        guard let http = response as? HTTPURLResponse else {
            throw R2Error.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            let message = extractErrorMessage(from: body)
            throw R2Error.httpError(statusCode: http.statusCode, message: message)
        }
    }

    private func extractErrorMessage(from body: Data) -> String {
        guard let raw = String(data: body, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return ""
        }
        // Pull <Message>...</Message> from S3/R2 XML error payloads if present.
        if let start = raw.range(of: "<Message>"),
           let end = raw.range(of: "</Message>", range: start.upperBound..<raw.endIndex) {
            return String(raw[start.upperBound..<end.lowerBound])
        }
        if raw.count > 240 {
            return String(raw.prefix(240)) + "…"
        }
        return raw
    }
}
