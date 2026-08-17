import Foundation

/// One page of a paged query: the items plus the wire `Pagination` block that came with them.
public struct Page<Item: Codable & Sendable>: Codable, Sendable {
    public let items: [Item]
    public let pagination: Pagination?

    public init(items: [Item], pagination: Pagination? = nil) {
        self.items = items
        self.pagination = pagination
    }

    /// 1-indexed page number, when the server sent one.
    public var number: Int? { pagination?.page }
}

/// The accumulated pages of an infinite query — React Query's `InfiniteData` equivalent.
public struct PagedQuery<Item: Codable & Sendable>: Codable, Sendable {
    public var pages: [Page<Item>]

    public init(pages: [Page<Item>] = []) {
        self.pages = pages
    }

    /// Every item, in page order — what a feed row or grid binds to.
    public var items: [Item] { pages.flatMap(\.items) }

    /// Appends `page`, or replaces the page carrying the same number: re-fetching page 2 must not
    /// produce a second page 2.
    public mutating func append(_ page: Page<Item>) {
        if let number = page.number,
           let existing = pages.firstIndex(where: { $0.number == number }) {
            pages[existing] = page
        } else {
            pages.append(page)
        }
    }
}

/// The two *contradictory* next-page rules the web client applies to the same `pagination` object
/// (**KI-18**).
///
/// There is deliberately **no default**: `QueryClient.fetchNextPage` always takes the rule from the
/// caller, because picking one here would silently change paging for half the app. Each feature slice
/// passes the rule its React counterpart uses, verbatim.
public enum NextPageRule {
    /// `total`-as-**page count**: feed-collections, live-categories, live-channels.
    /// `total <= 1 || page >= total` → no more pages.
    @Sendable public static func totalPages<I: Codable & Sendable>(_ page: Page<I>) -> Int? {
        guard let pagination = page.pagination else { return nil }
        guard pagination.total > 1, pagination.page < pagination.total else { return nil }
        return pagination.page + 1
    }

    /// `hasNext`-authoritative ("Use hasNext from backend (most reliable)"): feed-collection-items,
    /// search-collection, person-collection-items.
    @Sendable public static func hasNext<I: Codable & Sendable>(_ page: Page<I>) -> Int? {
        guard let pagination = page.pagination, pagination.hasNext else { return nil }
        return pagination.page + 1
    }
}

/// The first page every hook the app mounts asks for.
public enum PageDefaults {
    public static let initialPageParam = 1

    /// How many pages of a paged query survive a restore from disk (**KI-41**).
    ///
    /// One, so a warm launch renders the same row a cold one would: `initialPageParam` is the only
    /// page a first load ever asks for. Restoring more is what turned `Trending` into a 100-card,
    /// 100-focus-stop row that grew on every launch. The reasoning in full — including what React
    /// does instead — is on `PersistedCache.pageBounded(to:)`, which applies it.
    ///
    /// This bounds **restoring only**. Pages fetched during a run are all kept: dropping one under a
    /// user who is scrolling would make items vanish from the front of the row.
    public static let maxRestoredPages = 1
}

// `Pagination` ships as a `Decodable`-only wire type (it is never sent to the server). Caching a page
// means round-tripping it through JSON, so the encode half is added here rather than by editing the
// model — synthesis is unavailable in an extension, hence the explicit implementation.
/// Deliberately *not* named `CodingKeys`: the synthesized `Decodable` conformance already owns that
/// name inside `Pagination`, and re-declaring it in an extension breaks the compiler.
private enum PaginationEncodingKeys: String, CodingKey {
    case page, perPage, totalItems, total, hasNext
}

extension Pagination: Encodable {
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: PaginationEncodingKeys.self)
        try container.encode(page, forKey: .page)
        try container.encode(perPage, forKey: .perPage)
        try container.encode(totalItems, forKey: .totalItems)
        try container.encode(total, forKey: .total)
        try container.encode(hasNext, forKey: .hasNext)
    }
}
