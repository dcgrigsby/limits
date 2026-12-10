import LimitsBLE
import LimitsCore
import SwiftUI

/// The onboarding window: one step at a time, with Back and Continue.
struct OnboardingView: View {
    let model: OnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            StepIndicator(current: model.step)
            Text(model.step.title)
                .font(.title2.bold())
            Group {
                switch model.step {
                case .providers: ProvidersStep(model: model)
                case .statusLine: StatusLineStep(model: model)
                case .bluetooth: BluetoothStep(model: model)
                case .pairing: PairingStep(model: model)
                case .done: DoneStep(model: model)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            Divider()
            HStack {
                if model.step != .providers, model.step != .done {
                    Button("Back") { model.back() }
                }
                Spacer()
                footerButtons
            }
        }
        .padding(24)
        .frame(width: 520, height: 440)
    }

    @ViewBuilder private var footerButtons: some View {
        switch model.step {
        case .providers:
            Button("Continue") { model.forward() }
                .keyboardShortcut(.defaultAction)
        case .statusLine:
            if case .installed = model.statusLine {
                Button("Continue") { model.forward() }
                    .keyboardShortcut(.defaultAction)
            } else {
                Button("Not Now") { model.skipStatusLine() }
                Button("Install Status Line") { model.installStatusLine() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.statusLine == .helperMissing)
            }
        case .bluetooth:
            Button("Skip Display Setup") { model.go(to: .done) }
            Button("Continue") { model.forward() }
                .keyboardShortcut(.defaultAction)
                .disabled(model.bluetoothState != .ready)
        case .pairing:
            Button("Skip for Now") { model.skipPairing() }
        case .done:
            Button("Done") { model.finish() }
                .keyboardShortcut(.defaultAction)
        }
    }
}

private struct StepIndicator: View {
    let current: OnboardingModel.Step

    var body: some View {
        HStack(spacing: 6) {
            ForEach(OnboardingModel.Step.allCases, id: \.self) { step in
                Capsule()
                    .fill(step <= current ? Color.accentColor : Color.secondary.opacity(0.3))
                    .frame(height: 4)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Step \(current.rawValue + 1) of \(OnboardingModel.Step.allCases.count)")
    }
}

/// A line with a status symbol.
private struct CheckLine: View {
    enum Kind { case good, warning, neutral, working }
    let kind: Kind
    let text: String

    var body: some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            switch kind {
            case .good: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            case .warning: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            case .neutral: Image(systemName: "info.circle").foregroundStyle(.secondary)
            case .working: ProgressView().controlSize(.small)
            }
        }
    }
}

private struct ProvidersStep: View {
    let model: OnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Limits shows how much of your Claude and Codex usage limits is left, in the menu bar and on a small e-paper display.")
                .fixedSize(horizontal: false, vertical: true)
            CheckLine(kind: model.claudeCodePresent ? .good : .warning, text: model.claudeSummary)
            switch model.codex {
            case nil: CheckLine(kind: .working, text: "Checking Codex…")
            case .signedIn?: CheckLine(kind: .good, text: CodexSetupState.signedIn.summary)
            case let state?: CheckLine(kind: .warning, text: state.summary)
            }
            if let codex = model.codex, codex != .signedIn {
                Button("Check Again") { model.detectProviders() }
            }
            Text("You can turn either provider off later in Settings.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct StatusLineStep: View {
    let model: OnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Claude Code reports your usage limits only to its status line. To read them, Limits sets Claude Code's statusLine in ~/.claude/settings.json to a small Limits command.")
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 4) {
                Text("• Your current status line is saved and keeps showing: Limits runs it and passes its output through.")
                Text("• Only the statusLine setting changes; the rest of the file is kept as it is.")
                Text("• Uninstall Limits… puts your original status line back.")
            }
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)
            switch model.statusLine {
            case .notInstalled:
                CheckLine(kind: .neutral, text: "Not installed. Nothing changes unless you choose Install.")
            case .installed(let message):
                CheckLine(kind: .good, text: message)
            case .skipped:
                CheckLine(kind: .neutral, text: "Skipped. Claude will show as \"Claude status line not installed\".")
            case .failed(let message):
                CheckLine(kind: .warning, text: message)
            case .helperMissing:
                CheckLine(kind: .warning, text: "The limits-statusline helper is missing from this copy of Limits, so it cannot be installed.")
            }
        }
    }
}

private struct BluetoothStep: View {
    let model: OnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Limits sends the dashboard to your display over Bluetooth. macOS asks once whether Limits may use Bluetooth.")
                .fixedSize(horizontal: false, vertical: true)
            switch model.bluetoothState {
            case .notAsked:
                Button("Allow Bluetooth") { model.requestBluetooth() }
            case .waiting:
                CheckLine(kind: .working, text: "Waiting for Bluetooth…")
            case .ready:
                CheckLine(kind: .good, text: "Bluetooth is ready.")
            case .denied:
                CheckLine(kind: .warning, text: "Limits is not allowed to use Bluetooth. Turn on Limits in System Settings › Privacy & Security › Bluetooth, then check again.")
                HStack {
                    Button("Open System Settings") { BluetoothHub.openPrivacySettings() }
                    Button("Check Again") { model.requestBluetooth() }
                }
            case .problem(let message):
                CheckLine(kind: .warning, text: message)
                Button("Try Again") { model.requestBluetooth() }
            }
            Text("You can skip this and pair a display later with Set Up Limits… in the menu.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct PairingStep: View {
    let model: OnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Turn on your OpenDisplay and keep it near this Mac. Choose it from the list; Limits reads its settings and sends the first image. No Wi-Fi or other setup is needed.")
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                if model.isScanning {
                    ProgressView().controlSize(.small)
                    Text("Searching for displays…").foregroundStyle(.secondary)
                } else if case .pairing = model.pairing {
                    ProgressView().controlSize(.small)
                    Text("Sending the first image. A full refresh takes about 20 seconds.")
                        .foregroundStyle(.secondary)
                }
            }
            if let problem = model.scanProblem {
                CheckLine(kind: .warning, text: problem)
            }
            if case .failed(let message) = model.pairing {
                CheckLine(kind: .warning, text: message)
            }
            List(model.devices) { device in
                DeviceRow(device: device, model: model)
            }
            .listStyle(.bordered)
            .overlay {
                if model.devices.isEmpty {
                    Text("No displays found yet")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

private struct DeviceRow: View {
    let device: ODDiscoveredDevice
    let model: OnboardingModel

    var body: some View {
        HStack {
            Image(systemName: "rectangle.on.rectangle")
            VStack(alignment: .leading) {
                Text(device.displayName)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if case .pairing(let id) = model.pairing, id == device.identifier {
                ProgressView().controlSize(.small)
            } else {
                Button("Pair") { model.pair(device) }
                    .disabled(isBusy)
            }
        }
        .padding(.vertical, 2)
    }

    private var isBusy: Bool {
        if case .pairing = model.pairing { return true }
        return false
    }

    private var detail: String {
        var parts = [device.rssi.map { "Signal \($0) dBm (\(Self.strength($0)))" } ?? "Signal unknown"]
        if let advertisement = device.advertisement {
            parts.append(String(format: "Battery %.2f V", Double(advertisement.batteryMillivolts) / 1000))
            if advertisement.claimMode == true || advertisement.sessionRequired == true {
                parts.append("claimed: cannot pair")
            }
        }
        if model.app.settings.pairedDevice?.identifier == device.identifier { parts.append("paired") }
        return parts.joined(separator: " · ")
    }

    static func strength(_ rssi: Int) -> String {
        switch rssi {
        case (-60)...: "strong"
        case (-75)...: "good"
        case (-85)...: "weak"
        default: "very weak"
        }
    }
}

private struct DoneStep: View {
    let model: OnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let device = model.pairedDevice {
                CheckLine(kind: .good, text: "Paired with \(device.name). It shows your limits now.")
                if let config = device.displayConfig {
                    Text("Display: \(config.pixelWidth)×\(config.pixelHeight), rotated \(config.rotation)°.")
                        .foregroundStyle(.secondary)
                }
            } else {
                CheckLine(kind: .neutral, text: "No display paired. The menu bar shows your limits; pair a display any time with Set Up Limits….")
            }
            Text("Limits checks every 5 minutes and when your Mac wakes. Find it in the menu bar; Settings… has the providers, the opt-ins and Open at Login.")
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
