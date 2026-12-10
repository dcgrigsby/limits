import Foundation
import Testing
@testable import LimitsCore

/// ODUploader against FakeTransport: the normal path (byte for byte against
/// the golden transcripts), the busy retry, every refusal code, every
/// timeout and a disconnect mid-transfer.
@Suite("Uploader")
struct ODUploaderTests {
    // MARK: Helpers

    typealias Fixtures = OpenDisplayTests

    static func configNotifications(_ device: String = "crowpanel-42") throws -> [Data] {
        try #require(Fixtures.json("config/\(device).json")["notifications_hex"] as? [String]).map(Fixtures.data(hex:))
    }

    static func frame() throws -> Data { try Fixtures.fixture("frames/testcard-400x300-r0.bin") }

    /// Records the uploader's sleeps (busy retry, connect backoff) and returns at once.
    actor SleepLog {
        private(set) var durations: [Duration] = []
        func record(_ duration: Duration) { durations.append(duration) }
    }

    /// Short timeouts, so the timeout tests run in well under a second.
    static let quick: ODUploadTiming = {
        var timing = ODUploadTiming()
        timing.readIdent = .milliseconds(80)
        timing.configRead = .milliseconds(80)
        timing.start = .milliseconds(80)
        timing.chunk = .milliseconds(80)
        timing.end = .milliseconds(80)
        timing.refresh = .milliseconds(80)
        return timing
    }()

    static func uploader(
        _ transport: FakeTransport,
        cache: ODConfigCache = ODConfigCache(),
        timing: ODUploadTiming = .standard,
        readIdent: Bool = false,
        sleeps: SleepLog = SleepLog()
    ) -> ODUploader {
        ODUploader(
            transport: transport, deviceID: "fake", configCache: cache, timing: timing,
            readIdent: readIdent, sleep: { await sleeps.record($0) })
    }

    /// Sends the 400×300 test card uncompressed.
    static func sendCard(_ uploader: ODUploader) async throws(ODUploadError) -> ODUploadResult {
        let frame = try! frame()
        return try await uploader.send { _, chunkSize in
            try ODFrameEncoder.uncompressedUpload(frame: frame, chunkSize: chunkSize)
        }
    }

    static func expectFailure(
        _ expected: ODUploadError,
        _ body: () async throws -> ODUploadResult,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async {
        do {
            _ = try await body()
            Issue.record("expected \(expected), but the upload succeeded", sourceLocation: sourceLocation)
        } catch {
            #expect(error as? ODUploadError == expected, sourceLocation: sourceLocation)
        }
    }

    static let chunkCount = 66 // 15000 bytes in 230-byte chunks

    // MARK: Normal path

    @Test("The normal path matches the uncompressed transcript, one command at a time")
    func normalPathUncompressed() async throws {
        let transport = FakeTransport(configNotifications: try Self.configNotifications())
        let result = try await Self.sendCard(Self.uploader(transport))

        let transcript = try Fixtures.transcript("uploads/testcard-400x300-uncompressed.txt")
        let expected = transcript.map { ($0.write ? "> " : "< ") + Fixtures.hex($0.bytes) }
        let log = await transport.log
        // connect, the config read, then exactly the transcript, then disconnect.
        let configLines = try Self.configNotifications().map { "< " + Fixtures.hex($0) }
        #expect(log == ["connect", "> 0040"] + configLines + expected + ["disconnect"])
        #expect(await transport.writesInFlightTogether == 0)
        #expect(await transport.connectCount == 1)
        #expect(await transport.disconnectCount == 1)
        #expect(!result.configFromCache)
        #expect(result.config.display.pixelWidth == 400)
        #expect(result.busyRetries == 0)
        #expect(!result.autoEnded)
        #expect(result.ident == nil)
    }

    @Test("A compressed upload matches the zlib transcript")
    func normalPathCompressed() async throws {
        let transport = FakeTransport(configNotifications: try Self.configNotifications())
        let stream = try Fixtures.fixture("uploads/testcard-400x300.zlib")
        _ = try await Self.uploader(transport).send { _, chunkSize in
            try ODFrameEncoder.compressedUpload(stream: stream, uncompressedSize: 15000, chunkSize: chunkSize)
        }
        let transcript = try Fixtures.transcript("uploads/testcard-400x300-zlib9.txt")
        #expect(Array(await transport.writes.dropFirst()) == transcript.filter(\.write).map(\.bytes))
        #expect(await transport.writesInFlightTogether == 0)
    }

    @Test("push renders the bitmap for the display's config")
    func pushBitmap() async throws {
        let transport = FakeTransport(configNotifications: try Self.configNotifications())
        let card = try MonoBitmap(pbm: Fixtures.fixture("images/testcard-400x300.pbm"))
        let result = try await Self.uploader(transport).push(card, allowCompression: false)
        #expect(result.upload.writes == (try Fixtures.transcript("uploads/testcard-400x300-uncompressed.txt").filter(\.write).map(\.bytes)))
    }

    @Test("The config is read once per device and then cached")
    func configCached() async throws {
        let transport = FakeTransport(configNotifications: try Self.configNotifications())
        let cache = ODConfigCache()
        let uploader = Self.uploader(transport, cache: cache)
        _ = try await Self.sendCard(uploader)
        let second = try await Self.sendCard(uploader)
        #expect(second.configFromCache)
        #expect(await transport.writes.filter { $0 == Data([0x00, 0x40]) }.count == 1)
        #expect(await transport.writesOfLastConnection.first == Data([0x00, 0x70]))
    }

    @Test("A smaller transport chunk limit is used for DATA")
    func transportChunkLimit() async throws {
        let transport = FakeTransport(configNotifications: try Self.configNotifications())
        await transport.setChunkLimit(100)
        let result = try await Self.sendCard(Self.uploader(transport))
        #expect(result.upload.chunks.count == 150)
    }

    @Test("READ_IDENT is sent first when asked for, and its answer kept")
    func readIdent() async throws {
        let transport = FakeTransport(configNotifications: try Self.configNotifications())
        let result = try await Self.sendCard(Self.uploader(transport, readIdent: true))
        #expect(Array(await transport.writes.prefix(2)) == [Data([0x00, 0x46]), Data([0x00, 0x40])])
        #expect(result.ident == Data([0x01, 0x02]))
    }

    @Test("A silent or refused READ_IDENT does not stop the upload", arguments: [
        FakeTransport.Step.silence, .reply([Data([0xFF, 0x46])]),
    ])
    func readIdentOptional(step: FakeTransport.Step) async throws {
        let transport = FakeTransport(configNotifications: try Self.configNotifications()) { command, _ in
            command == .readIdent ? step : nil
        }
        let result = try await Self.sendCard(Self.uploader(transport, timing: Self.quick, readIdent: true))
        #expect(result.ident == nil)
        #expect(await transport.log.contains("< 0073"))
    }

    @Test("Old firmware's auto-END after the last DATA: no END is sent")
    func autoEnd() async throws {
        let transport = FakeTransport(configNotifications: try Self.configNotifications()) { command, occurrence in
            if case .directWriteData = command, occurrence == Self.chunkCount - 1 {
                return .reply([Data([0x00, 0x72]), Data([0x00, 0x73])])
            }
            return nil
        }
        let result = try await Self.sendCard(Self.uploader(transport))
        #expect(result.autoEnded)
        #expect(!(await transport.writes.contains(Data([0x00, 0x72, 0x00]))))
    }

    @Test("A refresh result without an END ACK is accepted")
    func refreshWithoutEndAck() async throws {
        let transport = FakeTransport(configNotifications: try Self.configNotifications()) { command, _ in
            if case .directWriteEnd = command { return .reply([Data([0x00, 0x73])]) }
            return nil
        }
        _ = try await Self.sendCard(Self.uploader(transport))
    }

    @Test("A repeated ACK is not taken as the answer to the next command")
    func repeatedAck() async throws {
        let transport = FakeTransport(configNotifications: try Self.configNotifications()) { command, occurrence in
            if case .directWriteData = command, occurrence == 3 {
                return .reply([Data([0x00, 0x71]), Data([0x00, 0x71])])
            }
            return nil
        }
        let result = try await Self.sendCard(Self.uploader(transport))
        #expect(await transport.writes.count == 1 + 1 + Self.chunkCount + 1)
        #expect(result.upload.chunks.count == Self.chunkCount)
    }

    // MARK: Busy

    @Test("Panel busy: START is retried once after 5 s")
    func busyRetry() async throws {
        let transport = FakeTransport(configNotifications: try Self.configNotifications()) { command, occurrence in
            if case .directWriteStart = command, occurrence == 0 { return .reply([Data([0xFF, 0x70, 0x09, 0x00])]) }
            return nil
        }
        let sleeps = SleepLog()
        let result = try await Self.sendCard(Self.uploader(transport, sleeps: sleeps))
        #expect(result.busyRetries == 1)
        #expect(await sleeps.durations == [.seconds(5)])
        #expect(await transport.writes.filter { $0 == Data([0x00, 0x70]) }.count == 2)
        #expect(await transport.log.contains("< 0073"))
        #expect(await transport.writesInFlightTogether == 0)
    }

    @Test("Panel busy twice: the upload fails after one retry")
    func busyTwice() async throws {
        let transport = FakeTransport(configNotifications: try Self.configNotifications()) { command, _ in
            if case .directWriteStart = command { return .reply([Data([0xFF, 0x70, 0x09, 0x00])]) }
            return nil
        }
        let sleeps = SleepLog()
        await Self.expectFailure(.refused(.panelBusy, during: .start)) {
            try await Self.sendCard(Self.uploader(transport, sleeps: sleeps))
        }
        #expect(await sleeps.durations == [.seconds(5)])
        #expect(await transport.writes.filter { $0 == Data([0x00, 0x70]) }.count == 2)
        #expect(await transport.disconnectCount == 1)
    }

    // MARK: Error codes

    struct RefusalCase: Sendable, CustomTestStringConvertible {
        let name: String
        /// Which command gets the refusal.
        let opcode: ODOpcode
        let reply: String
        let expected: ODUploadError
        var testDescription: String { name }
    }

    static let refusals: [RefusalCase] = [
        .init(name: "no config", opcode: .configRead, reply: "ff400000", expected: .noConfig),
        .init(name: "config total 0", opcode: .configRead, reply: "0040000000000000", expected: .noConfig),
        .init(name: "config claim mode", opcode: .configRead, reply: "ff40fd", expected: .refused(.claimMode, during: .configRead)),
        .init(name: "config claimed (3.x)", opcode: .configRead, reply: "0040fe", expected: .refused(.claimed, during: .configRead)),
        .init(name: "config claimed (pre-3.x)", opcode: .configRead, reply: "fe40", expected: .refused(.claimed, during: .configRead)),
        .init(name: "config refused", opcode: .configRead, reply: "ff40", expected: .refused(.refused, during: .configRead)),
        .init(name: "needs config update", opcode: .directWriteStart, reply: "ff700800", expected: .refused(.needsConfigUpdate, during: .start)),
        .init(name: "START refused", opcode: .directWriteStart, reply: "ff70", expected: .refused(.refused, during: .start)),
        .init(name: "START claim mode", opcode: .directWriteStart, reply: "ff70fd", expected: .refused(.claimMode, during: .start)),
        .init(name: "START claimed (3.x)", opcode: .directWriteStart, reply: "0070fe", expected: .refused(.claimed, during: .start)),
        .init(name: "START claimed (pre-3.x)", opcode: .directWriteStart, reply: "fe70", expected: .refused(.claimed, during: .start)),
        .init(name: "START other error", opcode: .directWriteStart, reply: "ff7005", expected: .refused(.other(code: 5, data: Data([5])), during: .start)),
        .init(name: "START frame too long", opcode: .directWriteStart, reply: "ff70fe", expected: .refused(.frameTooLong, during: .start)),
        .init(name: "DATA frame too long", opcode: .directWriteData, reply: "ff71fe", expected: .refused(.frameTooLong, during: .data(index: 0, count: chunkCount))),
        .init(name: "DATA other error", opcode: .directWriteData, reply: "ff7103", expected: .refused(.other(code: 3, data: Data([3])), during: .data(index: 0, count: chunkCount))),
        .init(name: "DATA claimed", opcode: .directWriteData, reply: "0071fe", expected: .refused(.claimed, during: .data(index: 0, count: chunkCount))),
        .init(name: "END refused", opcode: .directWriteEnd, reply: "ff72", expected: .refused(.refused, during: .end)),
        .init(name: "END other error", opcode: .directWriteEnd, reply: "ff7207", expected: .refused(.other(code: 7, data: Data([7])), during: .end)),
        .init(name: "refresh timed out (0x74)", opcode: .directWriteEnd, reply: "0072,0074", expected: .refreshTimedOut),
        .init(name: "unknown status byte", opcode: .directWriteStart, reply: "0570", expected: .unexpectedReply(Data([0x05, 0x70]), during: .start)),
        .init(name: "early auto-END", opcode: .directWriteStart, reply: "0072", expected: .unexpectedReply(Data([0x00, 0x72]), during: .start)),
    ]

    @Test("Every refusal code stops the upload with its error", arguments: refusals)
    func refusal(_ refusal: RefusalCase) async throws {
        let replies = refusal.reply.split(separator: ",").map { Fixtures.data(hex: String($0)) }
        let transport = FakeTransport(configNotifications: try Self.configNotifications()) { command, _ in
            command.opcode == refusal.opcode ? .reply(replies) : nil
        }
        let sleeps = SleepLog()
        await Self.expectFailure(refusal.expected) {
            try await Self.sendCard(Self.uploader(transport, timing: Self.quick, sleeps: sleeps))
        }
        // Nothing is written after the refusal, nothing is retried, and the link is closed.
        let lastWrite = try #require(await transport.writes.last)
        #expect(try ODCommand(decoding: lastWrite).opcode == refusal.opcode)
        #expect(await sleeps.durations.isEmpty)
        #expect(await transport.disconnectCount == 1)
        #expect(await transport.log.last == "disconnect")
    }

    @Test("Claim mode and claimed are security refusals; others are not")
    func securityRefusals() {
        #expect(ODUploadError.refused(.claimMode, during: .start).isSecurityRefusal)
        #expect(ODUploadError.refused(.claimed, during: .configRead).isSecurityRefusal)
        #expect(!ODUploadError.refused(.panelBusy, during: .start).isSecurityRefusal)
        #expect(!ODUploadError.refreshTimedOut.isSecurityRefusal)
        #expect(ODUploadError.refused(.claimed, during: .start).message.contains("owner's key"))
        #expect(ODUploadError.refused(.claimMode, during: .start).message.contains("claim mode"))
    }

    @Test("A claimed answer to READ_IDENT stops before the config read")
    func readIdentClaimed() async throws {
        let transport = FakeTransport(configNotifications: try Self.configNotifications())
        await transport.setIdentReply(Data([0x00, 0x46, 0xFE]))
        await Self.expectFailure(.refused(.claimed, during: .readIdent)) {
            try await Self.sendCard(Self.uploader(transport, readIdent: true))
        }
        #expect(await transport.writes == [Data([0x00, 0x46])])
    }

    @Test("Needs config update drops the cached config")
    func needsConfigUpdateInvalidates() async throws {
        let transport = FakeTransport(configNotifications: try Self.configNotifications()) { command, occurrence in
            if case .directWriteStart = command, occurrence == 0 { return .reply([Data([0xFF, 0x70, 0x08, 0x00])]) }
            return nil
        }
        let cache = ODConfigCache()
        let uploader = Self.uploader(transport, cache: cache)
        await Self.expectFailure(.refused(.needsConfigUpdate, during: .start)) { try await Self.sendCard(uploader) }
        #expect(await cache.config(for: "fake") == nil)
        let second = try await Self.sendCard(uploader)
        #expect(!second.configFromCache)
    }

    @Test("A frame Limits cannot build fails before START")
    func encodeError() async throws {
        let transport = FakeTransport(configNotifications: try Self.configNotifications())
        await Self.expectFailure(.encode(.sizeMismatch(expected: [400, 300], got: [10, 10]))) {
            try await Self.uploader(transport).push(MonoBitmap(width: 10, height: 10))
        }
        #expect(await transport.writes == [Data([0x00, 0x40])])
        #expect(await transport.disconnectCount == 1)
    }

    // MARK: Timeouts

    @Test("The plan's timeouts are the defaults")
    func defaultTimeouts() {
        let timing = ODUploadTiming.standard
        #expect(timing.readIdent == .seconds(2))
        #expect(timing.start == .seconds(10))
        #expect(timing.chunk == .seconds(30))
        #expect(timing.end == .seconds(90))
        #expect(timing.refresh == .seconds(130))
        #expect(timing.busyRetryDelay == .seconds(5))
    }

    struct TimeoutCase: Sendable, CustomTestStringConvertible {
        let opcode: ODOpcode
        /// Replies before the silence (END's ACK, for the refresh timeout).
        let partial: [Data]
        let phase: ODUploadPhase
        var testDescription: String { "\(phase)" }
    }

    static let timeouts: [TimeoutCase] = [
        .init(opcode: .configRead, partial: [], phase: .configRead),
        .init(opcode: .directWriteStart, partial: [], phase: .start),
        .init(opcode: .directWriteData, partial: [], phase: .data(index: 0, count: chunkCount)),
        .init(opcode: .directWriteEnd, partial: [], phase: .end),
        .init(opcode: .directWriteEnd, partial: [Data([0x00, 0x72])], phase: .refresh),
    ]

    @Test("Each step times out with its own limit", arguments: timeouts)
    func timeout(_ timeout: TimeoutCase) async throws {
        let transport = FakeTransport(configNotifications: try Self.configNotifications()) { command, _ in
            guard command.opcode == timeout.opcode else { return nil }
            return timeout.partial.isEmpty ? .silence : .reply(timeout.partial)
        }
        await Self.expectFailure(.timedOut(timeout.phase, after: .milliseconds(80))) {
            try await Self.sendCard(Self.uploader(transport, timing: Self.quick))
        }
        #expect(await transport.disconnectCount == 1)
    }

    @Test("A config read that stalls half-way times out")
    func configReadStalls() async throws {
        let notifications = try Self.configNotifications()
        let transport = FakeTransport(configNotifications: notifications) { command, _ in
            command == .configRead ? .reply([notifications[0]]) : nil
        }
        await Self.expectFailure(.timedOut(.configRead, after: .milliseconds(80))) {
            try await Self.sendCard(Self.uploader(transport, timing: Self.quick))
        }
    }

    @Test("A DATA chunk late in the upload times out with its index")
    func laterChunkTimeout() async throws {
        let transport = FakeTransport(configNotifications: try Self.configNotifications()) { command, occurrence in
            if case .directWriteData = command, occurrence == 40 { return .silence }
            return nil
        }
        await Self.expectFailure(.timedOut(.data(index: 40, count: Self.chunkCount), after: .milliseconds(80))) {
            try await Self.sendCard(Self.uploader(transport, timing: Self.quick))
        }
    }

    // MARK: Disconnects and connecting

    @Test("A disconnect mid-transfer fails; the next attempt starts over from START")
    func disconnectMidTransfer() async throws {
        let transport = FakeTransport(configNotifications: try Self.configNotifications()) { command, occurrence in
            if case .directWriteData = command, occurrence == 10 { return .dropLink }
            return nil
        }
        let uploader = Self.uploader(transport)
        await Self.expectFailure(.disconnected(during: .data(index: 10, count: Self.chunkCount))) {
            try await Self.sendCard(uploader)
        }
        #expect(await transport.disconnectCount == 1)

        let result = try await Self.sendCard(uploader)
        let second = await transport.writesOfLastConnection
        #expect(second == result.upload.writes)
        #expect(second.first == Data([0x00, 0x70]))
        #expect(second.count == Self.chunkCount + 2)
        #expect(await transport.connectCount == 2)
    }

    @Test("A write that finds the link down fails as a disconnect")
    func writeFailsDisconnected() async throws {
        let transport = FakeTransport(configNotifications: try Self.configNotifications()) { command, _ in
            if case .directWriteEnd = command { return .failWrite }
            return nil
        }
        await Self.expectFailure(.disconnected(during: .end)) { try await Self.sendCard(Self.uploader(transport)) }
    }

    @Test("A link dropped while waiting for the END ACK fails as a disconnect")
    func dropDuringEnd() async throws {
        let transport = FakeTransport(configNotifications: try Self.configNotifications()) { command, _ in
            if case .directWriteEnd = command { return .dropLink }
            return nil
        }
        await Self.expectFailure(.disconnected(during: .end)) { try await Self.sendCard(Self.uploader(transport)) }
    }

    @Test("Connecting retries with backoff")
    func connectBackoff() async throws {
        let transport = FakeTransport(configNotifications: try Self.configNotifications())
        await transport.setFailingConnects(2)
        let sleeps = SleepLog()
        _ = try await Self.sendCard(Self.uploader(transport, sleeps: sleeps))
        #expect(await sleeps.durations == [.seconds(1), .seconds(2)])
        #expect(await transport.connectCount == 1)
    }

    @Test("Connecting gives up after every attempt fails")
    func connectGivesUp() async throws {
        let transport = FakeTransport(configNotifications: try Self.configNotifications())
        await transport.setFailingConnects(3)
        let sleeps = SleepLog()
        do {
            _ = try await Self.sendCard(Self.uploader(transport, sleeps: sleeps))
            Issue.record("expected a connect failure")
        } catch {
            guard case .connectFailed = error else { Issue.record("got \(error)"); return }
        }
        #expect(await sleeps.durations == [.seconds(1), .seconds(2)])
        #expect(await transport.writes.isEmpty)
    }

    @Test("Cancelling the task ends the upload and disconnects")
    func cancellation() async throws {
        let transport = FakeTransport(configNotifications: try Self.configNotifications()) { command, _ in
            command.opcode == .directWriteStart ? .silence : nil
        }
        let uploader = Self.uploader(transport)
        let task = Task { try await Self.sendCard(uploader) }
        while !(await transport.writes.contains(Data([0x00, 0x70]))) { await Task.yield() }
        task.cancel()
        let outcome = await task.result
        guard case .failure(let error) = outcome else { Issue.record("expected cancellation"); return }
        #expect(error as? ODUploadError == .cancelled)
        #expect(await transport.disconnectCount == 1)
    }
}

extension FakeTransport {
    func setChunkLimit(_ limit: Int) { dataChunkLimit = limit }
}
