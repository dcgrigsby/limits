import Foundation

/// Calls back when a file changes. The status-line tee replaces its cache by
/// renaming a temporary file over it, which a watch on the file itself would
/// miss, so this watches the folder with a `DispatchSource` and compares the
/// file's inode, size and modification time on every folder event.
public final class FileChangeWatcher: @unchecked Sendable {
    public let fileURL: URL
    private let queue: DispatchQueue
    private let onChange: @Sendable () -> Void
    private let lock = NSLock()
    private var source: DispatchSourceFileSystemObject?
    private var lastSignature: Signature?

    struct Signature: Equatable {
        var inode: UInt64
        var size: Int64
        var modified: TimeInterval
    }

    public init(
        fileURL: URL,
        queue: DispatchQueue = DispatchQueue(label: "limits.file-watcher", qos: .utility),
        onChange: @escaping @Sendable () -> Void
    ) {
        self.fileURL = fileURL
        self.queue = queue
        self.onChange = onChange
    }

    deinit {
        source?.cancel()
    }

    /// Starts watching, creating the folder (mode 0700) if needed. The file's
    /// current state is the baseline: only later changes call back.
    public func start() throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true,
            attributes: [.posixPermissions: AtomicFile.directoryMode])
        let descriptor = open(directory.path, O_EVTONLY)
        guard descriptor >= 0 else {
            throw AtomicFileError.posix(call: "open", path: directory.path, code: errno)
        }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .rename, .delete, .extend, .attrib], queue: queue)
        source.setEventHandler { [weak self] in self?.check() }
        source.setCancelHandler { close(descriptor) }
        lock.lock()
        self.source?.cancel()
        self.source = source
        lastSignature = signature()
        lock.unlock()
        source.resume()
    }

    public func stop() {
        lock.lock()
        source?.cancel()
        source = nil
        lock.unlock()
    }

    private func check() {
        let current = signature()
        lock.lock()
        let changed = current != nil && current != lastSignature
        lastSignature = current
        lock.unlock()
        if changed { onChange() }
    }

    private func signature() -> Signature? {
        var info = stat()
        guard stat(fileURL.path, &info) == 0 else { return nil }
        let modified = TimeInterval(info.st_mtimespec.tv_sec) + TimeInterval(info.st_mtimespec.tv_nsec) / 1e9
        return Signature(inode: UInt64(info.st_ino), size: Int64(info.st_size), modified: modified)
    }
}
