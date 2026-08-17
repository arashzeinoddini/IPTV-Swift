import XCTest
import ZebraCore
@testable import FeatureHome

/// Returning to Home re-asks the provider for continue-watching and favorites — quietly.
///
/// The two rows are the only ones on the feed that change without this app doing anything: progress is
/// saved from the phone, from the web client, from another TV. Everything else on Home is a catalogue
/// that keeps its pages across a tab switch, which is what makes the return instant, and that is left
/// alone.
///
/// The counterpart is `resyncSessionListRows`, covered in `CardMenuPresentationTests`: it re-reads the
/// shared cache entry and issues no request, which is what makes the three feed tabs agree with each
/// other. This file is about the request.
@MainActor
final class SessionListsRefreshTests: XCTestCase {

    // MARK: - The refresh happens

    func testReturningToHomeRefetchesBothSessionLists() async {
        let feed = FeedServiceStub()
        let model = await loadedModel(feed)
        let callsAfterLoad = feed.itemsCalls.count

        model.refreshSessionListRows()
        await model.settle()

        let refreshed = feed.itemsCalls.suffix(from: callsAfterLoad).map(\.key)
        XCTAssertEqual(Set(refreshed), ["continue_watching", "favorites"])
    }

    /// The catalogue rows are the reason a tab switch is instant. A refresh that took them too would be a
    /// full feed reload wearing a different name.
    func testTheCatalogueRowsAreNotRefetched() async {
        let feed = FeedServiceStub()
        let model = await loadedModel(feed)
        let callsAfterLoad = feed.itemsCalls.count

        model.refreshSessionListRows()
        await model.settle()

        XCTAssertFalse(
            feed.itemsCalls.suffix(from: callsAfterLoad).contains { $0.key == "trending" },
            "trending keeps its pages"
        )
    }

    /// Every return, not just the first. The rows are invalidated each time, so a cached-and-fresh entry
    /// can never quietly skip the request.
    func testEachReturnAsksAgain() async {
        let feed = FeedServiceStub()
        let model = await loadedModel(feed)
        let callsAfterLoad = feed.itemsCalls.count

        for _ in 0..<3 {
            model.refreshSessionListRows()
            await model.settle()
        }

        let refreshed = feed.itemsCalls.suffix(from: callsAfterLoad)
            .filter { $0.key == "continue_watching" }
        XCTAssertEqual(refreshed.count, 3)
    }

    /// Nothing to refresh before the screen has ever loaded — `HomeScreen` only calls this on the
    /// returning branch, and the guard makes that a property of the model rather than of one call site.
    func testAModelThatNeverAppearedMakesNoRequest() async {
        let feed = FeedServiceStub()
        let model = makeModel(feed)

        model.refreshSessionListRows()
        await model.settle()

        XCTAssertTrue(feed.itemsCalls.isEmpty)
    }

    // MARK: - Silently

    /// **The requirement, in one assertion.** `row.isLoading` is what `HomeFeedRowView` renders its
    /// shimmer from, so a refresh that set it would make every return to Home flash placeholders over
    /// cards that were already correct.
    func testNoRowEverShimmersDuringTheRefresh() async {
        let feed = FeedServiceStub()
        let gate = AsyncGate()
        let model = await loadedModel(feed)
        feed.itemsGate = gate

        model.refreshSessionListRows()
        await gate.waitUntilEntered()

        XCTAssertFalse(
            model.rows.contains(where: \.isLoading),
            "the cards stay on screen while the provider is asked"
        )
        await gate.open()
        await model.settle()
    }

    /// And the old cards are still the ones on screen while it runs, not an empty row.
    func testTheExistingItemsStayVisibleUntilTheAnswerArrives() async {
        let feed = FeedServiceStub()
        let gate = AsyncGate()
        let model = await loadedModel(feed)
        let before = model.rows.map { $0.items.map(\.tmdbId) }
        feed.itemsGate = gate

        model.refreshSessionListRows()
        await gate.waitUntilEntered()

        XCTAssertEqual(model.rows.map { $0.items.map(\.tmdbId) }, before)
        await gate.open()
        await model.settle()
    }

    // MARK: - What lands

    func testTheRowTakesTheNewItems() async {
        let feed = FeedServiceStub()
        let model = await loadedModel(feed)
        feed.itemPages["continue_watching#1"] = HomeFixture.page([HomeFixture.item(777)])

        model.refreshSessionListRows()
        await model.settle()

        let row = try? XCTUnwrap(model.rows.first { $0.collection.key == "continue_watching" })
        XCTAssertEqual(row?.items.map(\.tmdbId), [777])
    }

    /// Finishing the last title elsewhere empties the row, and an empty row must leave `rows` entirely —
    /// it renders nothing and vertical navigation would land focus on zero height.
    func testARowThatCameBackEmptyIsRemoved() async {
        let feed = FeedServiceStub()
        let model = await loadedModel(feed)
        feed.itemPages["continue_watching#1"] = HomeFixture.page([])

        model.refreshSessionListRows()
        await model.settle()

        XCTAssertFalse(model.rows.contains { $0.collection.key == "continue_watching" })
    }

    /// And the other direction: starting something on the phone brings the row back, in its feed position
    /// rather than appended at the end.
    func testARowThatCameBackFullIsRestoredInPlace() async {
        let feed = FeedServiceStub()
        let model = await loadedModel(feed, continueWatching: [])
        XCTAssertFalse(model.rows.contains { $0.collection.key == "continue_watching" })

        feed.itemPages["continue_watching#1"] = HomeFixture.page([HomeFixture.item(42)])
        model.refreshSessionListRows()
        await model.settle()

        XCTAssertEqual(model.rows.map(\.collection.key), ["continue_watching", "favorites", "trending"])
    }

    /// A provider that times out must not cost the user their continue-watching row. Stale beats gone.
    func testAFailedRefreshLeavesTheRowsAlone() async {
        let feed = FeedServiceStub()
        let model = await loadedModel(feed)
        let before = model.rows.map { $0.items.map(\.tmdbId) }
        feed.failingItemKeys = ["continue_watching", "favorites"]

        model.refreshSessionListRows()
        await model.settle()

        XCTAssertEqual(model.rows.map { $0.items.map(\.tmdbId) }, before)
        XCTAssertNil(model.error, "a background refresh is not an error the user can act on")
    }

    /// The Favorites screen's rows *are* the cached list — it has no collections endpoint to ask. The
    /// entry it reads is the one this refresh writes on the other screens.
    func testTheFavoritesScreenMakesNoRequest() async {
        let feed = FeedServiceStub()
        let model = await loadedModel(feed, screen: .favorites)
        let callsAfterLoad = feed.itemsCalls.count

        model.refreshSessionListRows()
        await model.settle()

        XCTAssertEqual(feed.itemsCalls.count, callsAfterLoad)
    }

    // MARK: - Helpers

    private func makeModel(_ feed: FeedServiceStub, screen: FeedScreenType = .home) -> HomeViewModel {
        HomeViewModel(
            feed: feed,
            queryClient: HomeTestQueryClient.make(),
            screen: screen,
            heroDebounce: 0,
            sleep: { _ in }
        )
    }

    /// A Home with the two session lists and one catalogue row, already appeared.
    private func loadedModel(
        _ feed: FeedServiceStub,
        screen: FeedScreenType = .home,
        continueWatching: [FeedItem] = [HomeFixture.item(1)]
    ) async -> HomeViewModel {
        feed.collectionPages[1] = HomeFixture.page(
            [
                HomeFixture.collection("continue_watching", name: "Continue Watching"),
                HomeFixture.collection("favorites", name: "Favorites"),
                HomeFixture.collection("trending", name: "Trending")
            ],
            perPage: 5
        )
        feed.itemPages["continue_watching#1"] = HomeFixture.page(continueWatching)
        feed.itemPages["favorites#1"] = HomeFixture.page([HomeFixture.item(2)])
        feed.itemPages["trending#1"] = HomeFixture.page([HomeFixture.item(3)])

        let model = makeModel(feed, screen: screen)
        await model.appear(snapshot: HomeFixture.snapshotFullyProvisioned)
        return model
    }
}
