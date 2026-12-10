import Darwin
import Foundation

/// The logic of `limits-statusline`, the command Claude Code runs to draw its
/// status line. Each run:
/// 1. reads Claude Code's status line JSON from stdin;
/// 2. caches `rate_limits` (only `five_hour` and `seven_day`, each with only
///    `used_percentage` and `resets_at`) plus `capturedAt`, with mode 0600 and
///    an atomic rename, for `ClaudeStatusLineProvider`;
/// 3. runs the user's original status line command, if the installer saved
///    one, with the same stdin, and forwards its stdout and exit code;
/// 4. otherwise, or when that command fails to start or runs past 2 s, prints
///    a short line such as `Claude · 5h 83% · 7d 80%`.
///
/// Nothing else from the input is read or stored. The model's display name is
/// read only to print the fallback line when there are no rate limits.
public enum StatusLineTee {
    /// How long the original command may run.
    public static let originalCommandTimeout: TimeInterval = 2

    /// The windows cached, in this order.
    static let windowKeys = ["five_hour", "seven_day"]
    /// The fields cached for each window.
    static let windowFields = ["used_percentage", "resets_at"]

    /// What to write to stdout and the exit code.
    public struct Result: Sendable, Hashable {
        public var stdout: Data
        public var exitCode: Int32

        public init(stdout: Data, exitCode: Int32) {
            self.stdout = stdout
            self.exitCode = exitCode
        }
    }

    /// Runs the tee on Claude Code's stdin. Failing to write the cache never
    /// breaks the status line.
    public static func run(
        input: Data,
        files: ClaudeStatusLineFiles = .standard(),
        now: Date = Date(),
        timeout: TimeInterval = originalCommandTimeout
    ) -> Result {
        let parsed = try? JSONValue(data: input)
        if let parsed, let cache = cacheDocument(from: parsed, capturedAt: now) {
            try? writeCache(cache, to: files)
        }

        if let command = originalCommand(at: files.original),
           case let .success(output) = ShellCommand.run(command, stdin: input, timeout: timeout)
        {
            return Result(stdout: output.stdout, exitCode: output.exitCode)
        }
        return Result(stdout: Data((fallbackLine(for: parsed) + "\n").utf8), exitCode: 0)
    }

    // MARK: - Cache

    /// The cache document for one status line input: `rate_limits` cut down
    /// to the known windows and fields, plus `capturedAt` in ISO 8601. `nil`
    /// when the input has no window with a numeric `used_percentage`, so a
    /// run without rate limits keeps the last good cache.
    public static func cacheDocument(from input: JSONValue, capturedAt: Date) -> JSONValue? {
        var rateLimits: [String: JSONValue] = [:]
        for key in windowKeys {
            guard let window = input["rate_limits"]?[key],
                  case .number? = window["used_percentage"] else { continue }
            var kept: [String: JSONValue] = [:]
            for field in windowFields {
                if case let .number(value)? = window[field] { kept[field] = .number(value) }
            }
            rateLimits[key] = .object(kept)
        }
        guard !rateLimits.isEmpty else { return nil }
        return .object([
            "rate_limits": .object(rateLimits),
            "capturedAt": .string(Timestamps.iso8601(capturedAt)),
        ])
    }

    /// Writes the cache atomically with mode 0600, creating the folder with
    /// mode 0700 when it is missing.
    public static func writeCache(_ document: JSONValue, to files: ClaudeStatusLineFiles) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try writeAtomically(try encoder.encode(document), to: files.cache)
    }

    /// Writes a temporary file in the destination's folder, with mode 0600
    /// from the start, then renames it over the destination.
    static func writeAtomically(_ data: Data, to url: URL) throws {
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        let temporary = directory.appendingPathComponent(
            ".\(url.lastPathComponent).\(getpid()).\(UInt32.random(in: 0...UInt32.max)).tmp"
        )
        let fd = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw posixError() }
        var ok = fchmod(fd, 0o600) == 0
        if ok {
            ok = data.withUnsafeBytes { buffer in
                var offset = 0
                while offset < buffer.count {
                    let count = write(fd, buffer.baseAddress! + offset, buffer.count - offset)
                    if count < 0 {
                        if errno == EINTR { continue }
                        return false
                    }
                    offset += count
                }
                return true
            }
        }
        if ok { ok = fsync(fd) == 0 }
        let error = ok ? nil : posixError()
        close(fd)
        if ok, rename(temporary.path, url.path) == 0 { return }
        let renameError = error ?? posixError()
        unlink(temporary.path)
        throw renameError
    }

    private static func posixError() -> Error {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }

    // MARK: - Original command

    /// The command from the saved original `statusLine` value: an object with
    /// a non-empty `command` and a `type` of `command` (or no `type`). `nil`
    /// when the file is missing, unreadable, holds anything else, or points
    /// back at `limits-statusline`, which would run itself forever.
    public static func originalCommand(at url: URL) -> String? {
        guard let data = try? Data(contentsOf: url),
              let saved = try? JSONValue(data: data),
              let command = saved["command"]?.stringValue,
              !command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        if let type = saved["type"], type.stringValue != "command" { return nil }
        if refersToSelf(command) { return nil }
        return command
    }

    /// True when the command's first word is a `limits-statusline` executable.
    static func refersToSelf(_ command: String) -> Bool {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        let first: Substring
        if let quote = trimmed.first, quote == "\"" || quote == "'" {
            first = trimmed.dropFirst().prefix { $0 != quote }
        } else {
            first = trimmed.prefix { !$0.isWhitespace }
        }
        return (String(first) as NSString).lastPathComponent == "limits-statusline"
    }

    // MARK: - Fallback line

    /// `Claude · 5h 83% · 7d 80%`, in percent left, for the windows present;
    /// the model's display name when there are none; `Claude` when the input
    /// has neither.
    public static func fallbackLine(for input: JSONValue?) -> String {
        var parts: [String] = []
        for key in windowKeys {
            guard case let .number(used)? = input?["rate_limits"]?[key]?["used_percentage"],
                  used.isFinite else { continue }
            let left = Int((100 - Windows.clampPercent(used)).rounded(.toNearestOrAwayFromZero))
            parts.append("\(Windows.label(minutes: key == "five_hour" ? 300 : 10080)) \(left)%")
        }
        if !parts.isEmpty { return (["Claude"] + parts).joined(separator: " · ") }
        if let name = input?["model"]?["display_name"]?.stringValue?
            .trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty
        {
            return name
        }
        return "Claude"
    }
}
