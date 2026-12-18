import Foundation
import os
import Testing
@testable import LimitsCore

/// StaleScreenTrigger with an injected notification center: sleep runs the
/// stale push and lets the system sleep only once it ends (or times out);
/// quit runs it directly; overlapping requests share one push.
@MainActor
@Suite("Push: all-stale screen before sleep and quit")
struct StaleScreenTriggerTests {
    /// Records pushes; each push waits until released (or finishes at once).
    @MainActor
    final class Pushes {
        var reasons: [StaleScreenTrigger.Reason] = []
        var finished = 0
        var hold = false
        private var waiting: [CheckedContinuation<Void, Never>] = []

        func push(_ reason: StaleScreenTrigger.Reason) async {
            reasons.append(reason)
            if hold { await withCheckedContinuation { waiting.append($0) } }
            finished += 1
        }

        func release() {
            let all = waiting
            waiting = []
            all.forEach { $0.resume() }
        }
    }

    /// Counts acknowledgements, from any thread.
    final class Acks: Sendable {
        private let count = OSAllocatedUnfairLock(initialState: 0)
        var value: Int { count.withLock { $0 } }
        func add() { count.withLock { $0 += 1 } }
    }

    /// Waits up to two seconds for `condition`.
    func eventually(_ condition: () -> Bool) async {
        for _ in 0..<200 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test("Will-sleep pushes the stale screen, then lets the Mac sleep")
    func sleepAcknowledgesAfterPush() async {
        let center = NotificationCenter()
        let pushes = Pushes()
        pushes.hold = true
        let trigger = StaleScreenTrigger(center: center, timeout: .seconds(5)) { await pushes.push($0) }
        trigger.start()
        let acks = Acks()

        center.post(name: StaleScreenTrigger.systemWillSleep, object: SleepAcknowledgement { acks.add() })
        await eventually { pushes.reasons == [.sleep] }
        #expect(pushes.reasons == [.sleep])
        // Sleep waits while the push runs.
        try? await Task.sleep(for: .milliseconds(50))
        #expect(acks.value == 0)

        pushes.release()
        await eventually { acks.value == 1 }
        #expect(acks.value == 1 && pushes.finished == 1)
        trigger.stop()
    }

    @Test("A push that hangs holds sleep back only until the timeout")
    func sleepTimeout() async {
        let center = NotificationCenter()
        let pushes = Pushes()
        pushes.hold = true
        let trigger = StaleScreenTrigger(center: center, timeout: .milliseconds(100)) { await pushes.push($0) }
        trigger.start()
        let acks = Acks()

        center.post(name: StaleScreenTrigger.systemWillSleep, object: SleepAcknowledgement { acks.add() })
        await eventually { acks.value == 1 }
        #expect(acks.value == 1)
        #expect(pushes.finished == 0)
        pushes.release()
        trigger.stop()
    }

    @Test("Without an acknowledgement (the NSWorkspace fallback) it still pushes")
    func sleepWithoutAcknowledgement() async {
        let center = NotificationCenter()
        let pushes = Pushes()
        let trigger = StaleScreenTrigger(center: center) { await pushes.push($0) }
        trigger.start()
        center.post(name: StaleScreenTrigger.systemWillSleep, object: nil)
        await eventually { pushes.finished == 1 }
        #expect(pushes.reasons == [.sleep])
        trigger.stop()
    }

    @Test("Quit runs the push and waits for it")
    func quit() async {
        let pushes = Pushes()
        let trigger = StaleScreenTrigger(center: NotificationCenter()) { await pushes.push($0) }
        #expect(await trigger.run(.quit))
        #expect(pushes.reasons == [.quit] && pushes.finished == 1)
    }

    @Test("Quit while the sleep push runs waits for that push instead of starting another")
    func overlapping() async {
        let center = NotificationCenter()
        let pushes = Pushes()
        pushes.hold = true
        let trigger = StaleScreenTrigger(center: center) { await pushes.push($0) }
        trigger.start()
        center.post(name: StaleScreenTrigger.systemWillSleep, object: nil)
        await eventually { pushes.reasons.count == 1 }
        let quit = Task { await trigger.run(.quit) }
        try? await Task.sleep(for: .milliseconds(50))
        pushes.release()
        #expect(await quit.value)
        #expect(pushes.reasons == [.sleep])
        trigger.stop()
    }

    @Test("Stopped, it ignores will-sleep")
    func stopped() async {
        let center = NotificationCenter()
        let pushes = Pushes()
        let trigger = StaleScreenTrigger(center: center) { await pushes.push($0) }
        trigger.start()
        trigger.stop()
        center.post(name: StaleScreenTrigger.systemWillSleep, object: nil)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(pushes.reasons.isEmpty)
    }

    @Test("An acknowledgement lets the system sleep once")
    func acknowledgeOnce() {
        let acks = Acks()
        let acknowledgement = SleepAcknowledgement { acks.add() }
        acknowledgement.acknowledge()
        acknowledgement.acknowledge()
        #expect(acks.value == 1)
    }
}
