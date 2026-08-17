import XCTest
@testable import ZebraCore

/// S1a §6 bullets 6–16. Every test drives `MockWebSocketTransport`; no socket is ever opened and
/// nothing depends on wall-clock time.
final class CentrifugoClientTests: XCTestCase {
    private var transport: MockWebSocketTransport!
    private var client: CentrifugoClient!
    private var recorder: CentrifugoEventRecorder!

    override func tearDown() {
        client?.close()
        transport?.finish()
        client = nil
        recorder = nil
        transport = nil
        super.tearDown()
    }

    // MARK: - 6. The connect frame, and nothing else

    func testConnectSendsExactlyOneConnectFrameAndNeverSubscribes() async throws {
        startClient()

        let frame = try await nextSend()
        XCTAssertEqual(frame, #"{"id":1,"connect":{"token":"tok"}}"#)

        // The same assertion, independent of key order, so the test pins the protocol rather than
        // `JSONEncoder`'s output order.
        let object = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: Data(frame.utf8)) as? [String: Any]
        )
        XCTAssertEqual(Set(object.keys), ["id", "connect"])
        XCTAssertEqual(object["id"] as? Int, 1)
        XCTAssertEqual((object["connect"] as? [String: Any])?["token"] as? String, "tok")

        // The connect reply is the only moment a subscribe could plausibly be sent. It is not
        // (§4.2: the channel is baked into the JWT).
        transport.receiveFromServer(#"{"connect":{"client":"c1","version":"5.0.0"}}"#)
        let event = try await nextEvent()

        XCTAssertEqual(event, .connected)
        XCTAssertEqual(transport.recordedSends.count, 1)
        XCTAssertEqual(transport.recordedConnects.map(\.absoluteString), [Self.wsURL])
    }

    func testConnectFrameEscapesTheToken() async throws {
        // The frame is assembled as a string, so escaping is the client's own responsibility.
        startClient(Self.credentials(token: "a\"b\\c"))

        let frame = try await nextSend()

        XCTAssertEqual(frame, #"{"id":1,"connect":{"token":"a\"b\\c"}}"#)
    }

    // MARK: - 7. Ping / pong

    func testEmptyObjectIsAnsweredWithEmptyObjectAndEmitsNoEvent() async throws {
        startClient()
        _ = try await nextSend() // the connect frame

        transport.receiveFromServer("{}")

        let pong = try await nextSend()
        XCTAssertEqual(pong, "{}")

        // No event was emitted for the ping: the next event is the one that follows it.
        transport.receiveFromServer(#"{"connect":{}}"#)
        let event = try await nextEvent()
        XCTAssertEqual(event, .connected)
        XCTAssertEqual(recorder.allEvents, [.connected])
    }

    // MARK: - 8. Connect reply

    func testConnectReplyIsRecognizedByItsKeyAloneAndIgnoresEveryField() async throws {
        startClient()
        _ = try await nextSend()

        transport.receiveFromServer(
            #"{"id":1,"connect":{"client":"c1","version":"5","expires":true,"ttl":600,"subs":{"login:x":{}},"ping":25,"pong":true,"unknown":[1,2]}}"#
        )

        let event = try await nextEvent()
        XCTAssertEqual(event, .connected)
    }

    // MARK: - 9. Login push

    func testLoginPushEmitsDecodedPayloadAndClosesTheSocket() async throws {
        startClient()
        _ = try await nextSend()

        let push = try String(decoding: ModelFixture.data("login_push", area: "Auth"), as: UTF8.self)
        transport.receiveFromServer(push)

        let event = try await nextEvent()
        guard case let .loginSucceeded(data) = try XCTUnwrap(event) else {
            return XCTFail("expected .loginSucceeded, got \(String(describing: event))")
        }
        XCTAssertEqual(data.type, "login")
        XCTAssertEqual(data.token, "jwt_token")
        XCTAssertEqual(data.user.id, "u_1")
        XCTAssertEqual(data.user.email, "test@example.com")
        XCTAssertTrue(data.user.isFirstTimeLogin)

        let close = try await nextClose()
        XCTAssertEqual(close.code, 1000)
    }

    // MARK: - 9b. Both `type` spellings log in (device-test regression, 2026-08-05)

    /// The bug the owner hit: the magic link was clicked, the push arrived, and the app ignored it.
    /// The web client tests `type === 'login'`; the **shipped tvOS client** accepted
    /// `"login_success" || "login"` after `.lowercased()`. Both must work, in any casing.
    func testBothLoginTypeSpellingsEmitLoginSucceededAndCloseTheSocket() async throws {
        for spelling in ["login", "login_success", "LOGIN_SUCCESS", "Login"] {
            let transport = MockWebSocketTransport()
            let client = CentrifugoClient(transport: transport)
            let recorder = CentrifugoEventRecorder(client.connect(using: Self.credentials()))
            _ = try await withTestTimeout { await transport.nextSend() }

            transport.receiveFromServer(Self.loginPush(channel: "login:lr_abc123", type: spelling))

            let event = try await withTestTimeout { await recorder.next() }
            guard case let .loginSucceeded(data) = try XCTUnwrap(event) else {
                XCTFail("expected .loginSucceeded for type=\(spelling), got \(String(describing: event))")
                client.close(); transport.finish()
                continue
            }
            XCTAssertEqual(data.token, "jwt_token", spelling)
            XCTAssertEqual(data.user.id, "u_9", spelling)

            let close = try await withTestTimeout { await transport.nextClose() }
            XCTAssertEqual(close.code, 1000, spelling)

            client.close()
            transport.finish()
        }
    }

    /// The other half of the same device failure: a payload missing `lastName`, `role`,
    /// `isFirstTimeLogin`, `hasPlaylist` and `id` used to throw inside `LoginPushData` and drop the
    /// login on the floor. `token` is now the only required key.
    func testLoginPushWithAPartialPayloadStillLogsIn() async throws {
        startClient()
        _ = try await nextSend()

        transport.receiveFromServer(
            #"{"push":{"pub":{"data":{"type":"login_success","token":"jwt_token","user":{"email":"partial@example.com"}}}}}"#
        )

        let event = try await nextEvent()
        guard case let .loginSucceeded(data) = try XCTUnwrap(event) else {
            return XCTFail("expected .loginSucceeded, got \(String(describing: event))")
        }
        XCTAssertEqual(data.token, "jwt_token")
        XCTAssertEqual(data.user.email, "partial@example.com")
        XCTAssertEqual(data.user.lastName, "")
        XCTAssertEqual(data.user.role, "")
        XCTAssertEqual(data.user.id, "")
        XCTAssertFalse(data.user.isFirstTimeLogin)
        XCTAssertFalse(data.user.hasPlaylist)
    }

    /// The one thing leniency must **not** swallow: a push with no token cannot make a session, so it
    /// is dropped (and logged — see `testDiagnosticPrefixesAreTheStringsTheOwnerIsToldToSearchFor`).
    func testLoginPushWithoutATokenIsDroppedAndLeavesTheSocketOpen() async throws {
        startClient()
        _ = try await nextSend()

        transport.receiveFromServer(
            #"{"push":{"pub":{"data":{"type":"login","user":{"email":"a@b.co"}}}}}"#
        )
        transport.receiveFromServer(#"{"connect":{}}"#)

        let event = try await nextEvent()
        XCTAssertEqual(event, .connected, "the tokenless push must not have emitted anything")
        XCTAssertEqual(recorder.allEvents, [.connected])
        XCTAssertTrue(transport.recordedCloses.isEmpty)
    }

    // MARK: - 9c. The diagnostics (debug aid, remove in P-FINAL)

    /// These two strings are what the owner is told to search the Xcode console for. If a refactor
    /// renames them, the instruction in the spec's §8 stops working — so they are pinned.
    func testDiagnosticPrefixesAreTheStringsTheOwnerIsToldToSearchFor() {
        XCTAssertEqual(CentrifugoDiagnostics.unhandledFramePrefix, "[Centrifugo] unhandled frame:")
        XCTAssertEqual(
            CentrifugoDiagnostics.undecodablePushPrefix,
            "[Centrifugo] login push failed to decode:"
        )
    }

    func testDiagnosticTruncationKeepsTheFrameReadableAndCountsWhatItDropped() {
        XCTAssertEqual(CentrifugoDiagnostics.truncate("short", limit: 10), "short")
        XCTAssertEqual(CentrifugoDiagnostics.truncate("0123456789", limit: 10), "0123456789")
        XCTAssertEqual(
            CentrifugoDiagnostics.truncate("0123456789ab", limit: 10),
            "0123456789… (+2 more characters)"
        )
        XCTAssertEqual(CentrifugoDiagnostics.maxLoggedFrameLength, 2_000)
    }

    /// `CentrifugoPushType` is the single place the two accepted spellings live.
    func testAcceptedPushTypes() {
        XCTAssertTrue(CentrifugoPushType.isLogin("login"))
        XCTAssertTrue(CentrifugoPushType.isLogin("login_success"))
        XCTAssertTrue(CentrifugoPushType.isLogin("  Login_Success \n"))
        XCTAssertFalse(CentrifugoPushType.isLogin("logout"))
        XCTAssertFalse(CentrifugoPushType.isLogin(""))
        XCTAssertFalse(CentrifugoPushType.isLogin(nil))
        XCTAssertEqual(CentrifugoPushType.loginSpellings, ["login", "login_success"])
    }

    // MARK: - 10. Any other push type is ignored

    func testPushWithNonLoginTypeEmitsNothing() async throws {
        startClient()
        _ = try await nextSend()

        transport.receiveFromServer(#"{"push":{"channel":"login:lr_abc123","pub":{"data":{"type":"logout"}}}}"#)
        transport.receiveFromServer(#"{"connect":{}}"#)

        let event = try await nextEvent()
        XCTAssertEqual(event, .connected)
        XCTAssertEqual(recorder.allEvents, [.connected])
        XCTAssertTrue(transport.recordedCloses.isEmpty)
    }

    // MARK: - 11. The channel is never validated

    func testLoginPushOnAForeignChannelStillSucceeds() async throws {
        // Pinned deliberately: the web client never compares `push.channel` with
        // `centrifugoChannel`, and that parity must not be "hardened" away (§4.5).
        startClient()
        _ = try await nextSend()

        transport.receiveFromServer(Self.loginPush(channel: "someone:else"))

        let event = try await nextEvent()
        guard case let .loginSucceeded(data) = try XCTUnwrap(event) else {
            return XCTFail("expected .loginSucceeded, got \(String(describing: event))")
        }
        XCTAssertEqual(data.user.id, "u_9")

        let close = try await nextClose()
        XCTAssertEqual(close.code, 1000)
    }

    // MARK: - 12. Error frame

    func testErrorFrameEmitsItsMessageAndLeavesTheSocketOpen() async throws {
        startClient()
        _ = try await nextSend()

        transport.receiveFromServer(#"{"error":{"code":109,"message":"token expired"}}"#)

        let event = try await nextEvent()
        XCTAssertEqual(event, .failed("token expired"))
        XCTAssertTrue(transport.recordedCloses.isEmpty, "an error frame must not close the socket")
    }

    func testErrorFrameWithoutMessageFallsBackToConnectionError() async throws {
        startClient()
        _ = try await nextSend()

        transport.receiveFromServer(#"{"error":{"code":109}}"#)

        let event = try await nextEvent()
        XCTAssertEqual(event, .failed("Connection error"))
    }

    // MARK: - 13. Malformed JSON

    func testMalformedFrameEmitsParseFailure() async throws {
        startClient()
        _ = try await nextSend()

        transport.receiveFromServer("not json at all")

        let event = try await nextEvent()
        XCTAssertEqual(event, .failed("Failed to parse WebSocket message"))
    }

    // MARK: - 14. Close codes

    func testCloseCodeMapping() async throws {
        let cases: [(code: Int, message: String?)] = [
            (3012, "Connection lost - No pong response"),
            (3500, "Invalid or expired token"),
            (3501, "Invalid or expired token"),
            (1000, nil),
            (1006, nil)
        ]

        for testCase in cases {
            let transport = MockWebSocketTransport()
            let client = CentrifugoClient(transport: transport)
            let recorder = CentrifugoEventRecorder(client.connect(using: Self.credentials()))
            _ = try await withTestTimeout { await transport.nextSend() }

            transport.simulateServerClose(code: testCase.code)

            var expected: [CentrifugoEvent] = []
            if let message = testCase.message { expected.append(.failed(message)) }
            expected.append(.closed(code: testCase.code))

            for event in expected {
                let received = try await withTestTimeout { await recorder.next() }
                XCTAssertEqual(received, event, "code \(testCase.code)")
            }
            // Terminal: the stream finishes right after `.closed`.
            let end = try await withTestTimeout { await recorder.next() }
            XCTAssertNil(end, "code \(testCase.code)")

            client.close()
            transport.finish()
        }
    }

    // MARK: - 15. No reconnection, ever

    func testClientNeverReconnectsAfterAClose() async throws {
        startClient()
        _ = try await nextSend()

        transport.simulateServerClose(code: 1006)

        let closeEvent = try await nextEvent()
        XCTAssertEqual(closeEvent, .closed(code: 1006))
        let end = try await nextEvent()
        XCTAssertNil(end, "the stream is finished after a close")

        // A second `connect(using:)` is a no-op: the client is single-use, and recovery means a new
        // instance built from fresh credentials (§4.5).
        let second = CentrifugoEventRecorder(client.connect(using: Self.credentials()))
        let secondEvent = try await withTestTimeout { await second.next() }
        XCTAssertNil(secondEvent)
        XCTAssertEqual(transport.recordedConnects.count, 1)
    }

    // MARK: - 16. Frame ids

    func testFrameIDsIncrementMonotonically() async throws {
        let generator = FrameIDGenerator()
        XCTAssertEqual([generator.next(), generator.next(), generator.next()], [1, 2, 3])

        // And the client's first frame is id 1 — the counter is pre-incremented from 0.
        startClient()
        let frame = try await nextSend()
        XCTAssertTrue(frame.hasPrefix(#"{"id":1,"#), frame)

        // The pong carries no id at all, so it cannot disturb the sequence.
        transport.receiveFromServer("{}")
        let pong = try await nextSend()
        XCTAssertEqual(pong, "{}")
    }

    // MARK: - Connect failures

    func testConnectThrowEmitsFailedToConnect() async throws {
        transport = MockWebSocketTransport()
        transport.connectError = MockWebSocketTransport.TestError.refused
        client = CentrifugoClient(transport: transport)
        recorder = CentrifugoEventRecorder(client.connect(using: Self.credentials()))

        let event = try await nextEvent()
        XCTAssertEqual(event, .failed("Failed to connect to real-time service"))
        let end = try await nextEvent()
        XCTAssertNil(end)
        XCTAssertTrue(transport.recordedSends.isEmpty)
    }

    func testUnusableURLEmitsFailedToConnectWithoutTouchingTheTransport() async throws {
        transport = MockWebSocketTransport()
        client = CentrifugoClient(transport: transport)
        recorder = CentrifugoEventRecorder(client.connect(using: Self.credentials(url: "")))

        let event = try await nextEvent()
        XCTAssertEqual(event, .failed("Failed to connect to real-time service"))
        XCTAssertTrue(transport.recordedConnects.isEmpty)
    }

    func testReceiveFailureEmitsTheTransportErrorMessage() async throws {
        startClient()
        _ = try await nextSend()

        transport.failReceive()

        let event = try await nextEvent()
        XCTAssertEqual(event, .failed("WebSocket connection error"))
        // No reconnect: the read loop simply stops.
        XCTAssertEqual(transport.recordedConnects.count, 1)
    }

    // MARK: - Helpers

    private static let wsURL = "wss://centrifugo.example.com/connection/websocket"

    private static func credentials(
        url: String = wsURL,
        token: String = "tok",
        channel: String = "login:lr_abc123"
    ) -> LoginOrRegisterResults {
        LoginOrRegisterResults(
            loginRequestId: "lr_abc123",
            centrifugoToken: token,
            centrifugoChannel: channel,
            centrifugoWsUrl: url
        )
    }

    private static func loginPush(channel: String, type: String = "login") -> String {
        """
        {"push":{"channel":"\(channel)","pub":{"data":{"type":"\(type)","token":"jwt_token",
        "user":{"id":"u_9","email":"other@example.com","firstName":"Other","lastName":"User",
        "role":"user","isFirstTimeLogin":false,"hasPlaylist":true}}}}}
        """
    }

    private func startClient(_ credentials: LoginOrRegisterResults = CentrifugoClientTests.credentials()) {
        transport = MockWebSocketTransport()
        client = CentrifugoClient(transport: transport)
        recorder = CentrifugoEventRecorder(client.connect(using: credentials))
    }

    private func nextEvent() async throws -> CentrifugoEvent? {
        let recorder = self.recorder!
        return try await withTestTimeout { await recorder.next() }
    }

    private func nextSend() async throws -> String {
        let transport = self.transport!
        return try await withTestTimeout { await transport.nextSend() }
    }

    private func nextClose() async throws -> WebSocketCloseEvent {
        let transport = self.transport!
        return try await withTestTimeout { await transport.nextClose() }
    }
}
