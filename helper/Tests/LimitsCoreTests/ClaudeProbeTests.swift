import Foundation
@testable import LimitsCore
import Testing

// The opt-in Claude probe. Every suite name contains "Probe" so that
// `swift test --filter Probe` runs them all. The process tests run a fake
// `claude` (a shell script) on a real pseudo-terminal, so no request is sent.

private func temporaryRoot() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("limits-probe-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

/// Writes an executable fake `claude` into `root/bin`. It runs in
/// `root/probe`, so it reaches the cache as `../claude-statusline.json` and
/// records what it read in `../typed`.
private func fakeClaude(in root: URL, script: String) throws -> URL {
    let bin = root.appendingPathComponent("bin", isDirectory: true)
    try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
    let url = bin.appendingPathComponent("claude")
    try ("#!/bin/sh\n" + script).write(to: url, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    return url
}

private let writeCache = """
printf '{"rate_limits":{"five_hour":{"used_percentage":12,"resets_at":1796940000}},"capturedAt":"2026-12-10T19:00:00Z"}' > ../claude-statusline.tmp
mv ../claude-statusline.tmp ../claude-statusline.json
"""

/// Reads one key and records it in hex in `../typed`. The terminal is put
/// in raw mode first (`rawMode`), as Claude Code does before drawing, so
/// Return arrives as 0d.
private let rawMode = "stty raw -echo\n"
private let readOneKey = """
dd bs=1 count=1 2>/dev/null | od -An -tx1 | tr -d ' \\n' >> ../typed
"""

private func probe(root: URL, executable: URL, timeout: TimeInterval = 10, installed: Bool? = true) -> ClaudeProbeProvider {
    ClaudeProbeProvider(
        files: ClaudeStatusLineFiles(directory: root),
        executable: executable,
        timeout: timeout,
        statusLineInstalled: { installed },
        inheritedEnvironment: [
            "HOME": root.path,
            "PATH": "/usr/bin:/bin",
            "ANTHROPIC_API_KEY": "must-not-leak",
            "CLAUDECODE": "1",
        ]
    )
}

private func typed(_ root: URL) -> String {
    (try? String(contentsOf: root.appendingPathComponent("typed"), encoding: .utf8)) ?? ""
}

@Suite("Probe screens")
struct ProbeScreenTests {
    @Test("login screens are recognised, including through escape codes and cursor moves")
    func login() {
        #expect(ClaudeProbeScreen.classify("Select login method:\r\n 1. Claude account with subscription") == .login)
        #expect(ClaudeProbeScreen.classify("\u{1B}[1mSelect\u{1B}[1Clogin\u{1B}[0m method") == .login)
        #expect(ClaudeProbeScreen.classify("Invalid API key · Please run /login") == .login)
        #expect(ClaudeProbeScreen.classify("OAuth token has expired.") == .login)
    }

    @Test("the folder-trust dialog is recognised")
    func trust() {
        #expect(ClaudeProbeScreen.classify("Do you trust the files in this folder?") == .folderTrust)
        #expect(ClaudeProbeScreen.classify("Quick safety check: Is this a project you created or one you trust?") == .folderTrust)
    }

    @Test("login and trust win over offers and the theme picker on the same screen")
    func priority() {
        #expect(ClaudeProbeScreen.classify("Choose the text style\nSelect login method") == .login)
        #expect(ClaudeProbeScreen.classify("Do you trust the files in this folder? Esc to cancel") == .folderTrust)
    }

    @Test("the theme picker and other offers are recognised")
    func themeAndOffers() {
        #expect(ClaudeProbeScreen.classify("Choose the text style that looks best with your terminal") == .themePicker)
        #expect(ClaudeProbeScreen.classify("Use Claude Code's terminal setup? Enter to confirm · Esc to skip") == .offer)
        #expect(ClaudeProbeScreen.classify("Would you like to enable notifications?") == .offer)
    }

    @Test("the normal prompt and a running request are left alone")
    func ordinary() {
        #expect(ClaudeProbeScreen.classify("> x\n✻ Thinking… (esc to interrupt)") == nil)
        #expect(ClaudeProbeScreen.classify("Hello! How can I help?") == nil)
    }

    @Test("escape sequences are stripped")
    func stripping() {
        #expect(ClaudeProbeScreen.stripEscapes("\u{1B}]0;title\u{07}a\u{1B}[38;5;2mb\u{1B}[?25hc\u{1B}=") == "abc")
    }
}

@Suite("Probe session")
struct ProbeSessionTests {
    @Test("the theme picker gets Return and an offer gets Escape, once per screen")
    func keys() {
        var session = ClaudeProbeSession()
        #expect(session.receive("Choose the text style") == .send([0x0D]))
        #expect(session.receive("…") == nil)
        #expect(session.receive("Would you like to") == .send([0x1B]))
        #expect(session.receive("plain output") == nil)
        #expect(session.keysSent == [[0x0D], [0x1B]])
    }

    @Test("a screen split across chunks is still recognised")
    func split() {
        var session = ClaudeProbeSession()
        #expect(session.receive("Do you trust the fi") == nil)
        #expect(session.receive("les in this folder?") == .finish(.folderNotTrusted))
    }

    @Test("login finishes without a key")
    func login() {
        var session = ClaudeProbeSession()
        #expect(session.receive("Select login method") == .finish(.notLoggedIn))
        #expect(session.keysSent.isEmpty)
    }

    @Test("keys stop after the cap")
    func cap() {
        var session = ClaudeProbeSession()
        for _ in 0..<ClaudeProbeSession.maxKeys { #expect(session.receive("Esc to skip") == .send([0x1B])) }
        #expect(session.receive("Esc to skip") == nil)
    }
}

@Suite("Probe schedule and settings")
struct ProbeScheduleTests {
    @Test("the default is every 10 minutes, about 144 requests a day")
    func defaults() {
        #expect(ClaudeProbeSchedule.defaultInterval == 600)
        #expect(ClaudeProbeSchedule.requestsPerDay(interval: 600) == 144)
        #expect(ClaudeProbeSchedule.requestsPerDay(interval: 1800) == 48)
        #expect(ClaudeProbeSchedule.costDescription(interval: 600).contains("about 144 small requests a day"))
    }

    @Test("the cadence is clamped to 5 minutes")
    func clamp() {
        #expect(ClaudeProbeSchedule.clamped(10) == 300)
        #expect(ClaudeProbeSchedule.clamped(.nan) == 600)
        #expect(OptIns(claudeProbeInterval: 1).claudeProbeInterval == 300)
    }

    @Test("a probe is due once the interval, less the slack, has passed")
    func due() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        #expect(ClaudeProbeSchedule.isDue(lastRunAt: nil, interval: 600, now: start))
        #expect(!ClaudeProbeSchedule.isDue(lastRunAt: start, interval: 600, now: start.addingTimeInterval(500)))
        #expect(ClaudeProbeSchedule.isDue(lastRunAt: start, interval: 600, now: start.addingTimeInterval(590)))
    }

    @Test("the probe is off by default and an old settings file gets the default cadence")
    func settings() throws {
        #expect(LimitsSettings.defaults.optIns.claudeProbe == false)
        let old = #"{"schemaVersion":1,"optIns":{"claudeProbe":true}}"#
        let settings = try JSONDecoder().decode(LimitsSettings.self, from: Data(old.utf8))
        #expect(settings.optIns.claudeProbe)
        #expect(settings.optIns.claudeProbeInterval == 600)
        let round = try JSONDecoder().decode(
            LimitsSettings.self,
            from: JSONEncoder().encode(LimitsSettings(optIns: OptIns(claudeProbe: true, claudeProbeInterval: 1800)))
        )
        #expect(round.optIns.claudeProbeInterval == 1800)
    }
}

@Suite("Probe environment and locator")
struct ProbeEnvironmentTests {
    @Test("the environment is clean: no API key, no Claude Code variables, the executable's folder on PATH")
    func clean() {
        let env = ClaudeProbeEnvironment.make(
            from: ["HOME": "/Users/x", "USER": "x", "ANTHROPIC_API_KEY": "k", "CLAUDECODE": "1", "PATH": "/weird", "FOO": "bar"],
            executable: URL(fileURLWithPath: "/opt/node/bin/claude"),
            homeDirectory: "/Users/x"
        )
        #expect(env["ANTHROPIC_API_KEY"] == nil)
        #expect(env["CLAUDECODE"] == nil)
        #expect(env["FOO"] == nil)
        #expect(env["HOME"] == "/Users/x")
        #expect(env["TERM"] == "xterm-256color")
        #expect(env["PATH"]?.hasPrefix("/opt/node/bin:/Users/x/.local/bin:") == true)
        #expect(env["PATH"]?.contains("/weird") == false)
    }

    @Test("claude is found on PATH, then in ~/.local/bin")
    func locate() throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let exe = try fakeClaude(in: root, script: "exit 0\n")
        #expect(ClaudeExecutableLocator(searchPath: exe.deletingLastPathComponent().path, fallbackPaths: []).locate() == exe)
        let local = root.appendingPathComponent(".local/bin", isDirectory: true)
        try FileManager.default.createDirectory(at: local, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: exe, to: local.appendingPathComponent("claude"))
        let found = ClaudeExecutableLocator(searchPath: "/nonexistent", homeDirectory: root.path).locate()
        #expect(found?.path == local.appendingPathComponent("claude").path)
        #expect(ClaudeExecutableLocator(searchPath: "", fallbackPaths: []).locate() == nil)
    }
}

@Suite("Probe process", .serialized)
struct ProbeProcessTests {
    @Test("accepts the theme screen, declines an offer, and stops when the cache updates")
    func updates() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let exe = try fakeClaude(in: root, script: """
        printf '%s\\n' "$*" > ../args
        env > ../env
        pwd -P > ../cwd
        \(rawMode)
        printf 'Choose the text style that looks best with your terminal\\r\\n'
        \(readOneKey)
        printf 'Use terminal setup? Enter to confirm \\033[1mEsc\\033[0m to skip\\r\\n'
        \(readOneKey)
        printf '> x\\r\\n(esc to interrupt)\\r\\n'
        \(writeCache)
        sleep 30
        """)
        let started = Date()
        let outcome = await probe(root: root, executable: exe).run()
        #expect(outcome == .updated)
        #expect(Date().timeIntervalSince(started) < 8)
        #expect(typed(root) == "0d1b")
        let args = try String(contentsOf: root.appendingPathComponent("args"), encoding: .utf8)
        #expect(args == "--model haiku x\n")
        let cwd = try String(contentsOf: root.appendingPathComponent("cwd"), encoding: .utf8)
        // pwd -P resolves /var to /private/var.
        #expect(cwd.trimmingCharacters(in: .newlines).hasSuffix(root.lastPathComponent + "/probe"))
        let env = try String(contentsOf: root.appendingPathComponent("env"), encoding: .utf8)
        #expect(!env.contains("must-not-leak"))
        #expect(!env.contains("CLAUDECODE"))
        #expect(env.contains("TERM=xterm-256color"))
        let mode = try FileManager.default.attributesOfItem(atPath: root.appendingPathComponent("probe").path)[.posixPermissions] as? Int
        #expect(mode == 0o700)
    }

    @Test("a login prompt is reported as not_logged_in and never answered")
    func login() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let exe = try fakeClaude(in: root, script: """
        \(rawMode)
        printf 'Select login method:\\r\\n  1. Claude account with subscription\\r\\nEsc to cancel\\r\\n'
        \(readOneKey)
        """)
        let outcome = await probe(root: root, executable: exe).run()
        #expect(outcome == .notLoggedIn)
        #expect(outcome.code == "not_logged_in")
        // The hang-up ends `dd` with nothing typed.
        try await Task.sleep(for: .milliseconds(300))
        #expect(typed(root) == "")
    }

    @Test("a folder-trust prompt is reported as folder_not_trusted and never answered")
    func trust() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let exe = try fakeClaude(in: root, script: """
        \(rawMode)
        printf 'Do you trust the files in this folder?\\r\\n 1. Yes, proceed\\r\\n 2. No, exit\\r\\nEnter to confirm · Esc to exit\\r\\n'
        \(readOneKey)
        """)
        let outcome = await probe(root: root, executable: exe).run()
        #expect(outcome == .folderNotTrusted)
        #expect(outcome.code == "folder_not_trusted")
        try await Task.sleep(for: .milliseconds(300))
        #expect(typed(root) == "")
    }

    @Test("stops at the time limit and kills claude")
    func timeout() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let exe = try fakeClaude(in: root, script: """
        echo $$ > ../pid
        printf 'Hello\\r\\n'
        sleep 60
        """)
        let started = Date()
        let outcome = await probe(root: root, executable: exe, timeout: 1.5).run()
        #expect(outcome == .timedOut)
        #expect(Date().timeIntervalSince(started) < 6)
        let pid = try #require(Int32(String(contentsOf: root.appendingPathComponent("pid"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)))
        #expect(kill(pid, 0) != 0)
    }

    @Test("an early exit is reported with its status")
    func exited() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let exe = try fakeClaude(in: root, script: "printf 'bye\\r\\n'\nexit 3\n")
        #expect(await probe(root: root, executable: exe).run() == .exited(status: 3))
    }

    @Test("without the status line installed, claude is never started")
    func notInstalled() async throws {
        let root = try temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let exe = try fakeClaude(in: root, script: "touch ../ran\n")
        #expect(await probe(root: root, executable: exe, installed: false).run() == .statusLineNotInstalled)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("ran").path))
    }
}
