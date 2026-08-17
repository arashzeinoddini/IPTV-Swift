import XCTest
@testable import ZebraCore

/// S1a §6 bullets 1–5. Every call goes through `URLProtocolStub`; the network is never touched.
final class AuthServiceTests: XCTestCase {
    override func setUp() {
        super.setUp()
        URLProtocolStub.reset()
    }

    override func tearDown() {
        URLProtocolStub.reset()
        super.tearDown()
    }

    // MARK: - 1. login-or-register

    func testLoginOrRegisterPostsTheEmailAndDecodesRawResults() async throws {
        URLProtocolStub.stub(.ok(try ModelFixture.data("login_or_register", area: "Auth")))

        let results = try await makeService().loginOrRegister(email: "a@b.com")

        let request = try XCTUnwrap(URLProtocolStub.lastRequest)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(
            request.url?.absoluteString,
            "https://staging.zebraiptv.com/api/v1/auth/login-or-register"
        )
        XCTAssertEqual(request.header("Content-Type"), "application/json")
        let body = try XCTUnwrap(request.body)
        XCTAssertEqual(String(decoding: body, as: UTF8.self), #"{"email":"a@b.com"}"#)

        XCTAssertEqual(results.loginRequestId, "lr_abc123")
        XCTAssertEqual(results.centrifugoToken, "cent_tok")
        XCTAssertEqual(results.centrifugoChannel, "login:lr_abc123")
        XCTAssertEqual(results.centrifugoWsUrl, "wss://centrifugo.example.com/connection/websocket")
    }

    // MARK: - 2. `success: false` is a refusal, not a decode failure

    func testLoginOrRegisterThrowsUnsuccessfulWhenTheEnvelopeSaysSo() async throws {
        URLProtocolStub.stub(
            .ok(Data(#"{"status":200,"success":false,"message":"Too many requests"}"#.utf8))
        )

        do {
            _ = try await makeService().loginOrRegister(email: "a@b.com")
            XCTFail("expected AuthServiceError.unsuccessful")
        } catch let error as AuthServiceError {
            XCTAssertEqual(error, .unsuccessful(message: "Too many requests"))
        }
    }

    func testLoginOrRegisterThrowsUnsuccessfulWhenResultsAreMissing() async throws {
        URLProtocolStub.stub(.ok(Data(#"{"status":200,"success":true}"#.utf8)))

        do {
            _ = try await makeService().loginOrRegister(email: "a@b.com")
            XCTFail("expected AuthServiceError.unsuccessful")
        } catch let error as AuthServiceError {
            XCTAssertEqual(error, .unsuccessful(message: nil))
        }
    }

    // MARK: - 3. /v1/me

    func testCurrentUserDecodesTheFullMePayload() async throws {
        URLProtocolStub.stub(.ok(try ModelFixture.data("me_full", area: "Auth")))

        let user = try await makeService().currentUser()

        let request = try XCTUnwrap(URLProtocolStub.lastRequest)
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.url?.absoluteString, "https://staging.zebraiptv.com/api/v1/me")

        XCTAssertEqual(user.email, "test@example.com")
        XCTAssertEqual(user.firstName, "Test")
        XCTAssertNil(user.lastName)
        XCTAssertEqual(user.selectedPlaylist?.id, "pl_1")
        XCTAssertEqual(user.subscription?.tier, "subscriber")
    }

    func testCurrentUserThrowsUnsuccessfulWhenSuccessIsFalse() async throws {
        URLProtocolStub.stub(
            .ok(Data(#"{"status":200,"success":false,"message":"nope","results":{"data":null}}"#.utf8))
        )

        do {
            _ = try await makeService().currentUser()
            XCTFail("expected AuthServiceError.unsuccessful")
        } catch let error as AuthServiceError {
            XCTAssertEqual(error, .unsuccessful(message: "nope"))
        }
    }

    // MARK: - 4. A 401 is just an `APIError` (KI-1 parity: no special-casing anywhere)

    func testCurrentUserPropagatesAPIErrorUnchanged() async throws {
        URLProtocolStub.stub(
            .status(401, data: Data(#"{"message":"Unauthenticated"}"#.utf8))
        )

        do {
            _ = try await makeService().currentUser()
            XCTFail("expected APIError")
        } catch let error as APIError {
            XCTAssertEqual(error.kind, .http)
            XCTAssertEqual(error.status, 401)
            XCTAssertEqual(error.message, "Unauthenticated")
            XCTAssertEqual(error.path, "/v1/me")
            XCTAssertEqual(error.method, "get")
        }
    }

    // MARK: - 5. DELETE /v1/user never checks `success` (KI-22)

    func testDeleteAccountSucceedsEvenWhenTheEnvelopeReportsFailure() async throws {
        // KI-22: `DeleteAccountConfirmModal` awaits the call and treats "did not throw" as success —
        // the response body is never inspected. Parity means `success: false` must NOT throw here.
        URLProtocolStub.stub(.ok(Data(#"{"status":200,"success":false,"message":"ignored"}"#.utf8)))

        try await makeService().deleteAccount()

        let request = try XCTUnwrap(URLProtocolStub.lastRequest)
        XCTAssertEqual(request.httpMethod, "DELETE")
        XCTAssertEqual(request.url?.absoluteString, "https://staging.zebraiptv.com/api/v1/user")
    }

    func testDeleteAccountIgnoresAnUndecodableBody() async throws {
        // Same reasoning as above: a body the envelope cannot parse is still not a failure signal.
        URLProtocolStub.stub(.ok(Data("<html>not json</html>".utf8)))

        try await makeService().deleteAccount()
    }

    func testDeleteAccountThrowsOnHTTP500() async throws {
        URLProtocolStub.stub(.status(500, data: Data(#"{"message":"boom"}"#.utf8)))

        do {
            try await makeService().deleteAccount()
            XCTFail("expected APIError")
        } catch let error as APIError {
            XCTAssertEqual(error.kind, .http)
            XCTAssertEqual(error.status, 500)
        }
    }

    // MARK: - Helpers

    private func makeService(token: @escaping @Sendable () -> String? = { nil }) -> AuthService {
        AuthService(
            client: APIClient(
                sessionConfiguration: URLProtocolStub.makeSessionConfiguration(),
                tokenProvider: token
            )
        )
    }
}
