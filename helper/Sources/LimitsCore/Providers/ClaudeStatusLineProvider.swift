import Foundation

/// Where the Claude Code status line tee and the helper exchange data, all in
/// `~/Library/Application Support/Limits/`:
/// - `claude-statusline.json`: the cache the tee writes, holding only
///   `rate_limits` and `capturedAt`;
/// - `claude-statusline-original.json`: the user's previous `statusLine`
///   value, saved verbatim by the installer, which the tee runs.
public struct ClaudeStatusLineFiles: Sendable, Hashable {
    /// The folder holding both files.
    public var directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    /// `~/Library/Application Support/Limits`. `LIMITS_SUPPORT_DIR` in
    /// `environment` replaces it, for QA runs that must not touch the real
    /// folder.
    public static func standard(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> ClaudeStatusLineFiles {
        if let override = environment["LIMITS_SUPPORT_DIR"], !override.isEmpty {
            return ClaudeStatusLineFiles(directory: URL(fileURLWithPath: override, isDirectory: true))
        }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support", isDirectory: true)
        return ClaudeStatusLineFiles(directory: support.appendingPathComponent("Limits", isDirectory: true))
    }

    /// The tee's cache: `claude-statusline.json`.
    public var cache: URL { directory.appendingPathComponent("claude-statusline.json") }

    /// The saved original `statusLine` value: `claude-statusline-original.json`.
    public var original: URL { directory.appendingPathComponent("claude-statusline-original.json") }
}

/// Why `ClaudeStatusLineProvider` has no usage to report.
public enum ClaudeStatusLineError: Error, Sendable, Hashable {
    /// The cache does not exist: the status line is not installed, or Claude
    /// Code has not drawn it since.
    case noStatusLineYet
    /// The cache exists but cannot be read or parsed.
    case invalidCache
    /// The cache holds no window with a usage percentage.
    case noWindows

    /// The error code stored in `ProviderSnapshot.error`.
    public var code: String {
        switch self {
        case .noStatusLineYet: "no_statusline_yet"
        case .invalidCache: "invalid_cache"
        case .noWindows: "no_windows"
        }
    }
}

/// Reports Claude usage from the cache that `limits-statusline` writes each
/// time Claude Code draws its status line. It needs no token and spends no
/// quota, but the data is only as fresh as the last Claude Code reply, so the
/// snapshot's `fetchedAt` is the cache's `capturedAt`, not the time of the read.
public struct ClaudeStatusLineProvider: Sendable {
    /// The `ProviderSnapshot.source` this provider sets.
    public static let source = "claude-statusline"

    /// The cache file to read.
    public var cacheURL: URL

    public init(cacheURL: URL = ClaudeStatusLineFiles.standard().cache) {
        self.cacheURL = cacheURL
    }

    /// Reads and normalizes the cache.
    public func fetch() -> Result<ProviderSnapshot, ClaudeStatusLineError> {
        let data: Data
        do {
            data = try Data(contentsOf: cacheURL)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return .failure(.noStatusLineYet)
        } catch {
            return .failure(.invalidCache)
        }
        guard let cache = try? JSONValue(data: data), cache.objectValue != nil else {
            return .failure(.invalidCache)
        }
        let usage = ClaudeNormalizer.normalize(statusLineRateLimits: cache["rate_limits"])
        guard !usage.windows.isEmpty else { return .failure(.noWindows) }
        return .success(ProviderSnapshot(
            windows: usage.windows,
            plan: usage.plan,
            fetchedAt: Timestamps.fromISO8601(cache["capturedAt"]),
            source: Self.source
        ))
    }
}
