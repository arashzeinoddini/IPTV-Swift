import Foundation

/// A close frame as the socket reported it.
public struct WebSocketCloseEvent: Sendable, Equatable {
    public let code: Int
    public let reason: String?

    public init(code: Int, reason: String? = nil) {
        self.code = code
        self.reason = reason
    }
}

/// Failures a transport reports to its reader.
public enum WebSocketTransportError: Error, Equatable, Sendable {
    /// The socket is gone and a `WebSocketCloseEvent` describes (or is about to describe) why.
    /// Distinguishing this from a genuine I/O error is what keeps a normal close from also
    /// producing the generic "WebSocket connection error".
    case closed

    /// `connect(to:)` was never called, or the URL could not be opened.
    case notConnected
}

/// The seam that keeps `CentrifugoClient` testable: everything socket-shaped lives behind it, so a
/// test can drive the protocol without opening a connection.
///
/// The Centrifugo JSON protocol speaks in text frames; a binary frame is read as UTF-8 and handed on
/// anyway (the shipped tvOS client did the same), and only non-UTF-8 bytes are skipped.
public protocol WebSocketTransport: Sendable {
    func connect(to url: URL) async throws
    func send(_ text: String) async throws
    /// One text frame. Throws `WebSocketTransportError.closed` once the socket is finished.
    func receive() async throws -> String
    func close(code: Int, reason: String?)
    var closeEvents: AsyncStream<WebSocketCloseEvent> { get }
}

/// `URLSessionWebSocketTask`-backed transport — the production implementation. Tests never use it.
///
/// Two `URLSession` quirks are absorbed here so the client above can stay naive:
///
/// 1. **Abnormal closes never reach `didCloseWith:`.** A dropped connection surfaces as
///    `didCompleteWithError:` instead, so this type synthesizes a `1006` close event for it. The
///    client is therefore guaranteed exactly one close event per socket, whatever went wrong.
/// 2. **`URLSessionWebSocketTask.CloseCode` cannot express Centrifugo's codes.** It is an
///    Objective-C enum with a fixed case list, so `CloseCode(rawValue: 3012)` is `nil`. Incoming
///    codes are therefore read as `rawValue` (never switched over exhaustively), and outgoing
///    non-standard codes fall back to `.normalClosure` — harmless, because the client only ever
///    closes with `1000`.
public final class URLSessionWebSocketTransport: NSObject, WebSocketTransport, URLSessionWebSocketDelegate, @unchecked Sendable {
    public let closeEvents: AsyncStream<WebSocketCloseEvent>

    private let closeContinuation: AsyncStream<WebSocketCloseEvent>.Continuation
    private let sessionConfiguration: URLSessionConfiguration
    private let lock = NSLock()

    private var session: URLSession?
    private var task: URLSessionWebSocketTask?
    private var openContinuation: CheckedContinuation<Void, Error>?
    private var didClose = false

    public init(sessionConfiguration: URLSessionConfiguration = .default) {
        var continuation: AsyncStream<WebSocketCloseEvent>.Continuation!
        closeEvents = AsyncStream { continuation = $0 }
        closeContinuation = continuation
        self.sessionConfiguration = sessionConfiguration
        super.init()
    }

    deinit {
        closeContinuation.finish()
        session?.invalidateAndCancel()
    }

    // MARK: - WebSocketTransport

    /// Resumes once the handshake completes — the analogue of the web client's `onopen`, which is
    /// where the connect frame is written.
    public func connect(to url: URL) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let session = URLSession(configuration: sessionConfiguration, delegate: self, delegateQueue: nil)
            let task = session.webSocketTask(with: url)

            lock.lock()
            self.session = session
            self.task = task
            openContinuation = continuation
            lock.unlock()

            task.resume()
        }
    }

    public func send(_ text: String) async throws {
        guard let task = currentTask() else { throw WebSocketTransportError.notConnected }
        try await task.send(.string(text))
    }

    public func receive() async throws -> String {
        while true {
            guard let task = currentTask() else { throw WebSocketTransportError.notConnected }

            let message: URLSessionWebSocketTask.Message
            do {
                message = try await task.receive()
            } catch {
                // A finished socket surfaces as a generic POSIX error here; the close code (or the
                // close event we already emitted) is what tells the two apart.
                if task.closeCode.rawValue != 0 || hasClosed() {
                    throw WebSocketTransportError.closed
                }
                throw error
            }

            switch message {
            case let .string(text):
                return text
            case let .data(data):
                // A binary frame is **read as UTF-8 text**, not dropped. Centrifugo's JSON protocol
                // is text-only in theory, but the shipped tvOS client decoded both
                // (`CentrifugoRealtimeClient.listen()`: `case .data(let data): if let text = …`),
                // and a silently dropped frame here is indistinguishable from a login that never
                // arrived — the 2026-08-05 device failure's whole shape. Undecodable bytes are still
                // skipped and reading continues.
                if let text = String(data: data, encoding: .utf8) {
                    return text
                }
                continue
            @unknown default:
                continue
            }
        }
    }

    public func close(code: Int, reason: String?) {
        let closeCode = URLSessionWebSocketTask.CloseCode(rawValue: code) ?? .normalClosure
        currentTask()?.cancel(with: closeCode, reason: reason.map { Data($0.utf8) })
    }

    // MARK: - URLSessionWebSocketDelegate

    public func urlSession(
        _ session: URLSession,
        webSocketTask: URLSessionWebSocketTask,
        didOpenWithProtocol protocol: String?
    ) {
        resumeOpen(with: .success(()))
    }

    public func urlSession(
        _ session: URLSession,
        webSocketTask: URLSessionWebSocketTask,
        didCloseWith closeCode: URLSessionWebSocketTask.CloseCode,
        reason: Data?
    ) {
        emitClose(
            code: closeCode.rawValue,
            reason: reason.flatMap { String(data: $0, encoding: .utf8) }
        )
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            resumeOpen(with: .failure(error))
        } else {
            resumeOpen(with: .failure(WebSocketTransportError.closed))
        }
        // Abnormal termination never produces `didCloseWith:`; 1006 is the code the browser reports
        // for it, and `emitClose` is idempotent so a preceding clean close still wins.
        emitClose(code: 1006, reason: nil)
    }

    // MARK: - State

    private func currentTask() -> URLSessionWebSocketTask? {
        lock.lock(); defer { lock.unlock() }
        return task
    }

    private func hasClosed() -> Bool {
        lock.lock(); defer { lock.unlock() }
        return didClose
    }

    private func resumeOpen(with result: Result<Void, Error>) {
        lock.lock()
        let continuation = openContinuation
        openContinuation = nil
        lock.unlock()
        continuation?.resume(with: result)
    }

    private func emitClose(code: Int, reason: String?) {
        lock.lock()
        guard !didClose else { return lock.unlock() }
        didClose = true
        let session = self.session
        self.session = nil
        lock.unlock()

        closeContinuation.yield(WebSocketCloseEvent(code: code, reason: reason))
        closeContinuation.finish()
        session?.finishTasksAndInvalidate()
    }
}
