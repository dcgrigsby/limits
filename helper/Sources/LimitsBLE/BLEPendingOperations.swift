import Foundation

/// Turns CoreBluetooth's delegate callbacks into `async` waits.
///
/// Every method except `wait` must run on `queue`, the queue CoreBluetooth
/// calls the delegates on, so the table needs no lock. A wait ends once:
/// with the first `resume` for its key, its timeout, or task cancellation.
final class BLEPendingOperations: @unchecked Sendable {
    private let queue: DispatchQueue
    private var waiters: [Int: (key: String, continuation: CheckedContinuation<Void, any Error>)] = [:]
    /// Results that arrived (a cancellation) before the wait registered.
    private var early: [Int: any Error] = [:]
    private var nextToken = 0
    private let tokenLock = NSLock()

    init(queue: DispatchQueue) { self.queue = queue }

    /// Registers a wait for `key`, then runs `start` on the queue (which may
    /// resume the key at once), and suspends until the key is resumed. After
    /// `timeout` it throws `timeoutError`.
    func wait(
        _ key: String,
        timeout: Duration?,
        timeoutError: @autoclosure @escaping @Sendable () -> any Error,
        start: @escaping @Sendable () -> Void = {}
    ) async throws {
        let token = tokenLock.withLock { nextToken += 1; return nextToken }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                queue.async { [self] in
                    if let error = early.removeValue(forKey: token) {
                        continuation.resume(throwing: error)
                        return
                    }
                    waiters[token] = (key, continuation)
                    if let timeout {
                        queue.asyncAfter(deadline: .now() + timeout.timeInterval) { [self] in
                            finish(token: token, with: .failure(timeoutError()))
                        }
                    }
                    start()
                }
            }
        } onCancel: {
            queue.async { [self] in
                if waiters[token] == nil { early[token] = CancellationError() }
                finish(token: token, with: .failure(CancellationError()))
            }
        }
    }

    /// Ends every wait for `key`. On the queue.
    func resume(_ key: String, with result: Result<Void, any Error> = .success(())) {
        for (token, waiter) in waiters where waiter.key == key {
            finish(token: token, with: result)
        }
    }

    /// Ends every wait whose key is not in `except`. On the queue.
    func failAll(_ error: any Error, except: Set<String> = []) {
        for (token, waiter) in waiters where !except.contains(waiter.key) {
            finish(token: token, with: .failure(error))
        }
    }

    func isWaiting(_ key: String) -> Bool { waiters.values.contains { $0.key == key } }

    private func finish(token: Int, with result: Result<Void, any Error>) {
        guard let waiter = waiters.removeValue(forKey: token) else { return }
        waiter.continuation.resume(with: result)
    }
}

extension Duration {
    var timeInterval: TimeInterval {
        let (seconds, attoseconds) = components
        return TimeInterval(seconds) + TimeInterval(attoseconds) / 1e18
    }
}
