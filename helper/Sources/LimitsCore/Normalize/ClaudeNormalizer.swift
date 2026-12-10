import Foundation

/// Normalizes Claude usage, from the Claude Code status line's `rate_limits`
/// or from `GET /api/oauth/usage`. Ported from `claudeStatuslineToUsage` and
/// `normalizeClaude` in touchbar-layers' `quota-core.mjs`.
///
/// Known usage shapes:
/// - keyed windows: `{ five_hour: {utilization, resets_at}, seven_day: {...},
///   seven_day_opus: {...}, ... }`, where a `five_hour_` or `seven_day_`
///   prefix gives the length and the rest of the key is a scope, and any other
///   key holding `utilization` is kept under its own name;
/// - a `limits` array: `[{ kind, utilization, resets_at, scope: { model: { display_name } } }]`.
public enum ClaudeNormalizer {
    private static let keyMinutes = ["five_hour": 300, "seven_day": 10080]
    private static let keyPrefixes = ["five_hour_", "seven_day_"]

    /// Turns the status line's `rate_limits` (`used_percentage` 0...100,
    /// `resets_at` in Unix seconds) into the usage shape `normalize` reads:
    /// `{ five_hour: { utilization, resets_at }, seven_day: {...} }`, with
    /// `resets_at` as ISO 8601. Windows without a numeric `used_percentage`
    /// are left out.
    public static func statusLineToUsage(_ rateLimits: JSONValue?) -> JSONValue {
        var usage: [String: JSONValue] = [:]
        for key in ["five_hour", "seven_day"] {
            guard let window = rateLimits?[key],
                  case let .number(used)? = window["used_percentage"] else { continue }
            var resetsAt = JSONValue.null
            if case let .number(seconds)? = window["resets_at"] {
                resetsAt = .string(Timestamps.iso8601(Date(timeIntervalSince1970: seconds)))
            }
            usage[key] = .object(["utilization": .number(used), "resets_at": resetsAt])
        }
        return .object(usage)
    }

    /// Normalizes the status line's `rate_limits` directly.
    public static func normalize(statusLineRateLimits rateLimits: JSONValue?) -> NormalizedUsage {
        normalize(statusLineToUsage(rateLimits))
    }

    public static func normalize(_ response: JSONValue?) -> NormalizedUsage {
        guard let members = response?.objectValue else { return NormalizedUsage() }
        var windows: [UsageWindow] = []

        for key in orderedKeys(members) {
            guard let value = members[key], let fields = value.objectValue,
                  fields.keys.contains("utilization") else { continue }
            var minutes = keyMinutes[key]
            var scope: String?
            if let prefix = keyPrefixes.first(where: { key.hasPrefix($0) && key.count > $0.count }) {
                minutes = keyMinutes[String(prefix.dropLast())]
                scope = String(key.dropFirst(prefix.count))
            } else if minutes == nil {
                // An unfamiliar key with a utilization: keep it, so no limit is lost.
                scope = key
            }
            let length = Windows.label(minutes: minutes)
            let made = Windows.make(
                id: "claude:\(key)",
                label: scope.map { "\(prettyScope($0)) \(length)".trimmingCharacters(in: .whitespaces) } ?? length,
                minutes: minutes,
                usedPercent: value["utilization"],
                resetsAt: Timestamps.fromISO8601(value["resets_at"]),
                scope: scope
            )
            if let made { windows.append(made) }
        }

        if let limits = members["limits"]?.arrayValue {
            for (index, limit) in limits.enumerated() where limit.objectValue != nil {
                let used = firstPresent(limit, ["utilization", "used_percentage", "usedPercent"])
                let kind = limit["kind"]?.stringValue
                let minutes = firstPresent(limit, ["window_minutes", "windowMinutes"])?.integerValue
                    ?? minutesForKind(kind ?? "")
                let model = limit["scope"]?["model"].flatMap { firstPresent($0, ["display_name", "name"]) }?.stringValue
                let length = Windows.label(minutes: minutes)
                let named = model.flatMap { $0.isEmpty ? nil : $0 }
                let made = Windows.make(
                    id: "claude:limits:\(kind ?? String(index)):\(model ?? "")",
                    label: named.map { "\($0) \(length)" } ?? length,
                    minutes: minutes,
                    usedPercent: used,
                    resetsAt: Timestamps.fromISO8601(firstPresent(limit, ["resets_at", "resetsAt"])),
                    scope: model
                )
                if let made { windows.append(made) }
            }
        }
        return NormalizedUsage(windows: Windows.finish(windows))
    }

    /// Parses and normalizes a raw `/api/oauth/usage` response.
    public static func normalize(data: Data) throws -> NormalizedUsage {
        normalize(try JSONValue(data: data))
    }

    /// `five_hour opus` → `Five Hour Opus`: underscores become spaces and each
    /// word starts upper-case, as the JavaScript `\b\w` replacement does.
    static func prettyScope(_ scope: String) -> String {
        var result = ""
        var previousIsWord = false
        for character in scope.replacingOccurrences(of: "_", with: " ") {
            let isWord = character.isASCII && (character.isLetter || character.isNumber || character == "_")
            result.append(isWord && !previousIsWord ? Character(character.uppercased()) : character)
            previousIsWord = isWord
        }
        return result
    }

    /// The window length a `limits[].kind` implies: session or 5h is 300
    /// minutes, week or 7d is 10080, case ignored.
    static func minutesForKind(_ kind: String) -> Int? {
        let lowered = kind.lowercased()
        if ["session", "five_hour", "5h"].contains(where: lowered.contains) { return 300 }
        if ["week", "seven_day", "7d"].contains(where: lowered.contains) { return 10080 }
        return nil
    }

    /// The first of `keys` whose value is present and not `null` (JavaScript `??`).
    private static func firstPresent(_ object: JSONValue, _ keys: [String]) -> JSONValue? {
        for key in keys {
            if let value = object[key], !value.isNull { return value }
        }
        return nil
    }

    /// `five_hour` and `seven_day` first, then the other keys alphabetically,
    /// so ties in the window sort are deterministic.
    private static func orderedKeys(_ members: [String: JSONValue]) -> [String] {
        let known = ["five_hour", "seven_day"].filter { members[$0] != nil }
        return known + members.keys.filter { !known.contains($0) }.sorted()
    }
}
