import Foundation

/// Why a collection ran.
public enum CollectionTrigger: String, Sendable, Hashable, CaseIterable {
    /// The app started.
    case launch
    /// The 5-minute timer fired.
    case timer
    /// The Mac woke (`NSWorkspace.didWakeNotification`).
    case wake
    /// The Claude status-line cache changed.
    case statusLine
    /// The user chose "Refresh now".
    case manual
    /// The user changed which providers are enabled.
    case settings
}

/// What happened to one provider in one collection.
public enum ProviderCollectionOutcome: Sendable, Hashable {
    /// Usage was collected and stored.
    case collected
    /// The call failed; the last windows are kept and the error is stored.
    case failed(code: String, detail: String?)
    /// The provider answered 429; nothing is asked before `until`.
    case rateLimited(until: Date)
    /// `Backoff` did not allow a call yet; the next one may go out at `until`.
    case waiting(until: Date)
    /// A call from an earlier collection is still running.
    case inFlight

    /// Whether the provider was actually called in this collection.
    public var didCall: Bool {
        switch self {
        case .collected, .failed, .rateLimited: true
        case .waiting, .inFlight: false
        }
    }
}

/// The result of `Collector.collect`.
public struct CollectionReport: Sendable {
    public var trigger: CollectionTrigger
    public var startedAt: Date
    public var finishedAt: Date
    /// One outcome per provider asked for, keyed by provider ID.
    public var outcomes: [String: ProviderCollectionOutcome]
    /// Every stored snapshot after the collection, keyed by provider ID.
    public var snapshots: [String: ProviderSnapshot]
    /// Set when `snapshots.json` could not be read or written.
    public var storeError: String?

    /// Whether any provider was called.
    public var calledAny: Bool { outcomes.values.contains { $0.didCall } }
    /// Whether any provider returned usage.
    public var anySuccess: Bool { outcomes.values.contains(.collected) }
}

/// Calls the enabled providers concurrently and merges the results into
/// `SnapshotStore`: a success replaces the windows, a failure keeps them and
/// records the error.
///
/// Providers that obey `Backoff` are asked at most every 5 minutes (with
/// 15 s of slack), and after a 429 not before the wait ends; that timing is
/// saved with the snapshot so it survives a restart. A provider whose call
/// is still running is not called again. The collector sets no timers: the
/// app calls `collect` every 5 minutes, on wake, when the status-line cache
/// changes and on "Refresh now".
public actor Collector {
    public typealias Clock = @Sendable () -> Date

    /// How often the app collects.
    public static let interval: TimeInterval = Backoff.minimumInterval
    /// The error code stored when a provider answers 429.
    public static let rateLimitedCode = "rate_limited"

    public nonisolated let store: SnapshotStore
    private let now: Clock
    private var backoff: [String: BackoffState] = [:]
    private var loadedBackoff = false
    private var inFlight: Set<String> = []

    public init(store: SnapshotStore, now: @escaping Clock = { Date() }) {
        self.store = store
        self.now = now
    }

    /// The provider's request timing, if it has been asked before.
    public func backoffState(for provider: String) -> BackoffState? {
        loadBackoffIfNeeded()
        return backoff[provider]
    }

    /// When `Backoff` next allows a call for a provider with `state`.
    public static func nextAllowed(_ state: BackoffState?) -> Date? {
        guard let state else { return nil }
        let interval = state.lastAttemptAt?.addingTimeInterval(Backoff.minimumInterval - Backoff.slack)
        switch (interval, state.backoffUntil) {
        case let (interval?, until?): return max(interval, until)
        case let (interval?, nil): return interval
        case let (nil, until?): return until
        case (nil, nil): return nil
        }
    }

    /// Calls each provider that may be called now, concurrently, and stores the results.
    public func collect(_ providers: [any UsageProvider], trigger: CollectionTrigger) async -> CollectionReport {
        loadBackoffIfNeeded()
        let startedAt = now()
        var outcomes: [String: ProviderCollectionOutcome] = [:]
        var toCall: [any UsageProvider] = []
        for provider in providers {
            let id = provider.id
            if inFlight.contains(id) {
                outcomes[id] = .inFlight
            } else if provider.obeysBackoff, !Backoff.mayRequest(backoff[id], now: startedAt) {
                outcomes[id] = .waiting(until: Self.nextAllowed(backoff[id]) ?? startedAt)
            } else {
                inFlight.insert(id)
                toCall.append(provider)
            }
        }

        // Each result is stored as soon as it arrives, so a quick provider
        // is free to be called again while a slow one is still running.
        var storeError: String?
        await withTaskGroup(of: (Int, ProviderFetchResult).self) { group in
            for (index, provider) in toCall.enumerated() {
                group.addTask { (index, await provider.fetch()) }
            }
            for await (index, result) in group {
                if let error = record(result, from: toCall[index], startedAt: startedAt, outcomes: &outcomes) {
                    storeError = error
                }
            }
        }
        let finishedAt = now()

        var snapshots: [String: ProviderSnapshot] = [:]
        do {
            snapshots = try store.load()
        } catch {
            storeError = storeError ?? "cannot read \(store.fileURL.path): \(error)"
        }
        return CollectionReport(
            trigger: trigger,
            startedAt: startedAt,
            finishedAt: finishedAt,
            outcomes: outcomes,
            snapshots: snapshots,
            storeError: storeError
        )
    }

    /// Merges one provider's result into the store and the request timing.
    /// Returns an error message when the store cannot be written.
    private func record(
        _ result: ProviderFetchResult,
        from provider: any UsageProvider,
        startedAt: Date,
        outcomes: inout [String: ProviderCollectionOutcome]
    ) -> String? {
        let id = provider.id
        let at = now()
        inFlight.remove(id)
        do {
            switch result {
            case .success(let snapshot):
                try store.recordSuccess(
                    provider: id,
                    usage: NormalizedUsage(windows: snapshot.windows, plan: snapshot.plan),
                    fetchedAt: snapshot.fetchedAt ?? at,
                    source: snapshot.source
                )
                outcomes[id] = .collected
                if provider.obeysBackoff {
                    backoff[id] = (backoff[id] ?? BackoffState()).recordingAttempt(at: startedAt)
                }
            case .failure(let code, let detail):
                try store.recordFailure(provider: id, error: code, at: at)
                outcomes[id] = .failed(code: code, detail: detail)
                if provider.obeysBackoff {
                    backoff[id] = (backoff[id] ?? BackoffState()).recordingAttempt(at: startedAt)
                }
            case .rateLimited(let retryAfter):
                let next = (backoff[id] ?? BackoffState()).recordingRateLimit(at: startedAt, retryAfter: retryAfter)
                backoff[id] = next
                try store.recordFailure(provider: id, error: Self.rateLimitedCode, at: at)
                outcomes[id] = .rateLimited(until: next.backoffUntil ?? at)
            }
            if provider.obeysBackoff {
                try store.recordBackoff(provider: id, backoff[id])
            }
            return nil
        } catch {
            return "cannot write \(store.fileURL.path): \(error)"
        }
    }

    /// Seeds the request timing from `snapshots.json` once, so a restart does
    /// not reset the 5-minute spacing or a 429 wait.
    private func loadBackoffIfNeeded() {
        guard !loadedBackoff else { return }
        loadedBackoff = true
        guard let snapshots = try? store.load() else { return }
        for (id, snapshot) in snapshots {
            if let state = snapshot.backoff, backoff[id] == nil { backoff[id] = state }
        }
    }
}
