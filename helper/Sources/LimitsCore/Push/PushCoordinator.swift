import Foundation

/// A rendered frame offered to the display.
public struct PushFrame: Sendable, Hashable {
    /// `RenderedDashboard.contentHash`: what the dashboard shows, without the clock.
    public var contentHash: String
    /// The image at the logical size; the uploader applies the panel's rotation.
    public var bitmap: MonoBitmap
    /// When the frame was drawn (`DisplayState.now`). The screen shows no
    /// time; the policy's 30-minute refresh rule still counts from it.
    public var updatedAt: Date

    public init(contentHash: String, bitmap: MonoBitmap, updatedAt: Date) {
        self.contentHash = contentHash
        self.bitmap = bitmap
        self.updatedAt = updatedAt
    }

    /// A frame from a render of the state drawn at `updatedAt`.
    public init(_ rendered: RenderedDashboard, updatedAt: Date) {
        self.init(contentHash: rendered.contentHash, bitmap: rendered.bitmap, updatedAt: updatedAt)
    }
}

/// Sends one frame to the display. `ODUploader` is the real one; tests stub it.
public protocol PushUploading: Sendable {
    func push(
        _ bitmap: MonoBitmap,
        refresh: ODRefreshMode,
        allowCompression: Bool
    ) async throws(ODUploadError) -> ODUploadResult
}

extension ODUploader: PushUploading {}

/// What one `offer` or `evaluate` call did.
public enum PushOutcome: Sendable, Equatable {
    /// The frame went to the display.
    case pushed(PushTrigger)
    /// The policy said not to push.
    case skipped(PushSkipReason)
    /// An upload is already running. The frame is kept as the latest; offer
    /// or evaluate again later.
    case busy
    /// There is no frame to evaluate yet.
    case noFrame
    /// The upload failed. The triggers stay pending and the next attempt
    /// waits out the minimum interval.
    case failed(PushTrigger, ODUploadError)
}

/// Runs `PushPolicy` against the latest frame and uploads one frame at a
/// time.
///
/// The app tells it about wake (`systemDidWake`) and collections
/// (`collectionFinished`), and offers a freshly rendered frame after each
/// collection and right after wake. It never pushes while `isAsleep()` is
/// true. It sets no timers: when it skips with a `retryAt`, the caller may
/// call `evaluate()` then; otherwise the next collection asks again.
public actor PushCoordinator {
    public typealias Clock = @Sendable () -> Date
    public typealias SleepState = @Sendable () -> Bool

    public let policy: PushPolicy
    private let uploader: any PushUploading
    private let now: Clock
    private let isAsleep: SleepState
    private let allowCompression: Bool

    /// What the policy knows about the display.
    public private(set) var state = PushState()
    /// The most recent frame offered.
    public private(set) var latestFrame: PushFrame?
    /// The last outcome, for the menu bar.
    public private(set) var lastOutcome: PushOutcome?
    /// Whether an upload is running.
    public private(set) var isUploading = false

    /// - Parameters:
    ///   - now: The clock. Tests inject a fake one.
    ///   - isAsleep: Whether the Mac is asleep right now. Tests inject it;
    ///     the app answers from `NSWorkspace` sleep and wake notifications.
    public init(
        uploader: any PushUploading,
        policy: PushPolicy = .standard,
        allowCompression: Bool = true,
        now: @escaping Clock = { Date() },
        isAsleep: @escaping SleepState
    ) {
        self.uploader = uploader
        self.policy = policy
        self.allowCompression = allowCompression
        self.now = now
        self.isAsleep = isAsleep
    }

    /// The Mac woke. The next frame is pushed without waiting for the minimum interval.
    public func systemDidWake() {
        state.recordWake()
    }

    /// A collection finished. The first success since launch is a trigger.
    public func collectionFinished(success: Bool) {
        state.recordCollection(success: success)
    }

    /// The user dealt with a security refusal: pushing may resume.
    public func clearBlock() {
        state.clearBlock()
    }

    /// A different display was paired: the next frame counts as changed.
    public func forgetDisplay() {
        state.forgetDisplay()
    }

    /// Records a frame that was uploaded outside the coordinator, such as the
    /// first push while pairing, so the policy does not push it again at once.
    /// The frame was drawn from collected data, so the next collection is
    /// not a first-collection trigger either.
    public func adoptPush(_ frame: PushFrame, at pushedAt: Date) {
        latestFrame = frame
        state.hasCollected = true
        state.recordPush(hash: frame.contentHash, updatedAt: frame.updatedAt, decidedAt: pushedAt)
        lastOutcome = .pushed(.contentChanged)
    }

    /// Keeps `frame` as the latest and pushes it if the policy says so.
    @discardableResult
    public func offer(_ frame: PushFrame) async -> PushOutcome {
        latestFrame = frame
        return await evaluate()
    }

    /// Asks the policy again about the latest frame.
    @discardableResult
    public func evaluate() async -> PushOutcome {
        let outcome = await run()
        lastOutcome = outcome
        return outcome
    }

    private func run() async -> PushOutcome {
        guard !isUploading else { return .busy }
        guard let frame = latestFrame else { return .noFrame }

        let decidedAt = now()
        let decision = policy.decide(
            contentHash: frame.contentHash, updatedAt: frame.updatedAt, now: decidedAt,
            isAsleep: isAsleep(), state: state)
        let trigger: PushTrigger
        let refresh: ODRefreshMode
        switch decision {
        case .skip(let reason):
            if reason == .unchanged { state.recordUnchanged() }
            return .skipped(reason)
        case .push(let pushTrigger, let pushRefresh):
            trigger = pushTrigger
            refresh = pushRefresh
        }

        return await upload(frame, trigger: trigger, refresh: refresh, decidedAt: decidedAt)
    }

    /// Pushes `frame` now, outside the policy's timing rules: the all-stale
    /// screen, when the Mac is about to sleep or Limits is quitting. It
    /// ignores the minimum interval, the retry wait and the sleep flag, waits
    /// for an upload already running (until the calling task is cancelled),
    /// and skips only when pushing is blocked or the display already shows
    /// this content. The frame does not replace `latestFrame`, so the next
    /// `evaluate` after wake offers the real numbers again.
    @discardableResult
    public func pushNow(_ frame: PushFrame) async -> PushOutcome {
        while isUploading {
            guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return .busy }
        }
        if state.blocked { return record(.skipped(.blocked)) }
        if state.lastPushedHash == frame.contentHash { return record(.skipped(.unchanged)) }
        // The stale screen is not the real numbers: wake and first-collection
        // triggers stay pending.
        let nothing = PushState.Pending(wakeCount: state.wakeCount, wake: false, firstCollection: false)
        return record(await upload(frame, trigger: .departure, refresh: policy.refresh, decidedAt: now(),
                                   covering: nothing))
    }

    private func record(_ outcome: PushOutcome) -> PushOutcome {
        lastOutcome = outcome
        return outcome
    }

    /// Uploads one frame and records the result.
    private func upload(
        _ frame: PushFrame, trigger: PushTrigger, refresh: ODRefreshMode, decidedAt: Date,
        covering: PushState.Pending? = nil
    ) async -> PushOutcome {
        // A wake or first collection recorded while the upload runs stays pending.
        let covering = covering ?? state.pending
        // One upload at a time: other calls see `.busy` until this one ends.
        isUploading = true
        defer { isUploading = false }
        do {
            _ = try await uploader.push(frame.bitmap, refresh: refresh, allowCompression: allowCompression)
            state.recordPush(
                hash: frame.contentHash, updatedAt: frame.updatedAt, decidedAt: decidedAt, covering: covering)
            return .pushed(trigger)
        } catch {
            state.recordFailure(decidedAt: decidedAt, securityRefusal: error.isSecurityRefusal)
            return .failed(trigger, error)
        }
    }
}
