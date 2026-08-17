import Foundation

/// HTTP verbs used by the API.
///
/// Raw values are lowercase to match the value reported in `APIError.method`.
public enum HTTPMethod: String, Equatable, Sendable, CaseIterable {
    case get
    case post
    case put
    case patch
    case delete

    /// Value written into `URLRequest.httpMethod`.
    var httpHeaderValue: String { rawValue.uppercased() }
}
