import Foundation

/// What one provider call returned.
public enum ProviderFetchResult: Sendable, Hashable {
    /// Usage was collected. The snapshot's `fetchedAt` is when the data is
    /// from, if the provider knows; otherwise the collector uses the time it
    /// finished.
    case success(ProviderSnapshot)
    /// The call failed with a documented error code, such as `codex_not_found`.
    case failure(code: String, detail: String?)
    /// The provider answered HTTP 429, with `Retry-After` in seconds if it sent one.
    case rateLimited(retryAfter: TimeInterval?)
}

/// A source of usage the `Collector` can call.
public protocol UsageProvider: Sendable {
    /// The provider ID used in settings and `snapshots.json`, such as `codex`.
    var id: String { get }
    /// Whether calls reach the provider's servers and so obey `Backoff`: at
    /// least 5 minutes apart, longer after a 429. Reading a local cache
    /// costs nothing and does not.
    var obeysBackoff: Bool { get }
    func fetch() async -> ProviderFetchResult
}

/// Claude usage from the status-line cache. It reads a local file, so it
/// does not obey `Backoff`; the collector rereads it whenever the cache changes.
public struct ClaudeStatusLineUsageProvider: UsageProvider {
    public var id: String { "claude" }
    public var obeysBackoff: Bool { false }
    public var reader: ClaudeStatusLineProvider

    public init(reader: ClaudeStatusLineProvider) {
        self.reader = reader
    }

    public func fetch() async -> ProviderFetchResult {
        switch reader.fetch() {
        case .success(let snapshot): .success(snapshot)
        case .failure(let error): .failure(code: error.code, detail: nil)
        }
    }
}

/// Codex usage from `codex app-server`, which asks OpenAI's servers, so it
/// obeys `Backoff`.
public struct CodexUsageProvider: UsageProvider {
    public var id: String { "codex" }
    public var obeysBackoff: Bool { true }
    public var provider: CodexAppServerProvider

    public init(provider: CodexAppServerProvider = CodexAppServerProvider()) {
        self.provider = provider
    }

    public func fetch() async -> ProviderFetchResult {
        do {
            return .success(try await provider.snapshot())
        } catch {
            return .failure(code: error.code.rawValue, detail: error.detail)
        }
    }
}

/// The providers this build can collect, and their display names.
public enum UsageProviders {
    /// The enabled providers in display order. Providers this build has no
    /// collector for are left out. Claude comes from the status-line cache,
    /// or from the OAuth usage endpoint when `optIns.claudeOAuth` is on; the
    /// OAuth provider touches the Keychain only when it is called.
    public static func enabled(
        in settings: LimitsSettings,
        files: ClaudeStatusLineFiles,
        codex: CodexAppServerProvider = CodexAppServerProvider(),
        claudeOAuth: @autoclosure () -> ClaudeOAuthUsageProvider = ClaudeOAuthUsageProvider()
    ) -> [any UsageProvider] {
        settings.enabledProviderIDs.compactMap { id -> (any UsageProvider)? in
            switch id {
            case "claude" where settings.optIns.claudeOAuth: claudeOAuth()
            case "claude": ClaudeStatusLineUsageProvider(reader: ClaudeStatusLineProvider(cacheURL: files.cache))
            case "codex": CodexUsageProvider(provider: codex)
            default: nil
            }
        }
    }

    /// The heading a provider gets in the menu and on the dashboard.
    public static func displayName(_ id: String) -> String {
        switch id {
        case "claude": "Claude"
        case "codex": "Codex"
        default: id.prefix(1).uppercased() + id.dropFirst()
        }
    }
}
