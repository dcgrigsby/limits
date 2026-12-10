import Foundation

/// Normalizes a CodexBar usage entry (`usage.primary|secondary|tertiary`, each
/// with `usedPercent`, `windowMinutes` and an ISO 8601 `resetsAt`). Ported from
/// `normalizeCodexBar` in touchbar-layers' `quota-core.mjs` so every one of its
/// test cases has a Swift equivalent; Limits has no CodexBar provider yet.
public enum CodexBarNormalizer {
    public static func normalize(_ entry: JSONValue?) -> NormalizedUsage {
        let usage = entry?["usage"].flatMap { $0.isNull ? nil : $0 } ?? entry
        guard let usage, usage.objectValue != nil else { return NormalizedUsage() }
        var windows: [UsageWindow] = []
        for slot in ["primary", "secondary", "tertiary"] {
            guard let window = usage[slot], window.objectValue != nil else { continue }
            let minutes = window["windowMinutes"]?.integerValue
            let made = Windows.make(
                id: "codexbar:\(slot):\(minutes.map(String.init) ?? "null")",
                minutes: minutes,
                usedPercent: window["usedPercent"],
                resetsAt: Timestamps.fromISO8601(window["resetsAt"])
            )
            if let made { windows.append(made) }
        }
        return NormalizedUsage(windows: Windows.finish(windows))
    }
}
