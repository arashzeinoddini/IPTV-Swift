import Foundation

/// The three auth endpoints the login flow needs.
///
/// Nothing here touches the session store: callers own the session (T1.3).
public protocol AuthServiceProtocol: Sendable {
    /// `POST /v1/auth/login-or-register` — asks the backend to mail a login link and returns the
    /// Centrifugo credentials the wizard listens on.
    func loginOrRegister(email: String) async throws -> LoginOrRegisterResults

    /// `GET /v1/me`.
    func currentUser() async throws -> CurrentUserData

    /// `DELETE /v1/user`.
    func deleteAccount() async throws
}

/// The "HTTP 200 but the envelope says `success: false`" case.
///
/// Kept separate from `APIError` so callers can tell a transport/HTTP failure from a well-formed
/// refusal.
public enum AuthServiceError: Error, Equatable, Sendable {
    /// `success == false`, or `success == true` with the payload missing.
    case unsuccessful(message: String?)
}

/// `APIClient`-backed implementation. No caching, no retry, no session mutation.
public struct AuthService: AuthServiceProtocol {
    private let client: APIClientProtocol

    public init(client: APIClientProtocol) {
        self.client = client
    }

    // MARK: - AuthServiceProtocol

    public func loginOrRegister(email: String) async throws -> LoginOrRegisterResults {
        let request = APIRequest(
            path: Path.loginOrRegister,
            method: .post,
            jsonBody: LoginOrRegisterBody(email: email)
        )

        // The payload sits directly in `results`, with no `data` wrapper.
        let response: APIRawResultsResponse<LoginOrRegisterResults> = try await client.send(request)

        guard response.success, let results = response.results else {
            throw AuthServiceError.unsuccessful(message: response.message)
        }
        return results
    }

    public func currentUser() async throws -> CurrentUserData {
        let request = APIRequest(path: Path.currentUser)

        let response: APIResponse<CurrentUserData> = try await client.send(request)

        // The web client checks exactly `response.success && response.results` before using it —
        // and never special-cases 401 (KI-1), so an `APIError` propagates untouched.
        guard response.success, let user = response.results?.data else {
            throw AuthServiceError.unsuccessful(message: response.message)
        }
        return user
    }

    public func deleteAccount() async throws {
        let request = APIRequest(path: Path.deleteUser, method: .delete)

        // KI-22: the web client never inspects this response — a non-throwing call *is* the success
        // signal. The body is decoded so a well-formed envelope is still validated in shape, but
        // neither `success` nor a decode failure may turn into a thrown error: only transport and
        // HTTP failures throw.
        do {
            let _: APIStatusResponse = try await client.send(request)
        } catch let error as APIError where error.kind == .decoding {
            return
        }
    }

    // MARK: - Wire details

    private enum Path {
        static let loginOrRegister = "/v1/auth/login-or-register"
        static let currentUser = "/v1/me"
        static let deleteUser = "/v1/user"
    }

    /// Serializes to exactly `{"email":"<email>"}`.
    private struct LoginOrRegisterBody: Encodable, Sendable {
        let email: String
    }
}
