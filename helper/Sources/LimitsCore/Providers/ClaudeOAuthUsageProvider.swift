import Foundation
import Security

/// Why `ClaudeOAuthUsageProvider` has no usage to report. The raw values are
/// the error codes the snapshot store and the menu show.
public enum ClaudeOAuthErrorCode: String, Sendable, Hashable, CaseIterable {
    /// The Keychain has no Claude Code sign-in, or it holds no access token.
    case noToken = "oauth_no_token"
    /// The user declined the macOS Keychain prompt.
    case keychainDenied = "oauth_keychain_denied"
    /// The Keychain failed in another way.
    case keychainError = "oauth_keychain_error"
    /// The stored token has expired. Limits never refreshes it; Claude Code
    /// does the next time it runs.
    case tokenExpired = "oauth_token_expired"
    /// The endpoint refused the token (401 or 403).
    case unauthorized = "oauth_unauthorized"
    /// Another HTTP status.
    case httpError = "http_error"
    /// The request did not complete: offline, DNS, TLS or a timeout.
    case networkError = "network_error"
    /// The body was not JSON.
    case invalidResponse = "invalid_response"
    /// The body held no usable window.
    case noWindows = "no_windows"
}

/// The result of one Keychain lookup, so tests can stand in a fake Keychain.
public enum KeychainLookup: Sendable, Hashable {
    case found(Data)
    case notFound
    /// The user declined access, or the Keychain could not ask (locked, no UI).
    case denied
    case failed(status: Int32)
}

/// Reads one generic-password item. The real one is `SystemKeychain`.
public protocol KeychainReading: Sendable {
    func genericPassword(service: String) -> KeychainLookup
}

/// The macOS login Keychain, through `SecItemCopyMatching`. The first read
/// shows the macOS prompt asking whether Limits may use Claude Code's item.
public struct SystemKeychain: KeychainReading {
    public init() {}

    public func genericPassword(service: String) -> KeychainLookup {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecReturnData as String: true,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess:
            guard let data = item as? Data else { return .failed(status: status) }
            return .found(data)
        case errSecItemNotFound:
            return .notFound
        case errSecUserCanceled, errSecAuthFailed, errSecInteractionNotAllowed:
            return .denied
        default:
            return .failed(status: status)
        }
    }
}

/// One HTTP GET, so tests can stand in a fake server.
public protocol ClaudeOAuthHTTPClient: Sendable {
    func get(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

/// `URLSession` with an ephemeral configuration: no disk cache, no cookie or
/// credential storage, so neither the request's token nor the response is
/// written anywhere.
public struct EphemeralHTTPClient: ClaudeOAuthHTTPClient {
    private let session: URLSession

    public init(timeout: TimeInterval = ClaudeOAuthUsageProvider.defaultTimeout) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        session = URLSession(configuration: configuration)
    }

    public func get(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http)
    }
}

/// Claude Code's OAuth access token, held only for the length of one call.
/// Its descriptions are redacted so it cannot reach a log by accident.
struct ClaudeOAuthToken: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    let value: String
    /// From the item's `expiresAt` (Unix milliseconds), when present.
    let expiresAt: Date?

    var description: String { "<redacted>" }
    var debugDescription: String { "<redacted>" }

    /// Reads Claude Code's Keychain item: JSON with
    /// `claudeAiOauth.accessToken` and, optionally, `claudeAiOauth.expiresAt`.
    /// Everything else in it, including the refresh token, is ignored.
    static func parse(_ data: Data) -> ClaudeOAuthToken? {
        guard let json = try? JSONValue(data: data),
              let oauth = json["claudeAiOauth"],
              let token = oauth["accessToken"]?.stringValue,
              !token.isEmpty else { return nil }
        var expiresAt: Date?
        if case let .number(milliseconds)? = oauth["expiresAt"], milliseconds.isFinite, milliseconds > 0 {
            expiresAt = Date(timeIntervalSince1970: milliseconds / 1000)
        }
        return ClaudeOAuthToken(value: token, expiresAt: expiresAt)
    }
}

/// Claude usage from `GET https://api.anthropic.com/api/oauth/usage`, the
/// endpoint behind Claude Code's `/usage`. It is **undocumented** and may
/// change or disappear without notice; when it does, this provider reports
/// an error and the status line remains the fallback.
///
/// Off by default (`OptIns.claudeOAuth`): the app turns it on only after the
/// user agrees to `consentText`. Each call reads Claude Code's access token
/// from the Keychain, sends it in one request, and drops it. The token is
/// never stored, logged or refreshed: when it expires the call fails with
/// `oauth_token_expired` until Claude Code refreshes it. The call reaches
/// Anthropic's servers, so it obeys `Backoff`, and a 429 reports
/// `Retry-After` to the collector.
public struct ClaudeOAuthUsageProvider: UsageProvider {
    /// The `ProviderSnapshot.source` for this collector.
    public static let source = "claude-oauth"
    public static let endpoint = URL(string: "https://api.anthropic.com/api/oauth/usage")!
    /// Claude Code's Keychain item (a generic password).
    public static let keychainService = "Claude Code-credentials"
    /// The beta header the OAuth endpoints require.
    public static let betaHeader = "oauth-2025-04-20"
    public static let defaultTimeout: TimeInterval = 20

    /// The question the app asks before turning the provider on.
    public static let consentTitle = "Read Claude Code's sign-in from the Keychain?"
    /// The explanation shown with `consentTitle`, before the first Keychain access.
    public static let consentText = """
        Limits will read Claude Code's sign-in token from your login Keychain each time it \
        collects (about every 5 minutes) and send it only to api.anthropic.com to ask for your \
        Claude usage. The token is never saved, logged or refreshed by Limits.

        macOS will ask whether Limits may use the "\(keychainService)" item; choose Allow.

        The usage endpoint is undocumented and may change or stop working without notice. You \
        can turn this off at any time in Settings.
        """

    public var id: String { "claude" }
    public var obeysBackoff: Bool { true }

    public var keychain: any KeychainReading
    public var http: any ClaudeOAuthHTTPClient
    public var now: @Sendable () -> Date
    /// The `User-Agent` sent with the request.
    public var userAgent: String

    public init(
        keychain: any KeychainReading = SystemKeychain(),
        http: any ClaudeOAuthHTTPClient = EphemeralHTTPClient(),
        now: @escaping @Sendable () -> Date = { Date() },
        userAgent: String = "Limits/1.0"
    ) {
        self.keychain = keychain
        self.http = http
        self.now = now
        self.userAgent = userAgent
    }

    public func fetch() async -> ProviderFetchResult {
        let token: ClaudeOAuthToken
        switch keychain.genericPassword(service: Self.keychainService) {
        case .found(let data):
            guard let parsed = ClaudeOAuthToken.parse(data) else {
                return failure(.noToken, "the Keychain item holds no access token")
            }
            token = parsed
        case .notFound:
            return failure(.noToken, "no \(Self.keychainService) item in the Keychain")
        case .denied:
            return failure(.keychainDenied, nil)
        case .failed(let status):
            return failure(.keychainError, "OSStatus \(status)")
        }
        if let expiresAt = token.expiresAt, expiresAt <= now() {
            return failure(.tokenExpired, nil)
        }

        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await http.get(Self.request(token: token, userAgent: userAgent))
        } catch let error as URLError {
            return failure(.networkError, "URLError \(error.code.rawValue)")
        } catch {
            return failure(.networkError, nil)
        }

        switch response.statusCode {
        case 200..<300:
            break
        case 429:
            let header = response.value(forHTTPHeaderField: "Retry-After")
            return .rateLimited(retryAfter: Backoff.retryAfterSeconds(header: header, now: now()))
        case 401, 403:
            return failure(.unauthorized, "HTTP \(response.statusCode)")
        default:
            return failure(.httpError, "HTTP \(response.statusCode)")
        }

        let usage: NormalizedUsage
        do {
            usage = try ClaudeNormalizer.normalize(data: data)
        } catch {
            return failure(.invalidResponse, nil)
        }
        guard !usage.windows.isEmpty else { return failure(.noWindows, nil) }
        return .success(ProviderSnapshot(
            windows: usage.windows,
            plan: usage.plan,
            fetchedAt: now(),
            source: Self.source
        ))
    }

    static func request(token: ClaudeOAuthToken, userAgent: String) -> URLRequest {
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: defaultTimeout)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token.value)", forHTTPHeaderField: "Authorization")
        request.setValue(betaHeader, forHTTPHeaderField: "anthropic-beta")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        return request
    }

    /// Failure details are fixed text and status numbers only, never the
    /// token or the response body.
    private func failure(_ code: ClaudeOAuthErrorCode, _ detail: String?) -> ProviderFetchResult {
        .failure(code: code.rawValue, detail: detail)
    }
}
