import Foundation

/// The single error type every `APIClient` call throws.
public struct APIError: Error, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// Response arrived with a status outside `200...299`.
        case http
        /// The request never produced a usable HTTP response (offline, timeout, cancelled…).
        case transport
        /// The response body could not be decoded into the requested type, or a request body
        /// could not be encoded.
        case decoding
    }

    public let kind: Kind
    /// HTTP status; `nil` for `.transport` and `.decoding`.
    public let status: Int?
    public let message: String
    /// Server-provided validation messages.
    public let errors: [String]?
    /// Request path, e.g. `/v1/me`.
    public let path: String?
    /// Lowercase HTTP method, e.g. `get`.
    public let method: String?

    public init(
        kind: Kind,
        status: Int? = nil,
        message: String,
        errors: [String]? = nil,
        path: String? = nil,
        method: String? = nil
    ) {
        self.kind = kind
        self.status = status
        self.message = message
        self.errors = errors
        self.path = path
        self.method = method
    }

    /// Last resort message when neither the body nor an underlying error offers one.
    public static let fallbackMessage = "Request failed"
}

/// Shape of an error response body: `{ "message": String, "errors": [String]? }`.
struct APIErrorBody: Decodable {
    let message: String?
    let errors: [String]?
}
