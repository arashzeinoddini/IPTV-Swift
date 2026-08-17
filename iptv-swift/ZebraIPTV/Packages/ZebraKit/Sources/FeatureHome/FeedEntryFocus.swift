import Foundation

// MARK: - Which kind of arrival this is

/// How the user got to a feed screen — the fact that decides whether the focus memory applies.
///
/// React keeps the same distinction, in a place easy to miss: `Home.screen.tsx:299-313` is an effect
/// keyed on `[navCurrent.name, homeScreenId, skipFeedAutoFocus]`, and `homeScreenId` is
/// `home:${type}:${genreId}` (`:88`). When the id changes — which is exactly when a genre is applied or
/// removed — it scrolls the column back to the top, clears the per-row column memory and the pending
/// focus, resets the focused row index to 0 and calls `enterPolicy.reset()`. Whatever the user was
/// looking at before does not survive that, on purpose: a filtered feed is a *different list*, and the
/// card that sat at row 2, column 4 of the unfiltered one is not the card that sits there now.
public enum FeedScreenEntry: Equatable, Sendable {
    /// **The screen is being entered.** A genre filter has just been applied, so nothing remembered may
    /// be honoured and focus starts at the first ready row's first card — even if the focus engine has
    /// already parked focus somewhere else while the screen was building.
    case fresh
    /// **The screen is being returned to** — a tab switch back, Right from the sidebar, or a card menu
    /// that closed on a row that no longer exists. The anchor is the whole point of these, and the
    /// owner reported its absence as a bug.
    case returning
}

// MARK: - The rule

/// Where focus goes when a feed screen appears.
///
/// One ladder, three rungs, kept out of the view so the answer is assertable without a focus engine:
///
/// 1. A header card owns the first focus while it is up — React focuses `PublicHero`'s CTA after 100 ms
///    and suppresses the feed's own autofocus entirely (`hero/index.tsx:50-67`,
///    `Home.screen.tsx:89-93`).
/// 2. **Returning only:** the card the user left, resolved through `FeedFocusRestore` against the rows
///    as they are *now*.
/// 3. The first row that has anything in it, first card.
///
/// The rung that does **not** exist is "leave focus wherever it happens to be". That is what a
/// `.fresh` entry has to override: on tvOS the focus engine picks a candidate as soon as the screen has
/// one, so by the time a pushed genre screen has finished loading, focus is already sitting on whatever
/// card happened to be under the old one — which is the owner's report, *"focus does not return to the
/// first item"*.
public enum FeedEntryFocus: Equatable, Sendable {
    case headerCardCTA
    case card(FeedFocusPosition)
    /// **Hold the first card's slot while the feed loads.**
    ///
    /// Focus must not be allowed to leave the screen while there is nothing in it. The shell disables the
    /// content view the moment the sidebar takes focus (`SidebarNavigationView.swift:134`), and a disabled
    /// subtree is not a focus candidate on tvOS — so once focus has fled to the rail, the screen cannot
    /// call it back, however many times it assigns `@FocusState`. That is the whole of the owner's report
    /// that a genre selection leaves focus stranded on the sidebar: the problem is the leaving, not the
    /// returning.
    ///
    /// So a loading screen keeps **one** focusable placeholder, at `(0, 0)` — the position the first real
    /// card will occupy. Because the tag is the same, SwiftUI hands focus over when the card replaces the
    /// shimmer: there is no transfer to write and no moment when focus belongs to nothing.
    ///
    /// This is not a reversal of the rule that shimmers are not focus candidates. That rule is about rows
    /// of them: ten focus targets that answer to nothing, which is what made focus skip whole rows earlier
    /// in S2. One placeholder, only while the screen has no rows at all, is a placeholder for one card.
    case loadingPlaceholder
    /// Nothing focusable, and nothing coming either — an empty feed or a failed one.
    case none

    public static func resolve(
        entry: FeedScreenEntry,
        hasHeaderCard: Bool,
        anchor: FeedFocusAnchor?,
        rows: [FeedFocusRowSnapshot],
        isLoading: Bool = false
    ) -> FeedEntryFocus {
        if hasHeaderCard { return .headerCardCTA }

        if entry == .returning, let restored = FeedFocusRestore.resolve(anchor, in: rows) {
            return .card(restored)
        }

        if let rowIndex = rows.firstIndex(where: { !$0.itemIDs.isEmpty }) {
            return .card(FeedFocusPosition(rowIndex: rowIndex, itemIndex: 0))
        }

        // Nothing has arrived yet. Hold the slot if something is still on its way; otherwise there is
        // genuinely nothing to focus and the screen says so rather than parking focus on a lie.
        return isLoading ? .loadingPlaceholder : .none
    }
}
