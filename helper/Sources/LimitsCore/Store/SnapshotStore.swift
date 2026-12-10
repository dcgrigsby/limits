import Foundation

extension ProviderSnapshot {
    /// The snapshot after a successful collection: the windows, plan and
    /// fetch time are replaced, `source` is updated, and any error is cleared.
    public func merging(success usage: NormalizedUsage, fetchedAt: Date, source: String?) -> ProviderSnapshot {
        var next = self
        next.windows = usage.windows
        next.plan = usage.plan
        next.fetchedAt = fetchedAt
        next.error = nil
        next.errorAt = nil
        if let source { next.source = source }
        return next
    }

    /// The snapshot after a failed collection: the last windows, plan, fetch
    /// time and source are kept, and the error and its time are recorded.
    public func merging(failure error: String, at errorAt: Date) -> ProviderSnapshot {
        var next = self
        next.error = error
        next.errorAt = errorAt
        return next
    }
}

/// Keeps the latest `ProviderSnapshot` of every provider in `snapshots.json`
/// under the root directory, keyed by provider ID (`claude`, `codex`).
///
/// Every change reads the file, merges, and writes it back atomically with
/// mode 0600. A missing, unreadable-as-JSON or foreign-version file counts as
/// empty: it is a cache that the next collection rebuilds.
public final class SnapshotStore: @unchecked Sendable {
    /// The version written into `snapshots.json`.
    public static let schemaVersion = 1
    /// The file name under the root directory.
    public static let fileName = "snapshots.json"

    /// The directory holding `snapshots.json`.
    public let root: URL
    private let lock = NSLock()

    /// `root` defaults to `~/Library/Application Support/Limits/`.
    public init(root: URL = LimitsDirectory.applicationSupport) {
        self.root = root
    }

    /// The path of `snapshots.json`.
    public var fileURL: URL { root.appendingPathComponent(Self.fileName) }

    /// Every stored snapshot, keyed by provider ID.
    public func load() throws -> [String: ProviderSnapshot] {
        lock.lock()
        defer { lock.unlock() }
        return try loadUnlocked()
    }

    /// The stored snapshot of one provider.
    public func snapshot(for provider: String) throws -> ProviderSnapshot? {
        try load()[provider]
    }

    /// Replaces the whole file with `snapshots`.
    public func save(_ snapshots: [String: ProviderSnapshot]) throws {
        lock.lock()
        defer { lock.unlock() }
        try saveUnlocked(snapshots)
    }

    /// Merges a successful collection into the provider's snapshot and saves it.
    @discardableResult
    public func recordSuccess(
        provider: String,
        usage: NormalizedUsage,
        fetchedAt: Date,
        source: String? = nil
    ) throws -> ProviderSnapshot {
        try update(provider) { $0.merging(success: usage, fetchedAt: fetchedAt, source: source) }
    }

    /// Merges a failed collection into the provider's snapshot and saves it.
    @discardableResult
    public func recordFailure(provider: String, error: String, at errorAt: Date) throws -> ProviderSnapshot {
        try update(provider) { $0.merging(failure: error, at: errorAt) }
    }

    /// Saves the provider's `Backoff` timing, leaving its windows and error alone.
    @discardableResult
    public func recordBackoff(provider: String, _ backoff: BackoffState?) throws -> ProviderSnapshot {
        try update(provider) { snapshot in
            var next = snapshot
            next.backoff = backoff
            return next
        }
    }

    private func update(_ provider: String, _ change: (ProviderSnapshot) -> ProviderSnapshot) throws -> ProviderSnapshot {
        lock.lock()
        defer { lock.unlock() }
        var snapshots = try loadUnlocked()
        let next = change(snapshots[provider] ?? ProviderSnapshot())
        snapshots[provider] = next
        try saveUnlocked(snapshots)
        return next
    }

    private struct File: Codable {
        var schemaVersion: Int
        var providers: [String: ProviderSnapshot]
    }

    private func loadUnlocked() throws -> [String: ProviderSnapshot] {
        guard let data = try AtomicFile.readIfPresent(fileURL) else { return [:] }
        guard let file = try? StoreJSON.decoder().decode(File.self, from: data),
              file.schemaVersion == Self.schemaVersion
        else { return [:] }
        return file.providers
    }

    private func saveUnlocked(_ snapshots: [String: ProviderSnapshot]) throws {
        let data = try StoreJSON.encoder().encode(File(schemaVersion: Self.schemaVersion, providers: snapshots))
        try AtomicFile.write(data, to: fileURL)
    }
}
