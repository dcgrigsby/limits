import Foundation
@testable import LimitsCore
import Testing

// CodexAppServerProvider against helper/Fixtures/fake-codex/codex, a shell
// script that plays `codex app-server` and answers from the sanitized
// fixture. Suite names contain "Codex", so `swift test --filter Codex` runs
// them with the normalizer's Codex tests.

/// The fake executable.
let fakeCodexURL = fixtureURL("fake-codex/codex")

/// The account ID the fake puts in its read result.
let fakeAccountID = "acct-FAKE-SECRET-0001"

/// A provider that runs the fake in `mode` and finds nothing else.
func fakeProvider(
    mode: String,
    log: URL? = nil,
    timeout: Duration = .seconds(10)
) -> CodexAppServerProvider {
    var environment = ["PATH": "/usr/bin:/bin", "FAKE_CODEX_MODE": mode]
    if let log { environment["FAKE_CODEX_LOG"] = log.path }
    return CodexAppServerProvider(
        executableOverride: fakeCodexURL.path,
        timeout: timeout,
        environment: environment,
        fallbackPaths: []
    )
}

/// Runs `fetch` and returns its error code, or `nil` when it succeeded.
func fetchErrorCode(_ provider: CodexAppServerProvider) async -> CodexAppServerErrorCode? {
    do {
        _ = try await provider.fetch()
        return nil
    } catch {
        return error.code
    }
}

/// A fresh temporary directory.
func makeTemporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("limits-codex-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

/// Writes an executable file.
@discardableResult
func makeExecutable(at url: URL, contents: String = "#!/bin/sh\nexit 0\n") throws -> URL {
    try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true
    )
    try contents.write(to: url, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    return url
}

@Suite("Codex app-server provider: success")
struct CodexAppServerSuccessTests {
    @Test("the fake app-server's fixture response produces normalized windows")
    func fixtureWindows() async throws {
        let usage = try await fakeProvider(mode: "ok").fetch()
        #expect(usage.plan == "plus")
        #expect(usage.windows.count == 1)
        let window = try #require(usage.windows.first)
        #expect(window.id == "codex:10080")
        #expect(window.label == "7d")
        #expect(window.minutes == 10080)
        #expect(window.scope == nil)
        #expect(window.usedPercent == 76)
        #expect(window.remainingPercent == 24)
        #expect(window.resetsAt == Date(timeIntervalSince1970: 1_796_888_302))
    }

    @Test("the result matches CodexNormalizer on the same fixture")
    func matchesNormalizer() async throws {
        let usage = try await fakeProvider(mode: "ok").fetch()
        let direct = try CodexNormalizer.normalize(
            data: Data(contentsOf: fixtureURL("codex-app-server.sanitized.json"))
        )
        #expect(usage == direct)
    }

    @Test("it sends initialize with clientInfo name limits, then initialized, then the read with id 2")
    func requestSequence() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let log = directory.appendingPathComponent("requests.jsonl")

        _ = try await fakeProvider(mode: "ok", log: log).fetch()

        let requests = try String(contentsOf: log, encoding: .utf8)
            .split(separator: "\n")
            .map { try JSONValue(data: Data($0.utf8)) }
        #expect(requests.map { $0["method"]?.stringValue } == ["initialize", "initialized", "account/rateLimits/read"])
        #expect(requests.map { $0["id"]?.integerValue } == [1, nil, 2])
        #expect(requests.first?["params"]?["clientInfo"]?["name"]?.stringValue == "limits")
    }

    @Test("non-JSON lines, notifications, server requests and other ids are skipped")
    func skipsNoise() async throws {
        let usage = try await fakeProvider(mode: "noise").fetch()
        #expect(usage.windows.map(\.label) == ["7d"])
    }

    @Test("a snapshot carries the windows, plan, time and source")
    func snapshot() async throws {
        let now = Date(timeIntervalSince1970: 1_796_745_600)
        let snapshot = try await fakeProvider(mode: "ok").snapshot(fetchedAt: now)
        #expect(snapshot.windows.map(\.id) == ["codex:10080"])
        #expect(snapshot.plan == "plus")
        #expect(snapshot.fetchedAt == now)
        #expect(snapshot.source == "codex-app-server")
        #expect(snapshot.error == nil)
    }
}

@Suite("Codex app-server provider: privacy")
struct CodexAppServerPrivacyTests {
    @Test("no account identifiers are stored")
    func noAccountIdentifiers() async throws {
        let snapshot = try await fakeProvider(mode: "ok").snapshot()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let stored = String(decoding: try encoder.encode(snapshot), as: UTF8.self)
        #expect(!stored.contains(fakeAccountID))
        #expect(!stored.lowercased().contains("account"))
        let usage = try await fakeProvider(mode: "ok").fetch()
        #expect(!String(describing: usage).contains(fakeAccountID))
    }

    @Test("an error detail never holds the account ID")
    func noAccountIdentifiersInErrors() async throws {
        do {
            _ = try await fakeProvider(mode: "empty").fetch()
            Issue.record("expected no_windows")
        } catch {
            #expect(error.code == .noWindows)
            #expect(!(error.detail ?? "").contains(fakeAccountID))
        }
    }
}

@Suite("Codex app-server provider: error codes")
struct CodexAppServerErrorTests {
    @Test("no codex anywhere gives codex_not_found")
    func notFound() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let provider = CodexAppServerProvider(
            environment: ["PATH": directory.path],
            fallbackPaths: [directory.appendingPathComponent("missing/codex").path]
        )
        #expect(await fetchErrorCode(provider) == .codexNotFound)
    }

    @Test("an override that is not executable gives codex_not_found")
    func badOverride() async throws {
        let provider = CodexAppServerProvider(
            executableOverride: "/nonexistent/limits-tests/codex",
            environment: ["PATH": fakeCodexURL.deletingLastPathComponent().path],
            fallbackPaths: []
        )
        #expect(await fetchErrorCode(provider) == .codexNotFound)
    }

    @Test("a codex that cannot be started gives spawn_failed")
    func spawnFailed() async throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        // Executable bit set, but neither a Mach-O file nor a script.
        let broken = try makeExecutable(
            at: directory.appendingPathComponent("codex"),
            contents: "\u{7F}\u{01}\u{02}\u{03} not a program\n"
        )
        let provider = CodexAppServerProvider(
            executableOverride: broken.path,
            environment: ["PATH": "/usr/bin:/bin"],
            fallbackPaths: []
        )
        #expect(await fetchErrorCode(provider) == .spawnFailed)
    }

    @Test("a server that quits before answering gives exited")
    func exited() async {
        #expect(await fetchErrorCode(fakeProvider(mode: "exit")) == .exited)
    }

    @Test("an error reply to initialize gives init_failed")
    func initFailed() async throws {
        do {
            _ = try await fakeProvider(mode: "init_error").fetch()
            Issue.record("expected init_failed")
        } catch {
            #expect(error.code == .initFailed)
            #expect(error.detail == "not signed in")
        }
    }

    @Test("an error reply to the read gives rpc_error")
    func rpcError() async {
        #expect(await fetchErrorCode(fakeProvider(mode: "rpc_error")) == .rpcError)
    }

    @Test("a read with no windows gives no_windows")
    func noWindows() async {
        #expect(await fetchErrorCode(fakeProvider(mode: "empty")) == .noWindows)
    }

    @Test("a server that never answers gives timeout, without hanging", arguments: ["hang", "stall_read"])
    func timeout(mode: String) async {
        let clock = ContinuousClock()
        let start = clock.now
        let code = await fetchErrorCode(fakeProvider(mode: mode, timeout: .milliseconds(1500)))
        let elapsed = clock.now - start
        #expect(code == .timeout)
        #expect(elapsed >= .milliseconds(1400))
        #expect(elapsed < .seconds(5))
    }

    @Test("the default time limit is 20 s")
    func defaultTimeout() {
        #expect(CodexAppServerProvider.defaultTimeout == .seconds(20))
        #expect(CodexAppServerProvider().timeout == .seconds(20))
    }

    @Test("error codes have their documented names")
    func codeNames() {
        #expect(CodexAppServerErrorCode.allCases.map(\.rawValue) == [
            "codex_not_found", "spawn_failed", "exited", "timeout",
            "init_failed", "rpc_error", "no_windows",
        ])
    }
}

@Suite("Codex executable locator")
struct CodexExecutableLocatorTests {
    @Test("PATH wins over the fallback paths, in PATH order")
    func pathFirst() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = directory.appendingPathComponent("a")
        let second = try makeExecutable(at: directory.appendingPathComponent("b/codex"))
        let fallback = try makeExecutable(at: directory.appendingPathComponent("app/codex"))
        try FileManager.default.createDirectory(at: first, withIntermediateDirectories: true)

        let locator = CodexExecutableLocator(
            searchPath: "\(first.path)::\(second.deletingLastPathComponent().path)",
            fallbackPaths: [fallback.path]
        )
        #expect(locator.locate()?.path == second.path)
    }

    @Test("the fallback paths are tried in order")
    func fallbacksInOrder() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let missing = directory.appendingPathComponent("ChatGPT/codex")
        let notExecutable = directory.appendingPathComponent("Codex/codex")
        try FileManager.default.createDirectory(
            at: notExecutable.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try "plain file".write(to: notExecutable, atomically: true, encoding: .utf8)
        let homebrew = try makeExecutable(at: directory.appendingPathComponent("homebrew/codex"))
        let local = try makeExecutable(at: directory.appendingPathComponent("local/codex"))

        let locator = CodexExecutableLocator(
            searchPath: nil,
            fallbackPaths: [missing.path, notExecutable.path, homebrew.path, local.path]
        )
        #expect(locator.locate()?.path == homebrew.path)
    }

    @Test("a directory named codex is not an executable")
    func directoryIsSkipped() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(
            at: directory.appendingPathComponent("bin/codex"), withIntermediateDirectories: true
        )
        let locator = CodexExecutableLocator(
            searchPath: directory.appendingPathComponent("bin").path,
            fallbackPaths: []
        )
        #expect(locator.locate() == nil)
    }

    @Test("an override is used alone, and ~ is expanded")
    func override() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let onPath = try makeExecutable(at: directory.appendingPathComponent("bin/codex"))
        let custom = try makeExecutable(at: directory.appendingPathComponent("custom/my-codex"))

        let chosen = CodexExecutableLocator(
            override: custom.path, searchPath: onPath.deletingLastPathComponent().path, fallbackPaths: []
        )
        #expect(chosen.locate()?.path == custom.path)

        let wrong = CodexExecutableLocator(
            override: directory.appendingPathComponent("nope").path,
            searchPath: onPath.deletingLastPathComponent().path,
            fallbackPaths: []
        )
        #expect(wrong.locate() == nil)

        let blank = CodexExecutableLocator(
            override: "  ", searchPath: onPath.deletingLastPathComponent().path, fallbackPaths: []
        )
        #expect(blank.locate()?.path == onPath.path)

        let tilde = CodexExecutableLocator(override: "~/", searchPath: nil, fallbackPaths: [])
        #expect(tilde.locate() == nil) // the home directory is not a file
    }

    @Test("the documented fallback paths, in order")
    func documentedFallbacks() {
        #expect(CodexExecutableLocator.fallbackPaths == [
            "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex",
            "/Applications/Codex.app/Contents/Resources/codex",
            "/opt/homebrew/bin/codex",
            "/usr/local/bin/codex",
        ])
    }
}
