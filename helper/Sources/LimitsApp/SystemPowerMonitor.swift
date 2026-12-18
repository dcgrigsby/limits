import AppKit
import Foundation
import IOKit
import IOKit.pwr_mgt
import LimitsCore

/// Tells `StaleScreenTrigger` that the Mac is about to sleep, in time to put
/// the stale screen on the display first.
///
/// It registers for IOKit's system power messages. On "system will sleep" it
/// posts `StaleScreenTrigger.systemWillSleep` with a `SleepAcknowledgement`
/// that calls `IOAllowPowerChange`; the system waits for it (up to 30
/// seconds), and the trigger acknowledges after the push or after 20 seconds.
/// "Can the system sleep?" (idle sleep) is always allowed at once. If IOKit
/// registration fails, it falls back to `NSWorkspace.willSleepNotification`,
/// which cannot hold sleep back: the push is then best effort.
@MainActor
final class SystemPowerMonitor {
    // IOKit's message constants are C macros that Swift does not import:
    // iokit_common_msg(0x270), (0x280), from IOKit/IOMessage.h.
    private static let canSystemSleep: natural_t = 0xE000_0270
    private static let systemWillSleep: natural_t = 0xE000_0280

    private let center: NotificationCenter
    private var rootPort: io_connect_t = 0
    private var notifyPort: IONotificationPortRef?
    private var notifier: io_object_t = 0
    private var fallback: NSObjectProtocol?

    init(center: NotificationCenter = .default) {
        self.center = center
    }

    func start() {
        guard rootPort == 0, fallback == nil else { return }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        rootPort = IORegisterForSystemPower(refcon, &notifyPort, { refcon, _, messageType, argument in
            guard let refcon else { return }
            let monitor = Unmanaged<SystemPowerMonitor>.fromOpaque(refcon).takeUnretainedValue()
            MainActor.assumeIsolated {
                monitor.handle(messageType, notificationID: Int(bitPattern: argument))
            }
        }, &notifier)
        if rootPort != 0, let notifyPort {
            CFRunLoopAddSource(
                CFRunLoopGetMain(), IONotificationPortGetRunLoopSource(notifyPort).takeUnretainedValue(),
                .commonModes)
            return
        }
        rootPort = 0
        let center = self.center
        fallback = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { _ in
            center.post(name: StaleScreenTrigger.systemWillSleep, object: nil)
        }
    }

    func stop() {
        if let fallback { NSWorkspace.shared.notificationCenter.removeObserver(fallback) }
        fallback = nil
        guard rootPort != 0 else { return }
        if let notifyPort {
            CFRunLoopRemoveSource(
                CFRunLoopGetMain(), IONotificationPortGetRunLoopSource(notifyPort).takeUnretainedValue(),
                .commonModes)
        }
        IODeregisterForSystemPower(&notifier)
        IOServiceClose(rootPort)
        if let notifyPort { IONotificationPortDestroy(notifyPort) }
        notifyPort = nil
        rootPort = 0
    }

    private func handle(_ messageType: natural_t, notificationID: Int) {
        let rootPort = self.rootPort
        switch messageType {
        case Self.canSystemSleep:
            IOAllowPowerChange(rootPort, notificationID)
        case Self.systemWillSleep:
            let acknowledgement = SleepAcknowledgement { IOAllowPowerChange(rootPort, notificationID) }
            center.post(name: StaleScreenTrigger.systemWillSleep, object: acknowledgement)
        default:
            break
        }
    }
}
