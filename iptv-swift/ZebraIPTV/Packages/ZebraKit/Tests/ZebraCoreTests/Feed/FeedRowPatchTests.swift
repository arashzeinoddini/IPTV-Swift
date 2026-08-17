import XCTest
@testable import ZebraCore

/// The cache patch, asserted the way the brief asks for: **given a cached payload and a toggle, assert the
/// resulting payload.** No view, no cache, no network.
///
/// Every expectation is React's `CacheManager` (`lib/cache/cache-manager.ts`), cited per test.
final class FeedRowPatchTests: XCTestCase {

    // MARK: - Fixtures

    private func movie(_ tmdbId: Int, progress: WatchProgress? = nil) -> FeedItem {
        FeedItem(
            tmdbId: tmdbId,
            name: "Movie \(tmdbId)",
            poster: "/p\(tmdbId).jpg",
            backdrop: "/b\(tmdbId).jpg",
            type: .movie,
            watchProgress: progress
        )
    }

    private func series(_ tmdbId: Int) -> FeedItem {
        FeedItem(tmdbId: tmdbId, name: "Series \(tmdbId)", type: .series)
    }

    private func channel(_ streamId: Int) -> FeedItem {
        FeedItem(name: "Channel \(streamId)", type: .live, streamId: streamId)
    }

    private func paged(_ pages: [[FeedItem]]) -> PagedQuery<FeedItem> {
        PagedQuery(
            pages: pages.enumerated().map { index, items in
                Page(
                    items: items,
                    pagination: Pagination(
                        page: index + 1,
                        perPage: 50,
                        totalItems: items.count,
                        total: pages.count,
                        hasNext: index + 1 < pages.count
                    )
                )
            }
        )
    }

    // MARK: - Identity (`matchesFeedItem`, cache-manager.ts:177-182)

    func testLiveChannelsAreMatchedByStreamIdAndEverythingElseByTmdbId() {
        XCTAssertTrue(FeedRowPatch.matches(movie(7), movie(7)))
        XCTAssertFalse(FeedRowPatch.matches(movie(7), movie(8)))
        XCTAssertTrue(FeedRowPatch.matches(channel(42), channel(42)))
        XCTAssertFalse(FeedRowPatch.matches(channel(42), channel(43)))
    }

    /// The one deliberate tightening over React, which compares `tmdbId` with no kind check: a live
    /// channel `42` is not movie `42`, and neither is series `7` movie `7`.
    func testTheKindHasToAgree() {
        XCTAssertFalse(FeedRowPatch.matches(movie(7), series(7)))
        XCTAssertFalse(FeedRowPatch.matches(channel(7), movie(7)))
    }

    func testAnItemWithNoUsableIdMatchesNothing() {
        let anonymous = FeedItem(name: "No ids", type: .movie)
        XCTAssertFalse(FeedRowPatch.matches(anonymous, movie(7)))
        // Genre and person cards cannot be favourited, so they are never "the same title" as anything.
        XCTAssertFalse(
            FeedRowPatch.matches(
                FeedItem(tmdbId: 1, type: .genre),
                FeedItem(tmdbId: 1, type: .genre)
            )
        )
    }

    // MARK: - Which cached entries get rewritten (`findFeedRowCaches`, :97-108)

    func testOnlyFavoritesRowKeysAreRewritten() {
        let favorites = HomeQueryKeysDouble.items("favorites")
        let userFavorites = HomeQueryKeysDouble.items("user_favorites")
        let continueWatching = HomeQueryKeysDouble.items("continue_watching")
        let trending = HomeQueryKeysDouble.items("trending")

        XCTAssertTrue(FeedRowPatch.isFavoritesRow(favorites))
        // React matches by `includes`, so a prefixed server key still counts.
        XCTAssertTrue(FeedRowPatch.isFavoritesRow(userFavorites))
        XCTAssertFalse(FeedRowPatch.isFavoritesRow(continueWatching))
        XCTAssertFalse(FeedRowPatch.isFavoritesRow(trending))
    }

    // MARK: - The projection (:448-456)

    /// React's feed projection carries no `watchProgress`, and that is observable rather than cosmetic:
    /// `CardMenu` reads `item.watchProgress?.watchId` first, so a copy that kept it would offer *Remove
    /// from Continue Watching* on the favorites row.
    func testTheInsertedCardKeepsItsArtworkAndDropsItsWatchProgress() {
        let resumable = movie(7, progress: WatchProgress(current: 600, watchId: "w-1"))
        let entry = FeedRowPatch.favoritesEntry(for: resumable)

        XCTAssertEqual(entry.tmdbId, 7)
        XCTAssertEqual(entry.name, "Movie 7")
        XCTAssertEqual(entry.poster, "/p7.jpg")
        XCTAssertEqual(entry.backdrop, "/b7.jpg")
        XCTAssertEqual(entry.type, .movie)
        XCTAssertNil(entry.watchProgress)
    }

    // MARK: - Favouriting (`prependItemToFeedPage`, :184-209)

    /// The whole of defect 1 in one assertion: **head of page 0**, so the film the owner just favourited
    /// is the first card in the row when they scroll up to it.
    func testFavouritingPrependsToTheHeadOfPageZero() {
        let before = paged([[movie(1), movie(2)]])
        let after = FeedRowPatch.applyingFavorite(true, of: movie(9), to: before)

        XCTAssertEqual(after.items.compactMap(\.tmdbId), [9, 1, 2])
    }

    func testFavouritingLeavesTheOtherPagesAndThePaginationBlockAlone() {
        let before = paged([[movie(1)], [movie(2)], [movie(3)]])
        let after = FeedRowPatch.applyingFavorite(true, of: movie(9), to: before)

        XCTAssertEqual(after.pages.count, 3)
        XCTAssertEqual(after.pages[0].items.compactMap(\.tmdbId), [9, 1])
        XCTAssertEqual(after.pages[1].items.compactMap(\.tmdbId), [2])
        XCTAssertEqual(after.pages[2].items.compactMap(\.tmdbId), [3])
        XCTAssertEqual(after.pages[0].pagination?.page, 1)
        XCTAssertEqual(after.pages[0].pagination?.perPage, 50)
    }

    /// `alreadyExists` (`:192-193`). A double toggle, or a patch racing a refetch, must not produce two of
    /// the same card — a duplicated `id` inside one `ForEach` makes SwiftUI mis-associate focus.
    func testFavouritingSomethingAlreadyInTheRowChangesNothing() {
        let before = paged([[movie(1), movie(2)]])
        let after = FeedRowPatch.applyingFavorite(true, of: movie(2), to: before)

        XCTAssertEqual(after.items.compactMap(\.tmdbId), [1, 2])
    }

    /// `if (!old?.pages?.[0]) return old` (`:188`). An entry that has never been fetched has no page 0 to
    /// write into; React's fallback is a refetch, not an invented page.
    func testAnEmptyPagedQueryIsNotPatched() {
        let after = FeedRowPatch.applyingFavorite(true, of: movie(9), to: PagedQuery<FeedItem>())
        XCTAssertTrue(after.pages.isEmpty)
    }

    /// A fetched-but-empty row *does* have a page 0, so the first favourite lands in it.
    func testAFetchedButEmptyRowAcceptsTheFirstFavourite() {
        let after = FeedRowPatch.applyingFavorite(true, of: movie(9), to: paged([[]]))
        XCTAssertEqual(after.items.compactMap(\.tmdbId), [9])
    }

    // MARK: - Unfavouriting (`removeItemFromFeedPage`, :211-240)

    func testUnfavouritingRemovesTheCardFromPageZero() {
        let before = paged([[movie(1), movie(2), movie(3)]])
        let after = FeedRowPatch.applyingFavorite(false, of: movie(2), to: before)

        XCTAssertEqual(after.items.compactMap(\.tmdbId), [1, 3])
    }

    func testUnfavouritingALiveChannelMatchesOnItsStreamId() {
        let before = paged([[channel(10), movie(10), channel(11)]])
        let after = FeedRowPatch.applyingFavorite(false, of: channel(10), to: before)

        XCTAssertEqual(after.pages[0].items.count, 2)
        XCTAssertEqual(after.pages[0].items[0].tmdbId, 10)
        XCTAssertEqual(after.pages[0].items[1].streamId, 11)
    }

    func testUnfavouritingSomethingThatIsNotThereChangesNothing() {
        let before = paged([[movie(1)]])
        let after = FeedRowPatch.applyingFavorite(false, of: movie(99), to: before)

        XCTAssertEqual(after.items.compactMap(\.tmdbId), [1])
    }

    /// Page 0 only, both ways — and that is enough, because favorites and continue-watching are
    /// single-page rows (`FeedCollection.isSinglePage`: 50 items, never paginated).
    func testUnfavouritingDoesNotReachPastPageZero() {
        let before = paged([[movie(1)], [movie(2)]])
        let after = FeedRowPatch.applyingFavorite(false, of: movie(2), to: before)

        XCTAssertEqual(after.items.compactMap(\.tmdbId), [1, 2])
    }

    // MARK: - Round trip

    /// The patch runs inside `QueryCache.mutate`, which decodes and re-encodes the payload. A field lost in
    /// that round trip would silently blank a card, so it is pinned here rather than discovered on a TV.
    func testAPatchedPayloadSurvivesTheCacheRoundTrip() throws {
        let patched = FeedRowPatch.applyingFavorite(true, of: movie(9), to: paged([[movie(1)]]))
        let data = try JSONEncoder().encode(patched)
        let restored = try JSONDecoder().decode(PagedQuery<FeedItem>.self, from: data)

        XCTAssertEqual(restored.items.compactMap(\.tmdbId), [9, 1])
        XCTAssertEqual(restored.items.first?.poster, "/p9.jpg")
        XCTAssertEqual(restored.items.first?.name, "Movie 9")
        XCTAssertEqual(restored.pages.first?.pagination?.page, 1)
    }
}

/// `HomeQueryKeys` lives in `FeatureHome`, which `ZebraCoreTests` may not import. The shape is restated
/// here so the predicate is tested against the real key layout rather than a hand-written array.
private enum HomeQueryKeysDouble {
    static func items(_ collectionKey: String) -> QueryKey {
        QueryKeys.feedCollectionItems.appending(collectionKey, "infinite", "50", "none")
    }
}
