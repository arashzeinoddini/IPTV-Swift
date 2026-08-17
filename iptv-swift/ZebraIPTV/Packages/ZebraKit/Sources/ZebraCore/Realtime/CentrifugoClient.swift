import Foundation

/// Monotonic id for outgoing frames. Pre-incremented, so the first frame ever sent is `id: 1`.
final class FrameIDGenerator: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    func next() -> Int {
        lock.lock(); defer { lock.unlock() }
        value += 1
        return value
    }
}

/// A hand-rolled, deliberately minimal Centrifugo client — the exact protocol subset the web client
/// implements, and nothing more.
///
/// What it does: opens the socket, sends one `connect` frame, answers server pings with `{}`, and
/// waits for the login push. What it deliberately does **not** do (**KI-26**, all verified absent in
/// the web client):
///
/// - no reconnect, retry or backoff,
/// - no timeout waiting for the login push,
/// - no `subscribe` frame — the channel is baked into the JWT and `centrifugoChannel` is never read,
/// - no client heartbeat: the server closing with `3012` is the only liveness signal,
/// - no channel validation on the push,
/// - no HTTP polling fallback (`poll-login-status` has no callers).
///
/// The consequence is real: if the socket dies quietly the wizard waits forever. The only recovery
/// is the user pressing **Resend Link**, which runs `loginOrRegister` again and builds a *new*
/// client — hence single-use: `connect(using:)` may be called once per instance.
public final class CentrifugoClient: @unchecked Sendable {
    private let transport: WebSocketTransport
    private let frameIDs = FrameIDGenerator()
    private let lock = NSLock()

    private var continuation: AsyncStream<CentrifugoEvent>.Continuation?
    private var readTask: Task<Void, Never>?
    private var closeTask: Task<Void, Never>?
    private var didStart = false
    private var didClose = false
    private var didFinish = false

    public init(transport: WebSocketTransport) {
        self.transport = transport
    }

    deinit {
        readTask?.cancel()
        closeTask?.cancel()
        continuation?.finish()
    }

    /// Opens the socket described by `credentials` and returns the event stream.
    ///
    /// Single-use: a second call returns an already-finished stream and touches nothing.
    /// The same socket, described by its three fields rather than by the DTO that happened to carry them.
    ///
    /// The playlist build gets its credentials from `POST /v1/hybrid-playlist`, not from
    /// `login-or-register`, and the socket does not care which: it is one URL and one token. Added so the
    /// build path does not have to fabricate a login response to reach it.
    public func connect(token: String, channel: String, wsURL: String) -> AsyncStream<CentrifugoEvent> {
        // `channel` is accepted and unused, exactly as everywhere else in this protocol: it is baked into
        // the JWT and no client — web, Kotlin or this one — ever sends a `subscribe` frame. Taking it
        // keeps the call sites honest about what the server handed them.
        _ = channel
        return connect(token: token, wsURL: wsURL)
    }

    public func connect(using credentials: LoginOrRegisterResults) -> AsyncStream<CentrifugoEvent> {
        connect(token: credentials.centrifugoToken, wsURL: credentials.centrifugoWsUrl)
    }

    private func connect(token: String, wsURL: String) -> AsyncStream<CentrifugoEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: CentrifugoEvent.self)

        lock.lock()
        guard !didStart else {
            lock.unlock()
            continuation.finish()
            return stream
        }
        didStart = true
        self.continuation = continuation
        lock.unlock()

        store(readTask: Task { [weak self] in
            guard let self else { return }
            await run(token: token, wsURL: wsURL)
        })

        return stream
    }

    /// Tears the socket down from the caller's side (screen dismissed, wizard restarted).
    public func close() {
        transport.close(code: 1000, reason: nil)
        finish()
    }

    // MARK: - Lifecycle

    private func run(token: String, wsURL: String) async {
        // Watch for the close frame first: the stream buffers, so nothing is lost if the socket dies
        // during the handshake.
        store(closeTask: Task { [weak self] in
            guard let self else { return }
            for await event in transport.closeEvents {
                handleClose(event)
                break // One close per socket; there is nothing to reconnect to.
            }
        })

        // The URL is used verbatim — nothing is constructed or appended.
        guard let url = URL(string: wsURL) else {
            emit(.failed(CentrifugoErrorMessage.connectFailed))
            finish()
            return
        }

        do {
            try await transport.connect(to: url)
        } catch {
            emit(.failed(CentrifugoErrorMessage.connectFailed))
            finish()
            return
        }

        do {
            try await transport.send(connectFrame(token: token))
        } catch {
            emit(.failed(CentrifugoErrorMessage.connectionError))
            return
        }

        await readLoop()
    }

    private func readLoop() async {
        while !Task.isCancelled {
            let text: String
            do {
                text = try await transport.receive()
            } catch {
                // The web client's `onerror`. A socket that is merely finished has already told its
                // story through the close event, so only a genuine I/O failure speaks up here.
                // Either way the loop stops: there is no reconnect.
                if !isTransportClosed(error), !hasClosed() {
                    emit(.failed(CentrifugoErrorMessage.connectionError))
                }
                return
            }
            await handle(text)
        }
    }

    // MARK: - Frames

    /// Exactly `{"id":<n>,"connect":{"token":"<token>"}}`.
    ///
    /// Written by hand rather than through `JSONEncoder`, whose key order is not stable across
    /// processes — the wire format here is a fixed string, so it is produced as one.
    private func connectFrame(token: String) -> String {
        #"{"id":\#(frameIDs.next()),"connect":{"token":\#(Self.jsonQuoted(token))}}"#
    }

    /// The JSON literal for `value`, quotes and escaping included.
    ///
    /// Encoding a one-element array and trimming the brackets is the shortest way to reuse
    /// `JSONEncoder`'s escaping without depending on top-level fragment support.
    private static func jsonQuoted(_ value: String) -> String {
        guard let data = try? JSONEncoder().encode([value]),
              let text = String(data: data, encoding: .utf8),
              text.count >= 2 else {
            return "\"\""
        }
        return String(text.dropFirst().dropLast())
    }

    /// Recognition order is the web client's, top to bottom.
    private func handle(_ text: String) async {
        guard let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            emit(.failed(CentrifugoErrorMessage.parseFailure))
            return
        }

        // 1. A server ping is literally an object with zero keys. The pong carries no id.
        if object.isEmpty {
            try? await transport.send("{}")
            return
        }

        // 2. Any `connect` key means the reply arrived. Everything inside it is ignored —
        //    `client`, `version`, `expires`, `ttl`, `subs`, `ping`, `pong`, all of it.
        if object[Key.connect] != nil {
            emit(.connected)
            return
        }

        // 3. The login push. `push.channel` is *not* validated (the web client never looks at it).
        if object[Key.push] != nil {
            handlePush(object: object, data: data, text: text)
            return
        }

        // 4. An error frame leaves the socket open.
        if let error = object[Key.error] as? [String: Any] {
            let message = (error[Key.message] as? String) ?? CentrifugoErrorMessage.genericError
            emit(.failed(message))
            return
        }

        // Nothing above claimed it. Silently dropping a frame is how a lost login becomes
        // invisible — so it is logged instead (debug builds only). See `CentrifugoDiagnostics`.
        CentrifugoDiagnostics.logUnhandledFrame(text)
    }

    private func handlePush(object: [String: Any], data: Data, text: String) {
        let push = object[Key.push] as? [String: Any]
        let publication = push?[Key.pub] as? [String: Any]
        let payload = publication?[Key.data] as? [String: Any]

        // **The playlist build reports over this same socket**, with the same protocol and a different
        // push type. It is handled before the login branch because a build push is not a malformed login.
        if CentrifugoPushType.isPlaylistProgress(payload?[Key.type] as? String) {
            handlePlaylistProgress(data: data, text: text)
            return
        }

        // `"login"` **and** `"login_success"`, case-insensitively — the shipped tvOS client's rule,
        // see `CentrifugoPushType`. Every other push is dropped, but no longer in silence.
        guard CentrifugoPushType.isLogin(payload?[Key.type] as? String) else {
            CentrifugoDiagnostics.logUnhandledFrame(text)
            return
        }
        guard let envelope = try? JSONDecoder().decode(CentrifugoLoginPush.self, from: data) else {
            // `LoginPushData` is lenient in the T1.2b style, so the only thing that lands here is a
            // payload with no token at all (or a wire shape that changed above `pub.data`). The push
            // is still dropped — the wizard keeps waiting, the KI-26 shape — but the raw frame goes
            // to the console so the reason is recoverable.
            CentrifugoDiagnostics.logUndecodablePush(text)
            return
        }

        emit(.loginSucceeded(envelope.push.pub.data))
        // The web client closes the socket the moment login succeeds.
        transport.close(code: 1000, reason: nil)
    }

    /// A build-progress push.
    ///
    /// **The socket stays open**, unlike the login push: a build sends many of these and the caller
    /// decides when it is over (`PlaylistBuildStatus.isFinished`). Closing here would cut off the
    /// `success` message that carries the final counts.
    private func handlePlaylistProgress(data: Data, text: String) {
        guard let envelope = try? JSONDecoder().decode(CentrifugoPlaylistProgressPush.self, from: data) else {
            CentrifugoDiagnostics.logUndecodablePush(text)
            return
        }
        emit(.playlistProgress(envelope.push.pub.data))
    }

    private func handleClose(_ event: WebSocketCloseEvent) {
        lock.lock()
        guard !didClose else { return lock.unlock() }
        didClose = true
        lock.unlock()

        if let message = CentrifugoCloseCode.errorMessage(for: event.code) {
            emit(.failed(message))
        }
        emit(.closed(code: event.code))
        finish()
    }

    // MARK: - State

    private func emit(_ event: CentrifugoEvent) {
        lock.lock()
        let continuation = self.continuation
        lock.unlock()
        continuation?.yield(event)
    }

    private func finish() {
        lock.lock()
        guard !didFinish else { return lock.unlock() }
        didFinish = true
        let continuation = self.continuation
        let readTask = self.readTask
        let closeTask = self.closeTask
        lock.unlock()

        continuation?.finish()
        readTask?.cancel()
        closeTask?.cancel()
    }

    /// Synchronous on purpose: `NSLock` may not be taken across an `await`.
    private func store(readTask task: Task<Void, Never>) {
        lock.lock(); defer { lock.unlock() }
        readTask = task
    }

    private func store(closeTask task: Task<Void, Never>) {
        lock.lock(); defer { lock.unlock() }
        closeTask = task
    }

    private func hasClosed() -> Bool {
        lock.lock(); defer { lock.unlock() }
        return didClose
    }

    private func isTransportClosed(_ error: Error) -> Bool {
        (error as? WebSocketTransportError) == .closed
    }

    private enum Key {
        static let connect = "connect"
        static let push = "push"
        static let pub = "pub"
        static let data = "data"
        static let type = "type"
        static let error = "error"
        static let message = "message"
    }
}
