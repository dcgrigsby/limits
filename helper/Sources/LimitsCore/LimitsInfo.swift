// LimitsCore holds the parts of the helper that need no UI and no CoreBluetooth:
// usage models, normalization, providers, stores, the dashboard renderer, the
// OpenDisplay protocol and the push policy. All of it is tested with `swift test`.

/// Facts about this build of the helper.
public enum LimitsInfo {
    /// The helper's version, printed by the command-line tools.
    public static let version = "0.1.0-dev"
}
