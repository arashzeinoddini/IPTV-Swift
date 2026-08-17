import Foundation
import XCTest
@testable import ZebraCore

/// A `WebSocketTransport` that never opens anything: the test writes the server's side of the
/// conversation and reads back what the client said.
///
/// Every "wait for the client to do X" helper is `async` rather than a poll, so the tests stay
/// deterministic without sleeping.
final class MockWebSocketTransport: WebSocketTransport, @unchecked Sendable {
    // MARK: - Recorded traffic

    private let lock = NSLock()

    private var connectedURLs: [URL] = []
    private var sentFrames: [String] = []
    private var closeCalls: [WebSocketCloseEvent] = []

    /// Every URL `connect(to:)` was called with. Its `count` is the no-reconnect assertion.
    var recordedConnects: [URL] {
        lock.lock(); defer { lock.unlock() }
        return connectedURLs
    }

    var recordedSends: [String] {
        lock.lock(); defer { lock.unlock() }
        return sentFrames
    }

    var recordedCloses: [WebSocketCloseEvent] {
        lock.lock(); defer { lock.unlock() }
        return closeCalls
    }

    // MARK: - Scripted behavior

    /// When set, `connect(to:)` throws it instead of succeeding.
    var connectError: Error?

    /// When set, `send(_:)` throws it instead of recording.
    var sendError: Error?

    // MARK: - Pending queues

    private var inbound: [Result<String, Error>] = []
    private var receiveWaiter: CheckedContinuation<Result<String, Error>, Never>?

    private var unreadSends: [String] = []
    private var sendWaiters: [CheckedContinuation<String, Never>] = []

    private var unreadCloses: [WebSocketCloseEvent] = []
    private var closeWaiters: [CheckedContinuation<WebSocketCloseEvent, Never>] = []

    // MARK: - Close events

    let closeEvents: AsyncStream<WebSocketCloseEvent>
    private let closeContinuation: AsyncStream<WebSocketCloseEvent>.Continuation

    init() {
        var continuation: AsyncStream<WebSocketCloseEvent>.Continuation!
        closeEvents = AsyncStream { continuation = $0 }
        closeContinuation = continuation
    }

    // MARK: - WebSocketTransport

    func connect(to url: URL) async throws {
        try recordConnect(url)
    }

    func send(_ text: String) async throws {
        try recordSend(text)
    }

    /// The locked halves live in synchronous helpers: `NSLock` may not be taken across an `await`.
    private func recordConnect(_ url: URL) throws {
        lock.lock()
        connectedURLs.append(url)
        let error = connectError
        lock.unlock()

        if let error { throw error }
    }

    private func recordSend(_ text: String) throws {
        lock.lock()
        if let error = sendError {
            lock.unlock()
            throw error
        }
        sentFrames.append(text)
        let waiter = sendWaiters.isEmpty ? nil : sendWaiters.removeFirst()
        if waiter == nil { unreadSends.append(text) }
        lock.unlock()

        waiter?.resume(returning: text)
    }

    func receive() async throws -> String {
        let result: Result<String, Error> = await withCheckedContinuation { continuation in
            lock.lock()
            if inbound.isEmpty {
                receiveWaiter = continuation
                lock.unlock()
            } else {
                let head = inbound.removeFirst()
                lock.unlock()
                continuation.resume(returning: head)
            }
        }
        return try result.get()
    }

    func close(code: Int, reason: String?) {
        let event = WebSocketCloseEvent(code: code, reason: reason)

        lock.lock()
        closeCalls.append(event)
        let waiter = closeWaiters.isEmpty ? nil : closeWaiters.removeFirst()
        if waiter == nil { unreadCloses.append(event) }
        lock.unlock()

        waiter?.resume(returning: event)
    }

    // MARK: - Server side

    /// Delivers one text frame to the client's read loop.
    func receiveFromServer(_ text: String) {
        deliver(.success(text))
    }

    /// Fails the client's pending (or next) `receive()` — the transport-error path.
    func failReceive(_ error: Error = TestError.socket) {
        deliver(.failure(error))
    }

    /// The server closed: the close event fires and the read loop unblocks the way a real socket's
    /// would, with `WebSocketTransportError.closed`.
    func simulateServerClose(code: Int, reason: String? = nil) {
        closeContinuation.yield(WebSocketCloseEvent(code: code, reason: reason))
        deliver(.failure(WebSocketTransportError.closed))
    }

    /// Releases anything still blocked in `receive()`; call from `tearDown`.
    func finish() {
        closeContinuation.finish()
        deliver(.failure(WebSocketTransportError.closed))
    }

    private func deliver(_ result: Result<String, Error>) {
        lock.lock()
        let waiter = receiveWaiter
        receiveWaiter = nil
        if waiter == nil { inbound.append(result) }
        lock.unlock()

        waiter?.resume(returning: result)
    }

    // MARK: - Awaiting the client

    /// The next frame the client sends that this helper has not already returned.
    func nextSend() async -> String {
        await withCheckedContinuation { continuation in
            lock.lock()
            if unreadSends.isEmpty {
                sendWaiters.append(continuation)
                lock.unlock()
            } else {
                let head = unreadSends.removeFirst()
                lock.unlock()
                continuation.resume(returning: head)
            }
        }
    }

    /// The next `close(code:reason:)` the client performs.
    func nextClose() async -> WebSocketCloseEvent {
        await withCheckedContinuation { continuation in
            lock.lock()
            if unreadCloses.isEmpty {
                closeWaiters.append(continuation)
                lock.unlock()
            } else {
                let head = unreadCloses.removeFirst()
                lock.unlock()
                continuation.resume(returning: head)
            }
        }
    }

    enum TestError: Error, Equatable {
        case socket
        case refused
    }
}

// MARK: - Event recorder

/// Drains a `CentrifugoEvent` stream into a buffer so a test can await events one at a time,
/// and so `nil` cleanly means "the stream finished".
final class CentrifugoEventRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer: [CentrifugoEvent] = []
    private var waiters: [CheckedContinuation<CentrifugoEvent?, Never>] = []
    private var isFinished = false
    private var received: [CentrifugoEvent] = []
    private var task: Task<Void, Never>?

    /// Every event seen so far, in order.
    var allEvents: [CentrifugoEvent] {
        lock.lock(); defer { lock.unlock() }
        return received
    }

    init(_ stream: AsyncStream<CentrifugoEvent>) {
        task = Task { [weak self] in
            for await event in stream {
                self?.deliver(event)
            }
            self?.finish()
        }
    }

    deinit {
        task?.cancel()
    }

    /// `nil` once the stream has finished.
    func next() async -> CentrifugoEvent? {
        await withCheckedContinuation { continuation in
            lock.lock()
            if buffer.isEmpty {
                if isFinished {
                    lock.unlock()
                    continuation.resume(returning: nil)
                } else {
                    waiters.append(continuation)
                    lock.unlock()
                }
            } else {
                let head = buffer.removeFirst()
                lock.unlock()
                continuation.resume(returning: head)
            }
        }
    }

    private func deliver(_ event: CentrifugoEvent) {
        lock.lock()
        received.append(event)
        let waiter = waiters.isEmpty ? nil : waiters.removeFirst()
        if waiter == nil { buffer.append(event) }
        lock.unlock()

        waiter?.resume(returning: event)
    }

    private func finish() {
        lock.lock()
        isFinished = true
        let pending = waiters
        waiters = []
        lock.unlock()

        for waiter in pending { waiter.resume(returning: nil) }
    }
}

// MARK: - Timeout

struct TestTimeoutError: Error {}

/// Fails fast instead of hanging the whole suite when the client never does what a test expects.
/// The duration is a watchdog only — no assertion depends on timing.
func withTestTimeout<T: Sendable>(
    seconds: Double = 3,
    file: StaticString = #filePath,
    line: UInt = #line,
    _ operation: @escaping @Sendable () async -> T
) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask { await operation() }
        group.addTask {
            try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            throw TestTimeoutError()
        }
        do {
            guard let result = try await group.next() else { throw TestTimeoutError() }
            group.cancelAll()
            return result
        } catch {
            group.cancelAll()
            XCTFail("timed out after \(seconds)s", file: file, line: line)
            throw error
        }
    }
}
