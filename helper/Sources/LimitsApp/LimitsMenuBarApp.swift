import AppKit
import LimitsCore
import SwiftUI

/// Limits runs as a menu-bar-only app. `scripts/build-app.sh` sets
/// `LSUIElement` in Limits.app's Info.plist; the delegate also switches to
/// the accessory policy, so `swift run LimitsApp` shows no Dock icon either.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        model.start()
    }
}

@main
struct LimitsMenuBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            StatusMenu(model: delegate.model)
        } label: {
            Image(systemName: "gauge.with.dots.needle.33percent")
                .accessibilityLabel("Limits")
        }
        Settings {
            SettingsView(model: delegate.model)
        }
    }
}

/// The status menu: each provider's state, the display, and the actions.
struct StatusMenu: View {
    let model: AppModel
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        if model.statuses.isEmpty {
            Text("No providers enabled")
        }
        ForEach(model.statuses) { status in
            Text(status.headline)
            if let note = status.note {
                Text("    \(note)")
            }
        }
        Divider()
        Text(model.pushStatus)
        Text(lastCollectedText)
        if let next = model.nextAllowedText {
            Text(next)
        }
        if let problem = model.storageProblem {
            Text(problem)
        }
        Divider()
        Button(model.isCollecting ? "Refreshing…" : "Refresh Now") {
            model.refreshNow()
        }
        .keyboardShortcut("r")
        Button("Settings…") {
            NSApp.activate(ignoringOtherApps: true)
            openSettings()
        }
        .keyboardShortcut(",")
        Divider()
        Text("Limits \(LimitsInfo.version)")
        Button("Quit Limits") {
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q")
    }

    private var lastCollectedText: String {
        model.lastCollectedAt.map { "Last checked \(model.clock.time($0))" } ?? "Not checked yet"
    }
}
