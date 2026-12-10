import Foundation

/// Everything the dashboard shows: the providers in display order, each with
/// its latest snapshot, and the moment the screen is drawn. `DashboardLayout`
/// turns it into text and bars; nothing in it depends on the panel size.
public struct DisplayState: Sendable, Hashable {
    /// One provider block on the dashboard.
    public struct Provider: Sendable, Hashable {
        /// Stable identifier, such as `claude` or `codex`.
        public var id: String
        /// What the block's heading prints, such as `Claude`.
        public var name: String
        /// The latest snapshot; `nil` when the provider has never been collected.
        public var snapshot: ProviderSnapshot?

        public init(id: String, name: String, snapshot: ProviderSnapshot?) {
            self.id = id
            self.name = name
            self.snapshot = snapshot
        }
    }

    /// The providers, in the order the user chose.
    public var providers: [Provider]
    /// When the screen is drawn: the header's "Updated" time, and the
    /// reference for staleness, expiry and the "more than 24 hours" rule.
    public var now: Date
    /// Data older than this is marked stale (`~`).
    public var staleAfter: TimeInterval

    public init(
        providers: [Provider],
        now: Date,
        staleAfter: TimeInterval = Staleness.defaultStaleAfter
    ) {
        self.providers = providers
        self.now = now
        self.staleAfter = staleAfter
    }
}
