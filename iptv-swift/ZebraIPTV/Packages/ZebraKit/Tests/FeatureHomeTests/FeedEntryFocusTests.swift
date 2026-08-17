import XCTest
import SwiftUI
import ZebraCore
@testable import FeatureHome

/// Where focus lands when a feed screen appears — and, the owner's report, where it lands when a genre
/// filter has just been applied.
///
/// React: the screen-identity reset at `Home.screen.tsx:299-313`, keyed on `homeScreenId`
/// (`:88` — `home:${type}:${genreId}`), plus the enter policy at `:89-93`.
final class FeedEntryFocusTests: XCTestCase {

    // MARK: - Fixtures

    private let rows = [
        FeedFocusRowSnapshot(id: "continue_watching", itemIDs: []),
        FeedFocusRowSnapshot(id: "trending", itemIDs: ["movie-1", "movie-2", "movie-3"]),
        FeedFocusRowSnapshot(id: "new", itemIDs: ["movie-4"])
    ]

    /// Focus was on the third card of `trending` before the filter was applied.
    private let anchor = FeedFocusAnchor(
        rowID: "trending",
        rowIndex: 1,
        itemID: "movie-3",
        itemIndex: 2
    )

    private func resolve(
        _ entry: FeedScreenEntry,
        hasHeaderCard: Bool = false,
        anchor: FeedFocusAnchor? = nil,
        rows: [FeedFocusRowSnapshot]? = nil
    ) -> FeedEntryFocus {
        FeedEntryFocus.resolve(
            entry: entry,
            hasHeaderCard: hasHeaderCard,
            anchor: anchor,
            rows: rows ?? self.rows
        )
    }

    // MARK: - The header card outranks everything

    /// While a card is up its CTA owns the first focus, and the feed's own autofocus is suppressed
    /// entirely (`hero/index.tsx:50-67`). True on an arrival and on a return alike.
    func testAHeaderCardTakesTheFocusOnEitherKindOfEntry() {
        XCTAssertEqual(resolve(.fresh, hasHeaderCard: true, anchor: anchor), .headerCardCTA)
        XCTAssertEqual(resolve(.returning, hasHeaderCard: true, anchor: anchor), .headerCardCTA)
    }

    // MARK: - Returning: the anchor is the point

    /// The owner reported the absence of this as a bug: Right from the sidebar must come back to the
    /// card it left.
    func testReturningGoesBackToTheRememberedCard() {
        XCTAssertEqual(resolve(.returning, anchor: anchor), .card(.init(rowIndex: 1, itemIndex: 2)))
    }

    /// An empty first row is not a focus target — shimmers and dropped rows are skipped.
    func testReturningWithNoAnchorFallsToTheFirstRowThatHasItems() {
        XCTAssertEqual(resolve(.returning, anchor: nil), .card(.init(rowIndex: 1, itemIndex: 0)))
    }

    // MARK: - Fresh: the memory does not apply

    /// **The fix.** A genre filter has just been applied, so the anchor names a card from a *different
    /// list*. React clears the memory on exactly this transition; here the rule simply does not consult
    /// it. Same anchor as the test above, opposite answer — that contrast is the whole rule.
    func testAFreshEntryIgnoresTheAnchorAndStartsAtTheFirstReadyCard() {
        XCTAssertEqual(resolve(.fresh, anchor: anchor), .card(.init(rowIndex: 1, itemIndex: 0)))
    }

    /// And it does not merely reset the *column* — a remembered row is not honoured either.
    func testAFreshEntryDoesNotKeepTheRememberedRow() {
        let deepAnchor = FeedFocusAnchor(rowID: "new", rowIndex: 2, itemID: "movie-4", itemIndex: 0)

        XCTAssertEqual(resolve(.fresh, anchor: deepAnchor), .card(.init(rowIndex: 1, itemIndex: 0)))
        XCTAssertEqual(
            resolve(.returning, anchor: deepAnchor),
            .card(.init(rowIndex: 2, itemIndex: 0)),
            "the same anchor still resolves on a return — only the arrival ignores it"
        )
    }

    /// **Which appearances are `.fresh` is the half of this rule that lives in the screen** — and getting it
    /// wrong there was a dead remote, not a misplaced highlight.
    ///
    /// A rebuilt screen that asks to *resume* names the card the anchor remembers, which may sit at row 4,
    /// column 12. A freshly built feed has not mounted it — `rowsContent` is a `LazyVStack` at
    /// `defaultScrollAnchor(.top)`, and each `PosterRow` mounts only `PosterRowWindow`'s span around an
    /// `advance` of 0 — and a `@FocusState` write naming a view that is not in the layout is dropped
    /// silently. Focus then stays on the shell's invisible `contentFocusAnchor`, which answers to nothing:
    /// the owner's *"when I press the Movies link again focus is lost, I can't do anything"*, for nearly
    /// every sidebar item.
    ///
    /// So the arrival is pinned here rather than left to a comment. Row 0, item 0 is always mounted, which
    /// is the property that makes `.fresh` safe as well as React-faithful (`Home.screen.tsx:299-313`).
    @MainActor
    func testAFreshlyBuiltScreenArrivesRatherThanResumes() {
        let entry = HomeScreen<EmptyView>.entryForFreshlyBuiltScreen
        XCTAssertEqual(entry, FeedScreenEntry.fresh)
    }

    // MARK: - Nothing to focus

    func testNoRowsMeansNoFocusAtAll() {
        for entry in [FeedScreenEntry.fresh, .returning] {
            XCTAssertEqual(resolve(entry, anchor: anchor, rows: []), FeedEntryFocus.none, "\(entry)")
        }
    }

    /// Every row still a shimmer: nothing is focusable yet (playbook rule 4) and the screen waits.
    func testRowsWithNoItemsYetMeanNoFocus() {
        let loading = [
            FeedFocusRowSnapshot(id: "a", itemIDs: []),
            FeedFocusRowSnapshot(id: "b", itemIDs: [])
        ]

        XCTAssertEqual(resolve(.fresh, rows: loading), FeedEntryFocus.none)
    }

    // MARK: - Holding the slot while the feed loads

    /// **The screen must not let focus leave it while there is nothing in it.**
    ///
    /// The owner's report: selecting a genre on Movies or Series loads a new feed, and focus ends up on
    /// the sidebar and never comes back. The cause is one line in the shell — the content view is
    /// `.disabled` while the sidebar holds focus (`SidebarNavigationView.swift:134`) — and a disabled
    /// subtree is not a focus candidate, so no amount of assigning `@FocusState` from inside the screen
    /// can retrieve it. The fix is to never lose it: hold the first card's slot with a placeholder that
    /// wears the same tag, so the real card inherits the focus when it arrives.
    func testALoadingScreenHoldsTheFirstCardsSlot() {
        XCTAssertEqual(
            FeedEntryFocus.resolve(
                entry: .fresh,
                hasHeaderCard: false,
                anchor: nil,
                rows: [],
                isLoading: true
            ),
            .loadingPlaceholder,
            "a filtered feed on its way in must keep focus inside the screen"
        )

        // Rows exist but none has produced an item yet — the same state, one step later.
        XCTAssertEqual(
            FeedEntryFocus.resolve(
                entry: .fresh,
                hasHeaderCard: false,
                anchor: nil,
                rows: [FeedFocusRowSnapshot(id: "a", itemIDs: [])],
                isLoading: true
            ),
            .loadingPlaceholder
        )
    }

    /// …and only while something is coming. An empty or failed feed has no first card to hold a slot
    /// for, and parking focus on a placeholder that will never become a card is its own bug — the same
    /// reason the row-wide focusable shimmers were reverted earlier in S2.
    func testAFeedWithNothingComingDoesNotHoldASlot() {
        XCTAssertEqual(
            FeedEntryFocus.resolve(
                entry: .fresh,
                hasHeaderCard: false,
                anchor: nil,
                rows: [],
                isLoading: false
            ),
            .none
        )
    }

    /// A header card outranks the placeholder: it is real content and it is focusable now.
    func testAHeaderCardStillWinsWhileLoading() {
        XCTAssertEqual(
            FeedEntryFocus.resolve(
                entry: .fresh,
                hasHeaderCard: true,
                anchor: nil,
                rows: [],
                isLoading: true
            ),
            .headerCardCTA
        )
    }

    /// And a row that has arrived outranks it too — the placeholder is for the gap, not for the feed.
    func testARowWithItemsOutranksThePlaceholder() {
        XCTAssertEqual(
            FeedEntryFocus.resolve(
                entry: .fresh,
                hasHeaderCard: false,
                anchor: nil,
                rows: [
                    FeedFocusRowSnapshot(id: "a", itemIDs: []),
                    FeedFocusRowSnapshot(id: "b", itemIDs: ["1", "2"])
                ],
                isLoading: true
            ),
            .card(FeedFocusPosition(rowIndex: 1, itemIndex: 0))
        )
    }
}
