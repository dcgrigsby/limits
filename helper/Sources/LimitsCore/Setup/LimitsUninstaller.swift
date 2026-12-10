import Foundation

/// The file-system half of "Uninstall Limits…": put Claude Code's status
/// line back, then delete Limits' Application Support and Logs folders. The
/// app does the rest (the login item and moving itself to the Trash).
///
/// The status line goes first because its saved original lives in the
/// support folder. If restoring it fails, the support folder is kept, so the
/// user's original `statusLine` value is never lost.
public struct LimitsUninstaller: Sendable {
    /// What happened to Claude Code's `statusLine`.
    public enum StatusLineOutcome: Sendable, Hashable {
        /// The user's earlier `statusLine` is back.
        case restored
        /// Limits added the only `statusLine`; the key is gone.
        case removed
        /// `statusLine` no longer pointed at Limits, so it was left alone.
        case leftAlone
        /// Limits had not installed it.
        case notInstalled
        /// Restoring failed; `detail` says why. Nothing in settings changed.
        case failed(String)
    }

    public struct Report: Sendable, Hashable {
        public var statusLine: StatusLineOutcome
        /// Folders that were deleted.
        public var removed: [URL] = []
        /// Folders that were kept, with the reason.
        public var kept: [String] = []

        /// Sentences for the alert after uninstalling.
        public var lines: [String] {
            var lines: [String] = []
            switch statusLine {
            case .restored: lines.append("Restored your Claude Code status line.")
            case .removed: lines.append("Removed the Limits status line from Claude Code.")
            case .leftAlone:
                lines.append("Claude Code's status line no longer pointed at Limits, so it was left as it is.")
            case .notInstalled: break
            case .failed(let detail): lines.append("Could not restore Claude Code's status line: \(detail)")
            }
            lines += removed.map { "Deleted \($0.path)." }
            lines += kept
            return lines
        }
    }

    public var statusLine: ClaudeSettingsInstaller
    public var supportDirectory: URL
    public var logsDirectory: URL

    public init(
        statusLine: ClaudeSettingsInstaller,
        supportDirectory: URL,
        logsDirectory: URL = LimitsDirectory.logs
    ) {
        self.statusLine = statusLine
        self.supportDirectory = supportDirectory
        self.logsDirectory = logsDirectory
    }

    /// Restores the status line and deletes the folders. Never throws: every
    /// problem ends up in the report.
    public func run() -> Report {
        var report = Report(statusLine: restoreStatusLine())
        var folders = [logsDirectory]
        if case .failed = report.statusLine {
            report.kept.append("Kept \(supportDirectory.path), which holds your original status line.")
        } else {
            folders.insert(supportDirectory, at: 0)
        }
        for folder in folders {
            guard FileManager.default.fileExists(atPath: folder.path) else { continue }
            do {
                try FileManager.default.removeItem(at: folder)
                report.removed.append(folder)
            } catch {
                report.kept.append("Could not delete \(folder.path): \(error.localizedDescription)")
            }
        }
        return report
    }

    private func restoreStatusLine() -> StatusLineOutcome {
        do {
            switch try statusLine.uninstall() {
            case .restored: return .restored
            case .removed: return .removed
            case .modifiedBySomeoneElse: return .leftAlone
            case .notInstalled: return .notInstalled
            }
        } catch ClaudeSettingsInstaller.Failure.invalidSettings {
            return .failed("~/.claude/settings.json is not valid JSON; fix it and uninstall again.")
        } catch ClaudeSettingsInstaller.Failure.invalidSavedOriginal {
            return .failed("the saved original status line is damaged.")
        } catch ClaudeSettingsInstaller.Failure.settingsChangedDuringUpdate {
            return .failed("~/.claude/settings.json changed while Limits was editing it; try again.")
        } catch {
            return .failed(error.localizedDescription)
        }
    }
}
