import Darwin
import Foundation

// The opt-in Claude probe: a Swift port of touchbar-layers'
// `scripts/claude-probe.py`. Claude Code only redraws its status line, and so
// only refreshes `claude-statusline.json`, after a reply. When the user opts
// in, the probe asks for one tiny reply on a schedule (every 10 minutes by
// default, about 144 small requests a day) so the Claude numbers stay fresh
// even when Claude Code is not otherwise in use.
//
// It runs `claude --model haiku <one letter>` in a pseudo-terminal
// (`forkpty`) inside `~/Library/Application Support/Limits/probe`, with a
// clean environment. It accepts the first-run theme screen with Return and
// declines any other offer with Escape, but it never answers a login or
// folder-trust prompt: those are the user's decisions, so it stops and
// reports `not_logged_in` or `folder_not_trusted`. It stops when the
// status-line cache changes or after 120 s, whichever is first.

/// How a probe run ended.
public enum ClaudeProbeOutcome: Sendable, Hashable {
    /// The status-line cache changed while the probe ran.
    case updated
    /// Claude Code showed a login screen; the probe did not answer it.
    case notLoggedIn
    /// Claude Code asked whether to trust the probe folder; the probe did not answer it.
    case folderNotTrusted
    /// The cache did not change within the time limit.
    case timedOut
    /// `claude` exited before the cache changed.
    case exited(status: Int32)
    /// No `claude` executable was found.
    case claudeNotFound
    /// `~/.claude/settings.json` does not run `limits-statusline`, so a reply
    /// would not reach the cache; the probe did not spend a request.
    case statusLineNotInstalled
    /// The pseudo-terminal or the process could not be created.
    case spawnFailed(String)

    /// A stable error code, as stored and logged; `nil` for `.updated`.
    public var code: String? {
        switch self {
        case .updated: nil
        case .notLoggedIn: "not_logged_in"
        case .folderNotTrusted: "folder_not_trusted"
        case .timedOut: "probe_timeout"
        case .exited: "claude_exited"
        case .claudeNotFound: "claude_not_found"
        case .statusLineNotInstalled: "statusline_not_installed"
        case .spawnFailed: "spawn_failed"
        }
    }

    /// Plain language for Settings and the menu.
    public var message: String {
        switch self {
        case .updated: "Claude data refreshed"
        case .notLoggedIn: "Claude Code is not signed in: run claude in Terminal and sign in"
        case .folderNotTrusted: "Claude Code does not trust the probe folder: run claude once in \(ClaudeProbeProvider.folderHint) and trust it"
        case .timedOut: "Claude Code did not reply in time"
        case .exited(let status): "Claude Code exited early (status \(status))"
        case .claudeNotFound: "Claude Code (claude) not found"
        case .statusLineNotInstalled: "Claude status line not installed, so the probe has nothing to refresh"
        case .spawnFailed(let detail): "Could not start Claude Code: \(detail)"
        }
    }
}

// MARK: - Schedule

/// How often the probe runs, and what that costs.
public enum ClaudeProbeSchedule {
    /// The default cadence: every 10 minutes.
    public static let defaultInterval: TimeInterval = 10 * 60
    /// The shortest cadence allowed: the 5-minute `Backoff` minimum.
    public static let minimumInterval: TimeInterval = Backoff.minimumInterval
    /// The choices Settings offers.
    public static let choices: [TimeInterval] = [10 * 60, 15 * 60, 30 * 60, 60 * 60]

    /// `interval` raised to the minimum; a non-finite value means the default.
    public static func clamped(_ interval: TimeInterval) -> TimeInterval {
        guard interval.isFinite else { return defaultInterval }
        return max(interval, minimumInterval)
    }

    /// Probe requests a day at `interval`: 144 at 10 minutes.
    public static func requestsPerDay(interval: TimeInterval) -> Int {
        Int((24 * 60 * 60 / clamped(interval)).rounded())
    }

    /// Whether a probe is due, given when the last one started.
    public static func isDue(lastRunAt: Date?, interval: TimeInterval, now: Date) -> Bool {
        guard let lastRunAt else { return true }
        return now.timeIntervalSince(lastRunAt) >= clamped(interval) - Backoff.slack
    }

    /// The cost line Settings shows under the switch.
    public static func costDescription(interval: TimeInterval) -> String {
        let minutes = Int((clamped(interval) / 60).rounded())
        return "Sends a tiny Claude request (model haiku) every \(minutes) minutes while the Mac is awake: "
            + "about \(requestsPerDay(interval: interval)) small requests a day, counted against your Claude quota."
    }
}

// MARK: - Screens

/// A Claude Code screen the probe reacts to.
public enum ClaudeProbeScreen: Sendable, Hashable {
    /// A login or sign-in screen: stop and report `not_logged_in`.
    case login
    /// The folder-trust dialog: stop and report `folder_not_trusted`.
    case folderTrust
    /// The first-run theme picker: accept the default with Return.
    case themePicker
    /// Any other offer or dialog: decline with Escape.
    case offer

    // Needles are lower case with all whitespace removed, because the TUI
    // may draw a space as a cursor move.
    static let loginNeedles = [
        "selectloginmethod",
        "claudeaccountwithsubscription",
        "anthropicconsoleaccount",
        "pleaserun/login",
        "invalidapikey",
        "oauthtokenhasexpired",
        "notloggedin",
    ]
    static let folderTrustNeedles = [
        "doyoutrustthefilesinthisfolder",
        "trustthefilesinthisfolder",
        "isthisaprojectyoucreatedoroneyoutrust",
        "quicksafetycheck",
    ]
    static let themeNeedles = [
        "choosethetextstyle",
        "thatlooksbestwithyourterminal",
    ]
    static let offerNeedles = [
        "esctoskip",
        "esctocancel",
        "esctodecline",
        "esctodismiss",
        "(y/n)",
        "wouldyouliketo",
    ]

    /// The screen `text` shows, if the probe should react to it. Login and
    /// trust win over everything else, so the probe never presses a key on
    /// a screen that holds either.
    public static func classify(_ text: String) -> ClaudeProbeScreen? {
        let squeezed = normalize(text)
        if loginNeedles.contains(where: squeezed.contains) { return .login }
        if folderTrustNeedles.contains(where: squeezed.contains) { return .folderTrust }
        if themeNeedles.contains(where: squeezed.contains) { return .themePicker }
        if offerNeedles.contains(where: squeezed.contains) { return .offer }
        return nil
    }

    /// Terminal output without escape sequences, lower-cased, whitespace removed.
    static func normalize(_ text: String) -> String {
        String(String.UnicodeScalarView(stripEscapes(text).lowercased().unicodeScalars.filter {
            !CharacterSet.whitespacesAndNewlines.contains($0)
        }))
    }

    /// Removes CSI, OSC and two-byte escape sequences.
    static func stripEscapes(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        var scalars = text.unicodeScalars.makeIterator()
        while let scalar = scalars.next() {
            guard scalar == "\u{1B}" else {
                out.append(scalar)
                continue
            }
            guard let kind = scalars.next() else { break }
            switch kind {
            case "[":
                // Parameters and intermediates, then one final byte in @...~.
                while let next = scalars.next() {
                    if (0x40...0x7E).contains(next.value) { break }
                }
            case "]":
                // Ends at BEL or ESC \.
                while let next = scalars.next() {
                    if next == "\u{07}" { break }
                    if next == "\u{1B}" { _ = scalars.next(); break }
                }
            default:
                break
            }
        }
        return String(out)
    }
}

/// What the probe does with Claude Code's output: a pure state machine, so
/// it can be tested without a terminal.
public struct ClaudeProbeSession: Sendable {
    public enum Action: Sendable, Hashable {
        /// Type these bytes.
        case send([UInt8])
        /// Stop the probe with this outcome.
        case finish(ClaudeProbeOutcome)
    }

    /// Return, which accepts the theme picker's default.
    public static let returnKey: [UInt8] = [0x0D]
    /// Escape, which declines an offer.
    public static let escapeKey: [UInt8] = [0x1B]
    /// At most this many keys per run, so a screen that keeps redrawing
    /// cannot make the probe type forever.
    public static let maxKeys = 8
    /// The output kept for matching.
    static let maxBuffer = 16 * 1024

    /// Output since the last key, which is what the next decision looks at.
    private var buffer = ""
    /// Keys sent so far.
    public private(set) var keysSent: [[UInt8]] = []

    public init() {}

    /// Feeds a chunk of output and returns what to do, if anything.
    public mutating func receive(_ text: String) -> Action? {
        buffer += text
        if buffer.utf8.count > Self.maxBuffer {
            buffer = String(buffer.suffix(Self.maxBuffer / 2))
        }
        switch ClaudeProbeScreen.classify(buffer) {
        case .login?:
            return .finish(.notLoggedIn)
        case .folderTrust?:
            return .finish(.folderNotTrusted)
        case .themePicker?:
            return press(Self.returnKey)
        case .offer?:
            return press(Self.escapeKey)
        case nil:
            return nil
        }
    }

    private mutating func press(_ key: [UInt8]) -> Action? {
        guard keysSent.count < Self.maxKeys else { return nil }
        keysSent.append(key)
        // The next decision looks only at what the screen draws after this key.
        buffer = ""
        return .send(key)
    }
}

// MARK: - Locating claude and its environment

/// Finds the `claude` executable: `PATH`, then the usual install places.
public struct ClaudeExecutableLocator: Sendable {
    /// Where to look after `PATH`, in order; `~` is expanded.
    public static let fallbackPaths = [
        "~/.local/bin/claude",
        "~/.claude/local/claude",
        "/opt/homebrew/bin/claude",
        "/usr/local/bin/claude",
    ]

    public var searchPath: String?
    public var fallbackPaths: [String]
    public var homeDirectory: String

    public init(
        searchPath: String? = ProcessInfo.processInfo.environment["PATH"],
        fallbackPaths: [String] = ClaudeExecutableLocator.fallbackPaths,
        homeDirectory: String = NSHomeDirectory()
    ) {
        self.searchPath = searchPath
        self.fallbackPaths = fallbackPaths
        self.homeDirectory = homeDirectory
    }

    public func locate() -> URL? {
        let pathEntries = (searchPath ?? "")
            .split(separator: ":", omittingEmptySubsequences: true)
            .map { URL(fileURLWithPath: String($0)).appendingPathComponent("claude").path }
        let fallbacks = fallbackPaths.map { path in
            path.hasPrefix("~/") ? homeDirectory + path.dropFirst() : path
        }
        for candidate in pathEntries + fallbacks where CodexExecutableLocator.isExecutableFile(candidate) {
            return URL(fileURLWithPath: candidate)
        }
        return nil
    }
}

/// The clean environment `claude` runs with: only what a login shell would
/// set, never the helper's own variables (such as `CLAUDECODE` or
/// `ANTHROPIC_API_KEY`, which would change which account answers).
public enum ClaudeProbeEnvironment {
    /// Variables passed through from the helper when set.
    public static let passThrough = ["HOME", "USER", "LOGNAME", "TMPDIR", "LANG", "LC_ALL", "LC_CTYPE"]

    /// The environment for `claude` at `executable`. `PATH` starts with the
    /// executable's own folder, which is where an npm install keeps `node`.
    public static func make(
        from inherited: [String: String] = ProcessInfo.processInfo.environment,
        executable: URL,
        homeDirectory: String = NSHomeDirectory()
    ) -> [String: String] {
        var env: [String: String] = [:]
        for key in passThrough {
            if let value = inherited[key], !value.isEmpty { env[key] = value }
        }
        env["HOME"] = env["HOME"] ?? homeDirectory
        env["LANG"] = env["LANG"] ?? "en_US.UTF-8"
        env["TERM"] = "xterm-256color"
        var path: [String] = []
        for entry in [
            executable.deletingLastPathComponent().path,
            homeDirectory + "/.local/bin",
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin",
            "/usr/sbin",
            "/sbin",
        ] where !path.contains(entry) {
            path.append(entry)
        }
        env["PATH"] = path.joined(separator: ":")
        return env
    }
}

// MARK: - The provider

/// Runs one probe. It reports what happened; the status-line cache it
/// refreshes is read by `ClaudeStatusLineProvider` as usual.
public struct ClaudeProbeProvider: Sendable {
    /// The probe folder, for messages.
    public static let folderHint = "~/Library/Application Support/Limits/probe"
    /// The longest a probe may run.
    public static let defaultTimeout: TimeInterval = 120
    /// The model asked; the smallest one, so each probe costs little.
    public static let model = "haiku"
    /// The one-letter prompt.
    public static let prompt = "x"

    /// The probe's working folder; created with mode 0700 if missing.
    public var workingDirectory: URL
    /// The cache whose change ends the probe.
    public var cacheURL: URL
    /// The executable; `nil` means `ClaudeExecutableLocator().locate()`.
    public var executable: URL?
    public var timeout: TimeInterval
    /// Whether the status line is installed; `false` skips the probe.
    public var statusLineInstalled: @Sendable () -> Bool?
    /// The environment the clean one is built from.
    public var inheritedEnvironment: [String: String]

    public init(
        files: ClaudeStatusLineFiles = .standard(),
        executable: URL? = nil,
        timeout: TimeInterval = ClaudeProbeProvider.defaultTimeout,
        statusLineInstalled: @escaping @Sendable () -> Bool? = { ClaudeStatusLineInstallation.isInstalled() },
        inheritedEnvironment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        self.workingDirectory = files.directory.appendingPathComponent("probe", isDirectory: true)
        self.cacheURL = files.cache
        self.executable = executable
        self.timeout = timeout
        self.statusLineInstalled = statusLineInstalled
        self.inheritedEnvironment = inheritedEnvironment
    }

    /// The arguments after the executable.
    public static let arguments = ["--model", model, prompt]

    /// Runs the probe on a background thread and returns how it ended.
    public func run() async -> ClaudeProbeOutcome {
        await withCheckedContinuation { continuation in
            let probe = self
            Thread.detachNewThread {
                continuation.resume(returning: probe.runBlocking())
            }
        }
    }

    /// Runs the probe on the calling thread, which it blocks for up to `timeout`.
    public func runBlocking() -> ClaudeProbeOutcome {
        if statusLineInstalled() == false { return .statusLineNotInstalled }
        guard let executable = executable ?? ClaudeExecutableLocator(searchPath: inheritedEnvironment["PATH"]).locate() else {
            return .claudeNotFound
        }
        do {
            try FileManager.default.createDirectory(
                at: workingDirectory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: AtomicFile.directoryMode]
            )
        } catch {
            return .spawnFailed("cannot create \(workingDirectory.path): \(error.localizedDescription)")
        }

        let before = CacheStamp(url: cacheURL)
        let environment = ClaudeProbeEnvironment.make(from: inheritedEnvironment, executable: executable)
        let terminal: PseudoTerminalProcess
        do {
            terminal = try PseudoTerminalProcess(
                executable: executable.path,
                arguments: Self.arguments,
                environment: environment,
                workingDirectory: workingDirectory.path
            )
        } catch {
            return .spawnFailed(String(describing: error))
        }
        defer { terminal.terminate() }

        var session = ClaudeProbeSession()
        let deadline = Date().addingTimeInterval(timeout)
        while true {
            if CacheStamp(url: cacheURL) != before { return .updated }
            let remaining = deadline.timeIntervalSinceNow
            if remaining <= 0 { return .timedOut }

            switch terminal.read(timeout: min(remaining, 0.25)) {
            case .data(let bytes):
                switch session.receive(String(decoding: bytes, as: UTF8.self)) {
                case .send(let key)?: terminal.write(key)
                case .finish(let outcome)?: return outcome
                case nil: break
                }
            case .idle:
                break
            case .closed:
                // The reply may have landed just before claude exited.
                if CacheStamp(url: cacheURL) != before { return .updated }
                return .exited(status: terminal.waitForExit(timeout: 2))
            }
        }
    }
}

/// Identifies one version of the cache file. The tee replaces it atomically,
/// so each write gives it a new inode as well as a new modification time.
struct CacheStamp: Equatable {
    var inode: UInt64
    var modified: timespec?

    init?(url: URL) {
        var info = stat()
        guard stat(url.path, &info) == 0 else { return nil }
        inode = UInt64(info.st_ino)
        modified = info.st_mtimespec
    }

    static func == (lhs: CacheStamp, rhs: CacheStamp) -> Bool {
        lhs.inode == rhs.inode
            && lhs.modified?.tv_sec == rhs.modified?.tv_sec
            && lhs.modified?.tv_nsec == rhs.modified?.tv_nsec
    }
}

// MARK: - Pseudo-terminal

/// A child process on a pseudo-terminal from `forkpty`, so Claude Code draws
/// its full interactive UI as it would in Terminal.
final class PseudoTerminalProcess: @unchecked Sendable {
    struct SpawnError: Error, CustomStringConvertible {
        var description: String
    }

    enum ReadResult {
        case data([UInt8])
        case idle
        case closed
    }

    let pid: pid_t
    private let master: Int32
    private var exitStatus: Int32?

    init(
        executable: String,
        arguments: [String],
        environment: [String: String],
        workingDirectory: String,
        columns: UInt16 = 120,
        rows: UInt16 = 40
    ) throws {
        // Everything the child needs is allocated before the fork: after it,
        // the child may only make async-signal-safe calls.
        let path = strdup(executable)
        let directory = strdup(workingDirectory)
        let argv = Self.cStringArray([executable] + arguments)
        let envp = Self.cStringArray(environment.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" })
        defer {
            free(path)
            free(directory)
            Self.freeCStringArray(argv)
            Self.freeCStringArray(envp)
        }

        var size = winsize(ws_row: rows, ws_col: columns, ws_xpixel: 0, ws_ypixel: 0)
        var masterFD: Int32 = -1
        let child = forkpty(&masterFD, nil, nil, &size)
        if child < 0 {
            throw SpawnError(description: "forkpty failed: \(String(cString: strerror(errno)))")
        }
        if child == 0 {
            // Signal masks and ignored signals survive exec, and the thread
            // that forked may block some, so claude would not stop when told.
            var none = sigset_t()
            sigemptyset(&none)
            sigprocmask(SIG_SETMASK, &none, nil)
            for number in [SIGHUP, SIGINT, SIGQUIT, SIGTERM, SIGPIPE, SIGCHLD] {
                signal(number, SIG_DFL)
            }
            if chdir(directory) != 0 { _exit(126) }
            execve(path, argv, envp)
            _exit(127)
        }
        pid = child
        master = masterFD
        _ = fcntl(master, F_SETFD, FD_CLOEXEC)
    }

    deinit {
        terminate()
    }

    func read(timeout: TimeInterval) -> ReadResult {
        var pollFD = pollfd(fd: master, events: Int16(POLLIN), revents: 0)
        let ready = poll(&pollFD, 1, Int32(max(0, timeout) * 1000))
        if ready == 0 || (ready < 0 && errno == EINTR) { return .idle }
        if ready < 0 { return .closed }
        var buffer = [UInt8](repeating: 0, count: 4096)
        let count = buffer.withUnsafeMutableBytes { Darwin.read(master, $0.baseAddress, $0.count) }
        if count > 0 { return .data(Array(buffer[0..<count])) }
        if count < 0 && (errno == EINTR || errno == EAGAIN) { return .idle }
        // 0, or EIO once the child has closed the terminal.
        return .closed
    }

    func write(_ bytes: [UInt8]) {
        var offset = 0
        while offset < bytes.count {
            let written = bytes[offset...].withUnsafeBytes { Darwin.write(master, $0.baseAddress, $0.count) }
            if written < 0 && errno == EINTR { continue }
            if written <= 0 { return }
            offset += written
        }
    }

    /// Waits up to `timeout` for the child to exit and returns its status
    /// (the exit code, or 128 plus the signal), or -1 if it is still running.
    @discardableResult
    func waitForExit(timeout: TimeInterval) -> Int32 {
        if let exitStatus { return exitStatus }
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            var status: Int32 = 0
            let result = waitpid(pid, &status, WNOHANG)
            if result == pid {
                let code = (status & 0x7F) == 0 ? (status >> 8) & 0xFF : 128 + (status & 0x7F)
                exitStatus = code
                return code
            }
            if result < 0 && errno != EINTR {
                exitStatus = -1
                return -1
            }
            usleep(20_000)
        } while Date() < deadline
        return -1
    }

    /// Hangs up and stops the child's process group, waiting briefly before
    /// killing it, and closes the terminal. Safe to call more than once.
    func terminate() {
        if exitStatus == nil {
            kill(-pid, SIGHUP)
            kill(-pid, SIGTERM)
            if waitForExit(timeout: 3) == -1, exitStatus == nil {
                kill(-pid, SIGKILL)
                kill(pid, SIGKILL)
                waitForExit(timeout: 3)
            }
        }
        if !closed {
            close(master)
            closed = true
        }
    }

    private var closed = false

    private static func cStringArray(_ strings: [String]) -> UnsafeMutablePointer<UnsafeMutablePointer<CChar>?> {
        let array = UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>.allocate(capacity: strings.count + 1)
        for (index, string) in strings.enumerated() { array[index] = strdup(string) }
        array[strings.count] = nil
        return array
    }

    private static func freeCStringArray(_ array: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) {
        var index = 0
        while let pointer = array[index] {
            free(pointer)
            index += 1
        }
        array.deallocate()
    }
}
