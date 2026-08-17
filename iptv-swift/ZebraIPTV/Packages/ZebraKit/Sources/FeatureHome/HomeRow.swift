import Foundation
import ZebraCore

/// One feed row's state.
///
/// `isSinglePage` and `isTopTen` are copied off the collection at construction rather than recomputed,
/// so the row's behavior cannot drift from the row's rendering if the display name ever changes under
/// us mid-session.
public struct HomeRow: Identifiable, Equatable, Sendable {
    public let collection: FeedCollection
    public var items: [FeedItem]
    public var isLoading: Bool
    public var hasMore: Bool
    /// Highest page fetched so far. `0` means "nothing yet".
    public var page: Int
    /// Continue-watching / favorites: 50 items, fetched once, never paginated.
    public let isSinglePage: Bool
    /// Renders rank badges.
    public let isTopTen: Bool
    /// The kinds this screen may show, or `nil` for "everything" (Home). See
    /// `FeedScreenType.acceptedItemKinds`.
    public let acceptedKinds: Set<FeedItemKind>?
    /// Whether a live channel may appear in this row when the row is a session list. See
    /// `FeedScreenType.allowsLiveInSessionLists` — the Favorites screen is the one that says yes.
    ///
    /// Copied off the screen at construction for the same reason `isSinglePage` is copied off the
    /// collection: a row's admission rule must not be able to change under a row that is already
    /// rendering.
    public let allowsLiveInSessionLists: Bool

    public var id: String { collection.id }

    public init(collection: FeedCollection, screen: FeedScreenType = .home) {
        self.collection = collection
        items = []
        isLoading = false
        // A single-page row is never allowed to think it has more, whatever the server says.
        hasMore = !collection.isSinglePage
        page = 0
        isSinglePage = collection.isSinglePage
        isTopTen = collection.isTopTen
        acceptedKinds = screen.acceptedItemKinds
        allowsLiveInSessionLists = screen.allowsLiveInSessionLists
    }

    public var title: String { collection.name }

    /// Top-10 rows show ten cards and no more — the badge art only goes to `g10`.
    public var displayedItems: [FeedItem] {
        isTopTen ? Array(items.prefix(HomeRow.topTenLimit)) : items
    }

    public static let topTenLimit = 10

    /// The focus index at which the next page is requested (S2 §3.3). `count - 3`, never for a
    /// single-page row, and floored at 0 so a short row does not fire on its first card.
    public func shouldPaginate(focusedItemIndex index: Int) -> Bool {
        guard !isSinglePage, hasMore, !isLoading, !items.isEmpty else { return false }
        return index >= max(0, items.count - HomeRow.paginationLookahead)
    }

    /// How close to the end of a row focus has to get. Both apps use 3.
    public static let paginationLookahead = 3

    /// Appends a page, dropping ids we already hold.
    ///
    /// De-duplication is not paranoia: `PagedQuery` replaces a re-fetched page in place, but the
    /// server can and does return an item on two pages when the underlying list shifts between calls,
    /// and a duplicate `id` inside one `ForEach` makes SwiftUI mis-associate focus.
    mutating func append(_ newItems: [FeedItem]) {
        var seen = Set(items.map(\.id))
        for item in newItems where accepts(item) && seen.insert(item.id).inserted {
            items.append(item)
        }
    }

    /// Two filters, in order of generality.
    ///
    /// 1. **The screen's kinds.** Movies keeps `movie`/`genre`, Series keeps `series`/`genre`, Home keeps
    ///    everything. This is React's `typesToShow`, applied to every row's items
    ///    (`HomeFeedRow.tsx:78-81`), and it is what makes the *continue-watching* row on Movies show only
    ///    what a movies screen can resume — the request for that row deliberately carries no `type`
    ///    (see `FeedCollection.itemsType(screen:)`), so the server cannot do it for us.
    /// 2. **The two session lists drop live channels** — continue-watching *and* favorites (owner,
    ///    2026-08-05 for continue-watching, 2026-08-06 for favorites: *"live items are never shown on
    ///    Home, on the series page, or on the movies page"*). Both server lists are cross-type; the
    ///    three feed screens are where a live channel does not belong, and React agrees by construction —
    ///    its `typesToShow` never contains `live` on any of the three, so **no** row on Home, Movies or
    ///    Series shows a live card (`Home.screen.tsx:318-323`, applied at `HomeFeedRow.tsx:78-81`).
    ///    On Movies and Series rule 1 already excludes `live`; this rule is what applies it on Home,
    ///    where there is no screen filter. It is scoped to the single-page rows rather than to every row
    ///    because those are the only two that ask the server for a cross-type list
    ///    (`FeedCollection.itemsType(screenType:)` forces their `type` to `nil`) — an ordinary row is
    ///    already whatever the server was asked for.
    ///
    ///    ⚠️ **The Favorites screen is the exception, and it is the reason this rule is a property
    ///    rather than a literal.** Its rows are single-page favourites rows too, but a channel the user
    ///    favourited is exactly what that screen exists to show — React builds a *"Favorite Live TV"*
    ///    collection for it (`Favorites.screen.tsx:109-130`). `allowsLiveInSessionLists` carries that
    ///    answer, so the exception lives on `FeedScreenType` next to the rule it bends instead of as an
    ///    `if` here.
    ///
    /// Filtered on the way in rather than at render time, so the row's own counts — what
    /// `shouldPaginate` reads, what the hero indexes into — are counts of what is actually on screen. It
    /// is also what a card patched into the row on a favourite toggle has to pass
    /// (`FavoritesRowPatch.apply`), so favouriting a channel from Live TV cannot put a live card on Home.
    ///
    /// ⚠️ A filtered row can end up empty, and an empty row is removed entirely (`HomeViewModel.apply`).
    /// That is React's behaviour too (`HomeFeedRow.tsx:150`: `if (allItems.length === 0) return null`):
    /// a user whose continue-watching list holds only series sees no continue-watching row on Movies, and
    /// a user who has favourited nothing but live channels sees no favorites row at all.
    func accepts(_ item: FeedItem) -> Bool {
        if let acceptedKinds, !acceptedKinds.contains(item.type) { return false }
        guard collection.isSinglePage, !allowsLiveInSessionLists else { return true }
        return item.type != .live
    }
}
