import Foundation
import LimitsBLE
import LimitsCore

/// `devices [--scan SECONDS]`: scans for OpenDisplay devices and lists them,
/// strongest signal first, with the identifier `push --device` takes.
struct DevicesCommand {
    var scanSeconds: Double = 5

    init(arguments: [String]) throws {
        let options = try ParsedOptions(arguments, valued: ["--scan"], flags: [])
        if let text = options["--scan"] {
            guard let seconds = Double(text), seconds > 0, seconds <= 120 else {
                throw UsageError("--scan must be a number of seconds above 0 and at most 120")
            }
            scanSeconds = seconds
        }
    }

    func run(files: ClaudeStatusLineFiles) async throws {
        let paired = try LimitsSettings.loadForCLI(files: files).pairedDevice
        let central = ODBLECentral()
        let devices: [ODDiscoveredDevice]
        do {
            devices = try await central.scan(for: .milliseconds(Int(scanSeconds * 1000)))
        } catch let error as ODBLEError {
            throw CommandError(error.description)
        }
        if devices.isEmpty {
            print("No OpenDisplay devices found in \(Self.format(scanSeconds)) s. Check that the display is on and in range.")
            return
        }
        for device in devices {
            print(Self.line(for: device, paired: device.identifier == paired?.identifier))
        }
    }

    /// One line per device: identifier, name, signal, battery and flags.
    static func line(for device: ODDiscoveredDevice, paired: Bool) -> String {
        var fields = [device.identifier.uuidString, device.displayName]
        fields.append(device.rssi.map { "\($0) dBm" } ?? "RSSI n/a")
        var flags: [String] = []
        if let advertisement = device.advertisement {
            fields.append(String(format: "%.2f V", Double(advertisement.batteryMillivolts) / 1000))
            if advertisement.claimMode == true { flags.append("claim mode") }
            if advertisement.sessionRequired == true { flags.append("claimed") }
            if advertisement.isUnconfigured { flags.append("no display config") }
        }
        if paired { flags.insert("paired", at: 0) }
        if !flags.isEmpty { fields.append("[" + flags.joined(separator: ", ") + "]") }
        return fields.joined(separator: "  ")
    }

    static func format(_ seconds: Double) -> String {
        seconds == seconds.rounded() ? String(Int(seconds)) : String(seconds)
    }
}
