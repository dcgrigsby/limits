import Foundation

extension CachedDisplayConfig {
    /// The parts of a config read that `settings.json` caches, with the raw
    /// bytes so the full config can be parsed again without a device read.
    public init(_ config: ODConfig, readAt: Date) {
        self.init(
            pixelWidth: Int(config.display.pixelWidth),
            pixelHeight: Int(config.display.pixelHeight),
            rotation: config.display.rotation.degrees,
            raw: config.raw,
            readAt: readAt)
    }

    /// The full config parsed from the cached bytes, when they are present and valid.
    public var parsedConfig: ODConfig? {
        guard let raw else { return nil }
        return try? ODConfig(parsing: raw)
    }
}
