import Foundation

/// Why a Codex collection failed. The raw values are the error codes the
/// snapshot store and the menu show (see "Error handling" in the plan).
public enum CodexAppServerErrorCode: String, Sendable, Hashable, Codable, CaseIterable {
    /// No `codex` executable on `PATH`, in the app bundles, in the Homebrew
    /// paths, or at the settings override.
    case codexNotFound = "codex_not_found"
    /// `codex` was found but could not be started.
    case spawnFailed = "spawn_failed"
    /// `codex app-server` closed its output or its input before answering.
    case exited
    /// No answer within the time limit (20 s by default).
    case timeout
    /// The server answered `initialize` with an error.
    case initFailed = "init_failed"
    /// The server answered `account/rateLimits/read` with an error, or with no result.
    case rpcError = "rpc_error"
    /// The read succeeded but held no usable window.
    case noWindows = "no_windows"
}

/// A failed Codex collection: a documented code plus a short detail for logs.
public struct CodexAppServerError: Error, Sendable, Hashable {
    public var code: CodexAppServerErrorCode
    /// A short, human-readable cause, such as the server's error message. It
    /// never holds account identifiers.
    public var detail: String?

    public init(_ code: CodexAppServerErrorCode, detail: String? = nil) {
        self.code = code
        self.detail = detail
    }
}

/// Finds the `codex` executable: the settings override when one is set, else
/// `PATH`, else the ChatGPT and Codex app bundles, else the Homebrew paths.
public struct CodexExecutableLocator: Sendable {
    /// Where to look after `PATH`, in order.
    public static let fallbackPaths = [
        "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex",
        "/Applications/Codex.app/Contents/Resources/codex",
        "/opt/homebrew/bin/codex",
        "/usr/local/bin/codex",
    ]

    /// A path from settings. When it is set, it is the only place looked at,
    /// so a wrong override reports `codex_not_found` instead of silently
    /// running another `codex`. `~` is expanded.
    public var override: String?
    /// The `PATH` to search, as a colon-separated list.
    public var searchPath: String?
    public var fallbackPaths: [String]

    public init(
        override: String? = nil,
        searchPath: String? = ProcessInfo.processInfo.environment["PATH"],
        fallbackPaths: [String] = CodexExecutableLocator.fallbackPaths
    ) {
        self.override = override
        self.searchPath = searchPath
        self.fallbackPaths = fallbackPaths
    }

    /// The first executable candidate, or `nil` when there is none.
    public func locate() -> URL? {
        if let override = override?.trimmingCharacters(in: .whitespacesAndNewlines), !override.isEmpty {
            let path = (override as NSString).expandingTildeInPath
            return Self.isExecutableFile(path) ? URL(fileURLWithPath: path) : nil
        }
        let pathEntries = (searchPath ?? "")
            .split(separator: ":", omittingEmptySubsequences: true)
            .map { URL(fileURLWithPath: String($0)).appendingPathComponent("codex").path }
        for candidate in pathEntries + fallbackPaths where Self.isExecutableFile(candidate) {
            return URL(fileURLWithPath: candidate)
        }
        return nil
    }

    static func isExecutableFile(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
              !isDirectory.boolValue else { return false }
        return FileManager.default.isExecutableFile(atPath: path)
    }
}

/// Collects Codex usage from `codex app-server`, as touchbar-layers'
/// `ai-quota.mjs` does: spawn it with stdio pipes, send `initialize` (with
/// `clientInfo.name` "limits"), then the `initialized` notification, then
/// `account/rateLimits/read` with id 2, reading newline-delimited JSON
/// replies, and give up after 20 s. The result is normalized with
/// `CodexNormalizer`; the rest of the response, including `accountId`, is
/// dropped and never stored.
public struct CodexAppServerProvider: Sendable {
    /// The `ProviderSnapshot.source` for this collector.
    public static let source = "codex-app-server"
    public static let defaultTimeout: Duration = .seconds(20)
    /// The `clientInfo.name` sent with `initialize`.
    public static let clientName = "limits"

    /// The `codex` path from settings, if any (see `CodexExecutableLocator.override`).
    public var executableOverride: String?
    /// The longest a whole collection may take, from spawn to the read's reply.
    public var timeout: Duration
    /// The environment `codex` runs with; its `PATH` is also searched for `codex`.
    public var environment: [String: String]
    /// Where to look after `PATH`.
    public var fallbackPaths: [String]
    /// The `clientInfo.version` sent with `initialize`.
    public var clientVersion: String

    public init(
        executableOverride: String? = nil,
        timeout: Duration = CodexAppServerProvider.defaultTimeout,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fallbackPaths: [String] = CodexExecutableLocator.fallbackPaths,
        clientVersion: String = "1.0"
    ) {
        self.executableOverride = executableOverride
        self.timeout = timeout
        self.environment = environment
        self.fallbackPaths = fallbackPaths
        self.clientVersion = clientVersion
    }

    /// The executable this provider would run, or `nil` when none is found.
    public func locateExecutable() -> URL? {
        CodexExecutableLocator(
            override: executableOverride,
            searchPath: environment["PATH"],
            fallbackPaths: fallbackPaths
        ).locate()
    }

    /// Runs one collection. Throws `CodexAppServerError` on every failure;
    /// it never waits much past `timeout`.
    public func fetch() async throws(CodexAppServerError) -> NormalizedUsage {
        guard let executable = locateExecutable() else {
            throw CodexAppServerError(.codexNotFound)
        }
        let session = try CodexAppServerSession(executable: executable, environment: environment)
        defer { session.stop() }

        let timeout = self.timeout
        let clientVersion = self.clientVersion
        do {
            return try await withThrowingTaskGroup(of: NormalizedUsage.self) { group in
                group.addTask {
                    try await Self.converse(with: session, clientVersion: clientVersion)
                }
                group.addTask {
                    try? await Task.sleep(for: timeout)
                    throw CodexAppServerError(.timeout, detail: "no answer within \(timeout)")
                }
                defer { group.cancelAll() }
                // The first child to finish decides; the other is cancelled.
                guard let usage = try await group.next() else {
                    throw CodexAppServerError(.timeout)
                }
                return usage
            }
        } catch let error as CodexAppServerError {
            throw error
        } catch {
            throw CodexAppServerError(.exited, detail: String(describing: error))
        }
    }

    /// Fetches and wraps the result as a successful snapshot.
    public func snapshot(fetchedAt: Date = Date()) async throws(CodexAppServerError) -> ProviderSnapshot {
        let usage = try await fetch()
        return ProviderSnapshot(
            windows: usage.windows,
            plan: usage.plan,
            fetchedAt: fetchedAt,
            source: Self.source
        )
    }

    // MARK: - Conversation

    private static func converse(
        with session: CodexAppServerSession,
        clientVersion: String
    ) async throws -> NormalizedUsage {
        var messages = session.messages.makeAsyncIterator()

        try session.send([
            "id": 1,
            "method": "initialize",
            "params": [
                "clientInfo": [
                    "name": clientName,
                    "title": "Limits",
                    "version": clientVersion,
                ],
            ],
        ])
        let initialized = try await response(to: 1, from: &messages, session: session)
        if let error = initialized["error"], !error.isNull {
            throw CodexAppServerError(.initFailed, detail: errorMessage(error))
        }

        try session.send(["method": "initialized"])
        try session.send(["id": 2, "method": "account/rateLimits/read"])
        let read = try await response(to: 2, from: &messages, session: session)
        if let error = read["error"], !error.isNull {
            throw CodexAppServerError(.rpcError, detail: errorMessage(error))
        }
        guard let result = read["result"], result.objectValue != nil else {
            throw CodexAppServerError(.rpcError, detail: "account/rateLimits/read returned no result")
        }

        let usage = CodexNormalizer.normalize(result)
        guard !usage.windows.isEmpty else {
            throw CodexAppServerError(.noWindows)
        }
        return usage
    }

    /// Waits for the reply with `id`, skipping notifications, server requests
    /// and replies to other ids.
    private static func response(
        to id: Int,
        from messages: inout AsyncStream<JSONValue>.AsyncIterator,
        session: CodexAppServerSession
    ) async throws -> JSONValue {
        while let message = await messages.next() {
            guard message["method"] == nil, message["id"]?.integerValue == id else { continue }
            return message
        }
        try Task.checkCancellation()
        throw CodexAppServerError(.exited, detail: session.exitDescription())
    }

    private static func errorMessage(_ error: JSONValue) -> String {
        if let message = error["message"]?.stringValue, !message.isEmpty { return message }
        if let code = error["code"]?.integerValue { return "error \(code)" }
        return error.stringValue ?? "error"
    }
}

/// One running `codex app-server`: its process, a writer for its stdin, and
/// its stdout as a stream of parsed JSON lines. Lines that are not JSON are
/// skipped.
final class CodexAppServerSession: @unchecked Sendable {
    /// A line longer than this without a newline ends the session.
    static let maxLineBytes = 8 << 20

    let messages: AsyncStream<JSONValue>
    private let continuation: AsyncStream<JSONValue>.Continuation
    private let process = Process()
    private let input: FileHandle
    private let output: FileHandle
    private let lock = NSLock()
    private var buffer = Data()
    private var stopped = false

    init(executable: URL, environment: [String: String]) throws(CodexAppServerError) {
        (messages, continuation) = AsyncStream.makeStream(of: JSONValue.self)

        let stdinPipe = Pipe()
        let stdoutPipe = Pipe()
        input = stdinPipe.fileHandleForWriting
        output = stdoutPipe.fileHandleForReading
        // A write after the server has gone must fail with EPIPE, not kill us with SIGPIPE.
        _ = fcntl(input.fileDescriptor, F_SETNOSIGPIPE, 1)

        process.executableURL = executable
        process.arguments = ["app-server"]
        process.environment = environment
        process.standardInput = stdinPipe
        process.standardOutput = stdoutPipe
        process.standardError = FileHandle.nullDevice

        output.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            self?.receive(chunk)
        }
        do {
            try process.run()
        } catch {
            output.readabilityHandler = nil
            continuation.finish()
            throw CodexAppServerError(.spawnFailed, detail: error.localizedDescription)
        }
        // Our copies of the child's ends must close, or EOF never arrives.
        try? stdinPipe.fileHandleForReading.close()
        try? stdoutPipe.fileHandleForWriting.close()
    }

    deinit {
        stop()
    }

    /// Sends one JSON-RPC message as a single line.
    func send(_ message: [String: Any]) throws(CodexAppServerError) {
        let data: Data
        do {
            data = try JSONSerialization.data(withJSONObject: message, options: [.sortedKeys, .withoutEscapingSlashes])
        } catch {
            throw CodexAppServerError(.rpcError, detail: "could not encode request")
        }
        do {
            try input.write(contentsOf: data + Data([0x0A]))
        } catch {
            throw CodexAppServerError(.exited, detail: exitDescription() ?? "stdin closed")
        }
    }

    /// The exit status, once the process has ended.
    func exitDescription() -> String? {
        guard !process.isRunning, process.processIdentifier != 0 else { return nil }
        return "codex app-server exited with status \(process.terminationStatus)"
    }

    /// Ends the session: closes the pipes and stops the process, with SIGKILL
    /// if it ignores SIGTERM for a second.
    func stop() {
        lock.lock()
        let alreadyStopped = stopped
        stopped = true
        lock.unlock()
        guard !alreadyStopped else { return }

        output.readabilityHandler = nil
        continuation.finish()
        try? input.close()
        try? output.close()
        guard process.processIdentifier != 0, process.isRunning else { return }
        process.terminate()
        let pid = process.processIdentifier
        let process = self.process
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) {
            if process.isRunning { kill(pid, SIGKILL) }
        }
    }

    private func receive(_ chunk: Data) {
        lock.lock()
        defer { lock.unlock() }
        guard !stopped else { return }
        if chunk.isEmpty {
            // EOF: the server closed stdout, which normally means it exited.
            output.readabilityHandler = nil
            if let rest = parse(buffer) { continuation.yield(rest) }
            buffer.removeAll()
            continuation.finish()
            return
        }
        buffer.append(chunk)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            if let message = parse(line) { continuation.yield(message) }
        }
        if buffer.count > Self.maxLineBytes {
            buffer.removeAll()
            output.readabilityHandler = nil
            continuation.finish()
        }
    }

    private func parse(_ line: Data) -> JSONValue? {
        guard let message = try? JSONValue(data: Data(line)), message.objectValue != nil else { return nil }
        return message
    }
}
