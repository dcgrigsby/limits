import Foundation

// The mode-0 upload state machine, from Firmware_Unified
// shared/protocol/opendisplay_protocol.h rules 11.2 (5), (6) and (10)-(12) at
// 72568c570813e67022e0bcc7d2791eac149cd5a4, and "Upload" in
// plans/epaper-usage-display/implementation-plan.md. docs/opendisplay-protocol.md
// records the points it relies on.
//
// One upload is: connect, enable notifications, optionally READ_IDENT (2 s),
// the config read (cached per device), START, DATA chunks, END, then the
// refresh result. It is stop-and-wait: each write waits for its reply before
// the next write, so only one command is ever in flight.

/// A step of an upload, for errors and logs.
public enum ODUploadPhase: Hashable, Sendable, CustomStringConvertible {
    case connect
    case enableNotifications
    case readIdent
    case configRead
    case start
    /// DATA chunk `index` (0-based) of `count`.
    case data(index: Int, count: Int)
    case end
    case refresh

    public var description: String {
        switch self {
        case .connect: "connect"
        case .enableNotifications: "enable notifications"
        case .readIdent: "READ_IDENT"
        case .configRead: "config read"
        case .start: "START"
        case .data(let index, let count): "DATA \(index + 1)/\(count)"
        case .end: "END"
        case .refresh: "refresh"
        }
    }
}

/// How long each step may take. The defaults are the plan's: 10 s for START,
/// 30 s per DATA chunk, 90 s for END and 130 s for the refresh result
/// (the display reports within 120 s of END, rule 11.1 (7)).
public struct ODUploadTiming: Hashable, Sendable {
    /// How long to wait for a READ_IDENT answer before going on without it.
    public var readIdent: Duration = .seconds(2)
    /// How long to wait for each config-read notification. The plan gives no
    /// figure; START's 10 s is used.
    public var configRead: Duration = .seconds(10)
    public var start: Duration = .seconds(10)
    public var chunk: Duration = .seconds(30)
    public var end: Duration = .seconds(90)
    public var refresh: Duration = .seconds(130)
    /// The pause before the one retry after `FF 70 09 00` (panel busy): at least 5 s.
    public var busyRetryDelay: Duration = .seconds(5)
    /// Connection attempts before giving up.
    public var connectAttempts: Int = 3
    /// The pause after the first failed connection; it doubles after each further failure.
    public var connectBackoff: Duration = .seconds(1)

    public init() {}

    public static let standard = ODUploadTiming()
}

/// Why an upload failed. Every failure ends the attempt; the next attempt
/// starts again from the beginning (connect, then START).
public enum ODUploadError: Error, Equatable, Sendable {
    /// The display could not be reached after every connection attempt.
    case connectFailed(String)
    /// The link dropped (or a write found it down) during `phase`.
    case disconnected(during: ODUploadPhase)
    /// No reply arrived in time.
    case timedOut(ODUploadPhase, after: Duration)
    /// The display refused a command. `panelBusy` here means it was still
    /// busy after the one retry.
    case refused(ODRefusal, during: ODUploadPhase)
    /// `00 74`: the panel's BUSY line never released after the refresh.
    case refreshTimedOut
    /// The display has no stored config (`FF 40 00 00`), so it cannot take an upload.
    case noConfig
    /// The config read went wrong (out-of-order chunks and the like).
    case configRead(ODConfigReader.ReadError)
    /// The stored config could not be parsed.
    case configParse(ODConfig.ParseError)
    /// Limits cannot build a frame for this display (colour scheme, layout and so on).
    case encode(ODFrameEncoder.EncodeError)
    /// A notification that is not an OpenDisplay reply, or a reply that makes
    /// no sense at this point.
    case unexpectedReply(Data, during: ODUploadPhase)
    /// The transport failed in some other way.
    case transport(String, during: ODUploadPhase)
    /// The task was cancelled.
    case cancelled

    /// A sentence for the menu bar and the logs.
    public var message: String {
        switch self {
        case .connectFailed(let detail): "Display not in range (\(detail))."
        case .disconnected(let phase): "The display disconnected during \(phase). The next push starts over."
        case .timedOut(let phase, let after): "The display did not answer \(phase) within \(after)."
        case .refused(.panelBusy, _): "The display's panel stayed busy. Limits will try again next cycle."
        case .refused(let refusal, _): refusal.message
        case .refreshTimedOut: "The display's panel did not finish refreshing."
        case .noConfig: ODRefusal.noConfig.message
        case .configRead(let error): "The display's configuration could not be read (\(error))."
        case .configParse(let error): "The display's configuration could not be understood (\(error))."
        case .encode(let error): "Limits cannot draw for this display (\(error))."
        case .unexpectedReply(let data, let phase):
            "The display sent an unexpected reply during \(phase): \(data.map { String(format: "%02x", $0) }.joined())."
        case .transport(let detail, let phase): "Bluetooth failed during \(phase): \(detail)."
        case .cancelled: "The upload was cancelled."
        }
    }

    /// The refusals that mean "stop and tell the user", with no retry loop:
    /// claim mode, claimed, and encrypted displays (rule 11.2 (5)).
    public var isSecurityRefusal: Bool {
        if case .refused(let refusal, _) = self { return refusal.isSecurityRefusal }
        return false
    }
}

/// What a successful upload learned.
public struct ODUploadResult: Hashable, Sendable {
    /// The config the frame was built for.
    public var config: ODConfig
    /// True when the config came from the per-device cache instead of a read.
    public var configFromCache: Bool
    /// The READ_IDENT answer (bytes after the echo), when asked for and answered.
    public var ident: Data?
    /// 1 when START was retried after panel busy, else 0.
    public var busyRetries: Int
    /// True when the display ended the upload by itself after the last DATA
    /// (old firmware), so no END was sent (rule 11.2 (11)).
    public var autoEnded: Bool
    /// The upload that was sent.
    public var upload: ODUpload
}

/// Stored configs, one per device, so a push reads the config only once.
/// The coordinator keeps one cache for the app; `invalidate` drops an entry
/// when the device is reconfigured.
public actor ODConfigCache {
    private var configs: [String: ODConfig] = [:]

    public init() {}

    public func config(for device: String) -> ODConfig? { configs[device] }
    public func store(_ config: ODConfig, for device: String) { configs[device] = config }
    public func invalidate(_ device: String) { configs[device] = nil }
}

/// Drives one `ODTransport` through a whole upload.
///
/// Calls on one uploader must not overlap: the push coordinator runs one
/// upload at a time per device.
public struct ODUploader: Sendable {
    public typealias Sleep = @Sendable (Duration) async throws -> Void

    public let transport: any ODTransport
    /// The key for the config cache (the BLE registry's identifier).
    public let deviceID: String
    public let configCache: ODConfigCache
    public var timing: ODUploadTiming
    /// Send READ_IDENT (`0x0046`) before the config read and wait up to
    /// `timing.readIdent` for it. Off by default, as in py-opendisplay.
    public var readIdent: Bool
    /// Waits for the busy retry and the connect backoff. Tests replace it.
    public var sleep: Sleep

    public init(
        transport: any ODTransport,
        deviceID: String,
        configCache: ODConfigCache = ODConfigCache(),
        timing: ODUploadTiming = .standard,
        readIdent: Bool = false,
        sleep: @escaping Sleep = { try await Task.sleep(for: $0) }
    ) {
        self.transport = transport
        self.deviceID = deviceID
        self.configCache = configCache
        self.timing = timing
        self.readIdent = readIdent
        self.sleep = sleep
    }

    /// Renders `bitmap` for the display's config and uploads it.
    public func push(
        _ bitmap: MonoBitmap,
        refresh: ODRefreshMode = .full,
        allowCompression: Bool = true
    ) async throws(ODUploadError) -> ODUploadResult {
        try await send { config, chunkSize in
            try ODFrameEncoder.upload(
                for: bitmap, display: config.display,
                allowCompression: allowCompression, chunkSize: chunkSize, refresh: refresh)
        }
    }

    /// Runs one upload. `makeUpload` gets the display's config and the
    /// transport's DATA chunk size once the config is known, before START.
    public func send(
        _ makeUpload: @escaping @Sendable (ODConfig, Int) throws -> ODUpload
    ) async throws(ODUploadError) -> ODUploadResult {
        let session = Session(uploader: self)
        do {
            let result = try await session.run(makeUpload)
            await session.close()
            return result
        } catch {
            await session.close()
            if let error = error as? ODUploadError {
                if case .refused(.needsConfigUpdate, _) = error { await configCache.invalidate(deviceID) }
                throw error
            }
            if error is CancellationError || Task.isCancelled { throw .cancelled }
            throw .transport(String(describing: error), during: session.phase)
        }
    }
}

// MARK: - One attempt

extension ODUploader {
    /// The state of one attempt. Nothing survives it, so a failed attempt
    /// leaves no half-finished transfer behind.
    fileprivate final class Session: @unchecked Sendable {
        // Only the task running `run` touches these, one step at a time.
        let uploader: ODUploader
        var phase: ODUploadPhase = .connect
        private var inbox: ReplyInbox?
        private var pump: Task<Void, Never>?
        private var connected = false

        init(uploader: ODUploader) { self.uploader = uploader }

        private var transport: any ODTransport { uploader.transport }
        private var timing: ODUploadTiming { uploader.timing }

        func close() async {
            pump?.cancel()
            pump = nil
            if connected { await transport.disconnect() }
            connected = false
        }

        func run(_ makeUpload: @Sendable (ODConfig, Int) throws -> ODUpload) async throws -> ODUploadResult {
            try await connect()

            phase = .enableNotifications
            let notifications: AsyncStream<Data>
            do { notifications = try await transport.enableNotifications() } catch { throw mapTransport(error) }
            let inbox = ReplyInbox()
            self.inbox = inbox
            pump = Task {
                for await frame in notifications { await inbox.deliver(frame) }
                await inbox.close()
            }

            var ident: Data?
            if uploader.readIdent { ident = try await readIdent() }

            let (config, fromCache) = try await loadConfig()
            let chunkSize = min(ODFrameEncoder.maxDataChunk, max(1, await transport.maximumDataChunk()))
            let upload: ODUpload
            do { upload = try makeUpload(config, chunkSize) } catch let error as ODFrameEncoder.EncodeError {
                throw ODUploadError.encode(error)
            }

            let busyRetries = try await start(upload)
            let autoEnded = try await sendData(upload)
            if !autoEnded { try await end(upload) }
            try await waitForRefresh()

            return ODUploadResult(
                config: config, configFromCache: fromCache, ident: ident,
                busyRetries: busyRetries, autoEnded: autoEnded, upload: upload)
        }

        // MARK: Steps

        private func connect() async throws {
            phase = .connect
            var backoff = timing.connectBackoff
            let attempts = max(1, timing.connectAttempts)
            for attempt in 1...attempts {
                try Task.checkCancellation()
                do {
                    try await transport.connect()
                    connected = true
                    return
                } catch {
                    // A connect that failed half-way may hold a link open.
                    await transport.disconnect()
                    if attempt == attempts { throw ODUploadError.connectFailed(String(describing: error)) }
                    try await uploader.sleep(backoff)
                    backoff = backoff * 2
                }
            }
        }

        /// READ_IDENT is optional: silence or a plain refusal means "go on
        /// without it". Only a security refusal stops the upload.
        private func readIdent() async throws -> Data? {
            phase = .readIdent
            try await write(.readIdent)
            let deadline = ContinuousClock.now.advanced(by: timing.readIdent)
            while true {
                guard let reply = try await nextReply(until: deadline, timeout: timing.readIdent) else {
                    return nil
                }
                guard reply.echo == ODOpcode.readIdent.echo else { continue }
                if let refusal = reply.refusal {
                    if refusal.isSecurityRefusal { throw ODUploadError.refused(refusal, during: .readIdent) }
                    return nil
                }
                return reply.data
            }
        }

        private func loadConfig() async throws -> (ODConfig, Bool) {
            if let cached = await uploader.configCache.config(for: uploader.deviceID) { return (cached, true) }
            phase = .configRead
            try await write(.configRead)
            var reader = ODConfigReader()
            while true {
                let deadline = ContinuousClock.now.advanced(by: timing.configRead)
                guard let frame = try await nextFrame(until: deadline, timeout: timing.configRead) else {
                    throw ODUploadError.timedOut(.configRead, after: timing.configRead)
                }
                if let refusal = try securityRefusal(in: frame) { throw ODUploadError.refused(refusal, during: .configRead) }
                // Stray ACKs for other commands (a late READ_IDENT answer) are skipped.
                if frame.count >= 2, frame[frame.startIndex] == 0x00, frame[frame.startIndex + 1] != ODOpcode.configRead.echo {
                    continue
                }
                do {
                    if try reader.add(frame) { break }
                } catch ODConfigReader.ReadError.noConfig {
                    throw ODUploadError.noConfig
                } catch ODConfigReader.ReadError.refused(let refusal) {
                    throw ODUploadError.refused(refusal, during: .configRead)
                } catch let error as ODConfigReader.ReadError {
                    throw ODUploadError.configRead(error)
                }
            }
            let config: ODConfig
            do { config = try ODConfig(parsing: reader.config!) } catch let error as ODConfig.ParseError {
                throw ODUploadError.configParse(error)
            }
            await uploader.configCache.store(config, for: uploader.deviceID)
            return (config, false)
        }

        /// START, retried once after `FF 70 09 00` (panel busy). Returns the retry count.
        private func start(_ upload: ODUpload) async throws -> Int {
            var retries = 0
            while true {
                phase = .start
                try await write(upload.start)
                let reply = try await awaitReply(to: .directWriteStart, timeout: timing.start, allowAutoEnd: false)
                switch reply {
                case .ack:
                    return retries
                case .refused(.panelBusy) where retries == 0:
                    retries += 1
                    try await uploader.sleep(timing.busyRetryDelay)
                case .refused(let refusal):
                    throw ODUploadError.refused(refusal, during: .start)
                case .autoEnded:
                    throw ODUploadError.unexpectedReply(Data([0x00, 0x72]), during: .start)
                }
            }
        }

        /// The DATA chunks. Returns true when the display answered the last
        /// chunk with `00 72` (auto-END), so END must not be sent.
        private func sendData(_ upload: ODUpload) async throws -> Bool {
            let count = upload.chunks.count
            for (index, chunk) in upload.chunks.enumerated() {
                phase = .data(index: index, count: count)
                try await write(chunk)
                let isLast = index == count - 1
                switch try await awaitReply(to: .directWriteData, timeout: timing.chunk, allowAutoEnd: isLast) {
                case .ack: continue
                case .autoEnded: return true
                case .refused(let refusal): throw ODUploadError.refused(refusal, during: phase)
                }
            }
            return false
        }

        private func end(_ upload: ODUpload) async throws {
            phase = .end
            try await write(upload.end)
            let deadline = ContinuousClock.now.advanced(by: timing.end)
            while true {
                guard let reply = try await nextReply(until: deadline, timeout: timing.end) else {
                    throw ODUploadError.timedOut(.end, after: timing.end)
                }
                if let refusal = reply.refusal {
                    guard reply.echo == ODOpcode.directWriteEnd.echo || refusal.isSecurityRefusal else {
                        throw ODUploadError.unexpectedReply(reply.raw, during: .end)
                    }
                    throw ODUploadError.refused(refusal, during: .end)
                }
                switch reply.echo {
                case ODOpcode.directWriteEnd.echo:
                    return
                // A display that skips the END ACK and reports the refresh at once.
                case ODEcho.refreshSucceeded, ODEcho.refreshTimedOut:
                    pendingRefresh = reply
                    return
                default:
                    continue
                }
            }
        }

        private var pendingRefresh: ODReply?

        private func waitForRefresh() async throws {
            phase = .refresh
            let deadline = ContinuousClock.now.advanced(by: timing.refresh)
            while true {
                let next: ODReply?
                if let pending = pendingRefresh { next = pending; pendingRefresh = nil } else {
                    next = try await nextReply(until: deadline, timeout: timing.refresh)
                }
                guard let reply = next else { throw ODUploadError.timedOut(.refresh, after: timing.refresh) }
                if let refusal = reply.refusal {
                    if refusal.isSecurityRefusal { throw ODUploadError.refused(refusal, during: .refresh) }
                    throw ODUploadError.unexpectedReply(reply.raw, during: .refresh)
                }
                switch reply.echo {
                case ODEcho.refreshSucceeded: return
                case ODEcho.refreshTimedOut: throw ODUploadError.refreshTimedOut
                // A late END ACK, or a repeat of the last ACK: skip it.
                default: continue
                }
            }
        }

        // MARK: Replies

        private enum Outcome {
            case ack
            case refused(ODRefusal)
            /// `00 72` in answer to the last DATA.
            case autoEnded
        }

        /// Waits for the answer to `opcode`. ACKs for other commands (repeats
        /// a Bluetooth stack delivered twice) are skipped; any refusal for
        /// this command, and any security refusal, ends the wait.
        private func awaitReply(to opcode: ODOpcode, timeout: Duration, allowAutoEnd: Bool) async throws -> Outcome {
            let deadline = ContinuousClock.now.advanced(by: timeout)
            while true {
                guard let reply = try await nextReply(until: deadline, timeout: timeout) else {
                    throw ODUploadError.timedOut(phase, after: timeout)
                }
                if let refusal = reply.refusal {
                    if reply.echo == opcode.echo || refusal.isSecurityRefusal { return .refused(refusal) }
                    throw ODUploadError.unexpectedReply(reply.raw, during: phase)
                }
                if reply.echo == opcode.echo { return .ack }
                if reply.echo == ODOpcode.directWriteEnd.echo {
                    if allowAutoEnd { return .autoEnded }
                    throw ODUploadError.unexpectedReply(reply.raw, during: phase)
                }
                // A stray ACK for an earlier command: skip it.
            }
        }

        /// The next decoded reply, or nil at the deadline. Throws on disconnect.
        private func nextReply(until deadline: ContinuousClock.Instant, timeout: Duration) async throws -> ODReply? {
            guard let frame = try await nextFrame(until: deadline, timeout: timeout) else { return nil }
            do { return try ODReply(decoding: frame) } catch {
                throw ODUploadError.unexpectedReply(frame, during: phase)
            }
        }

        private func nextFrame(until deadline: ContinuousClock.Instant, timeout: Duration) async throws -> Data? {
            guard let inbox else { throw ODUploadError.disconnected(during: phase) }
            switch await inbox.next(until: deadline) {
            case .frame(let frame): return frame
            case .timedOut:
                try Task.checkCancellation()
                return nil
            case .closed: throw ODUploadError.disconnected(during: phase)
            }
        }

        private func securityRefusal(in frame: Data) throws -> ODRefusal? {
            guard let reply = try? ODReply(decoding: frame), let refusal = reply.refusal, refusal.isSecurityRefusal else {
                return nil
            }
            return refusal
        }

        /// Writes one command. Anything still buffered was sent before this
        /// command, so it cannot be its answer (a repeat a Bluetooth stack
        /// delivered twice); it is dropped so it is never taken for one.
        private func write(_ command: ODCommand) async throws {
            try Task.checkCancellation()
            await inbox?.discardBuffered()
            do { try await transport.write(command.encoded) } catch { throw mapTransport(error) }
        }

        private func mapTransport(_ error: any Error) -> any Error {
            switch error {
            case ODTransportError.disconnected: ODUploadError.disconnected(during: phase)
            case is CancellationError: error
            case let error as ODUploadError: error
            default: ODUploadError.transport(String(describing: error), during: phase)
            }
        }
    }

    /// Buffers notifications so the uploader can wait for the next one with a
    /// deadline. The notification stream finishing closes it.
    fileprivate actor ReplyInbox {
        enum Event { case frame(Data), closed, timedOut }

        private var buffer: [Data] = []
        private var closed = false
        private var waiter: (id: Int, continuation: CheckedContinuation<Event, Never>)?
        private var nextID = 0

        func deliver(_ frame: Data) {
            if let waiter {
                self.waiter = nil
                waiter.continuation.resume(returning: .frame(frame))
            } else {
                buffer.append(frame)
            }
        }

        func discardBuffered() { buffer.removeAll() }

        func close() {
            closed = true
            resume(nil, with: .closed)
        }

        /// The next frame, `.closed` once the stream has ended and the buffer
        /// is empty, or `.timedOut` at `deadline` (or on cancellation).
        func next(until deadline: ContinuousClock.Instant) async -> Event {
            if !buffer.isEmpty { return .frame(buffer.removeFirst()) }
            if closed { return .closed }
            nextID += 1
            let id = nextID
            let timer = Task { [weak self] in
                try? await Task.sleep(until: deadline, clock: .continuous)
                await self?.resume(id, with: .timedOut)
            }
            defer { timer.cancel() }
            return await withTaskCancellationHandler {
                await withCheckedContinuation { continuation in
                    waiter = (id, continuation)
                }
            } onCancel: {
                Task { await self.resume(id, with: .timedOut) }
            }
        }

        /// Resumes the waiter `id` (or whichever is waiting, for nil).
        private func resume(_ id: Int?, with event: Event) {
            guard let waiter, id == nil || waiter.id == id else { return }
            self.waiter = nil
            waiter.continuation.resume(returning: event)
        }
    }
}
