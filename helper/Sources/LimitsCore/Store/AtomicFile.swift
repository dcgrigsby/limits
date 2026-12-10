import Foundation

/// Where Limits keeps its files, and how it writes them.
public enum LimitsDirectory {
    /// `~/Library/Application Support/Limits/`. Stores take their root as a
    /// parameter, so tests pass a temporary directory instead.
    public static var applicationSupport: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Limits", isDirectory: true)
    }

    /// `~/Library/Logs/Limits/`.
    public static var logs: URL {
        let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library")
        return library.appendingPathComponent("Logs/Limits", isDirectory: true)
    }
}

/// Errors from writing a file atomically.
public enum AtomicFileError: Error, Equatable {
    /// A POSIX call failed; `call` names it and `code` is its `errno`.
    case posix(call: String, path: String, code: Int32)
}

/// Writes whole files atomically with mode 0600: the bytes go to a temporary
/// file in the same directory, which is flushed and then renamed over the
/// target. A reader sees the old file or the new one, never a partial write.
public enum AtomicFile {
    /// The mode of every file Limits writes.
    public static let fileMode: mode_t = 0o600
    /// The mode of directories Limits creates.
    public static let directoryMode: Int = 0o700

    /// Writes `data` to `url` with `mode` (0600 unless a caller must keep
    /// another file's mode), creating its directory (mode 0700) if needed.
    public static func write(_ data: Data, to url: URL, mode: mode_t = fileMode) throws {
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: directoryMode]
        )

        let tempURL = directory.appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString).tmp")
        let tempPath = tempURL.path
        let fd = open(tempPath, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, mode)
        guard fd >= 0 else { throw posixError("open", tempPath) }

        var renamed = false
        defer { if !renamed { unlink(tempPath) } }
        do {
            defer { close(fd) }
            // The umask can only clear bits, but set the mode explicitly anyway.
            guard fchmod(fd, mode) == 0 else { throw posixError("fchmod", tempPath) }
            try data.withUnsafeBytes { buffer in
                var offset = 0
                while offset < buffer.count {
                    let written = Darwin.write(fd, buffer.baseAddress! + offset, buffer.count - offset)
                    if written < 0 {
                        if errno == EINTR { continue }
                        throw posixError("write", tempPath)
                    }
                    offset += written
                }
            }
            guard fsync(fd) == 0 else { throw posixError("fsync", tempPath) }
        }
        guard rename(tempPath, url.path) == 0 else { throw posixError("rename", url.path) }
        renamed = true
    }

    /// The file's contents, or `nil` when it does not exist.
    public static func readIfPresent(_ url: URL) throws -> Data? {
        do {
            return try Data(contentsOf: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        } catch let error as NSError where error.domain == NSPOSIXErrorDomain && error.code == Int(ENOENT) {
            return nil
        }
    }

    private static func posixError(_ call: String, _ path: String) -> AtomicFileError {
        .posix(call: call, path: path, code: errno)
    }
}

/// The JSON coders the stores share: sorted keys and ISO 8601 dates with
/// milliseconds. Decoding also accepts ISO 8601 without fractional seconds.
enum StoreJSON {
    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(Date.ISO8601FormatStyle.iso8601WithMilliseconds))
        }
        return encoder
    }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            if let date = try? Date(text, strategy: Date.ISO8601FormatStyle.iso8601WithMilliseconds) { return date }
            if let date = try? Date(text, strategy: .iso8601) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "not an ISO 8601 date: \(text)")
        }
        return decoder
    }
}

extension Date.ISO8601FormatStyle {
    static var iso8601WithMilliseconds: Date.ISO8601FormatStyle {
        Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    }
}
