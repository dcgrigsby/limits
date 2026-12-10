import Foundation

/// The migration hook for `settings.json`. Each step takes the stored JSON
/// of one schema version and returns the JSON of the next version; the store
/// runs steps until it reaches `currentVersion`.
public struct SettingsMigrations: Sendable {
    /// Upgrades the JSON of one version to the next.
    public typealias Step = @Sendable (JSONValue) throws -> JSONValue

    /// The version the steps lead to.
    public var currentVersion: Int
    /// The step that upgrades a file from the version that is its key.
    public var steps: [Int: Step]

    public init(currentVersion: Int = LimitsSettings.currentSchemaVersion, steps: [Int: Step] = [:]) {
        self.currentVersion = currentVersion
        self.steps = steps
    }

    /// The migrations this build ships. Version 1 is the first schema, so
    /// there are none yet: older or unversioned files reset to the defaults.
    public static let standard = SettingsMigrations()
}

/// How `SettingsStore.load()` arrived at its settings.
public enum SettingsLoadOutcome: Sendable, Hashable {
    /// There was no `settings.json`; the settings are the defaults.
    case missing
    /// The file was at the current version.
    case loaded
    /// The file was at an older version and was migrated.
    case migrated(from: Int)
    /// The file could not be used and the settings are the defaults.
    case reset(SettingsResetReason)

    /// Whether the settings differ from the file and should be saved.
    public var needsSave: Bool {
        switch self {
        case .loaded: false
        case .missing, .migrated, .reset: true
        }
    }
}

/// Why `SettingsStore.load()` fell back to the defaults.
public enum SettingsResetReason: Sendable, Hashable {
    /// The file is not JSON, or not a JSON object.
    case unreadable
    /// The file is at a version with no migration path to the current one;
    /// `nil` when it has no `schemaVersion`.
    case unsupportedVersion(Int?)
    /// The file is from a newer build of Limits.
    case newerVersion(Int)
    /// A migration step failed, or its output did not decode.
    case migrationFailed(from: Int)
    /// The file is at the current version but does not decode.
    case invalid
}

/// The result of `SettingsStore.load()`.
public struct SettingsLoad: Sendable, Hashable {
    public var settings: LimitsSettings
    public var outcome: SettingsLoadOutcome
}

/// Reads and writes `settings.json` under the root directory, atomically
/// with mode 0600.
///
/// `load()` never writes. When the file was missing, migrated or reset, it
/// says so in the outcome, and the caller saves the settings when it is ready
/// to. A reset never throws, so a damaged or too-new file cannot keep the app
/// from starting; saving over a newer build's file is left to the caller.
public final class SettingsStore: @unchecked Sendable {
    /// The file name under the root directory.
    public static let fileName = "settings.json"

    /// The directory holding `settings.json`.
    public let root: URL
    /// The migration hook.
    public let migrations: SettingsMigrations
    private let lock = NSLock()

    /// `root` defaults to `~/Library/Application Support/Limits/`.
    public init(root: URL = LimitsDirectory.applicationSupport, migrations: SettingsMigrations = .standard) {
        self.root = root
        self.migrations = migrations
    }

    /// The path of `settings.json`.
    public var fileURL: URL { root.appendingPathComponent(Self.fileName) }

    /// Reads the settings, migrating or resetting them as needed. Throws only
    /// when the file exists but cannot be read.
    public func load() throws -> SettingsLoad {
        lock.lock()
        defer { lock.unlock() }
        guard let data = try AtomicFile.readIfPresent(fileURL) else {
            return SettingsLoad(settings: .defaults, outcome: .missing)
        }
        return Self.decode(data, migrations: migrations)
    }

    /// Writes the settings, stamped with the current schema version.
    public func save(_ settings: LimitsSettings) throws {
        var stamped = settings
        stamped.schemaVersion = migrations.currentVersion
        let data = try StoreJSON.encoder().encode(stamped)
        lock.lock()
        defer { lock.unlock() }
        try AtomicFile.write(data, to: fileURL)
    }

    /// Loads, applies `change`, saves, and returns the saved settings.
    @discardableResult
    public func update(_ change: (inout LimitsSettings) -> Void) throws -> LimitsSettings {
        var settings = try load().settings
        change(&settings)
        try save(settings)
        settings.schemaVersion = migrations.currentVersion
        return settings
    }

    /// Decodes settings from the bytes of a `settings.json`.
    static func decode(_ data: Data, migrations: SettingsMigrations) -> SettingsLoad {
        func reset(_ reason: SettingsResetReason) -> SettingsLoad {
            SettingsLoad(settings: .defaults, outcome: .reset(reason))
        }

        guard var json = try? JSONValue(data: data), json.objectValue != nil else {
            return reset(.unreadable)
        }
        let stored = json["schemaVersion"]?.numberValue.flatMap { $0 == $0.rounded() ? Int(exactly: $0) : nil }
        // An unversioned file predates versioning: treat it as version 0.
        let original = stored ?? 0

        if original > migrations.currentVersion { return reset(.newerVersion(original)) }

        var version = original
        while version < migrations.currentVersion {
            guard let step = migrations.steps[version] else {
                return reset(.unsupportedVersion(stored))
            }
            do {
                json = try step(json)
            } catch {
                return reset(.migrationFailed(from: original))
            }
            version += 1
            guard case var .object(members) = json else { return reset(.migrationFailed(from: original)) }
            members["schemaVersion"] = .number(Double(version))
            json = .object(members)
        }

        guard let migratedData = try? JSONEncoder().encode(json),
              let settings = try? StoreJSON.decoder().decode(LimitsSettings.self, from: migratedData)
        else {
            return reset(original == migrations.currentVersion ? .invalid : .migrationFailed(from: original))
        }
        let outcome: SettingsLoadOutcome = original == migrations.currentVersion ? .loaded : .migrated(from: original)
        return SettingsLoad(settings: settings, outcome: outcome)
    }
}
