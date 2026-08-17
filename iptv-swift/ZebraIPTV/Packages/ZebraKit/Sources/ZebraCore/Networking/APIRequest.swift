import Foundation

/// A single API call, described as a value.
///
/// `path` is written with its leading slash and `/v1` prefix, e.g. `/v1/me`; it is appended to
/// `APIConfiguration.baseURL` verbatim.
public struct APIRequest: Sendable {
    public let path: String
    public let method: HTTPMethod

    /// Percent-encoded by `URLComponents`. Empty means no query string at all (no trailing `?`).
    public let queryItems: [URLQueryItem]

    /// Per-request headers. Applied last, so they win over the client's own headers.
    public let headers: [String: String]

    /// JSON request body. `Content-Type: application/json` is set only when this is non-nil.
    public let body: APIRequestBody?

    /// When `true`, the client asks its token provider for a bearer token.
    public let requiresAuth: Bool

    public init(
        path: String,
        method: HTTPMethod = .get,
        queryItems: [URLQueryItem] = [],
        headers: [String: String] = [:],
        body: APIRequestBody? = nil,
        requiresAuth: Bool = true
    ) {
        self.path = path
        self.method = method
        self.queryItems = queryItems
        self.headers = headers
        self.body = body
        self.requiresAuth = requiresAuth
    }

    /// Convenience for calls that send an `Encodable` JSON body.
    public init<Body: Encodable & Sendable>(
        path: String,
        method: HTTPMethod,
        queryItems: [URLQueryItem] = [],
        headers: [String: String] = [:],
        jsonBody: Body,
        requiresAuth: Bool = true
    ) {
        self.init(
            path: path,
            method: method,
            queryItems: queryItems,
            headers: headers,
            body: APIRequestBody(jsonBody),
            requiresAuth: requiresAuth
        )
    }
}

/// Type-erased JSON request body. Encoding is deferred to the client so that any encoding failure
/// is normalized into `APIError` alongside every other failure.
public struct APIRequestBody: Sendable {
    private let encodeValue: @Sendable (JSONEncoder) throws -> Data

    public init<Value: Encodable & Sendable>(_ value: Value) {
        encodeValue = { encoder in try encoder.encode(value) }
    }

    public func encoded(using encoder: JSONEncoder) throws -> Data {
        try encodeValue(encoder)
    }
}
