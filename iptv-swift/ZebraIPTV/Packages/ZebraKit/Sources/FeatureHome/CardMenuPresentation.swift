import Foundation
import ZebraCore

// MARK: - What the screen is showing a menu for

/// The open menu, as a value.
///
/// Carries the resolved `CardMenu` rather than recomputing it while the panel is up: React resolves the
/// item's status **once, when the dropdown opens** (`FeedGridItem.tsx:374-380`) and the labels then hold
/// still even if a row reloads underneath. Recomputing per frame would let "Add to Favorites" become
/// "Remove from Favorites" under the user's thumb.
public struct CardMenuTarget: Equatable, Sendable {
    public let item: FeedItem
    /// Where the card was, so the menu can put focus back and so a removal knows which row to edit.
    public let rowIndex: Int
    public let itemIndex: Int
    public let role: CardMenuRowRole
    public let menu: CardMenu
    /// The row whose mutation is in flight, if any — drives the spinner and blocks a second press.
    public var pendingAction: CardMenuAction?

    public init(
        item: FeedItem,
        rowIndex: Int,
        itemIndex: Int,
        role: CardMenuRowRole,
        menu: CardMenu,
        pendingAction: CardMenuAction? = nil
    ) {
        self.item = item
        self.rowIndex = rowIndex
        self.itemIndex = itemIndex
        self.role = role
        self.menu = menu
        self.pendingAction = pendingAction
    }

    /// The card's focus tag, so closing the menu can hand focus straight back to it.
    public var focus: HomeFocus { .card(rowIndex: rowIndex, itemIndex: itemIndex) }

    public var isBusy: Bool { pendingAction != nil }
}

// MARK: - Short press vs. long press

/// Decides whether a card's `Button` action is a real selection or the tail of a long press.
///
/// ## Why this is needed at all
///
/// On tvOS the "hold Select" affordance comes for free **only** from the system presenters —
/// `.contextMenu` and `Menu(_:content:label:primaryAction:)` — and neither can wear Liquid Glass (see
/// `AnchoredMenu`'s note). Driving a glass panel therefore means detecting the hold ourselves, with a
/// `LongPressGesture` attached alongside the button, and that leaves one hole: the gesture fires **while
/// the button is still held**, and the button's own action then fires on release. Without this, holding
/// Select would open the menu *and* navigate to Details behind it.
///
/// React has exactly the same problem and solves it the same way, one layer down: the hold timer sets
/// `isDropdownOpen`, and `keyup` checks that flag before calling `onShortPress`
/// (`usePressAndHoldEnter.ts:157-163, 184-188`).
///
/// ## Why it remembers the item and not just a `Bool`
///
/// A flag can get stuck. If a future SDK cancels the button press instead of delivering it, nothing ever
/// consumes the suppression and the *next* short press — possibly on another card — is eaten. Keying it
/// to the item makes a mismatch harmless, and `reset()` (called whenever the menu closes) closes the
/// remaining case.
public struct CardMenuPressArbiter: Equatable, Sendable {
    private var suppressedItemID: FeedItem.ID?

    public init() {}

    /// The hold reached its duration on `id`. The next activation of that card is the hold's release.
    public mutating func longPressFired(on id: FeedItem.ID) {
        suppressedItemID = id
    }

    /// - Returns: `true` when the button's action is a genuine short press. Consumes the suppression.
    public mutating func shouldActivate(_ id: FeedItem.ID) -> Bool {
        guard suppressedItemID == id else { return true }
        suppressedItemID = nil
        return false
    }

    /// Forget any pending suppression. Called when the menu closes, so a cancelled press cannot leave
    /// the next selection dead.
    public mutating func reset() {
        suppressedItemID = nil
    }

    public var isSuppressing: Bool { suppressedItemID != nil }

    /// **500 ms** — React's `holdDuration` default, used at all three call sites
    /// (`usePressAndHoldEnter.ts:79`, `FeedGridItem.tsx:229`, `FeedLiveItem.tsx:204`).
    public static let holdDuration: TimeInterval = 0.5
}

// MARK: - Where focus goes after a card disappears

/// Focus, after the menu has deleted the card it belonged to.
///
/// ## A declared deviation from React, not a port
///
/// React calls `focusNextItemAfterRemoval` → `findNextFocusableItem`
/// (`feed-grid-utils.ts:302-449`), whose name and its `setFocus(…, { direction: 'right' })` both promise
/// *the next item*. It does not do that. The loop starts at index 0 and returns the first key that is
/// not the removed one — and by the time it runs the card is already unmounted
/// (`FeedGridItem.tsx:274-280` sets `isHidden` first), so the removed key matches nothing and it plainly
/// returns **the first card of the row**. Delete the eighth favourite and focus jumps to the first.
///
/// That is a bug by the triage skill's test — the code contradicts itself — so it is **not** ported, on
/// the same grounds S2 declined to port `FocusedItemDetailsView`'s "no overview means no metadata" gate
/// (S2 §7.5.4). The rule here is the one a TV user expects: **stay at the same index**, which after a
/// removal is the card that slid into the deleted one's place, clamped to the row's new end.
///
/// Flagged for the owner rather than settled unilaterally; if they want React's behaviour back it is a
/// one-line change in `next(…)` plus its test.
public enum CardRemovalFocus {
    /// - Parameters:
    ///   - rowIndex: the row the card was in, **as it will be indexed after the removal**.
    ///   - removedItemIndex: the deleted card's position.
    ///   - remainingItemCount: how many cards that row has left. `0` means the row itself is gone.
    ///   - rowCountAfterRemoval: how many rows the screen has left.
    /// - Returns: the tag to write into the screen's `@FocusState`, or `nil` when there is nothing left
    ///   to focus and the caller should fall back to its ordinary entry rule.
    public static func next(
        rowIndex: Int,
        removedItemIndex: Int,
        remainingItemCount: Int,
        rowCountAfterRemoval: Int
    ) -> HomeFocus? {
        guard rowCountAfterRemoval > 0 else { return nil }

        if remainingItemCount > 0, rowIndex >= 0, rowIndex < rowCountAfterRemoval {
            // The card that took its place, or the new last card if it was the row's tail.
            let index = min(max(0, removedItemIndex), remainingItemCount - 1)
            return .card(rowIndex: rowIndex, itemIndex: index)
        }

        // The row emptied and was removed with it. The row that slid up into its slot is the closest
        // thing to "where the user was"; if it was the last row, the one above it.
        let nextRow = min(max(0, rowIndex), rowCountAfterRemoval - 1)
        return .card(rowIndex: nextRow, itemIndex: 0)
    }
}
