import Foundation

// MARK: - The anchor

/// Where content focus was when it left for the sidebar.
///
/// The owner's rule, verbatim: *"when we are on the first item of any row and press Left, focus must go
/// to the sidebar; and when we press Right from the sidebar, it must come back to **the item** that was
/// focused before."* The word that decides this type's shape is **item** — not "the first card", not
/// "the same slot". So the anchor carries an identity (`rowID`, `itemID`) *and* the position that
/// identity occupied (`rowIndex`, `itemIndex`), and `FeedFocusRestore` prefers the identity.
///
/// ## Why a position alone is not enough
///
/// `HomeFocus.card(rowIndex:itemIndex:)` is deliberately positional (see its own note): positions are
/// what let focus survive a row growing a page underneath it. That is right for the *live* focus tag and
/// wrong for a memory that has to outlive a trip to the sidebar, because between leaving and coming back
/// a row can be refreshed, re-ordered or have an item deleted from under the remembered index. A
/// positional memory then hands focus to a different film and the user cannot tell that anything went
/// wrong — which is the failure mode the owner called out.
///
/// ## Why an identity alone is not enough either
///
/// Continue-watching and favorites lose items while you are away. When the remembered item is gone, the
/// slot it occupied is the best remaining answer — that is what the shipped feed does
/// (`ContentFeedView.resolveBySectionKeyAndColumn`, `:2223`, finds the section by **key** and the item by
/// **column**). So both are kept and the ladder in `FeedFocusRestore` decides.
public struct FeedFocusAnchor: Equatable, Sendable {
    /// The row's stable id (`HomeRow.id` — the collection id), not its index.
    public let rowID: String
    /// Where that row sat. Only used as a starting point for rule 4.
    public let rowIndex: Int
    /// `FeedItem.id` — `"<type>-<tmdbId ?? streamId ?? name>"`, stable across endpoints by construction.
    public let itemID: String
    /// Where that item sat inside the row's *displayed* items.
    public let itemIndex: Int

    public init(rowID: String, rowIndex: Int, itemID: String, itemIndex: Int) {
        self.rowID = rowID
        self.rowIndex = rowIndex
        self.itemID = itemID
        self.itemIndex = itemIndex
    }
}

/// A resolved place to put focus.
public struct FeedFocusPosition: Equatable, Sendable {
    public let rowIndex: Int
    public let itemIndex: Int

    public init(rowIndex: Int, itemIndex: Int) {
        self.rowIndex = rowIndex
        self.itemIndex = itemIndex
    }
}

/// One row, reduced to what the restore rule actually reads.
///
/// A snapshot rather than `[HomeRow]` so the rule is a pure function of ids and can be tested without a
/// view model, a query client or a feed service — and so Movies/Series can reuse it unchanged.
public struct FeedFocusRowSnapshot: Equatable, Sendable {
    public let id: String
    public let itemIDs: [String]

    public init(id: String, itemIDs: [String]) {
        self.id = id
        self.itemIDs = itemIDs
    }
}

// MARK: - The restore rule

/// Resolves an anchor against the rows **as they are now** — the "forgetting" half of the sidebar
/// round-trip.
///
/// ## Where the ladder comes from
///
/// It is the shipped feed's ladder (`ContentFeedView.restoreNearestVisibleFocus`, `:2098-2154`) with one
/// step re-ordered. Shipped order is: section-by-key + **column**, then item id inside the remembered
/// section index, then item id anywhere, then the first item of the next non-empty section. Rules 1 and 2
/// below swap the first two *within the identified row*, so that an item which merely moved inside its
/// row is followed rather than left behind. That difference only shows when the row changed under us, and
/// when it does, following the item is what the owner asked for.
///
/// React arbitrates the same question with a focus key that concatenates all four facts —
/// `FEED_ITEM_<tmdbId>_<rowKey>_<index>` (`FeedGridRowV2.tsx:33-39`) — so it restores only on an exact
/// match of identity **and** position, and otherwise does nothing at all. See the note on rule 5.
///
/// ## When it forgets
///
/// Never on a clock, and never by an explicit clear. **Neither reference app clears its memory**: React's
/// `clearLastFocusKey` (`lastFocus.store.ts:19`) has no caller anywhere in the codebase, and the shipped
/// tvOS feed has no `lastFocusedContentId = nil` write. Forgetting is *resolution failure* — the anchor
/// stops resolving because the thing it names is gone — and this function is where that is decided.
///
/// The anchor is also rewritten on **every** focus change (`HomeViewModel.focusChanged`, and React's
/// `rememberContentFocus` inside `FeedGridItem.handleFocus`, `:94`), so it is never stale by more than one
/// focus event.
public enum FeedFocusRestore {
    /// - Returns: where to put focus, or `nil` when the anchor no longer names anything — in which case
    ///   the screen falls back to its own entry-focus policy.
    public static func resolve(
        _ anchor: FeedFocusAnchor?,
        in rows: [FeedFocusRowSnapshot]
    ) -> FeedFocusPosition? {
        guard let anchor, !rows.isEmpty else { return nil }

        if let rowIndex = rows.firstIndex(where: { $0.id == anchor.rowID }) {
            let items = rows[rowIndex].itemIDs

            // 1. The row is still here and so is the item — wherever it sits now. This is the answer
            //    almost every time, because the overwhelmingly common trip to the sidebar and back
            //    changes nothing.
            if let itemIndex = items.firstIndex(of: anchor.itemID) {
                return FeedFocusPosition(rowIndex: rowIndex, itemIndex: itemIndex)
            }

            // 2. The row is here, the item is not — a deletion from continue-watching or favorites.
            //    Keep the slot, clamped: the card that slid into the gap is what the eye expects.
            if !items.isEmpty {
                let clamped = min(max(anchor.itemIndex, 0), items.count - 1)
                return FeedFocusPosition(rowIndex: rowIndex, itemIndex: clamped)
            }
        }

        // 3. The row is gone (re-keyed, or dropped for being empty) but the item is still in the feed.
        //    Shipped `resolveContentId`'s cross-section scan (`:2274-2279`).
        for (rowIndex, row) in rows.enumerated() {
            if let itemIndex = row.itemIDs.firstIndex(of: anchor.itemID) {
                return FeedFocusPosition(rowIndex: rowIndex, itemIndex: itemIndex)
            }
        }

        // 4. Neither survived. The first non-empty row at or after where we were — shipped
        //    `focusFirstItemInNextNonEmptySection` (`:2159`), which also only ever looks forward.
        if let rowIndex = rows.indices.first(where: { $0 >= anchor.rowIndex && !rows[$0].itemIDs.isEmpty }) {
            return FeedFocusPosition(rowIndex: rowIndex, itemIndex: 0)
        }

        // 5. Nothing resolves.
        //
        //    **A declared deviation from React.** `restoreContentFocus` resolves `false` here and the
        //    sidebar's Right handler has already returned `false` to spatial nav, so the press does
        //    nothing at all and focus stays in the sidebar — a dead remote. On tvOS the caller falls back
        //    to its entry-focus policy instead, because a screen you cannot leave fails review.
        return nil
    }
}
