import Foundation
import Testing
@testable import LimitsCore

/// PushCoordinator with an injected clock and sleep state: it follows the
/// policy, records what reached the display, never pushes while asleep and
/// runs one upload at a time.
@Suite("Push coordinator")
struct PushCoordinatorTests {
    static let t0 = Date(timeIntervalSince1970: 1_796_900_000)

    /// A clock and sleep flag the test moves by hand.
    final class World: @unchecked Sendable {
        private let lock = NSLock()
        private var _now = PushCoordinatorTests.t0
        private var _asleep = false
        var now: Date { lock.withLock { _now } }
        var asleep: Bool {
            get { lock.withLock { _asleep } }
            set { lock.withLock { _asleep = newValue } }
        }
        func advance(_ seconds: TimeInterval) { lock.withLock { _now += seconds } }
    }

    /// Records pushes and answers from a script; by default every push succeeds.
    actor StubUploader: PushUploading {
        enum Reply: Sendable { case success, failure(ODUploadError), hang }
        let success: ODUploadResult
        var replies: [Reply] = []
        private(set) var pushes: [(bitmap: MonoBitmap, refresh: ODRefreshMode)] = []
        private var hung: [CheckedContinuation<Void, Never>] = []

        init(success: ODUploadResult) { self.success = success }

        func script(_ replies: [Reply]) { self.replies = replies }
        var pushCount: Int { pushes.count }
        var refreshModes: [ODRefreshMode] { pushes.map(\.refresh) }
        var hungCount: Int { hung.count }

        /// Lets every hanging push finish successfully.
        func release() {
            let waiting = hung
            hung = []
            for continuation in waiting { continuation.resume() }
        }

        func push(
            _ bitmap: MonoBitmap, refresh: ODRefreshMode, allowCompression: Bool
        ) async throws(ODUploadError) -> ODUploadResult {
            pushes.append((bitmap, refresh))
            let reply = replies.isEmpty ? .success : replies.removeFirst()
            switch reply {
            case .success: return success
            case .failure(let error): throw error
            case .hang:
                await withCheckedContinuation { hung.append($0) }
                return success
            }
        }
    }

    /// A real upload result, from ODUploader against FakeTransport.
    static func realResult() async throws -> ODUploadResult {
        let transport = FakeTransport(configNotifications: try ODUploaderTests.configNotifications())
        let uploader = ODUploaderTests.uploader(transport)
        return try await uploader.push(MonoBitmap(width: 400, height: 300))
    }

    static func frame(_ hash: String, at date: Date) -> PushFrame {
        PushFrame(contentHash: hash, bitmap: MonoBitmap(width: 400, height: 300), updatedAt: date)
    }

    static func make(_ world: World) async throws -> (PushCoordinator, StubUploader) {
        let stub = StubUploader(success: try await realResult())
        let coordinator = PushCoordinator(
            uploader: stub, now: { world.now }, isAsleep: { world.asleep })
        return (coordinator, stub)
    }

    @Test("A day in the life: first frame, first collection, interval, lag, sleep and wake")
    func dayInTheLife() async throws {
        let world = World()
        let (coordinator, stub) = try await Self.make(world)

        // Launch: the stored snapshot renders and goes out.
        #expect(await coordinator.offer(Self.frame("stored", at: world.now)) == .pushed(.contentChanged))

        // The first collection, seconds later, goes out at once.
        world.advance(5)
        await coordinator.collectionFinished(success: true)
        #expect(await coordinator.offer(Self.frame("A", at: world.now)) == .pushed(.firstCollection))

        // A change one minute later waits for the 5 minutes.
        world.advance(60)
        await coordinator.collectionFinished(success: true)
        #expect(await coordinator.offer(Self.frame("B", at: world.now))
            == .skipped(.minimumInterval(until: Self.t0.addingTimeInterval(305))))

        // Asking again at retryAt pushes the latest frame.
        world.advance(240)
        #expect(await coordinator.evaluate() == .pushed(.contentChanged))
        #expect(await coordinator.state.lastPushedHash == "B")

        // Unchanged content waits until the shown "Updated" time (that of
        // frame B, drawn at +65 s) is more than 30 minutes behind.
        #expect(await coordinator.state.shownUpdatedAt == Self.t0.addingTimeInterval(65))
        world.advance(65 + 1800 - 305)
        #expect(await coordinator.offer(Self.frame("B", at: world.now)) == .skipped(.unchanged))
        world.advance(1)
        #expect(await coordinator.offer(Self.frame("B", at: world.now)) == .pushed(.updatedLag))

        // Asleep: nothing is decided, whatever changes.
        world.asleep = true
        world.advance(3 * 3600)
        #expect(await coordinator.offer(Self.frame("C", at: world.now)) == .skipped(.asleep))
        #expect(await coordinator.evaluate() == .skipped(.asleep))

        // Wake: pushed at once.
        world.asleep = false
        await coordinator.systemDidWake()
        #expect(await coordinator.offer(Self.frame("C", at: world.now)) == .pushed(.wake))

        #expect(await stub.pushCount == 5)
        #expect(await stub.refreshModes.allSatisfy { $0 == .full })
        #expect(await coordinator.lastOutcome == .pushed(.wake))
    }

    @Test("Never pushes while asleep, even with every trigger pending")
    func neverWhileAsleep() async throws {
        let world = World()
        let (coordinator, stub) = try await Self.make(world)
        world.asleep = true
        await coordinator.systemDidWake()
        await coordinator.collectionFinished(success: true)
        for step in 0..<12 {
            world.advance(600)
            #expect(await coordinator.offer(Self.frame("hash-\(step)", at: world.now)) == .skipped(.asleep))
        }
        #expect(await stub.pushCount == 0)
        #expect(await coordinator.state.lastPushAt == nil)
    }

    @Test("A failure keeps the triggers and waits 5 minutes before retrying")
    func failureRetry() async throws {
        let world = World()
        let (coordinator, stub) = try await Self.make(world)
        await stub.script([.failure(.connectFailed("out of range"))])
        await coordinator.systemDidWake()

        #expect(await coordinator.offer(Self.frame("A", at: world.now))
            == .failed(.wake, .connectFailed("out of range")))
        #expect(await coordinator.state.wakePending)
        #expect(await coordinator.state.lastPushedHash == nil)

        world.advance(120)
        #expect(await coordinator.evaluate() == .skipped(.retryWait(until: Self.t0.addingTimeInterval(300))))
        world.advance(180)
        #expect(await coordinator.evaluate() == .pushed(.wake))
        #expect(await stub.pushCount == 2)
    }

    @Test("A security refusal stops pushing until the block is cleared")
    func securityRefusalBlocks() async throws {
        let world = World()
        let (coordinator, stub) = try await Self.make(world)
        let refusal = ODUploadError.refused(.claimed, during: .start)
        #expect(refusal.isSecurityRefusal)
        await stub.script([.failure(refusal)])

        #expect(await coordinator.offer(Self.frame("A", at: world.now)) == .failed(.contentChanged, refusal))
        world.advance(3600)
        #expect(await coordinator.offer(Self.frame("B", at: world.now)) == .skipped(.blocked))

        await coordinator.clearBlock()
        #expect(await coordinator.evaluate() == .pushed(.contentChanged))
        #expect(await stub.pushCount == 2)
    }

    @Test("One upload at a time: a frame offered mid-upload is kept, not sent")
    func oneAtATime() async throws {
        let world = World()
        let (coordinator, stub) = try await Self.make(world)
        await stub.script([.hang])

        let first = Task { await coordinator.offer(Self.frame("A", at: world.now)) }
        while await stub.hungCount == 0 { await Task.yield() }
        #expect(await coordinator.isUploading)

        world.advance(400)
        #expect(await coordinator.offer(Self.frame("B", at: world.now)) == .busy)
        #expect(await coordinator.latestFrame?.contentHash == "B")
        #expect(await stub.pushCount == 1)

        await stub.release()
        #expect(await first.value == .pushed(.contentChanged))
        #expect(await coordinator.state.lastPushedHash == "A")

        // The kept frame goes out once the interval since the first push allows.
        #expect(await coordinator.evaluate() == .pushed(.contentChanged))
        #expect(await coordinator.state.lastPushedHash == "B")
    }

    @Test("Evaluating a stale frame again and again pushes it once, not on every call (review F1)")
    func staleFrameLagPushesOnce() async throws {
        let world = World()
        let (coordinator, stub) = try await Self.make(world)
        #expect(await coordinator.offer(Self.frame("A", at: world.now)) == .pushed(.contentChanged))

        // Collections keep failing, so no newer frame is offered; the app keeps asking.
        world.advance(31 * 60)
        for _ in 0..<3 {
            #expect(await coordinator.evaluate() == .skipped(.unchanged))
        }
        #expect(await stub.pushCount == 1)

        // A fresh render of the same content ends the lag, once.
        #expect(await coordinator.offer(Self.frame("A", at: world.now)) == .pushed(.updatedLag))
        #expect(await coordinator.evaluate() == .skipped(.unchanged))
        #expect(await stub.pushCount == 2)
    }

    @Test("A first collection the display already shows does not let a later change skip the interval (review F2)")
    func spentFirstCollectionWaits() async throws {
        let world = World()
        let (coordinator, stub) = try await Self.make(world)
        #expect(await coordinator.offer(Self.frame("A", at: world.now)) == .pushed(.contentChanged))

        await coordinator.collectionFinished(success: true)
        world.advance(60)
        #expect(await coordinator.offer(Self.frame("A", at: world.now)) == .skipped(.unchanged))
        #expect(await !coordinator.state.firstCollectionPending)

        world.advance(60)
        #expect(await coordinator.offer(Self.frame("B", at: world.now))
            == .skipped(.minimumInterval(until: Self.t0.addingTimeInterval(300))))
        #expect(await stub.pushCount == 1)
    }

    @Test("A wake during an upload stays pending after the upload succeeds (review F3)")
    func wakeDuringUploadStaysPending() async throws {
        let world = World()
        let (coordinator, stub) = try await Self.make(world)
        await stub.script([.hang])

        let first = Task { await coordinator.offer(Self.frame("A", at: world.now)) }
        while await stub.hungCount == 0 { await Task.yield() }
        await coordinator.systemDidWake()
        await stub.release()
        #expect(await first.value == .pushed(.contentChanged))
        #expect(await coordinator.state.wakePending)

        world.advance(60)
        #expect(await coordinator.offer(Self.frame("A", at: world.now)) == .pushed(.wake))
        #expect(await !coordinator.state.wakePending)
        #expect(await stub.pushCount == 2)
    }

    @Test("Evaluating with no frame does nothing")
    func noFrame() async throws {
        let world = World()
        let (coordinator, stub) = try await Self.make(world)
        #expect(await coordinator.evaluate() == .noFrame)
        #expect(await stub.pushCount == 0)
    }

    @Test("Works end to end with ODUploader over FakeTransport, as a full refresh")
    func realUploader() async throws {
        let world = World()
        let transport = FakeTransport(configNotifications: try ODUploaderTests.configNotifications())
        let coordinator = PushCoordinator(
            uploader: ODUploaderTests.uploader(transport), now: { world.now }, isAsleep: { world.asleep })
        let rendered = DashboardRenderer.render(
            DisplayState(providers: [DisplayState.Provider(id: "claude", name: "Claude", snapshot: nil)], now: world.now),
            width: 400, height: 300)

        #expect(await coordinator.offer(PushFrame(rendered, updatedAt: world.now)) == .pushed(.contentChanged))
        let writes = await transport.writes
        #expect(writes.last == ODCommand.directWriteEnd(.full).encoded)
        #expect(await coordinator.state.lastPushedHash == rendered.contentHash)
    }

    // MARK: - The all-stale screen before sleep and quit

    @Test("pushNow sends the stale screen at once, even asleep, inside the interval or after a failure")
    func pushNowIgnoresTiming() async throws {
        let world = World()
        let (coordinator, stub) = try await Self.make(world)
        #expect(await coordinator.offer(Self.frame("A", at: world.now)) == .pushed(.contentChanged))
        world.advance(60)
        world.asleep = true
        #expect(await coordinator.pushNow(Self.frame("stale", at: world.now)) == .pushed(.departure))
        #expect(await stub.pushCount == 2)
        #expect(await coordinator.state.lastPushedHash == "stale")
        // It does not replace the latest real frame.
        #expect(await coordinator.latestFrame?.contentHash == "A")
        // Already on the display: not pushed again (sleep, then quit).
        #expect(await coordinator.pushNow(Self.frame("stale", at: world.now)) == .skipped(.unchanged))
        #expect(await stub.pushCount == 2)
    }

    @Test("After the stale screen, wake brings the real numbers back")
    func wakeAfterStale() async throws {
        let world = World()
        let (coordinator, stub) = try await Self.make(world)
        #expect(await coordinator.offer(Self.frame("A", at: world.now)) == .pushed(.contentChanged))
        world.asleep = true
        #expect(await coordinator.pushNow(Self.frame("stale", at: world.now)) == .pushed(.departure))
        world.advance(60) // woke a minute later, inside the minimum interval
        world.asleep = false
        await coordinator.systemDidWake()
        #expect(await coordinator.evaluate() == .pushed(.wake))
        #expect(await coordinator.state.lastPushedHash == "A")
        #expect(await stub.pushCount == 3)
    }

    @Test("pushNow waits for an upload already running, and keeps pending triggers")
    func pushNowWaits() async throws {
        let world = World()
        let (coordinator, stub) = try await Self.make(world)
        await coordinator.collectionFinished(success: true)
        await stub.script([.hang])
        let first = Task { await coordinator.offer(Self.frame("A", at: world.now)) }
        while await stub.hungCount == 0 { await Task.yield() }
        await coordinator.systemDidWake() // recorded while the upload runs
        let stale = Task { await coordinator.pushNow(Self.frame("stale", at: world.now)) }
        try await Task.sleep(for: .milliseconds(150))
        #expect(await stub.pushCount == 1)
        await stub.release()
        #expect(await first.value == .pushed(.firstCollection))
        #expect(await stale.value == .pushed(.departure))
        #expect(await stub.pushCount == 2)
        // The wake that came in while uploading is still due: the stale screen did not spend it.
        #expect(await coordinator.state.wakePending)
    }

    @Test("pushNow respects a security block")
    func pushNowBlocked() async throws {
        let world = World()
        let (coordinator, stub) = try await Self.make(world)
        await stub.script([.failure(.refused(.claimed, during: .start))])
        _ = await coordinator.offer(Self.frame("A", at: world.now))
        #expect(await coordinator.state.blocked)
        #expect(await coordinator.pushNow(Self.frame("stale", at: world.now)) == .skipped(.blocked))
        #expect(await stub.pushCount == 1)
    }

    @Test("The all-stale render differs from the normal one, so it is never skipped as unchanged")
    func allStaleHash() {
        let state = DashboardFixtures.states["fresh"]!
        let normal = DashboardRenderer.render(state, width: 400, height: 300)
        let stale = DashboardRenderer.render(state.markingAllStale(), width: 400, height: 300)
        #expect(normal.contentHash != stale.contentHash)
        #expect(normal.bitmap != stale.bitmap)
    }
}
