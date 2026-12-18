import Foundation

/// Everything the dashboard shows: the providers in display order, each with
/// its latest snapshot, and the moment the screen is drawn. `DashboardLayout`
/// turns it into dials; nothing in it depends on the panel size.
public struct DisplayState: Sendable, Hashable {
    /// One provider's dials on the dashboard.
    public struct Provider: Sendable, Hashable {
        /// Stable identifier, such as `claude` or `codex`; picks the logo.
        public var id: String
        /// The provider's name, such as `Claude`: shown when it has no logo.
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
    /// When the screen is drawn: the reference for expired windows. No time
    /// is drawn.
    public var now: Date
    /// Every dial with data is stale: Limits is about to stop updating the
    /// display, because the Mac is going to sleep or Limits is quitting.
    public var allStale: Bool

    public init(providers: [Provider], now: Date, allStale: Bool = false) {
        self.providers = providers
        self.now = now
        self.allStale = allStale
    }

    /// The same state with every dial stale: the screen pushed before sleep and quit.
    public func markingAllStale() -> DisplayState {
        var state = self
        state.allStale = true
        return state
    }
}
