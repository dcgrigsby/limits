import AppKit
import LimitsCore
import SwiftUI

/// Limits runs as a menu-bar-only app. `scripts/build-app.sh` sets
/// `LSUIElement` in Limits.app's Info.plist; the delegate also switches to
/// the accessory policy, so `swift run LimitsApp` shows no Dock icon either.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    lazy var onboarding = OnboardingWindowController(app: model)

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        // A menu-bar app has no windows, so macOS's automatic termination
        // would quit it within minutes (seen 2026-12-17: "No windows open
        // yet"), silently and without the stale push. Info.plist opts out
        // too; this covers `swift run LimitsApp`.
        ProcessInfo.processInfo.disableAutomaticTermination(
            "Limits collects usage and updates the display in the background")
        ProcessInfo.processInfo.disableSuddenTermination()
        model.start()
        if model.needsOnboarding {
            onboarding.show()
        }
    }

    /// Before quitting, the display gets every dial marked stale. Quitting
    /// waits for that push, 20 seconds at most.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Task { @MainActor in
            await model.prepareToQuit()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

@main
struct LimitsMenuBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            StatusMenu(model: delegate.model, delegate: delegate)
        } label: {
            Image(systemName: "gauge.with.dots.needle.33percent")
                .accessibilityLabel("Limits")
        }
        Settings {
            SettingsView(model: delegate.model, delegate: delegate)
        }
    }
}

/// The status menu: each provider's state, the display, and the actions.
struct StatusMenu: View {
    let model: AppModel
    let delegate: AppDelegate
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
        Button(model.settings.pairedDevice == nil ? "Set Up Limits…" : "Pair a Display…") {
            delegate.onboarding.show(at: model.settings.pairedDevice == nil ? .providers : .bluetooth)
        }
        Divider()
        Text("Limits \(LimitsInfo.version)")
        Button("Uninstall Limits…") {
            UninstallFlow.run(model: model)
        }
        Button("Quit Limits") {
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q")
    }

    private var lastCollectedText: String {
        model.lastCollectedAt.map { "Last checked \(model.clock.time($0))" } ?? "Not checked yet"
    }
}
