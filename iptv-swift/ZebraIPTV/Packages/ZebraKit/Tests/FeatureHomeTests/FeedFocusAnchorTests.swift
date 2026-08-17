import XCTest
import ZebraCore
@testable import FeatureHome

/// The sidebar round-trip's memory, and the rule for when it stops being trusted.
///
/// Every case here is a pure function call: the ladder in `FeedFocusRestore` is the whole of the
/// remembering/forgetting behaviour, so it is testable without a view, a focus engine or a device — which
/// is the point of keeping it out of view code.
final class FeedFocusAnchorTests: XCTestCase {

    // MARK: - Helpers

    private func rows(_ spec: [(String, [String])]) -> [FeedFocusRowSnapshot] {
        spec.map { FeedFocusRowSnapshot(id: $0.0, itemIDs: $0.1) }
    }

    private func anchor(
        row: String,
        rowIndex: Int,
        item: String,
        itemIndex: Int
    ) -> FeedFocusAnchor {
        FeedFocusAnchor(rowID: row, rowIndex: rowIndex, itemID: item, itemIndex: itemIndex)
    }

    // MARK: - 1. Nothing changed

    func testRestoresTheExactCardWhenNothingMoved() {
        let feed = rows([("continue", ["a", "b", "c"]), ("trending", ["d", "e"])])
        let position = FeedFocusRestore.resolve(
            anchor(row: "trending", rowIndex: 1, item: "e", itemIndex: 1),
            in: feed
        )
        XCTAssertEqual(position, FeedFocusPosition(rowIndex: 1, itemIndex: 1))
    }

    /// The case a positional-only memory gets wrong and nobody notices: a page arriving at the *head* of
    /// the row shifts every index by one, and the slot the user left now holds a different film.
    func testFollowsTheItemWhenItMovedInsideItsRow() {
        let feed = rows([("trending", ["new", "a", "b", "c"])])
        let position = FeedFocusRestore.resolve(
            anchor(row: "trending", rowIndex: 0, item: "b", itemIndex: 1),
            in: feed
        )
        XCTAssertEqual(
            position,
            FeedFocusPosition(rowIndex: 0, itemIndex: 2),
            "the owner asked for the item, not the slot"
        )
    }

    /// Appending a page — the ordinary pagination case — must be a no-op for the memory.
    func testAnAppendedPageDoesNotDisturbTheAnchor() {
        let grown = rows([("trending", ["a", "b", "c", "d", "e", "f", "g", "h"])])
        let position = FeedFocusRestore.resolve(
            anchor(row: "trending", rowIndex: 0, item: "c", itemIndex: 2),
            in: grown
        )
        XCTAssertEqual(position, FeedFocusPosition(rowIndex: 0, itemIndex: 2))
    }

    /// The row's *index* moved because a row above it was dropped. Rows are found by id, so this is fine.
    func testFollowsTheRowWhenARowAboveItDisappeared() {
        let feed = rows([("trending", ["d", "e", "f"])])
        let position = FeedFocusRestore.resolve(
            anchor(row: "trending", rowIndex: 1, item: "f", itemIndex: 2),
            in: feed
        )
        XCTAssertEqual(position, FeedFocusPosition(rowIndex: 0, itemIndex: 2))
    }

    // MARK: - 2. The item is gone, the row is not

    func testKeepsTheSlotWhenTheRememberedItemWasDeleted() {
        let feed = rows([("continue", ["a", "c", "d"])])
        let position = FeedFocusRestore.resolve(
            anchor(row: "continue", rowIndex: 0, item: "b", itemIndex: 1),
            in: feed
        )
        XCTAssertEqual(
            position,
            FeedFocusPosition(rowIndex: 0, itemIndex: 1),
            "the card that slid into the gap is the one the eye expects"
        )
    }

    func testClampsTheSlotWhenTheRowShrankPastIt() {
        let feed = rows([("continue", ["a", "b"])])
        let position = FeedFocusRestore.resolve(
            anchor(row: "continue", rowIndex: 0, item: "z", itemIndex: 7),
            in: feed
        )
        XCTAssertEqual(position, FeedFocusPosition(rowIndex: 0, itemIndex: 1))
    }

    // MARK: - 3. The row is gone, the item is not

    func testFindsTheItemInAnotherRowWhenItsOwnRowDisappeared() {
        let feed = rows([("trending", ["x", "y"]), ("favorites", ["a", "b"])])
        let position = FeedFocusRestore.resolve(
            anchor(row: "continue", rowIndex: 0, item: "b", itemIndex: 1),
            in: feed
        )
        XCTAssertEqual(position, FeedFocusPosition(rowIndex: 1, itemIndex: 1))
    }

    /// An empty row is not a landing place. Home removes empty rows from `rows` outright, but the rule
    /// must not depend on that for its correctness.
    func testAnEmptyRememberedRowFallsThroughRatherThanFocusingNothing() {
        let feed = rows([("continue", []), ("trending", ["a", "b"])])
        let position = FeedFocusRestore.resolve(
            anchor(row: "continue", rowIndex: 0, item: "a", itemIndex: 0),
            in: feed
        )
        XCTAssertEqual(position, FeedFocusPosition(rowIndex: 1, itemIndex: 0), "found by item id")
    }

    // MARK: - 4. Neither survived

    func testFallsForwardToTheFirstNonEmptyRowAtOrAfterWhereWeWere() {
        let feed = rows([("a", ["1"]), ("b", []), ("c", ["9", "10"])])
        let position = FeedFocusRestore.resolve(
            anchor(row: "gone", rowIndex: 1, item: "gone-item", itemIndex: 4),
            in: feed
        )
        XCTAssertEqual(position, FeedFocusPosition(rowIndex: 2, itemIndex: 0))
    }

    /// Forward-only, exactly like the shipped `focusFirstItemInNextNonEmptySection`. Looking backwards is
    /// the caller's fallback, not this rule's.
    func testDoesNotLookBackwardsForANonEmptyRow() {
        let feed = rows([("a", ["1", "2"]), ("b", [])])
        XCTAssertNil(
            FeedFocusRestore.resolve(
                anchor(row: "gone", rowIndex: 1, item: "gone-item", itemIndex: 0),
                in: feed
            )
        )
    }

    // MARK: - 5. Forgetting

    func testNoAnchorMeansNoRestore() {
        XCTAssertNil(FeedFocusRestore.resolve(nil, in: rows([("a", ["1"])])))
    }

    func testAnEmptyFeedMeansNoRestore() {
        XCTAssertNil(
            FeedFocusRestore.resolve(anchor(row: "a", rowIndex: 0, item: "1", itemIndex: 0), in: [])
        )
    }

    // MARK: - The view model's half

    /// The anchor is written on every focus event, so it is never more than one event stale.
    @MainActor
    func testTheViewModelRecordsAnAnchorOnEveryFocusChange() async {
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page(
            [HomeFixture.collection("a"), HomeFixture.collection("b")],
            perPage: 5
        )
        feed.itemPages["a#1"] = HomeFixture.page([HomeFixture.item(1), HomeFixture.item(2)])
        feed.itemPages["b#1"] = HomeFixture.page([HomeFixture.item(3)])

        let model = HomeViewModel(
            feed: feed,
            queryClient: HomeTestQueryClient.make(),
            heroDebounce: 0,
            sleep: { _ in }
        )
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)
        XCTAssertNil(model.lastFocusAnchor)

        model.focusChanged(rowIndex: 1, itemIndex: 0, item: model.rows[1].items[0])
        await model.settle()

        XCTAssertEqual(
            model.lastFocusAnchor,
            FeedFocusAnchor(rowID: "b", rowIndex: 1, itemID: "movie-3", itemIndex: 0)
        )
        XCTAssertEqual(model.focusToRestore(), .card(rowIndex: 1, itemIndex: 0))
    }

    /// A Top-10 row shows ten cards and no more, so the eleventh item can never be an anchor target —
    /// the snapshot has to be built from `displayedItems`, not `items`.
    @MainActor
    func testTheSnapshotUsesDisplayedItemsNotEveryLoadedItem() async {
        let feed = FeedServiceStub()
        feed.collectionPages[1] = HomeFixture.page(
            [HomeFixture.collection("top_10", name: "Top 10 Movies")],
            perPage: 5
        )
        feed.itemPages["top_10#1"] = HomeFixture.page((1...14).map { HomeFixture.item($0) })

        let model = HomeViewModel(
            feed: feed,
            queryClient: HomeTestQueryClient.make(),
            heroDebounce: 0,
            sleep: { _ in }
        )
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)

        XCTAssertTrue(model.rows[0].isTopTen, "fixture must actually produce a Top-10 row")
        XCTAssertEqual(model.focusRowSnapshot[0].itemIDs.count, HomeRow.topTenLimit)
    }
}
