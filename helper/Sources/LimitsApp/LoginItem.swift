import Foundation
import ServiceManagement

/// Starting Limits at login, through `SMAppService.mainApp`. The system keeps
/// the registration, so it persists across restarts and the app never stores
/// it in `settings.json`; the toggle always reads the live status.
@MainActor
enum LoginItem {
    struct State: Equatable {
        /// Whether the toggle shows on.
        var enabled: Bool
        /// Something the user should know, such as an approval to give.
        var note: String?
    }

    static var state: State {
        switch SMAppService.mainApp.status {
        case .enabled:
            return State(enabled: true)
        case .requiresApproval:
            return State(enabled: true, note: "Approve Limits in System Settings › General › Login Items.")
        case .notFound:
            return State(enabled: false, note: "Available once Limits runs from Limits.app.")
        case .notRegistered:
            return State(enabled: false)
        @unknown default:
            return State(enabled: false)
        }
    }

    /// Registers or unregisters the login item and returns the new state.
    static func set(_ enabled: Bool) -> State {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            var current = state
            current.note = "Could not \(enabled ? "turn on" : "turn off") Open at Login: \(error.localizedDescription)"
            return current
        }
        return state
    }

    static func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
