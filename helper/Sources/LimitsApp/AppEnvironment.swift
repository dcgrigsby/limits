import Foundation

/// Paths the app reads from its environment, so QA runs can keep away from
/// the real files: `LIMITS_SUPPORT_DIR` replaces Application Support (see
/// `ClaudeStatusLineFiles.standard`), and `LIMITS_HOME_DIR` replaces the home
/// folder that holds `.claude/settings.json`.
enum AppEnvironment {
    static var claudeHome: URL {
        if let override = ProcessInfo.processInfo.environment["LIMITS_HOME_DIR"], !override.isEmpty {
            return URL(fileURLWithPath: (override as NSString).expandingTildeInPath, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    /// True when `LIMITS_SUPPORT_DIR` is set.
    static var isSupportOverridden: Bool {
        !(ProcessInfo.processInfo.environment["LIMITS_SUPPORT_DIR"] ?? "").isEmpty
    }

    /// The `limits-statusline` tee: `Limits.app/Contents/Helpers/` in the
    /// built app, else beside the running binary (`swift run` puts both in
    /// `.build/debug`). Nil when neither exists.
    static func statusLineExecutable(bundle: Bundle = .main) -> URL? {
        let manager = FileManager.default
        var candidates: [URL] = []
        if bundle.bundleURL.pathExtension == "app" {
            candidates.append(bundle.bundleURL.appendingPathComponent("Contents/Helpers/limits-statusline"))
        }
        if let executable = bundle.executableURL {
            candidates.append(executable.deletingLastPathComponent().appendingPathComponent("limits-statusline"))
        }
        return candidates.first { manager.isExecutableFile(atPath: $0.path) }
    }

    /// The running app when it is a `.app` bundle, for moving to the Trash.
    static var appBundleURL: URL? {
        let url = Bundle.main.bundleURL
        return url.pathExtension == "app" ? url : nil
    }
}
