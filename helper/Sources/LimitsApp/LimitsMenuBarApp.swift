import AppKit
import LimitsCore
import SwiftUI

/// A placeholder for the Limits menu-bar app: a menu with the version and Quit.
/// The status menu, Settings, pairing and onboarding replace it later.
@main
struct LimitsMenuBarApp: App {
    var body: some Scene {
        MenuBarExtra("Limits", systemImage: "gauge.with.dots.needle.33percent") {
            Text("Limits \(LimitsInfo.version)")
            Divider()
            Button("Quit Limits") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        }
    }
}
