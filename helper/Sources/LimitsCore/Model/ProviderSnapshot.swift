import Foundation

/// The latest known usage for one provider: its windows, plan, when they were
/// fetched, and the last error. A failed collection keeps the previous
/// windows and records `error` and `errorAt`; `Staleness` decides whether the
/// windows can still be trusted.
public struct ProviderSnapshot: Sendable, Hashable, Codable {
    /// Unscoped windows first, then by length (see `Windows.sorted`).
    public var windows: [UsageWindow]
    /// The subscription plan when the provider reports it, such as `plus`.
    public var plan: String?
    /// When `windows` were collected.
    public var fetchedAt: Date?
    /// The last collection error, such as `network` or `no_oauth_token`.
    public var error: String?
    /// When `error` happened.
    public var errorAt: Date?
    /// Which collector produced the windows, such as `codex-app-server` or `claude-statusline`.
    public var source: String?
    /// When the provider was last asked and any 429 wait, so `Backoff`
    /// limits survive a restart. Only providers that call a server have it.
    public var backoff: BackoffState?

    public init(
        windows: [UsageWindow] = [],
        plan: String? = nil,
        fetchedAt: Date? = nil,
        error: String? = nil,
        errorAt: Date? = nil,
        source: String? = nil,
        backoff: BackoffState? = nil
    ) {
        self.windows = windows
        self.plan = plan
        self.fetchedAt = fetchedAt
        self.error = error
        self.errorAt = errorAt
        self.source = source
        self.backoff = backoff
    }
}

/// What a normalizer extracts from one provider response.
public struct NormalizedUsage: Sendable, Hashable {
    /// Deduplicated and sorted windows.
    public var windows: [UsageWindow]
    /// The plan, when the response names one.
    public var plan: String?

    public init(windows: [UsageWindow] = [], plan: String? = nil) {
        self.windows = windows
        self.plan = plan
    }
}
