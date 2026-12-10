import AppKit
import SwiftUI

/// Shows the onboarding window. An `NSWindow` rather than a SwiftUI scene,
/// so the app delegate can open it at launch.
@MainActor
final class OnboardingWindowController: NSObject, NSWindowDelegate {
    private let app: AppModel
    private var window: NSWindow?
    private var model: OnboardingModel?

    init(app: AppModel) {
        self.app = app
    }

    func show(at step: OnboardingModel.Step = .providers) {
        if let window, let model {
            model.go(to: step)
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }
        let model = OnboardingModel(app: app)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 440),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false)
        window.title = "Set Up Limits"
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: OnboardingView(model: model))
        window.delegate = self
        window.center()
        model.onClose = { [weak window] in window?.close() }
        self.window = window
        self.model = model
        model.begin(at: step)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func close() {
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        model?.windowClosed()
        model = nil
        window = nil
    }
}
