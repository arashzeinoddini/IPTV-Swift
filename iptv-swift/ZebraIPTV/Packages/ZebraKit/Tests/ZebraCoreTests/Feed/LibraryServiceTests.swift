import XCTest
@testable import ZebraCore

/// The two mutations behind the card menu, against `URLProtocolStub`. The network is never touched.
final class LibraryServiceTests: XCTestCase {
    override func setUp() {
        super.setUp()
        URLProtocolStub.reset()
    }

    override func tearDown() {
        URLProtocolStub.reset()
        super.tearDown()
    }

    // MARK: - Favourites

    /// `POST /v1/favorites/toggle` with `{ tmdbId, type }`
    /// — `services/favorites/useToggleFavoriteMutation.ts:47-52`.
    func testToggleFavoritePostsTheTmdbShapeAndReadsTheNewState() async throws {
        URLProtocolStub.stub(
            .ok(Data(#"{"status":200,"success":true,"results":{"data":{"isFavorite":true}}}"#.utf8))
        )

        let isFavorite = try await makeFavorites().toggle(
            FavoriteToggleTarget(tmdbId: 550, type: "movie")
        )

        let request = try XCTUnwrap(URLProtocolStub.lastRequest)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(
            request.url?.absoluteString,
            "https://staging.zebraiptv.com/api/v1/favorites/toggle"
        )
        XCTAssertEqual(request.header("Content-Type"), "application/json")
        XCTAssertEqual(request.header("Authorization"), "Bearer lib-token")

        let body = try XCTUnwrap(request.body)
        let json = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: body) as? [String: Any]
        )
        XCTAssertEqual(json["tmdbId"] as? Int, 550)
        XCTAssertEqual(json["type"] as? String, "movie")
        XCTAssertNil(json["streamId"], "the absent id is omitted, not sent as null")

        XCTAssertTrue(isFavorite)
    }

    /// Live sends `streamId` and no `tmdbId` — `FeedLiveItem.tsx:252`.
    func testToggleFavoriteSendsTheStreamShapeForALiveChannel() async throws {
        URLProtocolStub.stub(
            .ok(Data(#"{"success":true,"results":{"data":{"isFavorite":false}}}"#.utf8))
        )

        let isFavorite = try await makeFavorites().toggle(
            FavoriteToggleTarget(streamId: 4242, type: "live")
        )

        let body = try XCTUnwrap(URLProtocolStub.lastRequest?.body)
        let json = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: body) as? [String: Any]
        )
        XCTAssertEqual(json["streamId"] as? Int, 4242)
        XCTAssertEqual(json["type"] as? String, "live")
        XCTAssertNil(json["tmdbId"])
        XCTAssertFalse(isFavorite)
    }

    func testTargetIsBuiltFromTheItemAndRefusesKindsWithNoID() {
        let movie = FeedItem(tmdbId: 550, type: .movie)
        XCTAssertEqual(FavoriteToggleTarget(item: movie), FavoriteToggleTarget(tmdbId: 550, type: "movie"))

        let series = FeedItem(tmdbId: 1399, type: .series)
        XCTAssertEqual(
            FavoriteToggleTarget(item: series),
            FavoriteToggleTarget(tmdbId: 1399, type: "series")
        )

        let channel = FeedItem(type: .live, streamId: 4242)
        XCTAssertEqual(
            FavoriteToggleTarget(item: channel),
            FavoriteToggleTarget(streamId: 4242, type: "live")
        )

        XCTAssertNil(FavoriteToggleTarget(item: FeedItem(type: .movie)), "no tmdbId")
        XCTAssertNil(FavoriteToggleTarget(item: FeedItem(type: .live)), "no streamId")
        XCTAssertNil(FavoriteToggleTarget(item: FeedItem(tmdbId: 18, type: .genre)))
        XCTAssertNil(FavoriteToggleTarget(item: FeedItem(tmdbId: 287, type: .person)))
    }

    /// A provider that answers `"true"` must not fail the call — the server state is already changed
    /// by the time we decode, so throwing would leave the UI lying (T1.2b's contract).
    func testToggleFavoriteAcceptsAStringBoolean() async throws {
        URLProtocolStub.stub(
            .ok(Data(#"{"success":true,"results":{"data":{"isFavorite":"true"}}}"#.utf8))
        )

        let isFavorite = try await makeFavorites().toggle(
            FavoriteToggleTarget(tmdbId: 550, type: "movie")
        )

        XCTAssertTrue(isFavorite)
    }

    /// A `data` block with no `isFavorite` at all defaults to `false` rather than throwing — but the
    /// caller still learns the call succeeded.
    func testToggleFavoriteDefaultsToNotFavoriteWhenTheFieldIsMissing() async throws {
        URLProtocolStub.stub(.ok(Data(#"{"success":true,"results":{"data":{}}}"#.utf8)))

        let isFavorite = try await makeFavorites().toggle(
            FavoriteToggleTarget(tmdbId: 550, type: "movie")
        )

        XCTAssertFalse(isFavorite)
    }

    func testToggleFavoriteTreatsSuccessFalseAsARefusal() async {
        URLProtocolStub.stub(.ok(Data(#"{"success":false,"message":"Nope"}"#.utf8)))

        do {
            _ = try await makeFavorites().toggle(FavoriteToggleTarget(tmdbId: 550, type: "movie"))
            XCTFail("expected LibraryServiceError.unsuccessful")
        } catch let error as LibraryServiceError {
            XCTAssertEqual(error, .unsuccessful(message: "Nope"))
        } catch {
            XCTFail("wrong error type: \(error)")
        }
    }

    func testToggleFavoritePropagatesAnHTTPFailureAsAPIError() async {
        URLProtocolStub.stub(.status(503))

        do {
            _ = try await makeFavorites().toggle(FavoriteToggleTarget(tmdbId: 550, type: "movie"))
            XCTFail("expected APIError")
        } catch let error as APIError {
            XCTAssertEqual(error.kind, .http)
            XCTAssertEqual(error.status, 503)
        } catch {
            XCTFail("wrong error type: \(error)")
        }
    }

    // MARK: - Watch progress

    /// `DELETE /v1/watching/{watchId}` — `lib/watching/watching.api.ts:105-111`.
    func testDeleteProgressHitsTheWatchIDPath() async throws {
        URLProtocolStub.stub(.ok(Data(#"{"status":200,"success":true,"message":"ok"}"#.utf8)))

        try await makeWatchProgress().deleteProgress(watchID: "9001")

        let request = try XCTUnwrap(URLProtocolStub.lastRequest)
        XCTAssertEqual(request.httpMethod, "DELETE")
        XCTAssertEqual(
            request.url?.absoluteString,
            "https://staging.zebraiptv.com/api/v1/watching/9001"
        )
        XCTAssertNil(request.header("Content-Type"), "no body, so no content type")
    }

    func testDeleteProgressRefusesAnEmptyWatchIDWithoutCallingTheServer() async {
        do {
            try await makeWatchProgress().deleteProgress(watchID: "   ")
            XCTFail("expected LibraryServiceError.unsupportedItem")
        } catch let error as LibraryServiceError {
            XCTAssertEqual(error, .unsupportedItem)
            XCTAssertNil(URLProtocolStub.lastRequest, "nothing should have been sent")
        } catch {
            XCTFail("wrong error type: \(error)")
        }
    }

    /// **The owner's bug, second half.** `DELETE /v1/watching/{id}` can answer `204 No Content`, and our
    /// envelope decode then threw — so a removal the server had already performed was reported as a
    /// failure and the card silently stayed put.
    ///
    /// React cannot hit this: `deleteWatchingProgress` (`lib/watching/watching.api.ts:105-111`) returns
    /// `response.data` unread, axios rejects only on a non-2xx, and `useDeleteWatchProgressMutation`
    /// never inspects the envelope — **any 2xx runs `onSuccess`**.
    func testDeleteProgressAcceptsATwoHundredWithNoBody() async throws {
        URLProtocolStub.stub(.status(204))

        try await makeWatchProgress().deleteProgress(watchID: "9001")

        XCTAssertEqual(URLProtocolStub.lastRequest?.httpMethod, "DELETE", "and it really was sent")
    }

    /// The same for a 2xx whose body is not our envelope at all — a bare `true`, or HTML from a proxy.
    func testDeleteProgressAcceptsATwoHundredWithAnUnreadableBody() async throws {
        URLProtocolStub.stub(.ok(Data("true".utf8)))
        try await makeWatchProgress().deleteProgress(watchID: "9001")

        URLProtocolStub.stub(.ok(Data("<html>ok</html>".utf8)))
        try await makeWatchProgress().deleteProgress(watchID: "9002")
    }

    func testDeleteProgressTreatsSuccessFalseAsARefusal() async {
        URLProtocolStub.stub(.ok(Data(#"{"success":false,"message":"Unknown watch id"}"#.utf8)))

        do {
            try await makeWatchProgress().deleteProgress(watchID: "9001")
            XCTFail("expected LibraryServiceError.unsuccessful")
        } catch let error as LibraryServiceError {
            XCTAssertEqual(error, .unsuccessful(message: "Unknown watch id"))
        } catch {
            XCTFail("wrong error type: \(error)")
        }
    }

    func testDeleteProgressPropagatesAnHTTPFailure() async {
        URLProtocolStub.stub(.status(404))

        do {
            try await makeWatchProgress().deleteProgress(watchID: "9001")
            XCTFail("expected APIError")
        } catch let error as APIError {
            XCTAssertEqual(error.status, 404)
        } catch {
            XCTFail("wrong error type: \(error)")
        }
    }

    // MARK: - Helpers

    private func makeFavorites() -> FavoritesService {
        FavoritesService(client: makeClient())
    }

    private func makeWatchProgress() -> WatchProgressService {
        WatchProgressService(client: makeClient())
    }

    private func makeClient() -> APIClient {
        APIClient(
            sessionConfiguration: URLProtocolStub.makeSessionConfiguration(),
            tokenProvider: { "lib-token" }
        )
    }
}
