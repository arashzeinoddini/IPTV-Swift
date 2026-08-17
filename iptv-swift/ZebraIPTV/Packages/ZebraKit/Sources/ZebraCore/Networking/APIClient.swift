import Foundation

/// Transport contract used by every service in `ZebraCore` and by feature ViewModels.
public protocol APIClientProtocol: Sendable {
    /// Sends `request` and decodes the raw response body into `Response`.
    ///
    /// The body is decoded as-is: the client never unwraps a response envelope.
    func send<Response: Decodable>(_ request: APIRequest) async throws -> Response

    /// Sends `request` and discards the response body, still validating the status.
    func send(_ request: APIRequest) async throws
}

/// `URLSession`-backed API client. Composes requests against one host, injects the bearer token,
/// decodes JSON success bodies and normalizes every failure into `APIError`.
public final class APIClient: APIClientProtocol, @unchecked Sendable {
    private let configuration: APIConfiguration
    private let session: URLSession
    private let tokenProvider: @Sendable () -> String?

    /// - Parameters:
    ///   - configuration: host + timeout.
    ///   - sessionConfiguration: copied before use; its `timeoutIntervalForRequest` is overwritten
    ///     with `configuration.timeout`. Tests pass an ephemeral configuration carrying a
    ///     `URLProtocol` stub.
    ///   - tokenProvider: consulted before every request that has `requiresAuth == true`.
    public init(
        configuration: APIConfiguration = .default,
        sessionConfiguration: URLSessionConfiguration = .default,
        tokenProvider: @escaping @Sendable () -> String? = { nil }
    ) {
        self.configuration = configuration
        self.tokenProvider = tokenProvider

        let sessionConfiguration = (sessionConfiguration.copy() as? URLSessionConfiguration) ?? sessionConfiguration
        sessionConfiguration.timeoutIntervalForRequest = configuration.timeout
        session = URLSession(configuration: sessionConfiguration)
    }

    // MARK: - APIClientProtocol

    public func send<Response: Decodable>(_ request: APIRequest) async throws -> Response {
        let data = try await responseData(for: request)
        do {
            return try JSONDecoder().decode(Response.self, from: data)
        } catch {
            throw APIError(
                kind: .decoding,
                status: nil,
                message: Self.message(for: error),
                errors: nil,
                path: request.path,
                method: request.method.rawValue
            )
        }
    }

    public func send(_ request: APIRequest) async throws {
        _ = try await responseData(for: request)
    }

    // MARK: - Transport

    private func responseData(for request: APIRequest) async throws -> Data {
        let urlRequest = try makeURLRequest(for: request)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: urlRequest)
        } catch {
            throw APIError(
                kind: .transport,
                status: nil,
                message: Self.message(for: error),
                errors: nil,
                path: request.path,
                method: request.method.rawValue
            )
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError(
                kind: .transport,
                status: nil,
                message: APIError.fallbackMessage,
                errors: nil,
                path: request.path,
                method: request.method.rawValue
            )
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            let body = try? JSONDecoder().decode(APIErrorBody.self, from: data)
            throw APIError(
                kind: .http,
                status: httpResponse.statusCode,
                message: Self.nonEmpty(body?.message) ?? APIError.fallbackMessage,
                errors: body?.errors,
                path: request.path,
                method: request.method.rawValue
            )
        }

        return data
    }

    // MARK: - Request composition

    private func makeURLRequest(for request: APIRequest) throws -> URLRequest {
        // Plain concatenation on purpose: `URL(string:relativeTo:)` would drop the base's `/api`.
        guard var components = URLComponents(string: configuration.baseURL + request.path) else {
            throw Self.invalidURLError(for: request)
        }
        if !request.queryItems.isEmpty {
            components.queryItems = request.queryItems
        }
        guard let url = components.url else {
            throw Self.invalidURLError(for: request)
        }

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = request.method.httpHeaderValue

        if let body = request.body {
            do {
                urlRequest.httpBody = try body.encoded(using: JSONEncoder())
            } catch {
                throw APIError(
                    kind: .decoding,
                    status: nil,
                    message: Self.message(for: error),
                    errors: nil,
                    path: request.path,
                    method: request.method.rawValue
                )
            }
            urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        if request.requiresAuth, let token = Self.nonEmpty(tokenProvider()) {
            urlRequest.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        for (field, value) in request.headers {
            urlRequest.setValue(value, forHTTPHeaderField: field)
        }

        return urlRequest
    }

    // MARK: - Helpers

    private static func invalidURLError(for request: APIRequest) -> APIError {
        APIError(
            kind: .transport,
            status: nil,
            message: APIError.fallbackMessage,
            errors: nil,
            path: request.path,
            method: request.method.rawValue
        )
    }

    /// Message fallback chain: decoded `message`, then the underlying error's description,
    /// then `"Request failed"`.
    private static func message(for error: Error) -> String {
        nonEmpty(error.localizedDescription) ?? APIError.fallbackMessage
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return value
    }
}
