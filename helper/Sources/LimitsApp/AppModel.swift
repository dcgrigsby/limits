import AppKit
import Foundation
import LimitsBLE
import LimitsCore
import Observation
import os

/// The app's state and its collection loop: every 5 minutes, on wake, when
/// the status-line cache changes, and on "Refresh now".
@MainActor
@Observable
final class AppModel {
    /// The settings as last loaded or saved.
    private(set) var settings: LimitsSettings
    /// The enabled providers, in display order, as the menu shows them.
    private(set) var statuses: [ProviderStatus] = []
    /// When the last collection finished.
    private(set) var lastCollectedAt: Date?
    /// Whether a collection is running.
    private(set) var isCollecting = false
    /// The display line: "No display paired", or the last push time.
    private(set) var pushStatus = "No display paired"
    /// A problem with `settings.json` or `snapshots.json`, for the menu.
    private(set) var storageProblem: String?
    /// The login item toggle.
    private(set) var loginItem = LoginItem.State(enabled: false)
    /// The last Claude probe's result, for Settings: "Last probe at 1:05 PM:
    /// Claude data refreshed", or why it could not run.
    private(set) var probeStatus: String?
    /// Whether a probe is running.
    private(set) var isProbing = false

    @ObservationIgnored let files: ClaudeStatusLineFiles
    @ObservationIgnored let clock = ClockFormat()
    /// The home folder holding `.claude/settings.json`.
    @ObservationIgnored let claudeHome = AppEnvironment.claudeHome
    @ObservationIgnored let bluetooth = BluetoothHub()
    @ObservationIgnored private let settingsStore: SettingsStore
    @ObservationIgnored private let collector: Collector
    @ObservationIgnored private let sleep = SleepFlag()
    @ObservationIgnored private let push: PushController
    @ObservationIgnored private let powerMonitor = SystemPowerMonitor()
    @ObservationIgnored private var staleScreen: StaleScreenTrigger?
    @ObservationIgnored private var outcomes: [String: ProviderCollectionOutcome] = [:]
    @ObservationIgnored private var snapshots: [String: ProviderSnapshot] = [:]
    @ObservationIgnored private var running = 0
    @ObservationIgnored private var timerTask: Task<Void, Never>?
    @ObservationIgnored private var probeTask: Task<Void, Never>?
    @ObservationIgnored private var lastProbeAt: Date?
    @ObservationIgnored private var watcher: FileChangeWatcher?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var started = false
    /// Set by `settings.json` from a newer build, which onboarding must not overwrite.
    @ObservationIgnored private var settingsFromNewerBuild = false
    /// Set once "Uninstall Limits…" starts: nothing may write files after it.
    @ObservationIgnored private(set) var isUninstalling = false

    /// `files.directory` holds every Limits file; `LIMITS_SUPPORT_DIR`
    /// replaces it for QA runs.
    init(files: ClaudeStatusLineFiles = .standard()) {
        self.files = files
        settingsStore = SettingsStore(root: files.directory)
        collector = Collector(store: SnapshotStore(root: files.directory))
        let bluetooth = self.bluetooth
        push = PushController(sleep: sleep) { device in bluetooth.uploader(for: device.identifier) }
        settings = .defaults
        loadSettings()
    }

    /// Starts the timer, the wake and sleep observers and the cache watch,
    /// and runs the first collection.
    func start() {
        guard !started else { return }
        started = true
        loginItem = LoginItem.state
        if let device = settings.pairedDevice {
            Task { await bluetooth.seed(device) }
        }
        push.configure(device: settings.pairedDevice)

        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [sleep] _ in
            sleep.set(true)
        })
        observers.append(center.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self, sleep] _ in
            sleep.set(false)
            Task { @MainActor in await self?.systemDidWake() }
        })

        // Before sleep, and on quit (`prepareToQuit`), the display gets every
        // dial marked stale: Limits cannot update it until it runs again.
        let staleScreen = StaleScreenTrigger { [weak self] _ in await self?.pushAllStale() }
        staleScreen.start()
        self.staleScreen = staleScreen
        powerMonitor.start()

        let watcher = FileChangeWatcher(fileURL: files.cache) { [weak self] in
            Task { @MainActor in await self?.collect(.statusLine, only: ["claude"]) }
        }
        do {
            try watcher.start()
            self.watcher = watcher
        } catch {
            storageProblem = "Cannot watch \(files.directory.path): \(error)"
        }

        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Collector.interval))
                guard !Task.isCancelled else { return }
                await self?.collect(.timer)
            }
        }
        Task { await collect(.launch) }
        restartProbeLoop()
    }

    // MARK: - Claude probe

    /// Runs the opt-in probe on its cadence while it is on, Claude is shown
    /// and the Mac is awake. Settings changes restart the loop.
    private func restartProbeLoop() {
        probeTask?.cancel()
        probeTask = nil
        guard started, settings.optIns.claudeProbe else { return }
        probeTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let interval = self.settings.optIns.claudeProbeInterval
                if ClaudeProbeSchedule.isDue(lastRunAt: self.lastProbeAt, interval: interval, now: Date()) {
                    await self.probeOnce()
                }
                let next = (self.lastProbeAt ?? Date()).addingTimeInterval(interval)
                let wait = max(30, next.timeIntervalSinceNow)
                try? await Task.sleep(for: .seconds(wait))
            }
        }
    }

    private func probeOnce() async {
        guard settings.optIns.claudeProbe,
              settings.enabledProviderIDs.contains("claude"),
              !sleep.isAsleep,
              !isProbing else { return }
        isProbing = true
        let startedAt = Date()
        lastProbeAt = startedAt
        let outcome = await ClaudeProbeProvider(files: files).run()
        isProbing = false
        probeStatus = "Last probe at \(clock.time(startedAt)): \(outcome.message)"
        // The cache watch usually collects already; this makes sure the menu
        // catches a change that landed just as the probe stopped.
        if outcome == .updated { await collect(.statusLine, only: ["claude"]) }
    }

    // MARK: - Collection

    func refreshNow() {
        Task { await collect(.manual) }
    }

    private func systemDidWake() async {
        await push.systemDidWake()
        await collect(.wake)
    }

    /// Collects the enabled providers (or only those in `only`), then
    /// updates the menu and offers a frame to the display.
    func collect(_ trigger: CollectionTrigger, only: Set<String>? = nil) async {
        guard !isUninstalling else { return }
        var providers = UsageProviders.enabled(in: settings, files: files)
        if let only { providers = providers.filter { only.contains($0.id) } }

        running += 1
        isCollecting = true
        let report = await collector.collect(providers, trigger: trigger)
        running -= 1
        isCollecting = running > 0

        for (id, outcome) in report.outcomes { outcomes[id] = outcome }
        snapshots = report.snapshots
        if report.calledAny { lastCollectedAt = report.finishedAt }
        storageProblem = report.storeError
        rebuildStatuses()
        guard !isUninstalling else { return }

        let state = displayState(now: Date())
        await push.collectionFinished(called: report.calledAny, success: report.anySuccess, state: state)
        pushStatus = await push.statusText(clock: clock)
    }

    /// What the dashboard shows now, from the last snapshots.
    func displayState(now: Date) -> DisplayState {
        DisplayState(
            providers: settings.enabledProviderIDs.map {
                DisplayState.Provider(id: $0, name: UsageProviders.displayName($0), snapshot: snapshots[$0])
            },
            now: now
        )
    }

    private func rebuildStatuses() {
        let installed = ClaudeStatusLineInstallation.isInstalled(homeDirectory: claudeHome)
        let now = Date()
        statuses = settings.enabledProviderIDs.map { id in
            ProviderStatus.describe(
                id: id,
                name: UsageProviders.displayName(id),
                snapshot: snapshots[id],
                outcome: outcomes[id],
                statusLineInstalled: installed,
                now: now,
                clock: clock
            )
        }
    }

    /// When Codex (or another provider that obeys backoff) may next be
    /// asked, if "Refresh now" would have to wait for it.
    var nextAllowedText: String? {
        let waits = statuses.compactMap { status -> Date? in
            if case .waiting(let until)? = outcomes[status.id], until > Date() { return until }
            return nil
        }
        return waits.min().map { "Next server check at \(clock.time($0))" }
    }

    // MARK: - Settings

    /// The providers in display order with their switches, including disabled ones.
    var providerSettings: [ProviderSetting] { settings.providers }

    func setEnabled(_ id: String, _ enabled: Bool) {
        changeSettings { settings in
            guard let index = settings.providers.firstIndex(where: { $0.id == id }) else { return }
            settings.providers[index].enabled = enabled
        }
        Task { await collect(.settings, only: enabled ? [id] : []) }
    }

    /// Moves a provider up (`-1`) or down (`+1`) in the display order.
    func move(_ id: String, by offset: Int) {
        changeSettings { settings in
            guard let index = settings.providers.firstIndex(where: { $0.id == id }) else { return }
            let target = index + offset
            guard settings.providers.indices.contains(target) else { return }
            settings.providers.swapAt(index, target)
        }
        Task { await collect(.settings, only: []) }
    }

    func setClaudeProbe(_ on: Bool) {
        changeSettings { $0.optIns.claudeProbe = on }
        if !on { probeStatus = nil }
        restartProbeLoop()
    }

    func setClaudeProbeInterval(_ interval: TimeInterval) {
        changeSettings { $0.optIns.claudeProbeInterval = ClaudeProbeSchedule.clamped(interval) }
        restartProbeLoop()
    }

    /// Call with `true` only after the user has agreed to
    /// `ClaudeOAuthUsageProvider.consentText`. Claude is collected again
    /// at once from the newly chosen source.
    func setClaudeOAuth(_ on: Bool) {
        changeSettings { $0.optIns.claudeOAuth = on }
        Task { await collect(.settings, only: ["claude"]) }
    }

    func setLaunchAtLogin(_ on: Bool) {
        loginItem = LoginItem.set(on)
    }

    func refreshLoginItem() {
        loginItem = LoginItem.state
    }

    private func changeSettings(_ change: (inout LimitsSettings) -> Void) {
        guard !isUninstalling else { return }
        do {
            settings = try settingsStore.update(change)
            if storageProblem?.hasPrefix("Settings") == true { storageProblem = nil }
        } catch {
            change(&settings)
            storageProblem = "Settings not saved: \(error)"
        }
        push.configure(device: settings.pairedDevice)
        rebuildStatuses()
    }

    private func loadSettings() {
        do {
            let load = try settingsStore.load()
            settings = load.settings
            switch load.outcome {
            case .reset(.newerVersion):
                // A newer build wrote this file: use the defaults without
                // overwriting it until the user changes a setting.
                settingsFromNewerBuild = true
                storageProblem = "Settings are from a newer Limits; using defaults"
            case let outcome where outcome.needsSave:
                try settingsStore.save(settings)
            default:
                break
            }
        } catch {
            storageProblem = "Settings unreadable: \(error)"
        }
        snapshots = (try? collector.store.load()) ?? [:]
        rebuildStatuses()
    }

    // MARK: - Onboarding and pairing

    /// First run: onboarding has not been finished or dismissed. A settings
    /// file from a newer build is left alone, so it does not count.
    var needsOnboarding: Bool { !settings.onboardingCompleted && !settingsFromNewerBuild }

    func completeOnboarding() {
        guard !settings.onboardingCompleted else { return }
        changeSettings { $0.onboardingCompleted = true }
    }

    /// The status line was installed or removed: the Claude line in the menu
    /// changes, and the tee may already have data.
    func statusLineChanged() {
        rebuildStatuses()
        Task { await collect(.settings, only: ["claude"]) }
    }

    /// Pairs `found`: reads its config, pushes the current dashboard drawn
    /// for that config, then saves the device and its config. The device is
    /// saved only after the push works, so a display that cannot take a
    /// frame is never paired.
    func pair(_ found: ODDiscoveredDevice) async throws(ODUploadError) -> PairedDevice {
        let state = displayState(now: Date())
        let uploader = bluetooth.uploader(for: found.identifier)
        let drawn = OSAllocatedUnfairLock<RenderedDashboard?>(initialState: nil)
        let result = try await uploader.send { config, chunkSize in
            let size = config.display.logicalSize
            let rendered = DashboardRenderer.render(state, width: size.width, height: size.height)
            drawn.withLock { $0 = rendered }
            return try ODFrameEncoder.upload(
                for: rendered.bitmap, display: config.display, chunkSize: chunkSize, refresh: .full)
        }
        let pushedAt = Date()
        let device = PairedDevice(
            identifier: found.identifier,
            name: found.displayName,
            displayConfig: CachedDisplayConfig(result.config, readAt: pushedAt))
        changeSettings { $0.pairedDevice = device }
        if let rendered = drawn.withLock({ $0 }) {
            await push.adoptFirstPush(device: device, frame: PushFrame(rendered, updatedAt: state.now), at: pushedAt)
        }
        pushStatus = await push.statusText(clock: clock)
        return device
    }

    /// Forgets the paired display. The display keeps its last image.
    func forgetDisplay() {
        changeSettings { $0.pairedDevice = nil }
        Task { pushStatus = await push.statusText(clock: clock) }
    }

    // MARK: - Sleep and quit

    private func pushAllStale() async {
        guard !isUninstalling else { return }
        _ = await push.pushAllStale(displayState(now: Date()))
        pushStatus = await push.statusText(clock: clock)
    }

    /// Limits is quitting: puts the all-stale screen on the display, waiting
    /// at most `StaleScreenTrigger.defaultTimeout`.
    func prepareToQuit() async {
        guard let staleScreen else { return }
        await staleScreen.run(.quit)
        staleScreen.stop()
        powerMonitor.stop()
    }

    // MARK: - Uninstall

    /// Stops collecting, watching and pushing, so nothing writes to the
    /// support folder while "Uninstall Limits…" deletes it.
    func prepareForUninstall() {
        isUninstalling = true
        timerTask?.cancel()
        timerTask = nil
        watcher?.stop()
        watcher = nil
        let center = NSWorkspace.shared.notificationCenter
        observers.forEach(center.removeObserver)
        observers.removeAll()
        staleScreen?.stop()
        staleScreen = nil
        powerMonitor.stop()
        push.configure(device: nil)
    }
}
