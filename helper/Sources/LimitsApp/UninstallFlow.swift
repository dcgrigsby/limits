import AppKit
import LimitsCore
import ServiceManagement

/// "Uninstall Limits…": confirm, restore Claude Code's status line, turn off
/// the login item, delete Application Support and Logs, move Limits.app to
/// the Trash, and quit. Nothing happens unless the user confirms.
@MainActor
enum UninstallFlow {
    static func run(model: AppModel) {
        NSApp.activate(ignoringOtherApps: true)
        let confirm = NSAlert()
        confirm.alertStyle = .warning
        confirm.messageText = "Uninstall Limits?"
        confirm.informativeText = """
            Limits will:
            • put your Claude Code status line back as it was,
            • stop opening at login,
            • delete its settings and data (\(model.files.directory.path)) and its logs,
            • move Limits to the Trash and quit.

            Your display keeps showing its last image.
            """
        confirm.addButton(withTitle: "Uninstall")
        confirm.addButton(withTitle: "Cancel")
        confirm.buttons.first?.hasDestructiveAction = true
        guard confirm.runModal() == .alertFirstButtonReturn else { return }

        model.prepareForUninstall()
        var lines: [String] = []

        // Login item: only when it is registered, so a `swift run` build
        // (which has none) reports nothing.
        switch SMAppService.mainApp.status {
        case .enabled, .requiresApproval:
            let state = LoginItem.set(false)
            lines.append(state.enabled ? (state.note ?? "Could not turn off Open at Login.") : "Turned off Open at Login.")
        default:
            break
        }

        let tee = AppEnvironment.statusLineExecutable()
            ?? URL(fileURLWithPath: "/Applications/Limits.app/Contents/Helpers/limits-statusline")
        let uninstaller = LimitsUninstaller(
            statusLine: ClaudeSettingsInstaller(
                statusLineExecutable: tee, homeDirectory: model.claudeHome, files: model.files),
            supportDirectory: model.files.directory,
            // A QA run with LIMITS_SUPPORT_DIR keeps away from the real logs.
            logsDirectory: AppEnvironment.isSupportOverridden
                ? model.files.directory.appendingPathComponent("Logs", isDirectory: true)
                : LimitsDirectory.logs)
        let report = uninstaller.run()
        lines.insert(contentsOf: report.lines, at: 0)

        Task { @MainActor in
            if let app = AppEnvironment.appBundleURL {
                do {
                    _ = try await NSWorkspace.shared.recycle([app])
                    lines.append("Moved \(app.lastPathComponent) to the Trash.")
                } catch {
                    lines.append("Could not move \(app.path) to the Trash: \(error.localizedDescription). Drag it there yourself.")
                }
            } else {
                lines.append("This copy of Limits is not an app bundle, so nothing was moved to the Trash.")
            }
            let done = NSAlert()
            done.messageText = "Limits is uninstalled"
            done.informativeText = lines.joined(separator: "\n")
            done.addButton(withTitle: "Quit")
            done.runModal()
            NSApp.terminate(nil)
        }
    }
}
