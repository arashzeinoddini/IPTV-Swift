import Foundation

/// Pagination block, always a sibling of `data` inside a response's `results`.
///
/// Deliberately carries **no** `hasMorePages` / next-page helper: the web client applies two
/// incompatible rules (`total`-based in feed and live-TV, `hasNext`-based in feed-items, search and
/// person), so each feature slice must carry its own rule verbatim.
public struct Pagination: Decodable, Equatable, Sendable {
    /// Current page, 1-indexed.
    public let page: Int
    public let perPage: Int
    public let totalItems: Int
    /// Total **page** count (not item count — `totalItems` is the item count).
    public let total: Int
    public let hasNext: Bool

    public init(page: Int, perPage: Int, totalItems: Int, total: Int, hasNext: Bool) {
        self.page = page
        self.perPage = perPage
        self.totalItems = totalItems
        self.total = total
        self.hasNext = hasNext
    }
}
