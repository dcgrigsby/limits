import Foundation
@testable import LimitsCore
import Testing

// ClaudeSettingsInstaller: installing and uninstalling the limits-statusline
// tee in ~/.claude/settings.json. The suite name contains "SettingsInstaller"
// so that `swift test --filter SettingsInstaller` runs it.

private let tee = URL(fileURLWithPath: "/Applications/Limits.app/Contents/Helpers/limits-statusline")

/// A temporary home folder and Limits support folder for one test.
private struct Sandbox {
    let home: URL
    let files: ClaudeStatusLineFiles

    init() {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("limits-settings-installer-\(UUID().uuidString)", isDirectory: true)
        home = root.appendingPathComponent("home", isDirectory: true)
        files = ClaudeStatusLineFiles(directory: root.appendingPathComponent("Limits", isDirectory: true))
    }

    var settings: URL { home.appendingPathComponent(".claude/settings.json") }

    func installer(_ executable: URL = tee) -> ClaudeSettingsInstaller {
        ClaudeSettingsInstaller(statusLineExecutable: executable, homeDirectory: home, files: files)
    }

    func writeSettings(_ text: String) throws {
        try FileManager.default.createDirectory(
            at: settings.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try Data(text.utf8).write(to: settings)
    }

    func readSettings() throws -> Data { try Data(contentsOf: settings) }

    func parsedSettings() throws -> JSONValue { try JSONValue(data: readSettings()) }

    var hasSavedOriginal: Bool { FileManager.default.fileExists(atPath: files.original.path) }
}

private let prettyWithStatusLine = """
{
  "$schema": "https://json.schemastore.org/claude-code-settings.json",
  "model": "opus",
  "statusLine": {
    "type": "command",
    "command": "~/.claude/statusline.sh",
    "padding": 0
  },
  "permissions": { "allow": ["Bash(ls:*)"], "deny": [] },
  "cleanupPeriodDays": 30.0,
  "env": { "NOTE": "caf\\u00e9 \\"quoted\\" {not} [an, object]", "UNICODE": "日本" }
}

"""

private let prettyWithoutStatusLine = """
{
    "model": "sonnet",
    "hooks": {"Stop": [{"hooks": [{"type": "command", "command": "say done"}]}]},
    "includeCoAuthoredBy": false,
    "big": 1e3
}
"""

@Suite("ClaudeSettingsInstaller")
struct ClaudeSettingsInstallerTests {
    @Test("install then uninstall gives back the same bytes", arguments: [
        prettyWithStatusLine,
        prettyWithoutStatusLine,
        #"{"model":"opus","statusLine":{"type":"command","command":"cat"}}"#,
        #"{"model":"opus"}"#,
        "{}",
        "{\n}\n",
        "{\n\t\"statusLine\": \"weird\",\n\t\"model\": \"opus\"\n}",
        "\u{FEFF}{ \"a\" : [1, {\"b\": null}] , \"c\":true }\r\n",
    ])
    func roundTrip(settings: String) throws {
        let sandbox = Sandbox()
        try sandbox.writeSettings(settings)
        let before = try sandbox.readSettings()

        _ = try sandbox.installer().install()
        #expect(try sandbox.readSettings() != before)
        let installed = try sandbox.parsedSettings()
        #expect(installed["statusLine"]?["type"] == "command")
        #expect(installed["statusLine"]?["command"]?.stringValue == tee.path)

        let result = try sandbox.installer().uninstall()
        #expect(result == .restored || result == .removed)
        #expect(try sandbox.readSettings() == before)
        #expect(!sandbox.hasSavedOriginal)
    }

    @Test("install keeps every other key and saves the old statusLine verbatim")
    func installKeepsOtherKeys() throws {
        let sandbox = Sandbox()
        try sandbox.writeSettings(prettyWithStatusLine)
        let before = try JSONValue(data: Data(prettyWithStatusLine.utf8))

        #expect(try sandbox.installer().install() == .installed(preservedOriginal: true))

        var expected = before.objectValue!
        expected["statusLine"] = ["type": "command", "command": .string(tee.path)]
        #expect(try sandbox.parsedSettings() == .object(expected))

        let saved = String(decoding: try Data(contentsOf: sandbox.files.original), as: UTF8.self)
        #expect(saved == """
        {
            "type": "command",
            "command": "~/.claude/statusline.sh",
            "padding": 0
          }
        """)
        // Only the statusLine value changed: the text around it is untouched.
        let text = String(decoding: try sandbox.readSettings(), as: UTF8.self)
        #expect(text.hasPrefix("{\n  \"$schema\": \"https://json.schemastore.org/claude-code-settings.json\",\n  \"model\": \"opus\",\n  \"statusLine\": {\"type\": \"command\", \"command\": \"/Applications/Limits.app/Contents/Helpers/limits-statusline\"},\n  \"permissions\""))
        #expect(text.contains("\"cleanupPeriodDays\": 30.0,"))
    }

    @Test("an existing custom statusLine is preserved and the tee runs it")
    func teeRunsPreservedOriginal() throws {
        let sandbox = Sandbox()
        try sandbox.writeSettings(#"{"statusLine": {"type": "command", "command": "cat >/dev/null; printf 'my own line'"}}"#)

        #expect(try sandbox.installer().install() == .installed(preservedOriginal: true))
        #expect(StatusLineTee.originalCommand(at: sandbox.files.original) == "cat >/dev/null; printf 'my own line'")

        let result = StatusLineTee.run(input: Data(#"{"rate_limits": {}}"#.utf8), files: sandbox.files)
        #expect(String(decoding: result.stdout, as: UTF8.self) == "my own line")
        #expect(result.exitCode == 0)
    }

    @Test("without an earlier statusLine nothing is saved, and a stale saved copy is removed")
    func noOriginal() throws {
        let sandbox = Sandbox()
        try sandbox.writeSettings(prettyWithoutStatusLine)
        try AtomicFile.write(Data(#"{"type":"command","command":"old"}"#.utf8), to: sandbox.files.original)

        #expect(try sandbox.installer().install() == .installed(preservedOriginal: false))
        #expect(!sandbox.hasSavedOriginal)
        #expect(try sandbox.installer().uninstall() == .removed)
        #expect(try sandbox.parsedSettings()["statusLine"] == nil)
    }

    @Test("uninstall leaves everything untouched when statusLine no longer points at Limits")
    func modifiedBySomeoneElse() throws {
        let sandbox = Sandbox()
        try sandbox.writeSettings(prettyWithStatusLine)
        _ = try sandbox.installer().install()
        let savedBefore = try Data(contentsOf: sandbox.files.original)

        let edited = """
        {
          "model": "opus",
          "statusLine": {"type": "command", "command": "~/bin/another-line"}
        }
        """
        try sandbox.writeSettings(edited)
        #expect(try sandbox.installer().uninstall() == .modifiedBySomeoneElse)
        #expect(try sandbox.readSettings() == Data(edited.utf8))
        #expect(try Data(contentsOf: sandbox.files.original) == savedBefore)

        // Removing the key is also someone else's edit.
        try sandbox.writeSettings(#"{"model": "opus"}"#)
        #expect(try sandbox.installer().uninstall() == .modifiedBySomeoneElse)
        #expect(try sandbox.readSettings() == Data(#"{"model": "opus"}"#.utf8))
        #expect(sandbox.hasSavedOriginal)
    }

    @Test("a missing settings file is treated as empty")
    func missingSettings() throws {
        let sandbox = Sandbox()
        #expect(try sandbox.installer().uninstall() == .notInstalled)

        #expect(try sandbox.installer().install() == .installed(preservedOriginal: false))
        #expect(try sandbox.parsedSettings() == ["statusLine": ["type": "command", "command": .string(tee.path)]])

        #expect(try sandbox.installer().uninstall() == .removed)
        #expect(try sandbox.readSettings() == Data("{\n}\n".utf8))
        #expect(try sandbox.installer().uninstall() == .notInstalled)
    }

    @Test("installing again keeps the saved original; a new path only updates the command")
    func reinstall() throws {
        let sandbox = Sandbox()
        try sandbox.writeSettings(prettyWithStatusLine)
        _ = try sandbox.installer().install()
        let saved = try Data(contentsOf: sandbox.files.original)
        let installed = try sandbox.readSettings()

        #expect(try sandbox.installer().install() == .alreadyInstalled)
        #expect(try sandbox.readSettings() == installed)

        let moved = URL(fileURLWithPath: "/Users/someone/Applications/Limits.app/Contents/Helpers/limits-statusline")
        #expect(try sandbox.installer(moved).install() == .updated)
        #expect(try sandbox.parsedSettings()["statusLine"]?["command"]?.stringValue == moved.path)
        #expect(try Data(contentsOf: sandbox.files.original) == saved)

        #expect(try sandbox.installer(moved).uninstall() == .restored)
        #expect(try sandbox.readSettings() == Data(prettyWithStatusLine.utf8))
    }

    @Test("settings that are not a JSON object are refused and left alone", arguments: [
        "not json", "[1, 2]", #"{"a": }"#, "\"text\"",
    ])
    func invalidSettings(settings: String) throws {
        let sandbox = Sandbox()
        try sandbox.writeSettings(settings)
        #expect(throws: ClaudeSettingsInstaller.Failure.invalidSettings) { try sandbox.installer().install() }
        #expect(throws: ClaudeSettingsInstaller.Failure.invalidSettings) { try sandbox.installer().uninstall() }
        #expect(try sandbox.readSettings() == Data(settings.utf8))
        #expect(!sandbox.hasSavedOriginal)
    }

    @Test("a saved original that is not JSON stops uninstall without changes")
    func invalidSavedOriginal() throws {
        let sandbox = Sandbox()
        try sandbox.writeSettings(prettyWithStatusLine)
        _ = try sandbox.installer().install()
        try AtomicFile.write(Data("{broken".utf8), to: sandbox.files.original)
        let installed = try sandbox.readSettings()

        #expect(throws: ClaudeSettingsInstaller.Failure.invalidSavedOriginal) { try sandbox.installer().uninstall() }
        #expect(try sandbox.readSettings() == installed)
    }

    @Test("the file's mode is kept and a symlinked settings.json stays a symlink")
    func modeAndSymlink() throws {
        let sandbox = Sandbox()
        let real = sandbox.home.appendingPathComponent("dotfiles/claude-settings.json")
        try FileManager.default.createDirectory(at: real.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(prettyWithoutStatusLine.utf8).write(to: real)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: real.path)
        try FileManager.default.createDirectory(
            at: sandbox.settings.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try FileManager.default.createSymbolicLink(at: sandbox.settings, withDestinationURL: real)

        _ = try sandbox.installer().install()
        let link = try FileManager.default.destinationOfSymbolicLink(atPath: sandbox.settings.path)
        #expect(link == real.path)
        let mode = try FileManager.default.attributesOfItem(atPath: real.path)[.posixPermissions] as? NSNumber
        #expect(mode?.intValue == 0o644)
        #expect(try JSONValue(data: Data(contentsOf: real))["statusLine"] != nil)

        _ = try sandbox.installer().uninstall()
        #expect(try Data(contentsOf: real) == Data(prettyWithoutStatusLine.utf8))
    }

    @Test("a path with spaces is quoted for /bin/sh and still recognized as Limits")
    func quotedPath() throws {
        let sandbox = Sandbox()
        let spaced = URL(fileURLWithPath: "/Users/someone/My Apps/Limits.app/Contents/Helpers/limits-statusline")
        _ = try sandbox.installer(spaced).install()
        let value = try sandbox.parsedSettings()["statusLine"]!
        #expect(value["command"]?.stringValue == "'\(spaced.path)'")
        #expect(ClaudeSettingsInstaller.pointsAtLimits(value))
        #expect(try sandbox.installer(spaced).install() == .alreadyInstalled)
        #expect(try sandbox.installer(spaced).uninstall() == .removed)
    }

    @Test("only a command running limits-statusline points at Limits")
    func pointsAtLimits() {
        #expect(ClaudeSettingsInstaller.pointsAtLimits(["type": "command", "command": "/x/limits-statusline"]))
        #expect(ClaudeSettingsInstaller.pointsAtLimits(["command": "limits-statusline --flag"]))
        #expect(!ClaudeSettingsInstaller.pointsAtLimits(["type": "command", "command": "~/statusline.sh"]))
        #expect(!ClaudeSettingsInstaller.pointsAtLimits(["type": "other", "command": "/x/limits-statusline"]))
        #expect(!ClaudeSettingsInstaller.pointsAtLimits("limits-statusline"))
    }
}
