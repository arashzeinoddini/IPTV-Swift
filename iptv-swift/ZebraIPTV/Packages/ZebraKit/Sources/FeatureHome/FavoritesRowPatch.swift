import Foundation
import ZebraCore

/// What a favourite toggle did to the **row list**, as opposed to a row's items.
///
/// It exists because the screen's focus tags are *positions* (`HomeFocus.card(rowIndex:itemIndex:)`), so
/// a favorites row that appears or disappears silently re-numbers every row below it. The menu is about
/// to hand focus back to a card by index; without this the card it lands on is the neighbour's.
enum FavoritesRowChange: Equatable, Sendable {
    /// The favorites row's items changed, or nothing changed. Either way no index moved.
    case none
    /// A favorites row that had been dropped for being empty was rebuilt at this index.
    case inserted(at: Int)
    /// The favorites row emptied and was removed from this index.
    case removed(at: Int)
}

/// The other half of the favourite patch: the rows that are **on screen right now**.
///
/// `FeedRowPatch` rewrites the cached payload so the row is still right after a tab switch or a relaunch;
/// this rewrites the rows the view is bound to so it is right *immediately*. Both are needed, and for the
/// reason the report names — the owner favourited a film, scrolled up, and the Favorites row had not
/// changed, because the old code only marked caches stale and nothing re-read them.
///
/// React needs no equivalent: its rows *are* the cache (`useGetFeedCollectionItemsInfiniteQuery` inside
/// `HomeFeedRow`), so patching the entry re-renders the row. Ours holds `[HomeRow]` in a view model, so
/// the same fact has to be written twice.
///
/// A pure function over `[HomeRow]`, deliberately: "does favouriting a live channel put a card on Home?"
/// is then a test, not a device session.
enum FavoritesRowPatch {

    struct Outcome: Equatable {
        var rows: [HomeRow]
        var change: FavoritesRowChange
    }

    /// - Parameters:
    ///   - isFavorite: the server's **new** state, straight from `POST /v1/favorites/toggle`.
    ///   - item: the card the menu acted on. It may live in any row — favouriting from Trending has to
    ///     change the Favorites row just the same, which is what React's step 3 does regardless of where
    ///     the toggle came from (`cache-manager.ts:447-464`).
    ///   - rows: the screen's current rows.
    ///   - collections: every collection the feed returned, in server order — including ones whose row was
    ///     dropped for being empty. Needed to put a rebuilt Favorites row back where it belongs.
    ///   - screen: which of the three screens, so the rebuilt row carries the right kind filter.
    static func apply(
        isFavorite: Bool,
        item: FeedItem,
        rows: [HomeRow],
        collections: [FeedCollection],
        screen: FeedScreenType
    ) -> Outcome {
        isFavorite
            ? adding(item, to: rows, collections: collections, screen: screen)
            : removing(item, from: rows)
    }

    // MARK: - Add

    private static func adding(
        _ item: FeedItem,
        to rows: [HomeRow],
        collections: [FeedCollection],
        screen: FeedScreenType
    ) -> Outcome {
        // The same projection the cache gets, so the visible row and the cached row hold the same card.
        let entry = FeedRowPatch.favoritesEntry(for: item)
        var rows = rows

        if let index = rows.firstIndex(where: { $0.collection.isFavorites }) {
            // **The screen's own rule wins.** A live channel favourited from Live TV must not appear in
            // Home's favorites row, and a series favourited on Home must not appear in the Movies one:
            // `HomeRow.accepts` is the single place that decides, and the patch obeys it exactly as a
            // fetched page does.
            guard rows[index].accepts(entry),
                  !rows[index].items.contains(where: { FeedRowPatch.matches(entry, $0) }) else {
                return Outcome(rows: rows, change: .none)
            }
            // Head, matching React's `prependItemToFeedPage`.
            rows[index].items.insert(entry, at: 0)
            return Outcome(rows: rows, change: .none)
        }

        // No favorites row on screen. Either the feed has none at all — nothing to do — or it had one and
        // `HomeViewModel.apply` dropped it for being empty, which is precisely the state a user with no
        // favourites is in when they favourite their first title.
        guard let collection = collections.first(where: { $0.isFavorites }) else {
            return Outcome(rows: rows, change: .none)
        }
        var row = HomeRow(collection: collection, screen: screen)
        guard row.accepts(entry) else { return Outcome(rows: rows, change: .none) }
        row.items = [entry]
        row.hasMore = false
        let index = insertionIndex(for: collection, in: rows, collections: collections)
        rows.insert(row, at: index)
        return Outcome(rows: rows, change: .inserted(at: index))
    }

    // MARK: - Remove

    private static func removing(_ item: FeedItem, from rows: [HomeRow]) -> Outcome {
        var rows = rows
        guard let index = rows.firstIndex(where: { $0.collection.isFavorites }) else {
            return Outcome(rows: rows, change: .none)
        }
        let before = rows[index].items.count
        rows[index].items.removeAll { FeedRowPatch.matches(item, $0) }
        guard rows[index].items.count != before else { return Outcome(rows: rows, change: .none) }

        // An emptied row is removed for the same reason `HomeViewModel.apply` removes one: a 0-height row
        // is somewhere focus can land and nothing can be seen.
        if rows[index].items.isEmpty {
            rows.remove(at: index)
            return Outcome(rows: rows, change: .removed(at: index))
        }
        return Outcome(rows: rows, change: .none)
    }

    // MARK: - Placement

    /// Where a row for `collection` goes so `rows` stays in server order.
    ///
    /// Shared with `HomeViewModel.resyncSessionListRows`, which rebuilds a dropped continue-watching or
    /// favorites row from the cache for the same reason: a row that comes back must come back in its own
    /// place, not at the end of the feed.
    static func insertionIndex(
        for collection: FeedCollection,
        in rows: [HomeRow],
        collections: [FeedCollection]
    ) -> Int {
        guard let target = collections.firstIndex(where: { $0.id == collection.id }) else {
            return rows.count
        }
        let order = Dictionary(
            collections.enumerated().map { ($0.element.id, $0.offset) },
            uniquingKeysWith: { first, _ in first }
        )
        return rows.firstIndex { (order[$0.collection.id] ?? Int.max) > target } ?? rows.count
    }

    // MARK: - Focus

    /// Re-numbers a focus tag after the row list changed under it.
    ///
    /// Only a card tag can move: `.headerCardCTA` and `.refresh` are not row-relative, and `nil` means
    /// "leave focus alone".
    /// The same re-numbering, for the three-case focus outcome the card menu answers with.
    ///
    /// Only `.move` carries a row index, so `.leaveAlone` and `.fallBackToEntryRule` pass through
    /// untouched — a focus the caller was told not to move cannot be shifted by a row insertion either.
    static func shifting(
        _ outcome: HomeViewModel.CardMenuFocusOutcome,
        by change: FavoritesRowChange
    ) -> HomeViewModel.CardMenuFocusOutcome {
        guard case let .move(focus) = outcome else { return outcome }
        return shifting(focus, by: change).map(HomeViewModel.CardMenuFocusOutcome.move) ?? outcome
    }

    static func shifting(_ focus: HomeFocus?, by change: FavoritesRowChange) -> HomeFocus? {
        guard let focus, case let .card(rowIndex, itemIndex) = focus else { return focus }
        switch change {
        case .none:
            return focus
        case .inserted(let at):
            // A row inserted *at* the focused index pushed that row down.
            return at <= rowIndex ? .card(rowIndex: rowIndex + 1, itemIndex: itemIndex) : focus
        case .removed(let at):
            // A row removed *at* the focused index means the focused row is gone; the caller only ever
            // passes a surviving row's index here, so only rows strictly below it move up.
            return at < rowIndex ? .card(rowIndex: rowIndex - 1, itemIndex: itemIndex) : focus
        }
    }
}

extension HomeViewModel.CardMenuFocusOutcome {
    /// Convenience for the call site in `HomeViewModel.toggleFavorite`.
    func shifted(by change: FavoritesRowChange) -> Self {
        FavoritesRowPatch.shifting(self, by: change)
    }
}
