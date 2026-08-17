import XCTest
@testable import FeaturePlaylists
import ZebraCore

/// The playlists screen's model.
///
/// The two behaviours worth guarding are the ones the user only notices when they go wrong: the tick
/// moving to the playlist they just chose, and **the content cache being thrown away when it does** —
/// because everything the app can see is a function of which provider account is active.
final class PlaylistsViewModelTests: XCTestCase {

    @MainActor
    func testTheListLoadsOnce() async {
        let service = SpyPlaylistsService()
        let model = makeModel(service)

        await model.ensureLoaded()
        await model.ensureLoaded()

        XCTAssertEqual(service.listCalls, 1, "onAppear fires on every return; the fetch must not")
        XCTAssertEqual(model.playlists.count, 2)
    }

    @MainActor
    func testReloadAsksAgain() async {
        let service = SpyPlaylistsService()
        let model = makeModel(service)

        await model.ensureLoaded()
        await model.reload()

        XCTAssertEqual(service.listCalls, 2)
    }

    // MARK: - Selecting

    @MainActor
    func testSelectingMovesTheTickBeforeTheServerAnswers() async {
        let service = SpyPlaylistsService()
        let model = makeModel(service)
        await model.ensureLoaded()

        XCTAssertTrue(model.isSelected(model.playlists[0]), "the fixture starts with the first active")

        await model.select(id: "b")

        XCTAssertFalse(model.isSelected(model.playlists[0]))
        XCTAssertTrue(model.isSelected(model.playlists[1]))
        XCTAssertEqual(service.selected, ["b"])
    }

    /// The half that matters: a different provider account means different content everywhere, so the
    /// caches go. React's `resetAllCachesOnPlaylistSwitch`.
    @MainActor
    func testSelectingThrowsAwayTheContentCache() async {
        let service = SpyPlaylistsService()
        let client = makeQueryClient()
        try? client.cache.setValue(PagedQuery(pages: [Page(items: [1, 2, 3])]), forKey: QueryKey("feed-collections"), updatedAt: Date())
        let model = makeModel(service, queryClient: client)
        await model.ensureLoaded()

        await model.select(id: "b")

        XCTAssertNil(
            try? client.cache.value(forKey: QueryKey("feed-collections"), as: PagedQuery<Int>.self),
            "the previous playlist's feed must not survive the switch"
        )
    }

    @MainActor
    func testAFailedSelectPutsTheTickBack() async {
        let service = SpyPlaylistsService()
        service.selectError = PlaylistsServiceError.unsuccessful(message: "nope")
        let model = makeModel(service)
        await model.ensureLoaded()

        let ok = await model.select(id: "b")

        XCTAssertFalse(ok)
        XCTAssertTrue(model.isSelected(model.playlists[0]), "the server refused; the tick goes back")
        XCTAssertEqual(model.error, "nope")
    }

    @MainActor
    func testSelectingWhatIsAlreadySelectedDoesNothing() async {
        let service = SpyPlaylistsService()
        let model = makeModel(service)
        await model.ensureLoaded()

        let ok = await model.select(id: "a")

        XCTAssertFalse(ok)
        XCTAssertTrue(service.selected.isEmpty, "no request, and no cache flush for a no-op")
    }

    // MARK: - Deleting

    @MainActor
    func testDeletingRemovesTheRowWithoutRefetching() async {
        let service = SpyPlaylistsService()
        let model = makeModel(service)
        await model.ensureLoaded()

        let ok = await model.delete(id: "b")

        XCTAssertTrue(ok)
        XCTAssertEqual(model.playlists.map(\.id), ["a"])
        XCTAssertEqual(service.listCalls, 1, "deleting a playlist nobody was watching changes no content")
    }

    // MARK: - Building

    @MainActor
    func testAFailedCreateKeepsTheUserOnTheForm() async {
        let service = SpyPlaylistsService()
        service.createError = PlaylistsServiceError.unsuccessful(message: "bad credentials")
        let source = FakeProgressSource()
        let model = makeModel(service, source: source)

        await model.create(title: "Home", url: "http://h", username: "u", password: "p")

        XCTAssertNil(model.build, "there is no build to show")
        XCTAssertEqual(model.error, "bad credentials")
    }

    @MainActor
    func testABuildRunsToSuccessAndRefreshesTheList() async {
        let service = SpyPlaylistsService()
        let source = FakeProgressSource()
        let model = makeModel(service, source: source)

        await model.create(title: "Home", url: "http://h", username: "u", password: "p")
        XCTAssertEqual(model.build, .waiting)

        source.send(.connected)
        await settle()
        XCTAssertEqual(model.build?.isConnected, true)

        source.send(.playlistProgress(Self.update(status: "syncing", progress: 60, message: "Series…")))
        await settle()
        XCTAssertEqual(model.build?.progress, 60)
        XCTAssertNil(model.buildOutcome, "still running")

        source.send(.playlistProgress(Self.update(status: "success", progress: 100, vod: 9)))
        await settle()

        XCTAssertEqual(model.buildOutcome, .succeeded(vod: 9, series: nil, live: nil))
        XCTAssertEqual(service.listCalls, 1, "the new playlist has to appear, so the list is re-read")
        XCTAssertTrue(source.isClosed)
    }

    /// React leaves the user on the progress bar forever when the socket dies (KI-26's shape). Here it
    /// is an outcome, so the wizard can say something.
    @MainActor
    func testASocketThatDiesMidBuildEndsAsAFailureRatherThanHanging() async {
        let service = SpyPlaylistsService()
        let source = FakeProgressSource()
        let model = makeModel(service, source: source)

        await model.create(title: nil, url: "http://h", username: "u", password: "p")
        source.send(.playlistProgress(Self.update(status: "syncing", progress: 30)))
        await settle()
        source.send(.closed(code: 1006))
        await settle()

        guard case .failed = model.buildOutcome else {
            return XCTFail("a dead socket must not leave the user watching a frozen bar")
        }
    }

    /// A connection error is *not* terminal in React — the line appears and the step stays.
    @MainActor
    func testAConnectionErrorIsShownWithoutEndingTheBuild() async {
        let service = SpyPlaylistsService()
        let source = FakeProgressSource()
        let model = makeModel(service, source: source)

        await model.create(title: nil, url: "http://h", username: "u", password: "p")
        source.send(.failed("WebSocket connection error"))
        await settle()

        XCTAssertEqual(model.build?.connectionError, "WebSocket connection error")
        XCTAssertNil(model.buildOutcome, "the build has not stopped")
    }

    @MainActor
    func testCancellingABuildClosesTheSocket() async {
        let service = SpyPlaylistsService()
        let source = FakeProgressSource()
        let model = makeModel(service, source: source)

        await model.create(title: nil, url: "http://h", username: "u", password: "p")
        model.cancelBuild()

        XCTAssertNil(model.build)
        XCTAssertTrue(source.isClosed)
    }

    // MARK: - Support

    @MainActor
    private func makeModel(
        _ service: SpyPlaylistsService,
        queryClient: QueryClient? = nil,
        source: FakeProgressSource = FakeProgressSource()
    ) -> PlaylistsViewModel {
        PlaylistsViewModel(
            service: service,
            queryClient: queryClient ?? makeQueryClient(),
            makeEventSource: { source }
        )
    }

    /// No disk, no sleeping — nothing in a test should wait.
    @MainActor
    private func makeQueryClient() -> QueryClient {
        QueryClient(cache: QueryCache(), persister: InMemoryQueryPersister(), sleep: { _ in })
    }

    /// The model listens on a `Task`; a couple of hops let it drain.
    private func settle() async {
        // A real suspension, not just a yield: the model consumes the socket on its own `Task` and
        // `Task.yield()` does not guarantee that task a turn.
        try? await Task.sleep(for: .milliseconds(20))
    }

    private static func update(
        status: String, progress: Int, message: String? = nil, vod: Int? = nil
    ) -> PlaylistProgressUpdate {
        var json: [String: Any] = ["playlistId": "new", "status": status, "progress": progress]
        if let message { json["message"] = message }
        if let vod { json["vodCount"] = vod }
        let data = try! JSONSerialization.data(withJSONObject: json)
        return try! JSONDecoder().decode(PlaylistProgressUpdate.self, from: data)
    }
}

// MARK: - Doubles

private final class SpyPlaylistsService: PlaylistsServiceProtocol, @unchecked Sendable {
    var listCalls = 0
    var selected: [String] = []
    var deleted: [String] = []
    var selectError: Error?
    var createError: Error?

    func list(page: Int, perPage: Int) async throws -> PagedQuery<UserSelectedPlaylist> {
        listCalls += 1
        return PagedQuery(pages: [Page(items: [Fixture.playlist(id: "a", selected: true),
                                               Fixture.playlist(id: "b", selected: false)])])
    }

    func details(id: String) async throws -> PlaylistDetails {
        throw PlaylistsServiceError.unsuccessful(message: nil)
    }

    func create(_ request: CreatePlaylistRequest) async throws -> PlaylistCreation {
        if let createError { throw createError }
        return Fixture.creation
    }

    func select(id: String) async throws {
        if let selectError { throw selectError }
        selected.append(id)
    }

    func delete(id: String) async throws { deleted.append(id) }

    func providerStatus(providerUrl: String, username: String, password: String) async throws -> ProviderAccountStatus {
        throw PlaylistsServiceError.badProviderURL
    }
}

private final class FakeProgressSource: PlaylistProgressSource, @unchecked Sendable {
    private var continuation: AsyncStream<CentrifugoEvent>.Continuation?
    private(set) var isClosed = false

    @MainActor
    func connect(token: String, channel: String, wsURL: String) -> AsyncStream<CentrifugoEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: CentrifugoEvent.self)
        self.continuation = continuation
        return stream
    }

    @MainActor
    func close() {
        isClosed = true
        continuation?.finish()
    }

    func send(_ event: CentrifugoEvent) { continuation?.yield(event) }
}

private enum Fixture {
    static func playlist(id: String, selected: Bool) -> UserSelectedPlaylist {
        let json: [String: Any] = [
            "id": id, "userId": "u", "providerUrl": "http://p", "title": "Playlist \(id)",
            "isSelected": selected, "status": "active", "expireAt": "2027-01-01T00:00:00Z",
            "vodCount": 1, "seriesCount": 2, "liveCount": 3, "sameGroupId": "g",
            "lastSyncAt": "", "createdAt": "", "updatedAt": "", "timezone": "UTC",
            "rtmp_port": "", "https_port": "", "timestamp_now": 0, "server_protocol": "http",
            "exp_date": "", "is_trial": false, "password": "p", "username": "u",
            "created_at": "", "active_cons": "0", "max_connections": "1",
            "allowed_output_formats": ["m3u8"]
        ]
        let data = try! JSONSerialization.data(withJSONObject: json)
        return try! JSONDecoder().decode(UserSelectedPlaylist.self, from: data)
    }

    static var creation: PlaylistCreation {
        let json: [String: Any] = [
            "id": "new", "title": "Home", "status": "pending", "isSelected": false,
            "centrifugoToken": "t", "centrifugoChannel": "c", "centrifugoWsUrl": "wss://x"
        ]
        let data = try! JSONSerialization.data(withJSONObject: json)
        return try! JSONDecoder().decode(PlaylistCreation.self, from: data)
    }
}
