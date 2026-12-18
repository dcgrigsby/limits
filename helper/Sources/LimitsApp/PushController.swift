import Foundation
import LimitsCore
import os

/// Whether the Mac is asleep, set from `NSWorkspace` notifications and read
/// by `PushCoordinator` from any thread.
final class SleepFlag: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: false)

    var isAsleep: Bool { state.withLock { $0 } }

    func set(_ asleep: Bool) {
        state.withLock { $0 = asleep }
    }
}

/// Owns the `PushCoordinator` for the paired display, renders a frame after
/// each collection and offers it. With no paired display every call here
/// does nothing but report that. Pairing pushes its first frame itself and
/// hands it over with `adoptFirstPush`.
@MainActor
final class PushController {
    /// Builds the uploader for a paired device; `nil` when this build cannot talk to it.
    typealias UploaderFactory = @MainActor (PairedDevice) -> (any PushUploading)?

    private let makeUploader: UploaderFactory
    private let sleep: SleepFlag
    private var device: PairedDevice?
    private var coordinator: PushCoordinator?
    private var retryTask: Task<Void, Never>?

    init(sleep: SleepFlag, makeUploader: @escaping UploaderFactory = { _ in nil }) {
        self.sleep = sleep
        self.makeUploader = makeUploader
    }

    /// Follows the paired device in settings. A different device gets a new
    /// coordinator, so its first frame counts as changed.
    func configure(device: PairedDevice?) {
        guard device?.identifier != self.device?.identifier || (device != nil && coordinator == nil) else {
            self.device = device
            return
        }
        retryTask?.cancel()
        self.device = device
        let sleep = self.sleep
        coordinator = device.flatMap { device in
            makeUploader(device).map { PushCoordinator(uploader: $0, isAsleep: { sleep.isAsleep }) }
        }
    }

    /// Takes over after pairing: follows `device` and records `frame`, which
    /// pairing already put on the display, so it is not pushed again at once.
    func adoptFirstPush(device: PairedDevice, frame: PushFrame, at pushedAt: Date) async {
        configure(device: device)
        guard let coordinator else { return }
        await coordinator.clearBlock()
        await coordinator.adoptPush(frame, at: pushedAt)
    }

    func systemDidWake() async {
        await coordinator?.systemDidWake()
    }

    /// Tells the coordinator a collection ended, then offers a frame of `state`.
    @discardableResult
    func collectionFinished(called: Bool, success: Bool, state: DisplayState) async -> PushOutcome? {
        guard let coordinator, let device else { return nil }
        if called { await coordinator.collectionFinished(success: success) }
        let config = device.displayConfig
        let rotation = PanelRotation(degrees: config?.rotation ?? 0) ?? .r0
        let size = rotation.logicalSize(
            nativeWidth: config?.pixelWidth ?? 400, nativeHeight: config?.pixelHeight ?? 300)
        let rendered = DashboardRenderer.render(state, width: size.width, height: size.height)
        let outcome = await coordinator.offer(PushFrame(rendered, updatedAt: state.now))
        scheduleRetry(after: outcome, coordinator: coordinator)
        return outcome
    }

    /// Puts `state` with every dial stale on the display now, outside the
    /// push policy's timing: before sleep and quit. Does nothing without a
    /// paired display. Cancelling the calling task stops waiting for an
    /// upload already running.
    @discardableResult
    func pushAllStale(_ state: DisplayState) async -> PushOutcome? {
        guard let coordinator, let device else { return nil }
        let config = device.displayConfig
        let rotation = PanelRotation(degrees: config?.rotation ?? 0) ?? .r0
        let size = rotation.logicalSize(
            nativeWidth: config?.pixelWidth ?? 400, nativeHeight: config?.pixelHeight ?? 300)
        let rendered = DashboardRenderer.render(state.markingAllStale(), width: size.width, height: size.height)
        return await coordinator.pushNow(PushFrame(rendered, updatedAt: state.now))
    }

    /// The menu's display line.
    func statusText(clock: ClockFormat) async -> String {
        guard let device else { return "No display paired" }
        guard let coordinator else { return "\(device.name): not reachable in this build" }
        let state = await coordinator.state
        let last = "\(device.name): " + (state.lastPushAt.map { "last push \(clock.time($0))" } ?? "not pushed yet")
        switch await coordinator.lastOutcome {
        case .failed(_, let error)?:
            return "\(last) · \(error.message)"
        default:
            return last
        }
    }

    /// When the policy skipped with a time to try again, asks it again then.
    private func scheduleRetry(after outcome: PushOutcome, coordinator: PushCoordinator) {
        guard case .skipped(let reason) = outcome, let retryAt = reason.retryAt else { return }
        retryTask?.cancel()
        let delay = max(1, retryAt.timeIntervalSinceNow)
        retryTask = Task {
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            await coordinator.evaluate()
        }
    }
}
