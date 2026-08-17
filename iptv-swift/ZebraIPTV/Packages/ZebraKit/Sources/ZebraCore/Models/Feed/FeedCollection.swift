import Foundation

/// One row descriptor from `GET /v2/feed/home`.
///
/// The server sends **nothing** that marks a row as Top-10 or as a genre row — both are display-name
/// conventions in React *and* in the shipped tvOS app (see `FeedRowConventions`). The wire object also
/// carries `contentType`, `loginRequired`, `activePlaylistRequired`, `itemCount`, an inline `items[]`
/// and a `pagination` block; none of those are modelled here, because Home fetches every row's items
/// through the items endpoint anyway and the remaining flags are gates S8/S9 own.
public struct FeedCollection: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    /// The path segment of `GET /v2/feed/home/{key}`. Also the single-page discriminator.
    public let key: String
    /// The row's display title — and, unavoidably, its type discriminator.
    public let name: String
    /// `"collection"` | `"category"` — kept as a `String` because the server sends more
    /// (`mixed`, `genre`, `movie`, `series`, `live`).
    public let type: String

    public init(id: String, key: String, name: String, type: String = "collection") {
        self.id = id
        self.key = key
        self.name = name
        self.type = type
    }

    private enum CodingKeys: String, CodingKey {
        case id, key, name, type
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        // `key` is the only genuinely required field: without it the row has no items endpoint and
        // cannot be fetched at all. Everything else degrades.
        guard let key = container.decodeLenientOptionalString(forKey: .key)?.nilIfEmpty else {
            throw DecodingError.dataCorruptedError(
                forKey: .key,
                in: container,
                debugDescription: "feed collection without a key cannot be fetched"
            )
        }
        self.key = key
        // A row with no id falls back to its key, which is unique per feed response.
        id = container.decodeLenientOptionalString(forKey: .id)?.nilIfEmpty ?? key
        name = container.decodeLenientString(forKey: .name)
        type = container.decodeLenientString(forKey: .type, default: "collection")
    }

    // MARK: - Row conventions (the testable decisions)

    /// Continue-watching and favorites: **50 items, one page, no `type` filter** (S2 §3.2, React's
    /// behavior — the shipped app's 10-with-pagination is the weaker one).
    public var isSinglePage: Bool {
        FeedRowConventions.singlePageKeyFragments.contains { key.lowercased().contains($0) }
    }

    /// Top-10 rows get rank badges. Detected by **display-name substring**, in both apps.
    ///
    /// ⚠️ This matches `"Top 100"` too, because `String.contains("Top 10")` does. That is the shipped
    /// behavior in React (`collection.name.includes('Top 10')`) and in tvOS
    /// (`section.key.contains("top_10")`), so it is reproduced rather than "fixed", and logged as
    /// **KI-40**: the server should send a row `type` instead. A test pins the `"Top 100"` case.
    public var isTopTen: Bool {
        name.contains(FeedRowConventions.topTenNameFragment)
    }

    /// Genre rows. **Home does not render them at all** (owner decision 2026-08-05, S2 §3.2): genre
    /// rows belong to Movies and Series. React reaches the same place by disabling the row's item
    /// query, which left a permanently-empty 0-height row; we simply never create the row.
    public var isGenreRow: Bool {
        name.lowercased().contains(FeedRowConventions.genreNameFragment)
    }

    /// Continue-watching specifically — **not** favorites, which is the other single-page row.
    ///
    /// The server's continue-watching list is cross-type and includes live channels; on Home the owner
    /// does not want them (2026-08-05: *"in the continue watching row on the home screen, don't show the
    /// live items"*). A live channel has no meaningful "resume" position, so a progress row is the one
    /// place it does not belong.
    public var isContinueWatching: Bool {
        key.lowercased().contains(FeedRowConventions.continueWatchingKeyFragment)
    }

    /// Favorites specifically — the other half of `isSinglePage`.
    ///
    /// Read by `CardMenuRowRole`: on this row the card menu offers *Remove* from Favorites without
    /// consulting any cache, because the row's own existence is the proof (React does the same, with
    /// `isFavorites || cardStatus?.isFavorite` at `FeedGridItem.tsx:382`).
    public var isFavorites: Bool {
        key.lowercased().contains(FeedRowConventions.favoritesKeyFragment)
    }

    /// `perPage` for this row's items call.
    public var itemsPerPage: Int {
        isSinglePage ? FeedPageSize.singlePageItems : FeedPageSize.items
    }

    /// The `type` filter this row's items call sends.
    ///
    /// Single-page rows force it to `nil`: continue-watching and favorites are cross-type lists, and
    /// filtering them to the screen's type would hide half of what the user saved.
    ///
    /// **This is right for all three screens, not just Home** — verified against React rather than
    /// assumed (`HomeFeedRow.tsx:72`):
    ///
    /// ```ts
    /// type: isSinglePageRow ? undefined : collectionType || undefined,
    /// ```
    ///
    /// On Movies and Series `collectionType` is `'movie'`/`'series'` and is **discarded** for these two
    /// rows; the request goes out with no `type` and the server answers with the mixed list. The
    /// screen-specific narrowing is done on the client afterwards, by `FeedScreenType.acceptedItemKinds`.
    ///
    /// A consequence worth knowing: because the request is byte-identical across the three screens, so is
    /// its cache key, so all three share one cached continue-watching list. React relies on the same
    /// sharing (`useSessionListsPrefetch.ts:84-95` warms it with `type: undefined` precisely so the three
    /// screens de-duplicate onto one entry).
    public func itemsType(screenType: String?) -> String? {
        isSinglePage ? nil : screenType
    }

    /// `itemsType(screenType:)` for a caller that holds the screen rather than the raw wire string.
    public func itemsType(screen: FeedScreenType) -> String? {
        itemsType(screenType: screen.wireValue)
    }
}

/// The three display-name / key conventions the feed depends on, in one place so a test can name them.
public enum FeedRowConventions {
    /// Matched against a lowercased `key`.
    public static let singlePageKeyFragments = [continueWatchingKeyFragment, favoritesKeyFragment]
    public static let continueWatchingKeyFragment = "continue_watching"
    public static let favoritesKeyFragment = "favorites"
    /// Matched against `name`, **case-sensitively** — `includes('Top 10')` in React.
    public static let topTenNameFragment = "Top 10"
    /// Matched against a lowercased `name`.
    public static let genreNameFragment = "genre"
}

/// Page sizes, per S2 §3.2.
public enum FeedPageSize {
    /// `GET /v2/feed/home`.
    public static let collections = 5
    /// `GET /v2/feed/home/{key}`, ordinary row.
    public static let items = 10
    /// `GET /v2/feed/home/{key}`, continue-watching / favorites — fetched whole, never paginated.
    public static let singlePageItems = 50
}
