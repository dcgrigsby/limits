import Foundation

/// One provider as the menu shows it: its usage, if any, and a plain-language
/// state when something needs the user's attention (see "Error handling" in
/// the plan).
public struct ProviderStatus: Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String
    /// The windows, such as `5h 80% 2h  7d 15% 3d`; `nil` when there has never been data.
    public var usage: String?
    /// For example "Codex CLI not found" or "Rate-limited: retrying at 11:05".
    public var message: String?
    /// The colour state of the window with the least left; grey when stale.
    public var color: ColorState

    public init(id: String, name: String, usage: String?, message: String?, color: ColorState) {
        self.id = id
        self.name = name
        self.usage = usage
        self.message = message
        self.color = color
    }

    /// The menu's main line: `Codex  5h 80% 2h`, or `Codex: Codex CLI not found`.
    public var headline: String {
        if let usage { return "\(name)  \(usage)" }
        return "\(name): \(message ?? "N/A")"
    }

    /// The menu's second line, shown under `headline` when there is usage and a message.
    public var note: String? {
        usage == nil ? nil : message
    }

    /// Describes a provider from its stored snapshot and the latest collection outcome.
    ///
    /// - Parameter statusLineInstalled: whether `~/.claude/settings.json`
    ///   points at `limits-statusline`; `nil` when it cannot be told.
    public static func describe(
        id: String,
        name: String,
        snapshot: ProviderSnapshot?,
        outcome: ProviderCollectionOutcome? = nil,
        statusLineInstalled: Bool? = nil,
        now: Date,
        clock: ClockFormat = ClockFormat(),
        staleAfter: TimeInterval = Staleness.defaultStaleAfter
    ) -> ProviderStatus {
        let summary = ProviderSummary(name: name, snapshot: snapshot, now: now, staleAfter: staleAfter)
        let hasWindows = !(snapshot?.windows.isEmpty ?? true)
        let usage = hasWindows ? String(summary.text.dropFirst(name.count)).trimmingCharacters(in: .whitespaces) : nil
        return ProviderStatus(
            id: id,
            name: name,
            usage: usage,
            message: message(
                id: id, snapshot: snapshot, outcome: outcome, statusLineInstalled: statusLineInstalled,
                now: now, clock: clock, staleAfter: staleAfter),
            color: summary.color
        )
    }

    static func message(
        id: String,
        snapshot: ProviderSnapshot?,
        outcome: ProviderCollectionOutcome?,
        statusLineInstalled: Bool?,
        now: Date,
        clock: ClockFormat,
        staleAfter: TimeInterval
    ) -> String? {
        if case .rateLimited(let until) = outcome, until > now {
            return "Rate-limited: retrying at \(clock.time(until))"
        }
        if let until = snapshot?.backoff?.backoffUntil, until > now {
            return "Rate-limited: retrying at \(clock.time(until))"
        }
        // An error newer than the data explains why the data is old or missing.
        if let error = snapshot?.error,
           snapshot?.fetchedAt == nil || (snapshot?.errorAt ?? now) >= (snapshot?.fetchedAt ?? .distantPast) {
            return errorMessage(error, provider: id, statusLineInstalled: statusLineInstalled)
        }
        switch Staleness.state(of: snapshot, now: now, staleAfter: staleAfter) {
        case .fresh:
            return nil
        case .stale(.noData):
            return "Not collected yet"
        case .stale(.old):
            guard let fetchedAt = snapshot?.fetchedAt else { return "Data time unknown" }
            if id == "claude", snapshot?.source != ClaudeOAuthUsageProvider.source {
                return "Last Claude Code reply at \(lastSeen(fetchedAt, now: now, clock: clock))"
            }
            return "Data from \(lastSeen(fetchedAt, now: now, clock: clock))"
        }
    }

    /// The plain-language text for a stored error code.
    public static func errorMessage(_ code: String, provider id: String, statusLineInstalled: Bool? = nil) -> String {
        switch (id, code) {
        case (_, Collector.rateLimitedCode): return "Rate-limited"
        case ("claude", "no_statusline_yet"):
            return statusLineInstalled == false
                ? "Claude status line not installed"
                : "No Claude data yet: use Claude Code once"
        case ("claude", "no_windows"): return "No Claude data yet: use Claude Code once"
        case ("claude", "invalid_cache"): return "Claude status-line data is unreadable"
        case ("claude", "oauth_no_token"): return "Claude Code sign-in not found in the Keychain"
        case ("claude", "oauth_keychain_denied"): return "Keychain access to Claude Code's sign-in was denied"
        case ("claude", "oauth_keychain_error"): return "Could not read the Keychain"
        case ("claude", "oauth_token_expired"), ("claude", "oauth_unauthorized"):
            return "Claude Code sign-in expired: open Claude Code"
        case ("claude", "http_error"), ("claude", "invalid_response"):
            return "Claude usage endpoint failed"
        case ("claude", "network_error"): return "Cannot reach Anthropic"
        case ("codex", "codex_not_found"): return "Codex CLI not found"
        case ("codex", "rpc_error"), ("codex", "no_windows"): return "Codex not signed in"
        case ("codex", "timeout"): return "Codex did not answer in time"
        case ("codex", "spawn_failed"), ("codex", "exited"), ("codex", "init_failed"): return "Codex could not start"
        default: return "Error: \(code)"
        }
    }

    private static func lastSeen(_ date: Date, now: Date, clock: ClockFormat) -> String {
        now.timeIntervalSince(date) > 24 * 60 * 60 ? clock.weekdayTime(date) : clock.time(date)
    }
}

/// Whether Claude Code's user settings run `limits-statusline`.
public enum ClaudeStatusLineInstallation {
    /// `true` when `~/.claude/settings.json` has a `statusLine` that runs
    /// `limits-statusline`, `false` when it has none or another one, and
    /// `nil` when the file exists but cannot be read.
    public static func isInstalled(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> Bool? {
        let url = homeDirectory
            .appendingPathComponent(".claude", isDirectory: true)
            .appendingPathComponent("settings.json")
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return false
        } catch {
            return nil
        }
        guard let json = try? JSONValue(data: data), json.objectValue != nil else { return nil }
        guard let value = json[ClaudeSettingsInstaller.key] else { return false }
        return ClaudeSettingsInstaller.pointsAtLimits(value)
    }
}
