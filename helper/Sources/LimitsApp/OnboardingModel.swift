import CoreBluetooth
import Foundation
import LimitsBLE
import LimitsCore
import Observation

/// First-run onboarding: find the providers, offer the Claude status line,
/// get Bluetooth permission, pair a display and push to it. Every step can
/// be skipped, and nothing here asks for a network or Wi-Fi details: the
/// display is reached over Bluetooth only.
@MainActor
@Observable
final class OnboardingModel {
    enum Step: Int, CaseIterable, Comparable {
        case providers, statusLine, bluetooth, pairing, done

        static func < (lhs: Step, rhs: Step) -> Bool { lhs.rawValue < rhs.rawValue }

        var title: String {
            switch self {
            case .providers: "Welcome to Limits"
            case .statusLine: "Claude Code status line"
            case .bluetooth: "Bluetooth"
            case .pairing: "Pair your display"
            case .done: "All set"
            }
        }
    }

    enum BluetoothState: Equatable {
        case notAsked
        case waiting
        case ready
        /// Denied or restricted: only System Settings can change it.
        case denied
        case problem(String)
    }

    enum StatusLineState: Equatable {
        case notInstalled
        case installed(String)
        case skipped
        case failed(String)
        /// No `limits-statusline` binary next to the app.
        case helperMissing
    }

    enum PairingState: Equatable {
        case idle
        case pairing(UUID)
        case paired(PairedDevice)
        case failed(String)
    }

    private(set) var step: Step = .providers

    // Providers
    /// `nil` while the check runs.
    private(set) var codex: CodexSetupState?
    private(set) var claudeCodePresent = false

    // Status line
    private(set) var statusLine: StatusLineState = .notInstalled

    // Bluetooth
    private(set) var bluetoothState: BluetoothState = .notAsked

    // Pairing
    private(set) var devices: [ODDiscoveredDevice] = []
    private(set) var isScanning = false
    private(set) var scanProblem: String?
    private(set) var pairing: PairingState = .idle

    @ObservationIgnored let app: AppModel
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var detectTask: Task<Void, Never>?
    /// Called when the window should close.
    @ObservationIgnored var onClose: () -> Void = {}

    init(app: AppModel) {
        self.app = app
    }

    // MARK: - Navigation

    func begin(at start: Step = .providers) {
        go(to: start)
    }

    func go(to next: Step) {
        if step == .pairing, next != .pairing { stopScanning() }
        step = next
        switch next {
        case .providers: detectProviders()
        case .statusLine: refreshStatusLine()
        case .bluetooth: refreshBluetooth()
        case .pairing: startScanning()
        case .done: break
        }
    }

    func back() {
        guard let previous = Step(rawValue: step.rawValue - 1) else { return }
        go(to: previous)
    }

    func forward() {
        guard let next = Step(rawValue: step.rawValue + 1) else { return }
        go(to: next)
    }

    /// Finish (or close the window): onboarding does not come back on the
    /// next launch. "Set Up Limits…" in the menu reopens it.
    func finish() {
        stopScanning()
        detectTask?.cancel()
        app.completeOnboarding()
        onClose()
    }

    func windowClosed() {
        stopScanning()
        detectTask?.cancel()
        app.completeOnboarding()
    }

    // MARK: - Providers

    func detectProviders() {
        claudeCodePresent = ClaudeCodeDetector(homeDirectory: app.claudeHome).isPresent
        codex = nil
        detectTask?.cancel()
        detectTask = Task {
            let state = await Self.checkCodex()
            guard !Task.isCancelled else { return }
            codex = state
        }
    }

    /// Looks for `codex` first, so a Mac without it never spawns anything,
    /// then asks `codex app-server` for limits once.
    nonisolated private static func checkCodex() async -> CodexSetupState {
        let provider = CodexAppServerProvider()
        guard provider.locateExecutable() != nil else { return .notFound }
        do {
            return .classify(.success(try await provider.snapshot()))
        } catch {
            return .classify(.failure(error))
        }
    }

    var claudeSummary: String {
        claudeCodePresent
            ? "Claude Code found."
            : "Claude Code not found. Limits shows Claude once Claude Code is installed and used."
    }

    // MARK: - Status line

    private var installer: ClaudeSettingsInstaller? {
        AppEnvironment.statusLineExecutable().map {
            ClaudeSettingsInstaller(statusLineExecutable: $0, homeDirectory: app.claudeHome, files: app.files)
        }
    }

    func refreshStatusLine() {
        switch statusLine {
        case .skipped, .failed: return
        default: break
        }
        if ClaudeStatusLineInstallation.isInstalled(homeDirectory: app.claudeHome) == true {
            statusLine = .installed("The Limits status line is installed.")
        } else if installer == nil {
            statusLine = .helperMissing
        } else {
            statusLine = .notInstalled
        }
    }

    /// Runs only from the "Install" button: the user's explicit consent.
    func installStatusLine() {
        guard let installer else {
            statusLine = .helperMissing
            return
        }
        do {
            switch try installer.install() {
            case .installed(let preserved):
                statusLine = .installed(
                    preserved
                        ? "Installed. Your own status line still shows; Limits runs it and passes its output through."
                        : "Installed. Claude Code now shows a short Limits line.")
            case .updated:
                statusLine = .installed("Updated the Limits status line to this copy of Limits.")
            case .alreadyInstalled:
                statusLine = .installed("The Limits status line is already installed.")
            }
            app.statusLineChanged()
        } catch ClaudeSettingsInstaller.Failure.invalidSettings {
            statusLine = .failed("~/.claude/settings.json is not valid JSON, so Limits left it alone.")
        } catch ClaudeSettingsInstaller.Failure.settingsChangedDuringUpdate {
            statusLine = .failed("~/.claude/settings.json changed while Limits was editing it. Try again.")
        } catch {
            statusLine = .failed(error.localizedDescription)
        }
    }

    func skipStatusLine() {
        statusLine = .skipped
        forward()
    }

    // MARK: - Bluetooth

    func refreshBluetooth() {
        switch app.bluetooth.authorization {
        case .denied, .restricted: bluetoothState = .denied
        case .allowedAlways: if bluetoothState == .notAsked { requestBluetooth() }
        case .notDetermined: bluetoothState = .notAsked
        @unknown default: bluetoothState = .notAsked
        }
    }

    /// Creates the central, which makes macOS ask the first time, and waits
    /// for Bluetooth to be on.
    func requestBluetooth() {
        bluetoothState = .waiting
        let central = app.bluetooth.start()
        Task {
            do {
                // Long enough for the user to answer the permission prompt.
                try await central.waitUntilPoweredOn(timeout: .seconds(60))
                bluetoothState = .ready
            } catch ODBLEError.unauthorized {
                bluetoothState = .denied
            } catch let error as ODBLEError {
                bluetoothState = .problem(error.description)
            } catch {
                bluetoothState = .problem(error.localizedDescription)
            }
        }
    }

    // MARK: - Pairing

    /// Scans in 3-second rounds while the pairing step is showing, so the
    /// list fills in and signal strengths stay current.
    func startScanning() {
        guard scanTask == nil else { return }
        let central = app.bluetooth.start()
        isScanning = true
        scanProblem = nil
        scanTask = Task {
            while !Task.isCancelled {
                do {
                    let found = try await central.scan(for: .seconds(3))
                    guard !Task.isCancelled else { break }
                    devices = found
                    scanProblem = nil
                } catch is CancellationError {
                    break
                } catch ODBLEError.unauthorized {
                    scanProblem = ODBLEError.unauthorized.description
                    bluetoothState = .denied
                    break
                } catch let error as ODBLEError {
                    scanProblem = error.description
                    try? await Task.sleep(for: .seconds(3))
                } catch {
                    scanProblem = error.localizedDescription
                    try? await Task.sleep(for: .seconds(3))
                }
            }
            isScanning = false
            scanTask = nil
        }
    }

    func stopScanning() {
        scanTask?.cancel()
        scanTask = nil
        isScanning = false
    }

    /// Pairs and pushes the first frame. Scanning pauses meanwhile, because
    /// the radio is busy with the upload.
    func pair(_ device: ODDiscoveredDevice) {
        if case .pairing = pairing { return }
        stopScanning()
        pairing = .pairing(device.identifier)
        Task {
            do {
                let paired = try await app.pair(device)
                pairing = .paired(paired)
                go(to: .done)
            } catch {
                pairing = .failed(Self.explain(error, device: device))
                if step == .pairing { startScanning() }
            }
        }
    }

    func skipPairing() {
        go(to: .done)
    }

    static func explain(_ error: any Error, device: ODDiscoveredDevice) -> String {
        guard let error = error as? ODUploadError else { return error.localizedDescription }
        if error.isSecurityRefusal {
            return "\(device.displayName) is claimed or encrypted, which Limits v1 cannot use. "
                + "Reset it with the OpenDisplay tools, then try again."
        }
        if case .encode(.sizeMismatch) = error {
            return "\(device.displayName) reports a size Limits cannot draw for. \(error.message)"
        }
        return error.message
    }

    var pairedDevice: PairedDevice? {
        if case .paired(let device) = pairing { return device }
        return app.settings.pairedDevice
    }
}
