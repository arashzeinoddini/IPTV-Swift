import Foundation

/// The common response envelope: `{ status, success, message, results?: { data?: T, pagination? } }`.
///
/// `success` is the only reliable discriminator — callers check `success` together with the payload
/// they need. `status` and `message` are decoded for diagnostics and logging only; no behavior may
/// depend on them (`status` is absent on at least one endpoint, and `message` is free-form).
public struct APIResponse<T: Decodable & Sendable>: Decodable, Sendable {
    /// `pagination` is always a sibling of `data` inside `results` — never top-level, never nested
    /// inside `data`.
    public struct Results: Decodable, Sendable {
        public let data: T?
        public let pagination: Pagination?

        public init(data: T?, pagination: Pagination? = nil) {
            self.data = data
            self.pagination = pagination
        }
    }

    public let status: Int?
    public let success: Bool
    public let message: String?
    public let results: Results?

    public init(status: Int? = nil, success: Bool, message: String? = nil, results: Results? = nil) {
        self.status = status
        self.success = success
        self.message = message
        self.results = results
    }

    private enum CodingKeys: String, CodingKey {
        case status, success, message, results
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        status = try? container.decodeIfPresent(Int.self, forKey: .status)
        success = (try? container.decodeIfPresent(Bool.self, forKey: .success)) ?? false
        message = container.decodeEnvelopeMessage(forKey: .message)
        results = try container.decodeIfPresent(Results.self, forKey: .results)
    }
}

/// Envelope variant whose payload sits directly in `results`, with no `data` wrapper
/// (`POST /v1/auth/login-or-register`).
public struct APIRawResultsResponse<T: Decodable & Sendable>: Decodable, Sendable {
    public let status: Int?
    public let success: Bool
    public let message: String?
    public let results: T?

    public init(status: Int? = nil, success: Bool, message: String? = nil, results: T? = nil) {
        self.status = status
        self.success = success
        self.message = message
        self.results = results
    }

    private enum CodingKeys: String, CodingKey {
        case status, success, message, results
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        status = try? container.decodeIfPresent(Int.self, forKey: .status)
        success = (try? container.decodeIfPresent(Bool.self, forKey: .success)) ?? false
        message = container.decodeEnvelopeMessage(forKey: .message)
        results = try container.decodeIfPresent(T.self, forKey: .results)
    }
}

/// Envelope variant with no `results` at all (`DELETE /v1/user`, mutations that only report status).
public struct APIStatusResponse: Decodable, Sendable {
    public let status: Int?
    public let success: Bool
    public let message: String?

    public init(status: Int? = nil, success: Bool, message: String? = nil) {
        self.status = status
        self.success = success
        self.message = message
    }

    private enum CodingKeys: String, CodingKey {
        case status, success, message
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        status = try? container.decodeIfPresent(Int.self, forKey: .status)
        success = (try? container.decodeIfPresent(Bool.self, forKey: .success)) ?? false
        message = container.decodeEnvelopeMessage(forKey: .message)
    }
}

extension KeyedDecodingContainer {
    /// Decodes an envelope `message`, which the API types as `string | string[]`.
    /// An array is joined with `", "`; missing, null, and other shapes yield `nil` without throwing.
    func decodeEnvelopeMessage(forKey key: Key) -> String? {
        if let single = try? decodeIfPresent(String.self, forKey: key) {
            return single
        }
        if let list = try? decodeIfPresent([String].self, forKey: key) {
            return list.joined(separator: ", ")
        }
        return nil
    }
}
