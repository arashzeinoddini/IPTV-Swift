import XCTest
@testable import ZebraCore

final class APIClientTests: XCTestCase {
    override func setUp() {
        super.setUp()
        URLProtocolStub.reset()
    }

    override func tearDown() {
        URLProtocolStub.reset()
        super.tearDown()
    }

    // MARK: - 1. URL composition

    func testURLCompositionKeepsBasePathComponent() async throws {
        URLProtocolStub.stub(.ok(Data("{}".utf8)))
        let client = makeClient()

        let _: EmptyResponse = try await client.send(APIRequest(path: "/v1/me"))

        let request = try XCTUnwrap(URLProtocolStub.lastRequest)
        XCTAssertEqual(request.url?.absoluteString, "https://staging.zebraiptv.com/api/v1/me")
        XCTAssertEqual(request.httpMethod, "GET")
    }

    // MARK: - 2. Query encoding

    func testQueryItemsArePercentEncodedAndOmittedWhenEmpty() async throws {
        URLProtocolStub.stub(.ok(Data("{}".utf8)))
        let client = makeClient()

        let _: EmptyResponse = try await client.send(
            APIRequest(
                path: "/v1/auth/poll-login-status",
                queryItems: [URLQueryItem(name: "loginRequestId", value: "abc 123")]
            )
        )

        let withQuery = try XCTUnwrap(URLProtocolStub.lastRequest)
        XCTAssertEqual(
            withQuery.url?.absoluteString,
            "https://staging.zebraiptv.com/api/v1/auth/poll-login-status?loginRequestId=abc%20123"
        )

        let _: EmptyResponse = try await client.send(APIRequest(path: "/v1/me"))

        let withoutQuery = try XCTUnwrap(URLProtocolStub.lastRequest)
        let absoluteString = try XCTUnwrap(withoutQuery.url?.absoluteString)
        XCTAssertFalse(absoluteString.contains("?"))
        XCTAssertEqual(absoluteString, "https://staging.zebraiptv.com/api/v1/me")
    }

    // MARK: - 3. Auth header present

    func testBearerTokenIsInjectedWhenProviderReturnsToken() async throws {
        URLProtocolStub.stub(.ok(Data("{}".utf8)))
        let client = makeClient(token: { "tok123" })

        let _: EmptyResponse = try await client.send(APIRequest(path: "/v1/me"))

        let request = try XCTUnwrap(URLProtocolStub.lastRequest)
        XCTAssertEqual(request.header("Authorization"), "Bearer tok123")
    }

    // MARK: - 4. Auth header absent

    func testNoAuthorizationHeaderWhenTokenIsMissingOrEmpty() async throws {
        for token in [nil, ""] as [String?] {
            URLProtocolStub.reset()
            URLProtocolStub.stub(.ok(Data("{}".utf8)))
            let client = makeClient(token: { token })

            let _: EmptyResponse = try await client.send(APIRequest(path: "/v1/me"))

            let request = try XCTUnwrap(URLProtocolStub.lastRequest)
            XCTAssertNil(request.header("Authorization"), "token: \(String(describing: token))")
            XCTAssertEqual(URLProtocolStub.recordedRequests.count, 1)
        }
    }

    // MARK: - 5. Guest token

    func testGuestTokenIsSentVerbatim() async throws {
        URLProtocolStub.stub(.ok(Data("{}".utf8)))
        let client = makeClient(token: { "guest_token" })

        let _: EmptyResponse = try await client.send(APIRequest(path: "/v1/me"))

        let request = try XCTUnwrap(URLProtocolStub.lastRequest)
        XCTAssertEqual(request.header("Authorization"), "Bearer guest_token")
    }

    // MARK: - 6. Success decode

    func testSuccessBodyIsDecodedWithoutEnvelopeUnwrapping() async throws {
        URLProtocolStub.stub(.ok(try fixture("me_success")))
        let client = makeClient(token: { "tok123" })

        let response: CurrentUserResponseFixture = try await client.send(APIRequest(path: "/v1/me"))

        XCTAssertEqual(response.status, 200)
        XCTAssertEqual(response.results.data.email, "test@example.com")
        XCTAssertEqual(response.results.data.firstName, "Test")
        XCTAssertNil(response.results.data.lastName)
        XCTAssertFalse(response.results.data.isFirstTimeLogin)
    }

    // MARK: - 7. Request body

    func testJSONBodyAndContentTypeAreSetOnlyWhenBodyExists() async throws {
        URLProtocolStub.stub(.ok(Data("{}".utf8)))
        let client = makeClient()

        let _: EmptyResponse = try await client.send(
            APIRequest(
                path: "/v1/auth/login-or-register",
                method: .post,
                jsonBody: LoginOrRegisterBody(email: "a@b.com"),
                requiresAuth: false
            )
        )

        let postRequest = try XCTUnwrap(URLProtocolStub.lastRequest)
        XCTAssertEqual(postRequest.httpMethod, "POST")
        XCTAssertEqual(postRequest.header("Content-Type"), "application/json")
        let sentBody = try XCTUnwrap(postRequest.body)
        XCTAssertEqual(try JSONDecoder().decode([String: String].self, from: sentBody), ["email": "a@b.com"])

        let _: EmptyResponse = try await client.send(APIRequest(path: "/v1/me"))

        let getRequest = try XCTUnwrap(URLProtocolStub.lastRequest)
        XCTAssertNil(getRequest.header("Content-Type"))
        XCTAssertNil(getRequest.body)
    }

    // MARK: - 8. HTTP error with envelope

    func testHTTPErrorWithJSONEnvelopeIsNormalized() async throws {
        URLProtocolStub.stub(.status(422, data: try fixture("error_envelope")))
        let client = makeClient()

        let error = try await apiError {
            let _: EmptyResponse = try await client.send(
                APIRequest(
                    path: "/v1/auth/login-or-register",
                    method: .post,
                    jsonBody: LoginOrRegisterBody(email: "nope"),
                    requiresAuth: false
                )
            )
        }

        XCTAssertEqual(error.kind, .http)
        XCTAssertEqual(error.status, 422)
        XCTAssertEqual(error.message, "The given data was invalid.")
        XCTAssertEqual(error.errors, ["Email is required.", "Email must be a valid address."])
        XCTAssertEqual(error.path, "/v1/auth/login-or-register")
        XCTAssertEqual(error.method, "post")
    }

    // MARK: - 9. HTTP error, non-JSON body

    func testHTTPErrorWithNonJSONBodyFallsBackToMessageChain() async throws {
        URLProtocolStub.stub(.status(500, data: Data("<html>oops</html>".utf8)))
        let client = makeClient()

        let error = try await apiError {
            let _: EmptyResponse = try await client.send(APIRequest(path: "/v1/me"))
        }

        XCTAssertEqual(error.kind, .http)
        XCTAssertEqual(error.status, 500)
        XCTAssertFalse(error.message.isEmpty)
        XCTAssertEqual(error.message, "Request failed")
        XCTAssertNil(error.errors)
    }

    // MARK: - 10. 401 is inert

    func testUnauthorizedIsSurfacedOnceWithoutRetryOrRefresh() async throws {
        URLProtocolStub.stub(.status(401, data: Data(#"{"message":"Unauthenticated."}"#.utf8)))
        let counter = CallCounter()
        let client = makeClient(token: {
            counter.increment()
            return "expired_token"
        })

        let error = try await apiError {
            let _: EmptyResponse = try await client.send(APIRequest(path: "/v1/me"))
        }

        XCTAssertEqual(error.kind, .http)
        XCTAssertEqual(error.status, 401)
        XCTAssertEqual(error.message, "Unauthenticated.")
        XCTAssertEqual(URLProtocolStub.recordedRequests.count, 1)
        XCTAssertEqual(counter.count, 1)
    }

    // MARK: - 11. Transport error

    func testTransportFailureIsNormalized() async throws {
        let urlError = URLError(.notConnectedToInternet)
        URLProtocolStub.stub(.failure(urlError))
        let client = makeClient()

        let error = try await apiError {
            let _: EmptyResponse = try await client.send(APIRequest(path: "/v1/me"))
        }

        XCTAssertEqual(error.kind, .transport)
        XCTAssertNil(error.status)
        XCTAssertEqual(error.message, urlError.localizedDescription)
        XCTAssertEqual(error.path, "/v1/me")
        XCTAssertEqual(error.method, "get")
    }

    // MARK: - 12. Decoding error

    func testDecodingFailureIsNormalized() async throws {
        URLProtocolStub.stub(.ok(Data(#"{"unexpected":true}"#.utf8)))
        let client = makeClient()

        let error = try await apiError {
            let _: CurrentUserResponseFixture = try await client.send(APIRequest(path: "/v1/me"))
        }

        XCTAssertEqual(error.kind, .decoding)
        XCTAssertNil(error.status)
        XCTAssertFalse(error.message.isEmpty)
    }

    // MARK: - 13. Void overload

    func testVoidOverloadAcceptsNoContentAndStillNormalizesErrors() async throws {
        URLProtocolStub.stub(.status(204))
        let client = makeClient(token: { "tok123" })

        try await client.send(APIRequest(path: "/v1/user", method: .delete))
        XCTAssertEqual(URLProtocolStub.recordedRequests.count, 1)
        XCTAssertEqual(URLProtocolStub.lastRequest?.httpMethod, "DELETE")

        URLProtocolStub.stub(.status(403, data: Data(#"{"message":"Forbidden."}"#.utf8)))
        let error = try await apiError {
            try await client.send(APIRequest(path: "/v1/user", method: .delete))
        }

        XCTAssertEqual(error.kind, .http)
        XCTAssertEqual(error.status, 403)
        XCTAssertEqual(error.method, "delete")
    }

    // MARK: - 14. Configuration defaults

    func testConfigurationDefaults() {
        let configuration = APIConfiguration()

        XCTAssertEqual(configuration.baseURL, "https://staging.zebraiptv.com/api")
        XCTAssertEqual(configuration.timeout, 30)
        XCTAssertEqual(APIConfiguration.default, configuration)
        XCTAssertEqual(APIConfiguration.staging, configuration)
    }
}

// MARK: - Helpers

private extension APIClientTests {
    func makeClient(
        configuration: APIConfiguration = .default,
        token: @escaping @Sendable () -> String? = { nil }
    ) -> APIClient {
        APIClient(
            configuration: configuration,
            sessionConfiguration: URLProtocolStub.makeSessionConfiguration(),
            tokenProvider: token
        )
    }

    func fixture(_ name: String) throws -> Data {
        let candidates = [
            Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures/Networking"),
            Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Networking"),
            Bundle.module.url(forResource: name, withExtension: "json")
        ]
        let url = try XCTUnwrap(candidates.compactMap { $0 }.first, "fixture \(name).json not found in test bundle")
        return try Data(contentsOf: url)
    }

    /// Runs `operation`, requiring it to throw an `APIError`.
    func apiError<T>(
        file: StaticString = #filePath,
        line: UInt = #line,
        _ operation: () async throws -> T
    ) async throws -> APIError {
        do {
            _ = try await operation()
        } catch let error as APIError {
            return error
        } catch {
            XCTFail("expected APIError, got \(error)", file: file, line: line)
            throw error
        }
        XCTFail("expected APIError, call succeeded", file: file, line: line)
        throw APIError(kind: .transport, message: "unreachable")
    }
}

// MARK: - Test-local response models (real domain models are T1.2)

private struct EmptyResponse: Decodable {}

private struct CurrentUserResponseFixture: Decodable {
    struct Results: Decodable {
        let data: CurrentUser
    }

    struct CurrentUser: Decodable {
        let email: String
        let firstName: String?
        let lastName: String?
        let createdAt: String
        let isFirstTimeLogin: Bool
        let isOnFreeTrial: Bool
        let hasUsedFreeTrial: Bool
    }

    let status: Int
    let success: Bool
    let message: String
    let results: Results
}

private struct LoginOrRegisterBody: Encodable, Sendable {
    let email: String
}

private final class CallCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0

    func increment() {
        lock.lock(); defer { lock.unlock() }
        value += 1
    }

    var count: Int {
        lock.lock(); defer { lock.unlock() }
        return value
    }
}
