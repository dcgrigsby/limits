import Foundation

/// What `settings.json` holds: which providers are shown and in what order,
/// the opt-ins, and the paired display.
public struct LimitsSettings: Sendable, Hashable, Codable {
    /// The schema this build writes. Raise it together with a step in
    /// `SettingsMigrations.standard` whenever the stored shape changes.
    public static let currentSchemaVersion = 1

    /// The schema the values were stored with.
    public var schemaVersion: Int
    /// Providers in display order.
    public var providers: [ProviderSetting]
    /// Collection opt-ins; all off by default.
    public var optIns: OptIns
    /// The paired e-paper display, when there is one.
    public var pairedDevice: PairedDevice?
    /// Whether the user has finished (or dismissed) first-run onboarding.
    /// A file without the key shows onboarding again.
    public var onboardingCompleted: Bool

    public init(
        schemaVersion: Int = LimitsSettings.currentSchemaVersion,
        providers: [ProviderSetting] = LimitsSettings.defaultProviders,
        optIns: OptIns = OptIns(),
        pairedDevice: PairedDevice? = nil,
        onboardingCompleted: Bool = false
    ) {
        self.schemaVersion = schemaVersion
        self.providers = providers
        self.optIns = optIns
        self.pairedDevice = pairedDevice
        self.onboardingCompleted = onboardingCompleted
    }

    /// The defaults: Claude then Codex, both shown, no opt-ins, no device,
    /// onboarding not done.
    public static let defaults = LimitsSettings()

    /// The v1 providers, both enabled.
    public static let defaultProviders = [
        ProviderSetting(id: "claude"),
        ProviderSetting(id: "codex"),
    ]

    /// The IDs of the enabled providers, in display order.
    public var enabledProviderIDs: [String] {
        providers.filter(\.enabled).map(\.id)
    }

    // Keys missing from the file take their defaults, so a file written by an
    // older build of the same schema still loads.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        providers = try container.decodeIfPresent([ProviderSetting].self, forKey: .providers) ?? Self.defaultProviders
        optIns = try container.decodeIfPresent(OptIns.self, forKey: .optIns) ?? OptIns()
        pairedDevice = try container.decodeIfPresent(PairedDevice.self, forKey: .pairedDevice)
        onboardingCompleted = try container.decodeIfPresent(Bool.self, forKey: .onboardingCompleted) ?? false
    }
}

/// One provider's place in the dashboard.
public struct ProviderSetting: Sendable, Hashable, Codable {
    /// The provider ID, such as `claude` or `codex`.
    public var id: String
    /// Whether the provider is collected and shown.
    public var enabled: Bool
    /// IDs of windows the user hid, such as `claude:seven_day`.
    public var hiddenWindowIDs: [String]

    public init(id: String, enabled: Bool = true, hiddenWindowIDs: [String] = []) {
        self.id = id
        self.enabled = enabled
        self.hiddenWindowIDs = hiddenWindowIDs
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        hiddenWindowIDs = try container.decodeIfPresent([String].self, forKey: .hiddenWindowIDs) ?? []
    }
}

/// Collection opt-ins. Both cost something (quota, or reading Claude Code's
/// Keychain token), so both are off until the user turns them on.
public struct OptIns: Sendable, Hashable, Codable {
    /// The background Claude probe.
    public var claudeProbe: Bool
    /// The Claude OAuth usage endpoint.
    public var claudeOAuth: Bool
    /// Seconds between probe runs: 10 minutes unless the user picks another
    /// cadence, never less than `ClaudeProbeSchedule.minimumInterval`.
    public var claudeProbeInterval: TimeInterval

    public init(
        claudeProbe: Bool = false,
        claudeOAuth: Bool = false,
        claudeProbeInterval: TimeInterval = ClaudeProbeSchedule.defaultInterval
    ) {
        self.claudeProbe = claudeProbe
        self.claudeOAuth = claudeOAuth
        self.claudeProbeInterval = ClaudeProbeSchedule.clamped(claudeProbeInterval)
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        claudeProbe = try container.decodeIfPresent(Bool.self, forKey: .claudeProbe) ?? false
        claudeOAuth = try container.decodeIfPresent(Bool.self, forKey: .claudeOAuth) ?? false
        claudeProbeInterval = ClaudeProbeSchedule.clamped(
            try container.decodeIfPresent(TimeInterval.self, forKey: .claudeProbeInterval)
                ?? ClaudeProbeSchedule.defaultInterval
        )
    }
}

/// The paired display.
public struct PairedDevice: Sendable, Hashable, Codable {
    /// The CoreBluetooth peripheral identifier. It is assigned per Mac, so it
    /// cannot be shared between computers.
    public var identifier: UUID
    /// The name the device advertises.
    public var name: String
    /// The display configuration last read from the device, so a push need
    /// not read it again.
    public var displayConfig: CachedDisplayConfig?

    public init(identifier: UUID, name: String, displayConfig: CachedDisplayConfig? = nil) {
        self.identifier = identifier
        self.name = name
        self.displayConfig = displayConfig
    }
}

/// The parts of the device's OpenDisplay config the renderer needs, plus the
/// raw config bytes so a later parser can read more from the same cache.
public struct CachedDisplayConfig: Sendable, Hashable, Codable {
    public var pixelWidth: Int
    public var pixelHeight: Int
    /// Rotation in degrees, as the device reports it.
    public var rotation: Int
    /// The reassembled config read, stored as base64 in JSON.
    public var raw: Data?
    /// When the config was read from the device.
    public var readAt: Date?

    public init(pixelWidth: Int, pixelHeight: Int, rotation: Int, raw: Data? = nil, readAt: Date? = nil) {
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.rotation = rotation
        self.raw = raw
        self.readAt = readAt
    }
}
