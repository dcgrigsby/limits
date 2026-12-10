import Foundation
@testable import LimitsCore
import Testing

// The Claude Code status line tee (limits-statusline) and
// ClaudeStatusLineProvider. Every suite name contains "StatusLine" so that
// `swift test --filter StatusLine` runs them all.

/// A status line input as Claude Code sends it, with fields the tee must never
/// keep: session, paths, cost, model, and extra rate-limit fields.
private let sampleInput = """
{
  "hook_event_name": "Status",
  "session_id": "secret-session-id",
  "transcript_path": "/Users/someone/.claude/projects/x/secret.jsonl",
  "cwd": "/Users/someone/secret-project",
  "model": { "id": "claude-opus-5-5", "display_name": "Opus" },
  "workspace": { "current_dir": "/Users/someone/secret-project", "project_dir": "/Users/someone/secret-project" },
  "version": "2.1.0",
  "output_style": { "name": "default" },
  "cost": { "total_cost_usd": 1.23, "total_duration_ms": 45000 },
  "rate_limits": {
    "five_hour": { "used_percentage": 17, "resets_at": 1796940000, "window_label": "secret" },
    "seven_day": { "used_percentage": 20.4, "resets_at": 1797400000 },
    "seven_day_opus": { "used_percentage": 50, "resets_at": 1797400000 },
    "account_email": "someone@example.com"
  }
}
"""

private let capturedAt = Date(timeIntervalSince1970: 1_796_923_800)

/// A fresh folder for one test's files.
private func temporaryFiles() throws -> ClaudeStatusLineFiles {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("limits-statusline-tests-\(UUID().uuidString)", isDirectory: true)
    return ClaudeStatusLineFiles(directory: directory.appendingPathComponent("Limits", isDirectory: true))
}

private func saveOriginal(_ value: JSONValue, in files: ClaudeStatusLineFiles) throws {
    try FileManager.default.createDirectory(at: files.directory, withIntermediateDirectories: true)
    try JSONEncoder().encode(value).write(to: files.original)
}

private func text(_ data: Data) -> String { String(decoding: data, as: UTF8.self) }

@Suite("StatusLine tee: cache")
struct StatusLineCacheTests {
    @Test("only rate_limits (five_hour and seven_day: used_percentage, resets_at) and capturedAt are cached")
    func onlyRateLimitsAndCapturedAt() throws {
        let files = try temporaryFiles()
        _ = StatusLineTee.run(input: Data(sampleInput.utf8), files: files, now: capturedAt)

        let cache = try JSONValue(data: Data(contentsOf: files.cache))
        #expect(cache == [
            "capturedAt": .string(Timestamps.iso8601(capturedAt)),
            "rate_limits": [
                "five_hour": ["used_percentage": 17, "resets_at": 1_796_940_000],
                "seven_day": ["used_percentage": 20.4, "resets_at": 1_797_400_000],
            ],
        ])
        let raw = try String(contentsOf: files.cache, encoding: .utf8)
        for secret in ["secret", "someone", "Opus", "cost", "session", "model", "workspace"] {
            #expect(!raw.contains(secret), "cache leaks \(secret)")
        }
    }

    @Test("the cache is mode 0600 in a 0700 folder, written by rename with no temporary left behind")
    func modeAndAtomicity() throws {
        let files = try temporaryFiles()
        _ = StatusLineTee.run(input: Data(sampleInput.utf8), files: files, now: capturedAt)
        _ = StatusLineTee.run(input: Data(sampleInput.utf8), files: files, now: capturedAt.addingTimeInterval(60))

        let attributes = try FileManager.default.attributesOfItem(atPath: files.cache.path)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
        let folder = try FileManager.default.attributesOfItem(atPath: files.directory.path)
        #expect((folder[.posixPermissions] as? NSNumber)?.intValue == 0o700)
        let names = try FileManager.default.contentsOfDirectory(atPath: files.directory.path)
        #expect(names == ["claude-statusline.json"])
        let cache = try JSONValue(data: Data(contentsOf: files.cache))
        #expect(cache["capturedAt"] == .string(Timestamps.iso8601(capturedAt.addingTimeInterval(60))))
    }

    @Test("an input without rate limits leaves the last cache alone")
    func noRateLimitsKeepsCache() throws {
        let files = try temporaryFiles()
        _ = StatusLineTee.run(input: Data(sampleInput.utf8), files: files, now: capturedAt)
        let before = try Data(contentsOf: files.cache)

        for input in [#"{"model":{"display_name":"Opus"}}"#, #"{"rate_limits":{}}"#,
                      #"{"rate_limits":{"five_hour":{"used_percentage":"17"}}}"#, "not json", ""]
        {
            _ = StatusLineTee.run(input: Data(input.utf8), files: files, now: capturedAt.addingTimeInterval(60))
        }
        #expect(try Data(contentsOf: files.cache) == before)
    }

    @Test("a window without resets_at is cached with used_percentage alone")
    func partialWindow() {
        let input: JSONValue = ["rate_limits": ["seven_day": ["used_percentage": 3, "resets_at": "soon"]]]
        #expect(StatusLineTee.cacheDocument(from: input, capturedAt: capturedAt) == [
            "capturedAt": .string(Timestamps.iso8601(capturedAt)),
            "rate_limits": ["seven_day": ["used_percentage": 3]],
        ])
    }

    @Test("an unwritable folder does not break the status line")
    func unwritableFolder() throws {
        let blocker = FileManager.default.temporaryDirectory
            .appendingPathComponent("limits-statusline-blocker-\(UUID().uuidString)")
        try Data().write(to: blocker)
        let files = ClaudeStatusLineFiles(directory: blocker.appendingPathComponent("Limits"))
        let result = StatusLineTee.run(input: Data(sampleInput.utf8), files: files, now: capturedAt)
        #expect(text(result.stdout) == "Claude · 5h 83% · 7d 80%\n")
        #expect(result.exitCode == 0)
    }
}

@Suite("StatusLine tee: original command")
struct StatusLineOriginalCommandTests {
    @Test("the original command gets the same stdin, and its stdout and exit code pass through")
    func passThrough() throws {
        let files = try temporaryFiles()
        try saveOriginal(["type": "command", "command": "cat; printf '<end>'; exit 7", "padding": 0], in: files)
        let input = Data(sampleInput.utf8)

        let result = StatusLineTee.run(input: input, files: files, now: capturedAt)
        #expect(result.stdout == input + Data("<end>".utf8))
        #expect(result.exitCode == 7)
        #expect(FileManager.default.fileExists(atPath: files.cache.path))
    }

    @Test("output passes through unchanged, including a missing newline and non-UTF-8 bytes")
    func outputUnchanged() throws {
        let files = try temporaryFiles()
        try saveOriginal(["type": "command", "command": #"printf '\033[1mbold\033[0m \377'"#], in: files)
        let result = StatusLineTee.run(input: Data(sampleInput.utf8), files: files, now: capturedAt)
        #expect(result.stdout == Data([0x1B] + Array("[1mbold".utf8) + [0x1B] + Array("[0m ".utf8) + [0xFF]))
        #expect(result.exitCode == 0)
    }

    @Test("a large stdin reaches a command that reads it, and one that ignores it still runs")
    func largeInput() throws {
        let files = try temporaryFiles()
        let big = Data(repeating: UInt8(ascii: "x"), count: 1_000_000)
        try saveOriginal(["command": "wc -c | tr -d ' '"], in: files)
        #expect(text(StatusLineTee.run(input: big, files: files, now: capturedAt).stdout) == "1000000\n")

        try saveOriginal(["command": "echo ignored"], in: files)
        let ignored = StatusLineTee.run(input: big, files: files, now: capturedAt)
        #expect(text(ignored.stdout) == "ignored\n")
        #expect(ignored.exitCode == 0)
    }

    @Test("a slow original command is cut off at 2 s and the fallback line is printed")
    func slowCommandTimesOut() throws {
        let files = try temporaryFiles()
        try saveOriginal(["type": "command", "command": "echo partial; sleep 30"], in: files)

        let started = Date()
        let result = StatusLineTee.run(input: Data(sampleInput.utf8), files: files, now: capturedAt)
        let elapsed = Date().timeIntervalSince(started)

        #expect(StatusLineTee.originalCommandTimeout == 2)
        #expect(elapsed >= 1.9 && elapsed < 3, "took \(elapsed) s")
        #expect(text(result.stdout) == "Claude · 5h 83% · 7d 80%\n")
        #expect(result.exitCode == 0)
    }

    @Test("a timeout kills the command's whole process group")
    func timeoutKillsChildren() throws {
        let marker = FileManager.default.temporaryDirectory
            .appendingPathComponent("limits-statusline-orphan-\(UUID().uuidString)")
        let result = ShellCommand.run("(sleep 1; touch '\(marker.path)') & wait", stdin: Data(), timeout: 0.3)
        #expect(result == .failure(.timedOut))
        Thread.sleep(forTimeInterval: 1.5)
        #expect(!FileManager.default.fileExists(atPath: marker.path))
    }

    @Test("a command killed by a signal reports 128 plus the signal")
    func signalExitCode() {
        #expect(ShellCommand.run("kill -TERM $$", stdin: Data(), timeout: 2)
            == .success(ShellCommand.Output(stdout: Data(), exitCode: 128 + SIGTERM)))
    }

    @Test("a missing, empty, malformed or self-referencing original falls back to the usage line",
          arguments: [
              nil,
              JSONValue.null,
              ["type": "command", "command": "  "],
              ["type": "static", "command": "echo nope"],
              "echo nope",
              ["type": "command", "command": "/Applications/Limits.app/Contents/Helpers/limits-statusline"],
              ["type": "command", "command": "'/Users/x/My Apps/limits-statusline' --flag"],
          ] as [JSONValue?])
    func fallbackWithoutUsableOriginal(original: JSONValue?) throws {
        let files = try temporaryFiles()
        if let original { try saveOriginal(original, in: files) }
        let result = StatusLineTee.run(input: Data(sampleInput.utf8), files: files, now: capturedAt)
        #expect(text(result.stdout) == "Claude · 5h 83% · 7d 80%\n")
        #expect(result.exitCode == 0)
    }

    @Test("an original file that is not JSON is ignored")
    func originalNotJSON() throws {
        let files = try temporaryFiles()
        try FileManager.default.createDirectory(at: files.directory, withIntermediateDirectories: true)
        try Data("echo hi".utf8).write(to: files.original)
        #expect(StatusLineTee.originalCommand(at: files.original) == nil)
    }
}

@Suite("StatusLine tee: fallback line")
struct StatusLineFallbackTests {
    @Test("percent left for the windows present, else the model name, else Claude")
    func fallbackLine() throws {
        #expect(StatusLineTee.fallbackLine(for: try JSONValue(data: Data(sampleInput.utf8)))
            == "Claude · 5h 83% · 7d 80%")
        #expect(StatusLineTee.fallbackLine(for: ["rate_limits": ["seven_day": ["used_percentage": 120]]])
            == "Claude · 7d 0%")
        #expect(StatusLineTee.fallbackLine(for: ["rate_limits": ["five_hour": ["used_percentage": 0.4]]])
            == "Claude · 5h 100%")
        #expect(StatusLineTee.fallbackLine(for: ["model": ["display_name": "Opus"], "rate_limits": [:]]) == "Opus")
        #expect(StatusLineTee.fallbackLine(for: ["model": ["display_name": ""]]) == "Claude")
        #expect(StatusLineTee.fallbackLine(for: nil) == "Claude")
    }
}

@Suite("StatusLine provider")
struct ClaudeStatusLineProviderTests {
    @Test("reports no_statusline_yet when the cache is missing")
    func missingCache() throws {
        let files = try temporaryFiles()
        let result = ClaudeStatusLineProvider(cacheURL: files.cache).fetch()
        #expect(result == .failure(.noStatusLineYet))
        #expect(ClaudeStatusLineError.noStatusLineYet.code == "no_statusline_yet")
    }

    @Test("normalizes the tee's cache and uses capturedAt as fetchedAt")
    func readsTeeCache() throws {
        let files = try temporaryFiles()
        _ = StatusLineTee.run(input: Data(sampleInput.utf8), files: files, now: capturedAt)

        let snapshot = try ClaudeStatusLineProvider(cacheURL: files.cache).fetch().get()
        #expect(snapshot.source == "claude-statusline")
        #expect(snapshot.fetchedAt.map { abs($0.timeIntervalSince(capturedAt)) < 0.001 } == true)
        #expect(snapshot.error == nil)
        #expect(snapshot.windows.map(\.id) == ["claude:five_hour", "claude:seven_day"])
        #expect(snapshot.windows.map(\.label) == ["5h", "7d"])
        #expect(snapshot.windows.map(\.remainingPercent) == [83, 79.6])
        #expect(snapshot.windows.map(\.resetsAt) == [
            Date(timeIntervalSince1970: 1_796_940_000), Date(timeIntervalSince1970: 1_797_400_000),
        ])
        #expect(snapshot == ProviderSnapshot(
            windows: ClaudeNormalizer.normalize(statusLineRateLimits: try JSONValue(data: Data(sampleInput.utf8))["rate_limits"]).windows,
            fetchedAt: snapshot.fetchedAt,
            source: "claude-statusline"
        ))
    }

    @Test("an unreadable or windowless cache is an error, not empty data")
    func badCache() throws {
        let files = try temporaryFiles()
        try FileManager.default.createDirectory(at: files.directory, withIntermediateDirectories: true)
        let provider = ClaudeStatusLineProvider(cacheURL: files.cache)

        try Data("{".utf8).write(to: files.cache)
        #expect(provider.fetch() == .failure(.invalidCache))
        try Data("[]".utf8).write(to: files.cache)
        #expect(provider.fetch() == .failure(.invalidCache))
        try Data(#"{"capturedAt":"2026-12-10T17:30:00.000Z","rate_limits":{}}"#.utf8).write(to: files.cache)
        #expect(provider.fetch() == .failure(.noWindows))
        #expect(ClaudeStatusLineError.noWindows.code == "no_windows")
    }

    @Test("a cache without capturedAt still reports windows, with no fetch time")
    func noCapturedAt() throws {
        let files = try temporaryFiles()
        try StatusLineTee.writeCache(["rate_limits": ["five_hour": ["used_percentage": 10]]], to: files)
        let snapshot = try ClaudeStatusLineProvider(cacheURL: files.cache).fetch().get()
        #expect(snapshot.windows.count == 1)
        #expect(snapshot.fetchedAt == nil)
    }

    @Test("the standard folder is Application Support/Limits, or LIMITS_SUPPORT_DIR")
    func standardFiles() {
        let standard = ClaudeStatusLineFiles.standard(environment: [:])
        #expect(standard.directory.path.hasSuffix("/Library/Application Support/Limits"))
        #expect(standard.cache.lastPathComponent == "claude-statusline.json")
        #expect(standard.original.lastPathComponent == "claude-statusline-original.json")
        #expect(ClaudeStatusLineFiles.standard(environment: ["LIMITS_SUPPORT_DIR": "/tmp/x"]).directory.path == "/tmp/x")
    }
}
