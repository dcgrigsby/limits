import Darwin
import Foundation

/// Installs and uninstalls the `limits-statusline` tee as Claude Code's
/// `statusLine` in the user-scope `~/.claude/settings.json`. Project-level
/// `statusLine` overrides are out of scope for v1.
///
/// The file is edited as text: only the bytes of the `statusLine` member
/// change, so the rest of the file keeps its formatting, key order and number
/// spelling. Install and uninstall are exact inverses, so installing and then
/// uninstalling with no edits in between gives back the same bytes.
///
/// - Install saves the existing `statusLine` value, byte for byte as it
///   appears in the file, to `claude-statusline-original.json`, which the tee
///   runs, then points `statusLine` at the tee.
/// - Uninstall acts only while `statusLine` still points at Limits. It puts
///   the saved value back (or removes the key if there was none) and deletes
///   the saved copy. Otherwise it reports `.modifiedBySomeoneElse` and changes
///   nothing.
public struct ClaudeSettingsInstaller: Sendable {
    /// What `install()` did.
    public enum InstallResult: Sendable, Hashable {
        /// `statusLine` now runs the tee. `preservedOriginal` is true when an
        /// earlier `statusLine` was saved for the tee to run.
        case installed(preservedOriginal: Bool)
        /// `statusLine` already pointed at Limits, at another path; only the
        /// command changed and the saved original was kept.
        case updated
        /// `statusLine` already runs this exact command; nothing changed.
        case alreadyInstalled
    }

    /// What `uninstall()` did.
    public enum UninstallResult: Sendable, Hashable {
        /// The saved `statusLine` value is back and the saved copy is gone.
        case restored
        /// There was no earlier `statusLine`, so the key was removed.
        case removed
        /// `statusLine` no longer points at Limits; nothing changed.
        case modifiedBySomeoneElse
        /// There is no settings file, or no `statusLine` and no saved copy.
        case notInstalled
    }

    public enum Failure: Error, Sendable, Hashable {
        /// `settings.json` is not a JSON object; nothing was changed.
        case invalidSettings
        /// The saved original value is not JSON; nothing was changed.
        case invalidSavedOriginal
        /// `settings.json` changed while it was being updated; nothing was
        /// written. Trying again is safe.
        case settingsChangedDuringUpdate
    }

    /// The settings key this installer owns.
    public static let key = "statusLine"

    /// `~/.claude/settings.json` under `homeDirectory`.
    public var settingsURL: URL
    /// Where the saved original value lives.
    public var files: ClaudeStatusLineFiles
    /// The shell command `statusLine` runs: the tee's path, quoted if needed.
    public var command: String

    /// - Parameters:
    ///   - statusLineExecutable: the `limits-statusline` binary, normally
    ///     `Limits.app/Contents/Helpers/limits-statusline`.
    ///   - homeDirectory: the home folder holding `.claude/settings.json`;
    ///     tests pass a temporary folder.
    ///   - files: where the saved original value is kept.
    public init(
        statusLineExecutable: URL,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        files: ClaudeStatusLineFiles = .standard()
    ) {
        settingsURL = homeDirectory
            .appendingPathComponent(".claude", isDirectory: true)
            .appendingPathComponent("settings.json")
        self.files = files
        command = Self.shellQuoted(statusLineExecutable.path)
    }

    /// The `statusLine` value install writes, as compact JSON.
    public var statusLineValue: Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        let path = (try? encoder.encode(command)).flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
        return Data(#"{"type": "command", "command": \#(path)}"#.utf8)
    }

    /// True when a `statusLine` value runs a `limits-statusline` executable.
    public static func pointsAtLimits(_ value: JSONValue) -> Bool {
        guard let command = value["command"]?.stringValue else { return false }
        if let type = value["type"], type.stringValue != "command" { return false }
        return StatusLineTee.refersToSelf(command)
    }

    // MARK: - Install

    public func install() throws -> InstallResult {
        let target = resolvedSettingsURL()
        let existing = try AtomicFile.readIfPresent(target)
        let original = existing.flatMap { isBlank($0) ? nil : $0 } ?? Data("{\n}\n".utf8)
        let document = try SettingsDocument(original)
        let replacement = statusLineValue

        if let member = document.member(Self.key) {
            let value = document.value(of: member)
            if Self.pointsAtLimits(value) {
                if value["command"]?.stringValue == command { return .alreadyInstalled }
                try write(document.replacingValue(of: member, with: replacement), over: existing, at: target)
                return .updated
            }
            // Save the value exactly as the file spells it, before touching settings.
            try AtomicFile.write(document.text(of: member), to: files.original)
            do {
                try write(document.replacingValue(of: member, with: replacement), over: existing, at: target)
            } catch {
                unlink(files.original.path)
                throw error
            }
            return .installed(preservedOriginal: true)
        }

        // No statusLine: a leftover saved copy must not be run or restored later.
        try removeSavedOriginal()
        try write(document.inserting(key: Self.key, value: replacement), over: existing, at: target)
        return .installed(preservedOriginal: false)
    }

    // MARK: - Uninstall

    public func uninstall() throws -> UninstallResult {
        let target = resolvedSettingsURL()
        guard let existing = try AtomicFile.readIfPresent(target), !isBlank(existing) else {
            return .notInstalled
        }
        let document = try SettingsDocument(existing)
        let saved = try AtomicFile.readIfPresent(files.original)

        guard let member = document.member(Self.key) else {
            return saved == nil ? .notInstalled : .modifiedBySomeoneElse
        }
        guard Self.pointsAtLimits(document.value(of: member)) else { return .modifiedBySomeoneElse }

        if let saved {
            guard (try? JSONSerialization.jsonObject(with: saved, options: [.fragmentsAllowed])) != nil else {
                throw Failure.invalidSavedOriginal
            }
            try write(document.replacingValue(of: member, with: saved), over: existing, at: target)
            try removeSavedOriginal()
            return .restored
        }
        try write(document.removing(member), over: existing, at: target)
        return .removed
    }

    // MARK: - Files

    /// The settings file, through a symlink if it is one (dotfile setups), so
    /// the rename replaces the real file rather than the link.
    private func resolvedSettingsURL() -> URL {
        settingsURL.resolvingSymlinksInPath()
    }

    /// Writes `updated` atomically with the old file's mode, after checking it
    /// is still a JSON object and that the file still holds `previous`.
    private func write(_ updated: Data, over previous: Data?, at url: URL) throws {
        _ = try SettingsDocument(updated)
        guard try AtomicFile.readIfPresent(url) == previous else { throw Failure.settingsChangedDuringUpdate }
        var mode = AtomicFile.fileMode
        if let permissions = try? FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber {
            mode = mode_t(permissions.uint16Value & 0o7777)
        }
        try AtomicFile.write(updated, to: url, mode: mode)
    }

    private func removeSavedOriginal() throws {
        if unlink(files.original.path) != 0, errno != ENOENT {
            throw AtomicFileError.posix(call: "unlink", path: files.original.path, code: errno)
        }
    }

    private func isBlank(_ data: Data) -> Bool {
        data.allSatisfy { SettingsDocument.isWhitespace($0) }
    }

    /// The path as one shell word: unchanged when it has only safe characters,
    /// otherwise in single quotes.
    static func shellQuoted(_ path: String) -> String {
        let safe = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789/._-+,:@%")
        if !path.isEmpty, path.allSatisfy({ safe.contains($0) }) { return path }
        return "'" + path.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
    }
}

/// A JSON object read as text, with the byte ranges of its top-level members,
/// so one member can be replaced, inserted or removed without reformatting
/// the rest.
struct SettingsDocument {
    struct Member {
        var key: String
        /// The opening quote of the key.
        var keyStart: Int
        /// The first byte of the value.
        var valueStart: Int
        /// One past the last byte of the value.
        var valueEnd: Int
    }

    let bytes: [UInt8]
    let parsed: JSONValue
    /// The object's `{`.
    let open: Int
    let members: [Member]

    init(_ data: Data) throws {
        guard let parsed = try? JSONValue(data: data), parsed.objectValue != nil else {
            throw ClaudeSettingsInstaller.Failure.invalidSettings
        }
        self.parsed = parsed
        bytes = Array(data)
        var scanner = Scanner(bytes: bytes)
        guard let layout = scanner.objectLayout() else { throw ClaudeSettingsInstaller.Failure.invalidSettings }
        open = layout.open
        members = layout.members
    }

    /// The last top-level member named `key`, the one JSON readers use.
    func member(_ key: String) -> Member? {
        members.last { $0.key == key }
    }

    func value(of member: Member) -> JSONValue {
        (try? JSONValue(data: text(of: member))) ?? .null
    }

    /// The value's bytes exactly as they appear in the file.
    func text(of member: Member) -> Data {
        Data(bytes[member.valueStart..<member.valueEnd])
    }

    func replacingValue(of member: Member, with value: Data) -> Data {
        splice(member.valueStart..<member.valueEnd, with: Array(value))
    }

    /// Adds `"key": value` after the last member, indented like the first
    /// member, or as the only member. `removing` undoes it exactly.
    func inserting(key: String, value: Data) -> Data {
        let quotedKey = (try? JSONEncoder().encode(key)) ?? Data("\"\(key)\"".utf8)
        let entry = Array(quotedKey) + Array(": ".utf8) + Array(value)
        if let first = members.first, let last = members.last {
            let indent = Array(bytes[(open + 1)..<first.keyStart])
            return splice(last.valueEnd..<last.valueEnd, with: Array(",".utf8) + indent + entry)
        }
        return splice((open + 1)..<(open + 1), with: Array("\n  ".utf8) + entry)
    }

    /// Removes a member and the separator `inserting` would have added.
    func removing(_ member: Member) -> Data {
        guard let index = members.firstIndex(where: { $0.keyStart == member.keyStart }) else { return Data(bytes) }
        if index > 0 {
            // From the end of the previous value: the comma, the indent, the member.
            return splice(members[index - 1].valueEnd..<member.valueEnd, with: [])
        }
        if members.count > 1 {
            // The first of several: the member, its comma and the next indent.
            return splice(member.keyStart..<members[1].keyStart, with: [])
        }
        // The only member: everything from the brace to the end of the value.
        return splice((open + 1)..<member.valueEnd, with: [])
    }

    private func splice(_ range: Range<Int>, with replacement: [UInt8]) -> Data {
        var copy = bytes
        copy.replaceSubrange(range, with: replacement)
        return Data(copy)
    }

    static func isWhitespace(_ byte: UInt8) -> Bool {
        byte == 0x20 || byte == 0x0A || byte == 0x0D || byte == 0x09
    }

    /// Finds the top-level members of a document already known to be valid
    /// JSON, so it checks structure only as far as it needs to.
    struct Scanner {
        let bytes: [UInt8]
        var index = 0

        init(bytes: [UInt8]) {
            self.bytes = bytes
        }

        mutating func objectLayout() -> (open: Int, members: [Member])? {
            if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { index = 3 }
            skipWhitespace()
            guard peek == UInt8(ascii: "{") else { return nil }
            let open = index
            index += 1
            var members: [Member] = []
            skipWhitespace()
            if peek == UInt8(ascii: "}") { return (open, members) }
            while index < bytes.count {
                skipWhitespace()
                let keyStart = index
                guard peek == UInt8(ascii: "\""), skipString() else { return nil }
                guard let key = try? JSONDecoder().decode(String.self, from: Data(bytes[keyStart..<index])) else {
                    return nil
                }
                skipWhitespace()
                guard peek == UInt8(ascii: ":") else { return nil }
                index += 1
                skipWhitespace()
                let valueStart = index
                guard skipValue() else { return nil }
                members.append(Member(key: key, keyStart: keyStart, valueStart: valueStart, valueEnd: index))
                skipWhitespace()
                if peek == UInt8(ascii: ",") {
                    index += 1
                } else if peek == UInt8(ascii: "}") {
                    return (open, members)
                } else {
                    return nil
                }
            }
            return nil
        }

        private var peek: UInt8? {
            index < bytes.count ? bytes[index] : nil
        }

        private mutating func skipWhitespace() {
            while let byte = peek, SettingsDocument.isWhitespace(byte) { index += 1 }
        }

        /// Skips a string starting at its opening quote.
        private mutating func skipString() -> Bool {
            index += 1
            while let byte = peek {
                index += 1
                if byte == UInt8(ascii: "\\") {
                    index += 1
                } else if byte == UInt8(ascii: "\"") {
                    return true
                }
            }
            return false
        }

        /// Skips one value: a string, a nested object or array, or a literal.
        private mutating func skipValue() -> Bool {
            guard let first = peek else { return false }
            if first == UInt8(ascii: "\"") { return skipString() }
            if first == UInt8(ascii: "{") || first == UInt8(ascii: "[") {
                var depth = 0
                while let byte = peek {
                    if byte == UInt8(ascii: "\"") {
                        guard skipString() else { return false }
                        continue
                    }
                    index += 1
                    if byte == UInt8(ascii: "{") || byte == UInt8(ascii: "[") {
                        depth += 1
                    } else if byte == UInt8(ascii: "}") || byte == UInt8(ascii: "]") {
                        depth -= 1
                        if depth == 0 { return true }
                    }
                }
                return false
            }
            let start = index
            while let byte = peek, !SettingsDocument.isWhitespace(byte),
                  byte != UInt8(ascii: ","), byte != UInt8(ascii: "}") {
                index += 1
            }
            return index > start
        }
    }
}
