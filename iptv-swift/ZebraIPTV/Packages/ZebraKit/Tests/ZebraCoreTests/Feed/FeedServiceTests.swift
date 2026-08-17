import XCTest
@testable import ZebraCore

/// S2 §5 bullets 1–8, data-layer half. Every call goes through `URLProtocolStub`; the network is never
/// touched.
final class FeedServiceTests: XCTestCase {
    override func setUp() {
        super.setUp()
        URLProtocolStub.reset()
    }

    override func tearDown() {
        URLProtocolStub.reset()
        super.tearDown()
    }

    // MARK: - 1. collections: request shape + `total`-as-page-count

    func testCollectionsSendsPerPageFiveAndDecodesTheEnvelope() async throws {
        URLProtocolStub.stub(.ok(try ModelFixture.data("feed_collections_page1", area: "Feed")))

        let page = try await makeService().collections(page: 1, type: nil, genreId: nil)

        let request = try XCTUnwrap(URLProtocolStub.lastRequest)
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(
            request.url?.absoluteString,
            "https://staging.zebraiptv.com/api/v2/feed/home?page=1&perPage=5"
        )
        // Bearer injection is `APIClient`'s job; the request just has to be authenticated.
        XCTAssertEqual(request.header("Authorization"), "Bearer feed-token")

        // The `type`/`genre_id` params are absent, not empty — an empty `type=` would filter to nothing.
        XCTAssertFalse(request.url?.absoluteString.contains("type=") ?? true)
        XCTAssertFalse(request.url?.absoluteString.contains("genre_id=") ?? true)

        XCTAssertEqual(page.items.map(\.key), [
            "continue_watching", "top_10_movies", "browse_by_genre", "favorites", "trending"
        ])
        // The last entry has no `id` and no `name`; both degrade rather than dropping the row.
        XCTAssertEqual(page.items.last?.id, "trending")
        XCTAssertEqual(page.items.last?.name, "")
        XCTAssertEqual(page.items.last?.type, "collection")
    }

    func testCollectionsSendsTypeAndGenreIdWhenGiven() async throws {
        URLProtocolStub.stub(.ok(try ModelFixture.data("feed_collections_page1", area: "Feed")))

        _ = try await makeService().collections(page: 2, type: "movie", genreId: "18")

        let url = try XCTUnwrap(URLProtocolStub.lastRequest?.url?.absoluteString)
        XCTAssertEqual(
            url,
            "https://staging.zebraiptv.com/api/v2/feed/home?page=2&perPage=5&type=movie&genre_id=18"
        )
    }

    /// `total` is a **page count** for this endpoint (KI-18).
    func testCollectionsNextPageRuleTreatsTotalAsAPageCount() async throws {
        URLProtocolStub.stub(.ok(try ModelFixture.data("feed_collections_page1", area: "Feed")))
        let first = try await makeService().collections(page: 1, type: nil, genreId: nil)
        XCTAssertEqual(FeedNextPageRule.collections(first), 2, "page 1 of 3 → 2")

        URLProtocolStub.stub(.ok(try ModelFixture.data("feed_collections_last_page", area: "Feed")))
        let last = try await makeService().collections(page: 3, type: nil, genreId: nil)
        XCTAssertNil(
            FeedNextPageRule.collections(last),
            "page 3 of 3 → nil, even though the server still says hasNext: true"
        )

        URLProtocolStub.stub(.ok(try ModelFixture.data("feed_collections_single_page", area: "Feed")))
        let only = try await makeService().collections(page: 1, type: nil, genreId: nil)
        XCTAssertNil(FeedNextPageRule.collections(only), "total: 1 → nil")
    }

    // MARK: - 2. items: request shape + `hasNext`

    func testItemsPagesOnHasNext() async throws {
        URLProtocolStub.stub(.ok(try ModelFixture.data("feed_items_page1", area: "Feed")))
        let first = try await makeService().items(
            collectionKey: "trending", page: 1, perPage: 10, type: nil, genreId: nil
        )
        XCTAssertEqual(FeedNextPageRule.items(first), 2)

        URLProtocolStub.stub(.ok(try ModelFixture.data("feed_items_last_page", area: "Feed")))
        let last = try await makeService().items(
            collectionKey: "trending", page: 5, perPage: 10, type: nil, genreId: nil
        )
        XCTAssertNil(
            FeedNextPageRule.items(last),
            "hasNext: false wins even though page 5 < total 5 would still allow one more"
        )
    }

    func testItemsPutsTheCollectionKeyInThePathAndEscapesIt() async throws {
        URLProtocolStub.stub(.ok(try ModelFixture.data("feed_items_page1", area: "Feed")))

        _ = try await makeService().items(
            collectionKey: "top 10 movies", page: 3, perPage: 10, type: "series", genreId: nil
        )

        XCTAssertEqual(
            URLProtocolStub.lastRequest?.url?.absoluteString,
            "https://staging.zebraiptv.com/api/v2/feed/home/top%2010%20movies?page=3&perPage=10&type=series"
        )
    }

    // MARK: - 3. Single-page rows

    func testSinglePageRowsUseFiftyItemsNoTypeAndNeverPaginate() throws {
        for key in ["continue_watching", "user_favorites", "Continue_Watching_Movies"] {
            let collection = FeedCollection(id: key, key: key, name: "Whatever")
            XCTAssertTrue(collection.isSinglePage, key)
            XCTAssertEqual(collection.itemsPerPage, 50, key)
            XCTAssertNil(collection.itemsType(screenType: "movie"), "the type filter is dropped")

            // `hasMore` is false from construction, regardless of what the server's pagination says.
            let row = HomeRowProbe(collection: collection)
            XCTAssertFalse(row.hasMore, key)
        }

        let ordinary = FeedCollection(id: "t", key: "trending", name: "Trending")
        XCTAssertFalse(ordinary.isSinglePage)
        XCTAssertEqual(ordinary.itemsPerPage, 10)
        XCTAssertEqual(ordinary.itemsType(screenType: "movie"), "movie")
    }

    // MARK: - 4. Genre rows are dropped on Home

    func testGenreCollectionsAreDetectedCaseInsensitively() {
        for name in ["Browse by genre", "GENRE", "Movie Genres", "by GeNrE"] {
            XCTAssertTrue(FeedCollection(id: "x", key: "k", name: name).isGenreRow, name)
        }
        XCTAssertFalse(FeedCollection(id: "x", key: "k", name: "Generally Popular").isGenreRow)
        XCTAssertFalse(FeedCollection(id: "x", key: "genre_row", name: "Top Picks").isGenreRow,
                       "the convention is on the display name, not the key")
    }

    // MARK: - 5. Top-10 detection, including the substring trap

    func testTopTenIsDetectedByNameSubstringIncludingTopHundred() {
        XCTAssertTrue(FeedCollection(id: "x", key: "k", name: "Top 10 Movies").isTopTen)
        XCTAssertTrue(FeedCollection(id: "x", key: "k", name: "This Week's Top 10").isTopTen)

        // Pinned deliberately: `"Top 100"` **does** match, because both apps use a plain substring
        // check (`name.includes('Top 10')` / `key.contains("top_10")`). Reproduced rather than fixed —
        // KNOWN_ISSUES KI-40 asks the server for a row `type` instead.
        XCTAssertTrue(
            FeedCollection(id: "x", key: "k", name: "Top 100 Of All Time").isTopTen,
            "substring semantics: 'Top 100' contains 'Top 10'"
        )

        XCTAssertFalse(FeedCollection(id: "x", key: "k", name: "top 10 movies").isTopTen,
                       "React's check is case-sensitive")
        XCTAssertFalse(FeedCollection(id: "x", key: "k", name: "Top Ten").isTopTen)
    }

    // MARK: - 6. Plural kinds

    func testFeedItemDecodesPluralKindsToTheSingularCases() async throws {
        URLProtocolStub.stub(.ok(try ModelFixture.data("feed_items_page1", area: "Feed")))

        let page = try await makeService().items(
            collectionKey: "mixed", page: 1, perPage: 10, type: nil, genreId: nil
        )

        // The trailing `.movie` is the fixture's type-only object, which survives on purpose.
        XCTAssertEqual(page.items.map(\.type), [.movie, .series, .genre, .person, .live, .movie])
        XCTAssertEqual(page.items[3].profilePath, "/tilda.jpg")
        XCTAssertEqual(page.items[4].streamId, 4242)
        XCTAssertEqual(page.items[2].description, "Funny things")
    }

    /// The two junk entries in the fixture (`"quasar"` and a type-only object) are dropped without
    /// taking the row with them — `LossyDecodedArray`'s whole purpose.
    func testAnUnrecognizedItemIsDroppedRatherThanFailingTheRow() async throws {
        URLProtocolStub.stub(.ok(try ModelFixture.data("feed_items_page1", area: "Feed")))

        let page = try await makeService().items(
            collectionKey: "mixed", page: 1, perPage: 10, type: nil, genreId: nil
        )

        XCTAssertEqual(page.items.count, 6, "7 wire entries, one unknown type dropped")
        XCTAssertFalse(page.items.contains { $0.name == "Broken" })
        // The type-only object survives: `type` is the only field that can reject an item.
        XCTAssertEqual(page.items.last?.id, "movie-unknown")
    }

    // MARK: - 7. Lenient item fields

    func testFeedItemSurvivesMissingNamePosterAndTmdbId() throws {
        let json = Data(#"{"type":"movie"}"#.utf8)
        let item = try JSONDecoder().decode(FeedItem.self, from: json)

        XCTAssertNil(item.name)
        XCTAssertNil(item.poster)
        XCTAssertNil(item.tmdbId)
        XCTAssertTrue(item.isPlayable, "absent isPlayable means playable — the field only says 'no'")
        XCTAssertEqual(item.id, "movie-unknown")
        XCTAssertFalse(item.drivesHero, "no tmdbId, so it cannot become the hero's subject")
    }

    func testFeedItemAcceptsAStringTmdbIdAndTheTitleAlias() async throws {
        URLProtocolStub.stub(.ok(try ModelFixture.data("feed_items_page1", area: "Feed")))

        let page = try await makeService().items(
            collectionKey: "mixed", page: 1, perPage: 10, type: nil, genreId: nil
        )
        let series = try XCTUnwrap(page.items.first { $0.type == .series })

        XCTAssertEqual(series.tmdbId, 1399, "\"1399\" arrives as a string (FlexibleTmdbIdSerializer)")
        XCTAssertEqual(series.name, "Game of Thrones", "decoded from the `title` alias")
        XCTAssertEqual(series.poster, "/poster-1399.jpg", "decoded from the `posterPath` alias")
        XCTAssertFalse(series.isPlayable)
        XCTAssertEqual(series.id, "series-1399")
    }

    func testWatchProgressAcceptsAllThreeElapsedSpellings() throws {
        let watchTime = try JSONDecoder().decode(
            WatchProgress.self, from: Data(#"{"watchTime":120}"#.utf8)
        )
        let snake = try JSONDecoder().decode(
            WatchProgress.self, from: Data(#"{"watch_time":120}"#.utf8)
        )
        let current = try JSONDecoder().decode(
            WatchProgress.self, from: Data(#"{"current":120,"duration":600}"#.utf8)
        )

        XCTAssertEqual(watchTime.current, 120)
        XCTAssertEqual(snake.current, 120)
        XCTAssertEqual(current.current, 120)
        XCTAssertEqual(current.duration, 600)
        XCTAssertNil(watchTime.duration, "the feed-item shape carries no duration")
        XCTAssertTrue(watchTime.isMeaningful)

        let empty = try JSONDecoder().decode(WatchProgress.self, from: Data("{}".utf8))
        XCTAssertFalse(empty.isMeaningful)
    }

    func testWatchIdArrivesAsANumberAndIsKeptAsAString() async throws {
        URLProtocolStub.stub(.ok(try ModelFixture.data("feed_items_page1", area: "Feed")))

        let page = try await makeService().items(
            collectionKey: "cw", page: 1, perPage: 50, type: nil, genreId: nil
        )

        XCTAssertEqual(page.items.first?.watchProgress?.watchId, "9001")
        XCTAssertTrue(try XCTUnwrap(page.items.first).hasWatchProgress)
    }

    // MARK: - 8. Minify

    func testMinifyMovieHitsTheMoviesPathAndDecodesANumericRating() async throws {
        URLProtocolStub.stub(.ok(try ModelFixture.data("minify_movie", area: "Feed")))

        let details = try await makeService().minify(tmdbId: 550, kind: .movie)

        XCTAssertEqual(
            URLProtocolStub.lastRequest?.url?.absoluteString,
            "https://staging.zebraiptv.com/api/v2/contents/movies/550/minify"
        )
        XCTAssertEqual(details.tmdbId, 550)
        XCTAssertEqual(details.type, "movie")
        XCTAssertEqual(details.voteAverage, 8.44)
        XCTAssertEqual(details.runtime, 139)
        XCTAssertEqual(details.genres.map(\.name), ["Drama", "Thriller", "Cult"])
        XCTAssertNil(details.genres.last?.id, "a genre with no id still decodes")
        XCTAssertNil(details.watchProgress, "the movie variant carries none — S2 §3.1")
        XCTAssertEqual(details.resolvedYear, 1999)
        XCTAssertFalse(details.isSeries)
    }

    func testMinifySeriesHitsTheSeriesPathAndDecodesAStringRating() async throws {
        URLProtocolStub.stub(.ok(try ModelFixture.data("minify_series_string_rating", area: "Feed")))

        let details = try await makeService().minify(tmdbId: 1399, kind: .series)

        XCTAssertEqual(
            URLProtocolStub.lastRequest?.url?.absoluteString,
            "https://staging.zebraiptv.com/api/v2/contents/series/1399/minify"
        )
        XCTAssertEqual(details.voteAverage, 8.4, "\"8.4\" arrives as a string")
        XCTAssertEqual(details.numberOfSeasons, 8)
        XCTAssertEqual(details.numberOfEpisodes, 73)
        XCTAssertEqual(details.watchProgress?.season, 2)
        XCTAssertEqual(details.defaultEpisode?.runtime, 53)
        XCTAssertEqual(details.resolvedYear, 2011, "from firstAirDate when `year` is absent")
        XCTAssertTrue(details.isSeries)
    }

    func testMinifyRefusesAKindWithNoEndpoint() async {
        for kind in [FeedItemKind.genre, .live, .person] {
            do {
                _ = try await makeService().minify(tmdbId: 1, kind: kind)
                XCTFail("expected unsupportedMinifyKind for \(kind)")
            } catch let error as FeedServiceError {
                XCTAssertEqual(error, .unsupportedMinifyKind(kind))
            } catch {
                XCTFail("wrong error type: \(error)")
            }
        }
    }

    func testMinifyRoundTripsThroughTheCacheEncoding() async throws {
        URLProtocolStub.stub(.ok(try ModelFixture.data("minify_series_string_rating", area: "Feed")))
        let details = try await makeService().minify(tmdbId: 1399, kind: .series)

        let reencoded = try JSONEncoder().encode(details)
        let restored = try JSONDecoder().decode(MinifyContentDetails.self, from: reencoded)

        XCTAssertEqual(restored, details, "QueryClient caches by re-encoding; it must be lossless")
    }

    // MARK: - Envelope failures

    func testASuccessFalseEnvelopeIsARefusalNotADecodeFailure() async throws {
        URLProtocolStub.stub(.ok(Data(#"{"status":200,"success":false,"message":"Nope"}"#.utf8)))

        do {
            _ = try await makeService().collections(page: 1, type: nil, genreId: nil)
            XCTFail("expected FeedServiceError.unsuccessful")
        } catch let error as FeedServiceError {
            XCTAssertEqual(error, .unsuccessful(message: "Nope"))
        }
    }

    func testAnHTTPFailurePropagatesAsAPIError() async throws {
        URLProtocolStub.stub(.status(500, data: Data(#"{"message":"boom"}"#.utf8)))

        do {
            _ = try await makeService().items(
                collectionKey: "trending", page: 1, perPage: 10, type: nil, genreId: nil
            )
            XCTFail("expected APIError")
        } catch let error as APIError {
            XCTAssertEqual(error.kind, .http)
            XCTAssertEqual(error.status, 500)
        }
    }

    // MARK: - Helpers

    private func makeService() -> FeedService {
        FeedService(
            client: APIClient(
                sessionConfiguration: URLProtocolStub.makeSessionConfiguration(),
                tokenProvider: { "feed-token" }
            )
        )
    }
}

/// Mirrors `HomeRow`'s single-page invariant without importing `FeatureHome` into `ZebraCoreTests`
/// (a core test may not depend on a feature target).
private struct HomeRowProbe {
    let hasMore: Bool

    init(collection: FeedCollection) {
        hasMore = !collection.isSinglePage
    }
}
