import Foundation

/// What onboarding found out about Codex.
public enum CodexSetupState: Sendable, Hashable {
    /// No `codex` executable anywhere Limits looks.
    case notFound
    /// `codex app-server` answered with usage windows.
    case signedIn
    /// `codex` runs but has no account to read limits for.
    case notSignedIn
    /// `codex` was found but the check failed for another reason (a timeout,
    /// a crash); `detail` is a plain-language sentence.
    case unavailable(String)

    /// Maps a Codex collection to the onboarding state. The codes follow
    /// `ProviderStatus.errorMessage`: `rpc_error` and `no_windows` mean the
    /// CLI runs but no account answers.
    public static func classify(_ result: Result<ProviderSnapshot, CodexAppServerError>) -> CodexSetupState {
        switch result {
        case .success:
            return .signedIn
        case .failure(let error):
            switch error.code {
            case .codexNotFound: return .notFound
            case .rpcError, .noWindows: return .notSignedIn
            case .timeout: return .unavailable("Codex did not answer within 20 seconds.")
            case .spawnFailed, .exited, .initFailed:
                return .unavailable(ProviderStatus.errorMessage(error.code.rawValue, provider: "codex"))
            }
        }
    }

    /// One line for the onboarding window.
    public var summary: String {
        switch self {
        case .notFound: "Codex CLI not found. Install Codex to show its limits."
        case .signedIn: "Codex found and signed in."
        case .notSignedIn: "Codex found but not signed in. Run `codex login` once, then refresh."
        case .unavailable(let detail): "Codex found, but the check failed: \(detail)"
        }
    }
}

/// Finds Claude Code without running it: its `~/.claude` folder, or a
/// `claude` executable on `PATH` or in the usual install locations. A GUI
/// app's `PATH` is short, so the fallbacks matter.
public struct ClaudeCodeDetector: Sendable {
    /// Where Homebrew and the standalone installer put `claude`, after
    /// `PATH`. `~` means `homeDirectory`.
    public static let fallbackPaths = [
        "~/.claude/local/claude",
        "~/.local/bin/claude",
        "/opt/homebrew/bin/claude",
        "/usr/local/bin/claude",
    ]

    public var homeDirectory: URL
    public var searchPath: String?
    public var fallbackPaths: [String]

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        searchPath: String? = ProcessInfo.processInfo.environment["PATH"],
        fallbackPaths: [String] = ClaudeCodeDetector.fallbackPaths
    ) {
        self.homeDirectory = homeDirectory
        self.searchPath = searchPath
        self.fallbackPaths = fallbackPaths
    }

    /// `~/.claude`, where Claude Code keeps `settings.json`.
    public var configDirectory: URL { homeDirectory.appendingPathComponent(".claude", isDirectory: true) }

    /// Where a `claude` executable may be, `PATH` first.
    public var executableCandidates: [String] {
        let fromPath = (searchPath ?? "")
            .split(separator: ":", omittingEmptySubsequences: true)
            .map { URL(fileURLWithPath: String($0)).appendingPathComponent("claude").path }
        let home = homeDirectory.path
        return fromPath + fallbackPaths.map { $0.hasPrefix("~/") ? home + $0.dropFirst() : $0 }
    }

    /// The first `claude` executable found, if any.
    public func locateExecutable() -> URL? {
        let manager = FileManager.default
        for path in executableCandidates where manager.isExecutableFile(atPath: path) {
            var isDirectory: ObjCBool = false
            if manager.fileExists(atPath: path, isDirectory: &isDirectory), !isDirectory.boolValue {
                return URL(fileURLWithPath: path)
            }
        }
        return nil
    }

    /// True when Claude Code looks installed or has been used on this Mac.
    public var isPresent: Bool {
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: configDirectory.path, isDirectory: &isDirectory),
           isDirectory.boolValue {
            return true
        }
        return locateExecutable() != nil
    }
}
