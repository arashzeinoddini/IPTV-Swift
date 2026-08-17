import Foundation
import ZebraCore

/// The Favorites screen's rows, as a pure function of the favourites list.
///
/// ## What this screen is
///
/// React's `Favorites.screen.tsx` is **Home's layout over a different list**: `<MainHero />` at the top
/// (`:215`) and `FeedGridRowV2`s beneath it (`:217-228`) — the same row component Home uses. What differs
/// is only where the rows come from. React fetches `GET /v1/favorites?page=1&perPage=100`
/// (`:47-57`, `useGetFavoritesQuery.ts:81-90`), which answers four buckets — `movie`, `series`, `live`,
/// `person` — and then, at `:60-136`, turns the first three into three collections in this order:
///
/// | id / key | title | source |
/// |---|---|---|
/// | `favorites-movies` | Favorite Movies | `:71-87` |
/// | `favorites-series` | Favorite Series | `:90-106` |
/// | `favorites-live` | Favorite Live TV | `:109-130` |
///
/// A bucket that is empty contributes no collection at all (`if (…​.length > 0)`), and `person` is
/// excluded in as many words at `:132`.
///
/// ## Why we do not make that request
///
/// The owner's instruction, and the reason this slice exists: *"this page reads all its data from the
/// cache, because we've cached all the favourites from Home, and it never happens that the user opens the
/// favorites page before the home page."*
///
/// Home's favourites **row** is the same list under another name. It is one cached entry —
/// `feed-collection-items/favorites/infinite/50/none`, verified in the device's own `query-cache.json` —
/// shared byte-for-byte by Home, Movies and Series because that row's request carries no `type`
/// (`FeedCollection.itemsType(screenType:)`). It is cross-type: the captured entry holds three movies,
/// one series and one live channel. Everything React's `/v1/favorites` call would return, we already have.
///
/// So the Favorites screen issues **no request of its own**. It reads that entry, buckets it, and renders.
/// The consequences, both good, are worth naming: a favourite toggled anywhere — Home, Movies, Series, or
/// this screen — lands in that one entry through `FeedRowPatch`, so this screen is never stale; and it
/// costs nothing to open.
///
/// ## The one deviation this creates
///
/// React asks for `perPage: 100`; Home's favourites row asks for **50** (`FeedPageSize.singlePageItems`).
/// A user with more than 50 favourites sees the first 50 here where the web would show 100. Recorded
/// rather than fixed: raising it would change Home's request too, and the honest fix is a real
/// `/v1/favorites` query when someone needs it.
enum FavoritesScreenRows {

    // MARK: - The three collections

    /// One bucket: which kind fills it, and the row it becomes.
    ///
    /// The keys carry the fragment `favorites` on purpose — that is what makes `FeedCollection.isFavorites`
    /// true, which is what makes the card menu offer *Remove from Favorites* on these cards without
    /// consulting any cache (`CardMenuRowRole.init(collection:)`). On this screen the row's own existence
    /// **is** the proof that the card is favourited, which is precisely React's rule
    /// (`FeedGridItem.tsx:382`). It also makes `isSinglePage` true, so no row here ever tries to paginate.
    ///
    /// ⚠️ Those keys never become cache keys. `HomeViewModel` fetches nothing for this screen, so nothing
    /// writes `feed-collection-items/favorites-movies/…`. That matters, because `FeedRowPatch.isFavoritesRow`
    /// matches by substring: if these three were ever cached, a favourited *movie* would be prepended into
    /// the cached *live* row as well. Keeping the screen read-only against the cache is what makes that
    /// impossible rather than merely unlikely.
    struct Section: Equatable, Sendable {
        let kind: FeedItemKind
        let collection: FeedCollection
    }

    /// React's three, in React's order.
    static let sections: [Section] = [
        Section(
            kind: .movie,
            collection: FeedCollection(
                id: "favorites-movies",
                key: "favorites-movies",
                name: "Favorite Movies",
                type: "movie"
            )
        ),
        Section(
            kind: .series,
            collection: FeedCollection(
                id: "favorites-series",
                key: "favorites-series",
                name: "Favorite Series",
                type: "series"
            )
        ),
        Section(
            kind: .live,
            collection: FeedCollection(
                id: "favorites-live",
                key: "favorites-live",
                name: "Favorite Live TV",
                type: "live"
            )
        ),
    ]

    /// The row titles are **React's** (`Favorites.screen.tsx:74`, `:93`, `:112`).
    ///
    /// The shipped tvOS screen calls the same two rows *"Movies"* and *"Series"*
    /// (`ContentFeedView.swift:2549`, `:2580`) and has no third. Ground rule 4 assigns visual treatment to
    /// the shipped app and behaviour — including copy, which every spec pins verbatim — to React, so
    /// React's longer titles ship and the tvOS pair is recorded here as the alternative if the owner
    /// prefers it.

    // MARK: - Building

    /// The collections a favourites list produces, in server order, **empty buckets omitted**.
    ///
    /// `HomeViewModel` keeps this list beside `rows` for the reason `applyCollections` does: it is the only
    /// thing that can say where a row belongs once that row has been dropped for being empty. On this
    /// screen every row is rebuilt from scratch on every change, so it is really `rows`' order made
    /// explicit — but `FavoritesRowPatch.insertionIndex` and the rest of the shared machinery read it, and
    /// handing them a truthful list costs nothing.
    static func collections(for items: [FeedItem]) -> [FeedCollection] {
        sections.filter { section in items.contains { $0.type == section.kind } }
            .map(\.collection)
    }

    /// The rows a favourites list produces.
    ///
    /// Order is preserved **within** a row: the cached list is in the order the server sent it, and
    /// `FeedRowPatch.prepending` puts a newly favourited title at its head, so "the thing you just saved is
    /// first" survives into this screen for free.
    ///
    /// De-duplication is `HomeRow.append`'s, and so is the kind filter — the same `accepts` a fetched page
    /// goes through. That is deliberate: it means a live channel is on this screen for exactly one reason
    /// (`FeedScreenType.allowsLiveInSessionLists`) rather than because this builder forgot to exclude it.
    static func rows(from items: [FeedItem], screen: FeedScreenType = .favorites) -> [HomeRow] {
        sections.compactMap { section in
            var row = HomeRow(collection: section.collection, screen: screen)
            row.append(items.filter { $0.type == section.kind })
            guard !row.items.isEmpty else { return nil }
            row.page = 1
            row.hasMore = false
            row.isLoading = false
            return row
        }
    }
}

// MARK: - Re-numbering

extension FavoritesRowChange {

    /// What happened to the **row list** between two rebuilds.
    ///
    /// The three feed screens splice a single card into "the favorites row" and report the row-level
    /// consequence themselves (`FavoritesRowPatch.apply`). This screen cannot: it has up to three
    /// favourites rows, and which one a card belongs to is decided by its kind, so splicing would have to
    /// re-implement the bucketing that `rows(from:)` already does. It rebuilds instead — and this is how the
    /// rebuild reports the same fact, so `FavoritesRowPatch.shifting` can re-number a focus tag either way.
    ///
    /// Only the single-row cases are distinguished, because only they can happen: one toggle changes one
    /// card, and one card belongs to one bucket. Anything larger answers `.none`, which tells the caller to
    /// leave focus alone — the honest answer when the screen has changed more than a focus tag can track.
    static func between(before: [HomeRow.ID], after: [HomeRow.ID]) -> FavoritesRowChange {
        if before == after { return .none }
        if after.count == before.count - 1,
           let index = firstDifference(before, after),
           Array(before[..<index] + before[(index + 1)...]) == after {
            return .removed(at: index)
        }
        if after.count == before.count + 1,
           let index = firstDifference(before, after),
           Array(after[..<index] + after[(index + 1)...]) == before {
            return .inserted(at: index)
        }
        return .none
    }

    /// The first position at which the two lists disagree, or the shorter one's length when one is a
    /// prefix of the other.
    private static func firstDifference(_ lhs: [HomeRow.ID], _ rhs: [HomeRow.ID]) -> Int? {
        for index in 0..<Swift.min(lhs.count, rhs.count) where lhs[index] != rhs[index] {
            return index
        }
        return Swift.min(lhs.count, rhs.count)
    }
}
