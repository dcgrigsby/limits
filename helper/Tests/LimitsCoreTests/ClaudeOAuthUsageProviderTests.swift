import Foundation
@testable import LimitsCore
import Testing

// The opt-in Claude OAuth usage provider: off by default, the token never
// reaching disk or error text, and 429 handling through the Collector.
// Everything runs against a fake Keychain and a fake server.

private let oauthBase = Date(timeIntervalSince1970: 1_796_900_000)
/// A token no real response or file would contain by chance.
private let secret = "sk-ant-oat01-TEST-SECRET-\(UUID().uuidString)"

private func oauthRoot() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("limits-oauth-tests-\(UUID().uuidString)", isDirectory: true)
}

private func keychainItem(token: String = secret, expiresAt: Date? = oauthBase.addingTimeInterval(3600)) -> Data {
    var oauth: [String: Any] = [
        "accessToken": token,
        "refreshToken": "sk-ant-ort01-REFRESH-\(UUID().uuidString)",
        "scopes": ["user:inference", "user:profile"],
        "subscriptionType": "max",
    ]
    if let expiresAt { oauth["expiresAt"] = expiresAt.timeIntervalSince1970 * 1000 }
    return try! JSONSerialization.data(withJSONObject: ["claudeAiOauth": oauth])
}

private let usageBody = Data("""
    {"five_hour": {"utilization": 42.0, "resets_at": "2026-12-10T20:00:00Z"},
     "seven_day": {"utilization": 10, "resets_at": "2026-12-14T08:00:00Z"},
     "seven_day_opus": null}
    """.utf8)

/// A Keychain holding one scripted lookup, counting reads.
private final class FakeKeychain: KeychainReading, @unchecked Sendable {
    private let lock = NSLock()
    private let lookup: KeychainLookup
    private var _reads: [String] = []
    init(_ lookup: KeychainLookup) { self.lookup = lookup }
    var reads: [String] { lock.withLock { _reads } }
    func genericPassword(service: String) -> KeychainLookup {
        lock.withLock { _reads.append(service) }
        return lookup
    }
}

/// A server answering from a script, recording each request.
private final class FakeServer: ClaudeOAuthHTTPClient, @unchecked Sendable {
    enum Reply {
        case http(Int, Data, [String: String])
        case error(any Error)
    }

    private let lock = NSLock()
    private var script: [Reply]
    private var _requests: [URLRequest] = []

    init(_ script: [Reply]) { self.script = script }
    var requests: [URLRequest] { lock.withLock { _requests } }

    func get(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let reply: Reply = lock.withLock {
            _requests.append(request)
            return script.count > 1 ? script.removeFirst() : script[0]
        }
        switch reply {
        case let .http(status, body, headers):
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
            return (body, response)
        case let .error(error):
            throw error
        }
    }
}

private final class OAuthClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Date
    init(_ start: Date) { value = start }
    var now: Date { lock.withLock { value } }
    func advance(_ seconds: TimeInterval) { lock.withLock { value = value.addingTimeInterval(seconds) } }
}

private func provider(
    _ keychain: FakeKeychain = FakeKeychain(.found(keychainItem())),
    _ server: FakeServer,
    clock: OAuthClock = OAuthClock(oauthBase)
) -> ClaudeOAuthUsageProvider {
    ClaudeOAuthUsageProvider(keychain: keychain, http: server, now: { clock.now })
}

/// Every byte under `root`, for checking that the token never lands on disk.
private func allFileContents(under root: URL) throws -> String {
    var text = ""
    let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)
    while let url = enumerator?.nextObject() as? URL {
        if let data = try? Data(contentsOf: url) { text += String(decoding: data, as: UTF8.self) }
    }
    return text
}

@Suite("Claude OAuth usage provider")
struct ClaudeOAuthUsageProviderTests {
    // MARK: Off by default, consent first

    @Test("the opt-in is off by default and the Keychain is never read without it")
    func offByDefault() async throws {
        #expect(LimitsSettings.defaults.optIns.claudeOAuth == false)
        let decoded = try JSONDecoder().decode(LimitsSettings.self, from: Data(#"{"schemaVersion":1}"#.utf8))
        #expect(decoded.optIns.claudeOAuth == false)

        let keychain = FakeKeychain(.found(keychainItem()))
        let server = FakeServer([.http(200, usageBody, [:])])
        let root = oauthRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let providers = UsageProviders.enabled(
            in: .defaults, files: ClaudeStatusLineFiles(directory: root),
            claudeOAuth: provider(keychain, server))
        #expect(providers.map(\.id) == ["claude", "codex"])
        #expect(providers[0] is ClaudeStatusLineUsageProvider)

        let collector = Collector(store: SnapshotStore(root: root), now: { oauthBase })
        _ = await collector.collect(providers.filter { $0.id == "claude" }, trigger: .launch)
        #expect(keychain.reads.isEmpty)
        #expect(server.requests.isEmpty)
    }

    @Test("with the opt-in on, Claude comes from the OAuth endpoint and obeys backoff")
    func optInSelectsOAuth() {
        var settings = LimitsSettings.defaults
        settings.optIns.claudeOAuth = true
        let providers = UsageProviders.enabled(
            in: settings, files: ClaudeStatusLineFiles(directory: oauthRoot()),
            claudeOAuth: provider(FakeKeychain(.notFound), FakeServer([.http(200, usageBody, [:])])))
        #expect(providers.map(\.id) == ["claude", "codex"])
        #expect(providers[0] is ClaudeOAuthUsageProvider)
        #expect(providers[0].obeysBackoff)
    }

    @Test("the consent text explains the Keychain read, the endpoint and how to turn it off")
    func consentText() {
        let text = ClaudeOAuthUsageProvider.consentText
        #expect(ClaudeOAuthUsageProvider.consentTitle.contains("Keychain"))
        #expect(text.contains("Keychain"))
        #expect(text.contains(ClaudeOAuthUsageProvider.keychainService))
        #expect(text.contains("api.anthropic.com"))
        #expect(text.contains("undocumented"))
        #expect(text.contains("never saved"))
        #expect(text.contains("Settings"))
    }

    // MARK: Request and normalization

    @Test("a 200 is normalized with ClaudeNormalizer and sends the token only in Authorization")
    func success() async throws {
        let server = FakeServer([.http(200, usageBody, [:])])
        let keychain = FakeKeychain(.found(keychainItem()))
        let result = await provider(keychain, server).fetch()

        guard case .success(let snapshot) = result else {
            Issue.record("expected success, got \(result)")
            return
        }
        #expect(snapshot.windows.map(\.id) == ["claude:five_hour", "claude:seven_day"])
        #expect(snapshot.windows.first?.remainingPercent == 58)
        #expect(snapshot.source == ClaudeOAuthUsageProvider.source)
        #expect(snapshot.fetchedAt == oauthBase)
        #expect(keychain.reads == ["Claude Code-credentials"])

        let request = try #require(server.requests.first)
        #expect(request.url == URL(string: "https://api.anthropic.com/api/oauth/usage"))
        #expect(request.httpMethod == "GET")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(secret)")
        #expect(request.value(forHTTPHeaderField: "anthropic-beta") == "oauth-2025-04-20")
        let otherHeaders = (request.allHTTPHeaderFields ?? [:]).filter { $0.key != "Authorization" }
        #expect(!otherHeaders.values.contains { $0.contains(secret) })
        #expect(request.url?.absoluteString.contains(secret) == false)
    }

    @Test("Keychain and token problems fail with documented codes and skip the request",
          arguments: [
              (KeychainLookup.notFound, "oauth_no_token"),
              (.denied, "oauth_keychain_denied"),
              (.failed(status: -25300), "oauth_keychain_error"),
              (.found(Data("not json".utf8)), "oauth_no_token"),
              (.found(Data(#"{"claudeAiOauth":{"accessToken":""}}"#.utf8)), "oauth_no_token"),
              (.found(keychainItem(expiresAt: oauthBase.addingTimeInterval(-60))), "oauth_token_expired"),
          ])
    func keychainFailures(lookup: KeychainLookup, code: String) async {
        let server = FakeServer([.http(200, usageBody, [:])])
        let result = await provider(FakeKeychain(lookup), server).fetch()
        guard case .failure(let got, _) = result else {
            Issue.record("expected failure, got \(result)")
            return
        }
        #expect(got == code)
        #expect(server.requests.isEmpty)
    }

    @Test("a token without expiresAt is still used")
    func noExpiry() async {
        let server = FakeServer([.http(200, usageBody, [:])])
        let result = await provider(FakeKeychain(.found(keychainItem(expiresAt: nil))), server).fetch()
        guard case .success = result else {
            Issue.record("expected success, got \(result)")
            return
        }
        #expect(server.requests.count == 1)
    }

    @Test("HTTP and body failures map to documented codes",
          arguments: [
              (401, "{}", "oauth_unauthorized"),
              (403, "{}", "oauth_unauthorized"),
              (500, "{}", "http_error"),
              (200, "<html>", "invalid_response"),
              (200, "{}", "no_windows"),
          ])
    func httpFailures(status: Int, body: String, code: String) async {
        let result = await provider(FakeKeychain(.found(keychainItem())), FakeServer([.http(status, Data(body.utf8), [:])])).fetch()
        guard case .failure(let got, _) = result else {
            Issue.record("expected failure, got \(result)")
            return
        }
        #expect(got == code)
    }

    @Test("a network error is network_error")
    func networkError() async {
        let result = await provider(FakeKeychain(.found(keychainItem())), FakeServer([.error(URLError(.notConnectedToInternet))])).fetch()
        #expect(result == .failure(code: "network_error", detail: "URLError \(URLError.Code.notConnectedToInternet.rawValue)"))
    }

    // MARK: The token stays secret

    @Test("the token never reaches the snapshot store, failure details or descriptions")
    func tokenNeverStored() async throws {
        let root = oauthRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let clock = OAuthClock(oauthBase)
        // Every reply echoes the token back, as a misbehaving server might.
        let echo = Data(#"{"error": "bad token \#(secret)"}"#.utf8)
        let server = FakeServer([
            .http(200, usageBody, [:]),
            .http(401, echo, [:]),
            .http(500, echo, [:]),
            .http(200, echo, [:]),
            .http(429, echo, ["Retry-After": "60"]),
            .error(URLError(.timedOut)),
        ])
        // The token outlives the six hours this test spans.
        let item = keychainItem(expiresAt: oauthBase.addingTimeInterval(24 * 3600))
        let oauth = provider(FakeKeychain(.found(item)), server, clock: clock)
        let collector = Collector(store: SnapshotStore(root: root), now: { clock.now })

        var details: [String] = []
        for _ in 0..<6 {
            let report = await collector.collect([oauth], trigger: .manual)
            if case .failed(_, let detail)? = report.outcomes["claude"], let detail { details.append(detail) }
            if let storeError = report.storeError { details.append(storeError) }
            clock.advance(Backoff.maximumDelay + 1)
        }
        #expect(server.requests.count == 6)
        #expect(!details.isEmpty)
        #expect(!details.contains { $0.contains(secret) })

        let onDisk = try allFileContents(under: root)
        #expect(onDisk.contains("claude"))
        #expect(!onDisk.contains(secret))
        #expect(!onDisk.contains("sk-ant-"))

        let token = try #require(ClaudeOAuthToken.parse(item))
        #expect(token.value == secret)
        #expect(String(describing: token) == "<redacted>")
        #expect(String(reflecting: token) == "<redacted>")
        #expect(!"\(token)".contains(secret))
    }

    // MARK: 429

    @Test("a 429 reports Retry-After, as seconds or an HTTP date")
    func rateLimited() async {
        let seconds = await provider(FakeKeychain(.found(keychainItem())),
                                     FakeServer([.http(429, Data(), ["Retry-After": "120"])])).fetch()
        #expect(seconds == .rateLimited(retryAfter: 120))

        let date = await provider(FakeKeychain(.found(keychainItem())),
                                  FakeServer([.http(429, Data(), ["Retry-After": "Thu, 10 Dec 2026 20:00:00 GMT"])])).fetch()
        let expected = Date(timeIntervalSince1970: 1_796_932_800).timeIntervalSince(oauthBase)
        #expect(date == .rateLimited(retryAfter: expected))

        let none = await provider(FakeKeychain(.found(keychainItem())), FakeServer([.http(429, Data(), [:])])).fetch()
        #expect(none == .rateLimited(retryAfter: nil))
    }

    @Test("429s back off through the Collector: no call while waiting, doubling, Retry-After honoured")
    func backoffThroughCollector() async throws {
        let root = oauthRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let clock = OAuthClock(oauthBase)
        let server = FakeServer([
            .http(429, Data(), [:]),
            .http(429, Data(), [:]),
            .http(429, Data(), ["Retry-After": "1800"]),
            .http(200, usageBody, [:]),
        ])
        let oauth = provider(FakeKeychain(.found(keychainItem())), server, clock: clock)
        let collector = Collector(store: SnapshotStore(root: root), now: { clock.now })

        // First 429: wait 5 minutes.
        var report = await collector.collect([oauth], trigger: .timer)
        #expect(report.outcomes["claude"] == .rateLimited(until: oauthBase.addingTimeInterval(300)))
        #expect(report.snapshots["claude"]?.error == Collector.rateLimitedCode)

        // Inside the wait nothing is sent.
        clock.advance(200)
        report = await collector.collect([oauth], trigger: .manual)
        #expect(report.outcomes["claude"] == .waiting(until: oauthBase.addingTimeInterval(300)))
        #expect(server.requests.count == 1)

        // Second 429: the wait doubles to 10 minutes.
        clock.advance(101)
        var start = clock.now
        report = await collector.collect([oauth], trigger: .timer)
        #expect(report.outcomes["claude"] == .rateLimited(until: start.addingTimeInterval(600)))

        // Third 429 asks for 30 minutes, more than the doubled 20.
        clock.advance(601)
        start = clock.now
        report = await collector.collect([oauth], trigger: .timer)
        #expect(report.outcomes["claude"] == .rateLimited(until: start.addingTimeInterval(1800)))
        #expect(try SnapshotStore(root: root).snapshot(for: "claude")?.backoff?.backoffUntil == start.addingTimeInterval(1800))

        // After the wait, a success clears the backoff.
        clock.advance(1801)
        report = await collector.collect([oauth], trigger: .timer)
        #expect(report.outcomes["claude"] == .collected)
        #expect(server.requests.count == 4)
        #expect(await collector.backoffState(for: "claude")?.backoffUntil == nil)
    }

    // MARK: Menu text

    @Test("OAuth errors read as plain language, and old OAuth data is not blamed on Claude Code")
    func menuText() {
        #expect(ProviderStatus.errorMessage("oauth_no_token", provider: "claude") == "Claude Code sign-in not found in the Keychain")
        #expect(ProviderStatus.errorMessage("oauth_keychain_denied", provider: "claude") == "Keychain access to Claude Code's sign-in was denied")
        #expect(ProviderStatus.errorMessage("oauth_token_expired", provider: "claude") == "Claude Code sign-in expired: open Claude Code")
        #expect(ProviderStatus.errorMessage("oauth_unauthorized", provider: "claude") == "Claude Code sign-in expired: open Claude Code")
        #expect(ProviderStatus.errorMessage("network_error", provider: "claude") == "Cannot reach Anthropic")
        for code in ClaudeOAuthErrorCode.allCases {
            #expect(!ProviderStatus.errorMessage(code.rawValue, provider: "claude").hasPrefix("Error:"))
        }

        let old = ProviderSnapshot(
            windows: [UsageWindow(id: "claude:five_hour", label: "5h", minutes: 300, scope: nil,
                                  usedPercent: 10, remainingPercent: 90,
                                  resetsAt: oauthBase.addingTimeInterval(7200))],
            fetchedAt: oauthBase.addingTimeInterval(-3600),
            source: ClaudeOAuthUsageProvider.source)
        let status = ProviderStatus.describe(id: "claude", name: "Claude", snapshot: old, now: oauthBase)
        #expect(status.message?.hasPrefix("Data from") == true)
    }
}
