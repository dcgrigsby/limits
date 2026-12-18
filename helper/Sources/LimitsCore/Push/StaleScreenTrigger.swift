import Foundation
import os

/// Lets the system go to sleep: called once, when the stale screen is on the
/// display or the wait for it ran out. The app's power monitor wraps
/// `IOAllowPowerChange` in one.
public final class SleepAcknowledgement: Sendable {
    private let allow: @Sendable () -> Void
    private let done = OSAllocatedUnfairLock(initialState: false)

    public init(_ allow: @escaping @Sendable () -> Void) {
        self.allow = allow
    }

    /// Allows the sleep. Only the first call does anything.
    public func acknowledge() {
        let first = done.withLock { done -> Bool in
            defer { done = true }
            return !done
        }
        if first { allow() }
    }
}

/// Puts the all-stale screen on the display when Limits is about to stop
/// updating it: before the Mac sleeps and when Limits quits. On wake, the
/// normal wake push brings the real numbers back.
///
/// Sleep arrives as `systemWillSleep` on the injected notification center.
/// The app's power monitor posts it from IOKit's "system will sleep" message
/// with a `SleepAcknowledgement` as the object, and the system waits for that
/// acknowledgement (macOS allows up to 30 seconds). The trigger acknowledges
/// as soon as the push ends, or after `timeout` at most. Quitting calls
/// `run(.quit)` directly and waits for it the same way.
@MainActor
public final class StaleScreenTrigger {
    public enum Reason: String, Sendable {
        case sleep
        case quit
    }

    /// Posted when the Mac is about to sleep. `object` may be a `SleepAcknowledgement`.
    public nonisolated static let systemWillSleep = Notification.Name("LimitsSystemWillSleep")

    /// The longest Limits holds up sleep or quitting for the push.
    public nonisolated static let defaultTimeout: Duration = .seconds(20)

    public typealias Push = @MainActor (Reason) async -> Void

    private let center: NotificationCenter
    private let timeout: Duration
    private let push: Push
    private var observer: NSObjectProtocol?
    private var running: Task<Void, Never>?

    public init(center: NotificationCenter = .default, timeout: Duration = defaultTimeout, push: @escaping Push) {
        self.center = center
        self.timeout = timeout
        self.push = push
    }

    /// Starts listening for `systemWillSleep`.
    public func start() {
        guard observer == nil else { return }
        observer = center.addObserver(forName: Self.systemWillSleep, object: nil, queue: .main) { [weak self] note in
            let acknowledgement = note.object as? SleepAcknowledgement
            MainActor.assumeIsolated {
                guard let self else {
                    acknowledgement?.acknowledge()
                    return
                }
                Task { @MainActor in
                    _ = await self.run(.sleep)
                    acknowledgement?.acknowledge()
                }
            }
        }
    }

    public func stop() {
        if let observer { center.removeObserver(observer) }
        observer = nil
    }

    /// Runs the push for `reason` and waits for it, at most `timeout`.
    /// Returns `true` when the push ended in time. While one push runs, a
    /// second call waits for that one instead of starting another. A push
    /// that runs out of time is cancelled.
    @discardableResult
    public func run(_ reason: Reason) async -> Bool {
        let task: Task<Void, Never>
        if let running {
            task = running
        } else {
            let push = self.push
            task = Task { @MainActor in await push(reason) }
            running = task
        }
        let timeout = self.timeout
        let finished = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            let once = Once(continuation)
            Task {
                await task.value
                once.resume(true)
            }
            Task {
                try? await Task.sleep(for: timeout)
                once.resume(false)
            }
        }
        if !finished { task.cancel() }
        if running == task { running = nil }
        return finished
    }

    /// Resumes a continuation once, from whichever side gets there first.
    private final class Once: Sendable {
        private let continuation: OSAllocatedUnfairLock<CheckedContinuation<Bool, Never>?>

        init(_ continuation: CheckedContinuation<Bool, Never>) {
            self.continuation = OSAllocatedUnfairLock(initialState: continuation)
        }

        func resume(_ value: Bool) {
            let pending = continuation.withLock { pending -> CheckedContinuation<Bool, Never>? in
                defer { pending = nil }
                return pending
            }
            pending?.resume(returning: value)
        }
    }
}
