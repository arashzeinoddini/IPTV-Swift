import XCTest
@testable import ZebraCore

/// The correction that came out of the owner's review: Details has no watch-progress endpoint because
/// the value lives in the cache the session prefetch warms. These tests are the contract for that.
@MainActor
final class ContentStatusResolverTests: XCTestCase {

    private func cacheWithRow(key: String, items: [FeedItem]) throws -> QueryCache {
        let cache = QueryCache()
        try cache.setValue(
            PagedQuery(pages: [Page(items: items)]),
            forKey: QueryKeys.feedCollectionItems.appending(key, "infinite", "50", "none"),
            updatedAt: Date(),
            gcTime: 3600,
            persist: true
        )
        return cache
    }

    func testTitleOnAFavoritesRowIsFavouritedAndPlayable() throws {
        let cache = try cacheWithRow(
            key: "favorites",
            items: [FeedItem(tmdbId: 550, type: .movie, isPlayable: true)]
        )

        let status = ContentStatusResolver.status(tmdbId: 550, kind: .movie, in: cache)

        XCTAssertTrue(status.isFavorite)
        XCTAssertEqual(status.isPlayable, true)
    }

    func testTitleOnAContinueWatchingRowIsPlayableButNotFavourited() throws {
        let cache = try cacheWithRow(
            key: "continue_watching",
            items: [
                FeedItem(
                    tmdbId: 550,
                    type: .movie,
                    isPlayable: false,
                    watchProgress: WatchProgress(current: 120, duration: 600, watchId: "w1")
                )
            ]
        )

        let status = ContentStatusResolver.status(tmdbId: 550, kind: .movie, in: cache)

        XCTAssertFalse(status.isFavorite, "being mid-watch says nothing about favourites")
        XCTAssertEqual(status.isPlayable, false)
        XCTAssertEqual(status.watchProgress?.current, 120)
    }

    func testTitleTheCacheHasNeverHeardOfYieldsNilPlayability() {
        let status = ContentStatusResolver.status(tmdbId: 550, kind: .movie, in: QueryCache())

        XCTAssertEqual(status, .unknown)
        XCTAssertNil(
            status.isPlayable,
            "nil is 'unknown', not 'no' — the caller must be able to fall through to its own default"
        )
    }

    func testPerTitleWatchProgressBeatsTheRowCopy() throws {
        let cache = try cacheWithRow(
            key: "continue_watching",
            items: [
                FeedItem(
                    tmdbId: 550,
                    type: .movie,
                    watchProgress: WatchProgress(current: 120, duration: 600)
                )
            ]
        )
        // What the player writes on exit — newer, and the only shape carrying streamId/seriesId.
        try cache.setValue(
            WatchProgress(current: 480, duration: 600, watchId: "w9", streamId: 77),
            forKey: ContentStatusResolver.watchProgressKey(tmdbId: 550, kind: .movie),
            updatedAt: Date(),
            gcTime: 3600,
            persist: true
        )

        let status = ContentStatusResolver.status(tmdbId: 550, kind: .movie, in: cache)

        XCTAssertEqual(status.watchProgress?.current, 480)
        XCTAssertEqual(
            status.watchProgress?.streamId, 77,
            "the per-title shape is what lets VersionSelection resume on the right version"
        )
    }

    func testAnEmptiedWatchProgressEntryReadsAsAbsentNotAsZero() throws {
        let cache = QueryCache()
        // "Remove from continue watching" blanks the entry rather than deleting it
        // (cache-manager.ts:645-655).
        try cache.setValue(
            WatchProgress(),
            forKey: ContentStatusResolver.watchProgressKey(tmdbId: 550, kind: .movie),
            updatedAt: Date(),
            gcTime: 3600,
            persist: true
        )

        XCTAssertNil(
            ContentStatusResolver.status(tmdbId: 550, kind: .movie, in: cache).watchProgress,
            "an empty entry must not draw a 0 % progress bar"
        )
    }

    func testAMovieAndASeriesWithTheSameTMDBIDDoNotMatchEachOther() throws {
        let cache = try cacheWithRow(
            key: "favorites",
            items: [FeedItem(tmdbId: 550, type: .series, isPlayable: true)]
        )

        XCTAssertFalse(ContentStatusResolver.status(tmdbId: 550, kind: .movie, in: cache).isFavorite)
        XCTAssertTrue(ContentStatusResolver.status(tmdbId: 550, kind: .series, in: cache).isFavorite)
    }

    func testRowsThatAreNeitherFavoritesNorContinueWatchingAreIgnored() throws {
        let cache = try cacheWithRow(
            key: "trending_now",
            items: [FeedItem(tmdbId: 550, type: .movie, isPlayable: true)]
        )

        XCTAssertEqual(
            ContentStatusResolver.status(tmdbId: 550, kind: .movie, in: cache),
            .unknown,
            "only the two user-list rows carry a statement about *this user*"
        )
    }
}
