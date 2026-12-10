import Darwin
import Foundation

/// Runs a shell command with `/bin/sh -c`, feeds it bytes on stdin, collects
/// its stdout, and kills it when it runs past a deadline. stderr is inherited.
///
/// The child gets its own process group, so a timeout kills the shell and
/// everything it started. The work runs on the calling thread with `poll`, so
/// a child that never reads its stdin or never closes its stdout cannot block
/// the caller past the deadline.
public enum ShellCommand {
    /// What a finished command produced.
    public struct Output: Sendable, Hashable {
        /// Everything the command wrote to stdout.
        public var stdout: Data
        /// The exit status, or 128 plus the signal number when a signal ended it.
        public var exitCode: Int32

        public init(stdout: Data, exitCode: Int32) {
            self.stdout = stdout
            self.exitCode = exitCode
        }
    }

    public enum Failure: Error, Sendable, Hashable {
        /// `/bin/sh` could not be started; carries `errno`.
        case spawnFailed(Int32)
        /// The command ran past the timeout and was killed.
        case timedOut
    }

    /// Runs `command` and waits up to `timeout` seconds for it to exit and
    /// close its stdout.
    public static func run(
        _ command: String,
        stdin input: Data,
        timeout: TimeInterval
    ) -> Result<Output, Failure> {
        let deadline = Date().addingTimeInterval(timeout)

        var stdinPipe: [Int32] = [-1, -1]
        var stdoutPipe: [Int32] = [-1, -1]
        guard pipe(&stdinPipe) == 0 else { return .failure(.spawnFailed(errno)) }
        guard pipe(&stdoutPipe) == 0 else {
            closeAll(stdinPipe)
            return .failure(.spawnFailed(errno))
        }
        for fd in stdinPipe + stdoutPipe { _ = fcntl(fd, F_SETFD, FD_CLOEXEC) }

        let spawned = spawnShell(command, stdin: stdinPipe[0], stdout: stdoutPipe[1])
        close(stdinPipe[0])
        close(stdoutPipe[1])
        var writeFD = stdinPipe[1]
        var readFD = stdoutPipe[0]
        let pid: pid_t
        switch spawned {
        case let .success(child):
            pid = child
        case let .failure(failure):
            close(writeFD)
            close(readFD)
            return .failure(failure)
        }

        // Writing to a child that has closed its stdin must give EPIPE, not
        // kill this process with SIGPIPE.
        _ = fcntl(writeFD, F_SETNOSIGPIPE, 1)
        setNonBlocking(writeFD)
        setNonBlocking(readFD)

        var stdout = Data()
        var written = 0
        var exitStatus: Int32?
        if input.isEmpty { closeFD(&writeFD) }

        while true {
            if exitStatus == nil {
                var status: Int32 = 0
                if waitpid(pid, &status, WNOHANG) == pid {
                    exitStatus = status
                    closeFD(&writeFD)
                }
            }
            if exitStatus != nil, readFD < 0 { break }

            let remaining = deadline.timeIntervalSinceNow
            guard remaining > 0 else {
                kill(-pid, SIGKILL)
                kill(pid, SIGKILL)
                if exitStatus == nil {
                    var status: Int32 = 0
                    while waitpid(pid, &status, 0) < 0, errno == EINTR {}
                }
                closeFD(&writeFD)
                closeFD(&readFD)
                return .failure(.timedOut)
            }

            var fds: [pollfd] = []
            if readFD >= 0 { fds.append(pollfd(fd: readFD, events: Int16(POLLIN), revents: 0)) }
            if writeFD >= 0 { fds.append(pollfd(fd: writeFD, events: Int16(POLLOUT), revents: 0)) }
            // Wake at least every 10 ms to notice the child exiting.
            let wait = Int32(min(remaining, 0.01) * 1000) + 1
            _ = poll(&fds, nfds_t(fds.count), wait)

            for entry in fds where entry.revents != 0 {
                if entry.fd == readFD {
                    if !drain(readFD, into: &stdout) { closeFD(&readFD) }
                } else if entry.fd == writeFD {
                    let result = input.withUnsafeBytes { buffer in
                        write(writeFD, buffer.baseAddress! + written, buffer.count - written)
                    }
                    if result > 0 {
                        written += result
                        if written == input.count { closeFD(&writeFD) }
                    } else if result < 0, errno != EAGAIN, errno != EINTR {
                        closeFD(&writeFD)
                    }
                }
            }
        }
        return .success(Output(stdout: stdout, exitCode: exitCode(exitStatus ?? 0)))
    }

    /// Starts `/bin/sh -c command` in a new process group, with only stdin,
    /// stdout and stderr open and the default SIGPIPE action.
    private static func spawnShell(_ command: String, stdin: Int32, stdout: Int32) -> Result<pid_t, Failure> {
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_adddup2(&actions, stdin, STDIN_FILENO)
        posix_spawn_file_actions_adddup2(&actions, stdout, STDOUT_FILENO)
        posix_spawn_file_actions_addinherit_np(&actions, STDERR_FILENO)

        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        posix_spawnattr_setflags(
            &attributes,
            Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK)
        )
        posix_spawnattr_setpgroup(&attributes, 0)
        var defaults = sigset_t()
        sigemptyset(&defaults)
        sigaddset(&defaults, SIGPIPE)
        posix_spawnattr_setsigdefault(&attributes, &defaults)
        var mask = sigset_t()
        sigemptyset(&mask)
        posix_spawnattr_setsigmask(&attributes, &mask)

        let arguments = ["/bin/sh", "-c", command]
        var argv: [UnsafeMutablePointer<CChar>?] = arguments.map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }

        var pid: pid_t = 0
        let result = posix_spawn(&pid, "/bin/sh", &actions, &attributes, &argv, environ)
        return result == 0 ? .success(pid) : .failure(.spawnFailed(result))
    }

    /// Reads what is available. Returns false at end of file or on an error.
    private static func drain(_ fd: Int32, into data: inout Data) -> Bool {
        var buffer = [UInt8](repeating: 0, count: 16384)
        while true {
            let count = read(fd, &buffer, buffer.count)
            if count > 0 {
                data.append(contentsOf: buffer[0..<count])
            } else if count == 0 {
                return false
            } else {
                return errno == EAGAIN || errno == EINTR
            }
        }
    }

    /// Converts a `waitpid` status the way shells do.
    static func exitCode(_ status: Int32) -> Int32 {
        let signal = status & 0x7F
        return signal == 0 ? (status >> 8) & 0xFF : 128 + signal
    }

    private static func setNonBlocking(_ fd: Int32) {
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
    }

    private static func closeFD(_ fd: inout Int32) {
        if fd >= 0 { close(fd) }
        fd = -1
    }

    private static func closeAll(_ fds: [Int32]) {
        for fd in fds where fd >= 0 { close(fd) }
    }
}
