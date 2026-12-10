import Foundation

/// Normalizes the `account/rateLimits/read` result from `codex app-server`.
/// Ported from `normalizeCodex` in touchbar-layers' `quota-core.mjs`.
///
/// The response has either `rateLimitsByLimitId` (a bucket per limit) or a
/// single `rateLimits` bucket; the per-limit map wins when it has entries.
/// Each bucket has `primary` and `secondary` windows with `usedPercent`,
/// `windowDurationMins` and `resetsAt` in Unix seconds. Windows are told
/// apart by their length, never by slot. The account ID is never read.
public enum CodexNormalizer {
    /// The limit ID of the account-wide Codex bucket, which gets no scope.
    public static let defaultLimitID = "codex"

    public static func normalize(_ response: JSONValue?) -> NormalizedUsage {
        guard let response, response.objectValue != nil else { return NormalizedUsage() }

        var buckets: [(limitID: String, bucket: JSONValue)] = []
        if let byID = response["rateLimitsByLimitId"]?.objectValue, !byID.isEmpty {
            // JavaScript keeps the server's key order; a Swift dictionary does
            // not, so visit the account-wide bucket first and the rest by ID.
            buckets = byID.keys
                .sorted { lhs, rhs in
                    (lhs == defaultLimitID ? 0 : 1, lhs) < (rhs == defaultLimitID ? 0 : 1, rhs)
                }
                .map { ($0, byID[$0]!) }
        } else if let single = response["rateLimits"], single.objectValue != nil {
            buckets = [(single["limitId"]?.stringValue ?? defaultLimitID, single)]
        }

        var windows: [UsageWindow] = []
        var plan: String?
        for (limitID, bucket) in buckets where bucket.objectValue != nil {
            if plan == nil { plan = bucket["planType"]?.stringValue }
            let scope: String? = limitID.isEmpty || limitID == defaultLimitID
                ? nil
                : (bucket["limitName"]?.stringValue).flatMap { $0.isEmpty ? nil : $0 } ?? limitID
            for slot in ["primary", "secondary"] {
                guard let window = bucket[slot], window.objectValue != nil else { continue }
                let minutes = window["windowDurationMins"]?.integerValue
                let base = Windows.label(minutes: minutes)
                let made = Windows.make(
                    id: "\(limitID):\(minutes.map(String.init) ?? slot)",
                    label: scope.map { "\($0) \(base)" } ?? base,
                    minutes: minutes,
                    usedPercent: window["usedPercent"],
                    resetsAt: Timestamps.fromUnixSeconds(window["resetsAt"]),
                    scope: scope
                )
                if let made { windows.append(made) }
            }
        }
        return NormalizedUsage(windows: Windows.finish(windows), plan: plan)
    }

    /// Parses and normalizes a raw JSON response.
    public static func normalize(data: Data) throws -> NormalizedUsage {
        normalize(try JSONValue(data: data))
    }
}
