import AppKit
import CoreBluetooth
import Foundation
import LimitsBLE
import LimitsCore

/// The app's one `ODBLECentral` and config cache.
///
/// The central is created on first use, because creating it is what makes
/// macOS ask for Bluetooth permission: onboarding explains why first, and a
/// launch with no paired display never touches Bluetooth.
@MainActor
final class BluetoothHub {
    private(set) var central: ODBLECentral?
    /// Shared by every uploader, so a push reads the display's config once.
    let configCache = ODConfigCache()

    /// `x-apple.systempreferences` link to Privacy & Security › Bluetooth.
    static let privacySettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth")!

    /// The permission as macOS reports it now.
    var authorization: CBManagerAuthorization { ODBLECentral.authorization }

    /// The central, created (and permission asked for) if needed.
    @discardableResult
    func start() -> ODBLECentral {
        if let central { return central }
        let central = ODBLECentral()
        self.central = central
        return central
    }

    /// An uploader for the display with this identifier.
    func uploader(for identifier: UUID) -> ODUploader {
        ODUploader(
            transport: start().transport(for: identifier),
            deviceID: identifier.uuidString,
            configCache: configCache)
    }

    /// Puts the config cached in `settings.json` into the uploaders' cache.
    func seed(_ device: PairedDevice) async {
        guard let config = device.displayConfig?.parsedConfig else { return }
        await configCache.store(config, for: device.identifier.uuidString)
    }

    static func openPrivacySettings() {
        NSWorkspace.shared.open(privacySettingsURL)
    }
}
