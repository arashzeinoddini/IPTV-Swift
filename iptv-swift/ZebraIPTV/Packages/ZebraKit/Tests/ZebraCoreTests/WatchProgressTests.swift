import XCTest
@testable import ZebraCore

/// The payload rules and the three report triggers.
///
/// Pinned because this is user data that was **not being written at all** since S7, and because every
/// rule in `WatchingPayload.build` is a decision to *withhold* something — the kind of logic that fails
/// silently and looks like the server's fault.
final class WatchProgressTests: XCTestCase {

    // MARK: - The extension

    func testTheExtensionComesOffThePathAndIsLowercased() {
        XCTAssertEqual(
            WatchingPayload.extension_(of: "http://host:8080/movie/user/pass/49088.MKV"),
            "mkv"
        )
    }

    func testAQueryAndFragmentAreNotPartOfTheExtension() {
        XCTAssertEqual(
            WatchingPayload.extension_(of: "http://host/a/b.m3u8?token=1#t=30"),
            "m3u8"
        )
    }

    func testNoDotMeansNoExtension() {
        XCTAssertEqual(WatchingPayload.extension_(of: "http://host/live/1234"), "")
        XCTAssertEqual(WatchingPayload.extension_(of: ""), "")
    }

    /// React's fallback branch exists for provider paths that are not valid URLs, and it is reachable —
    /// these are IPTV provider strings, not curated links.
    func testAStringThatIsNotAURLStillYieldsAnExtension() {
        XCTAssertEqual(WatchingPayload.extension_(of: "not a url/at all/clip.MP4?x=1"), "mp4")
    }

    // MARK: - What is withheld

    func testALiveStreamSendsItsIdAndNothingElse() {
        let payload = WatchingPayload.build(
            meta: WatchingMeta(kind: .live, streamId: 15922, videoURL: "http://h/live/15922.m3u8"),
            current: 88,
            duration: 0
        )
        XCTAssertEqual(payload?.type, "live")
        XCTAssertEqual(payload?.streamId, 15922)
        XCTAssertEqual(payload?.extension, "m3u8")
        XCTAssertNil(payload?.current, "a live stream has no position to resume")
        XCTAssertNil(payload?.duration)
    }

    func testALiveStreamWithoutAStreamIdIsNotSent() {
        XCTAssertNil(
            WatchingPayload.build(
                meta: WatchingMeta(kind: .live, videoURL: "http://h/x.m3u8"),
                current: 0,
                duration: 0
            )
        )
    }

    /// The rule that matters most: without a measured duration the server would be told the title was
    /// watched to zero.
    func testNothingIsSentBeforeTheDurationIsKnown() {
        XCTAssertNil(
            WatchingPayload.build(
                meta: WatchingMeta(kind: .movie, tmdbId: 550, videoURL: "http://h/a.mkv"),
                current: 300,
                duration: 0
            )
        )
    }

    func testAnItemWithNoIdentityIsNotSent() {
        XCTAssertNil(
            WatchingPayload.build(
                meta: WatchingMeta(kind: .movie, videoURL: "http://h/a.mkv"),
                current: 10,
                duration: 100
            )
        )
    }

    /// React omits a negative `current` rather than clamping it, so a player reporting garbage mid-seek
    /// cannot overwrite a good position.
    func testANegativePositionIsOmittedRatherThanClamped() {
        let payload = WatchingPayload.build(
            meta: WatchingMeta(kind: .movie, tmdbId: 550, videoURL: "http://h/a.mkv"),
            current: -1,
            duration: 100
        )
        XCTAssertNotNil(payload)
        XCTAssertNil(payload?.current)
        XCTAssertEqual(payload?.duration, 100)
    }

    func testPositionsAreRounded() {
        let payload = WatchingPayload.build(
            meta: WatchingMeta(kind: .movie, tmdbId: 550, videoURL: "http://h/a.mkv"),
            current: 12.6,
            duration: 99.4
        )
        XCTAssertEqual(payload?.current, 13)
        XCTAssertEqual(payload?.duration, 99)
    }

    func testASeriesCarriesItsEpisodeAndAMovieDoesNot() {
        let series = WatchingPayload.build(
            meta: WatchingMeta(
                kind: .series, tmdbId: 65942, streamId: 6033, seriesId: 6033,
                season: 1, episode: 2, videoURL: "http://h/series/6033.mkv"
            ),
            current: 951,
            duration: 3002
        )
        XCTAssertEqual(series?.seriesId, 6033)
        XCTAssertEqual(series?.season, 1)
        XCTAssertEqual(series?.episode, 2)

        let movie = WatchingPayload.build(
            meta: WatchingMeta(kind: .movie, tmdbId: 550, seriesId: 1, season: 9, episode: 9,
                               videoURL: "http://h/a.mkv"),
            current: 1,
            duration: 100
        )
        XCTAssertNil(movie?.season, "a movie must not carry an episode, whatever the meta holds")
        XCTAssertNil(movie?.episode)
        XCTAssertNil(movie?.seriesId)
    }

    /// An omitted field is an omitted key, not a null — which is what React's `JSON.stringify` of an
    /// `undefined` produces, and what the server is built to read.
    func testOmittedFieldsAreAbsentFromTheJSONRatherThanNull() throws {
        let payload = try XCTUnwrap(
            WatchingPayload.build(
                meta: WatchingMeta(kind: .movie, streamId: 49088, videoURL: "http://h/a.mkv"),
                current: 5,
                duration: 100
            )
        )
        let json = try XCTUnwrap(String(data: try JSONEncoder().encode(payload), encoding: .utf8))
        XCTAssertFalse(json.contains("tmdbId"), "an absent tmdbId must not appear as null")
        XCTAssertFalse(json.contains("season"))
        XCTAssertTrue(json.contains("streamId"))
    }

    // MARK: - The three triggers

    @MainActor
    func testTheFirstPlayReportsImmediately() async {
        let service = SpyWatchingService()
        let clock = TestClock()
        let reporter = WatchProgressReporter(service: service, now: clock.read)

        reporter.begin(.movie)
        await reporter.playbackStarted(current: 0, duration: 100)

        XCTAssertEqual(service.sent.count, 1, "a title abandoned before the first tick must still count")
        XCTAssertEqual(reporter.watchId, SpyWatchingService.assignedId)
    }

    @MainActor
    func testASecondPlayDoesNotReportAgain() async {
        let service = SpyWatchingService()
        let reporter = WatchProgressReporter(service: service, now: TestClock().read)

        reporter.begin(.movie)
        await reporter.playbackStarted(current: 0, duration: 100)
        await reporter.playbackStarted(current: 10, duration: 100)

        XCTAssertEqual(service.sent.count, 1, "pause and resume is not news")
    }

    @MainActor
    func testTicksInsideTwoMinutesAreDropped() async {
        let service = SpyWatchingService()
        let clock = TestClock()
        let reporter = WatchProgressReporter(service: service, now: clock.read)

        reporter.begin(.movie)
        await reporter.playbackStarted(current: 0, duration: 6_000)

        // The player reports every 30 s; React syncs every 120.
        for _ in 0..<3 {
            clock.advance(30)
            await reporter.positionChanged(current: 30, duration: 6_000)
        }
        XCTAssertEqual(service.sent.count, 1, "three 30 s ticks are 90 s — not yet")

        clock.advance(30)
        await reporter.positionChanged(current: 120, duration: 6_000)
        XCTAssertEqual(service.sent.count, 2)
        XCTAssertEqual(service.sent.last?.current, 120)
    }

    @MainActor
    func testALiveStreamReportsOnceAndNeverTicks() async {
        let service = SpyWatchingService()
        let clock = TestClock()
        let reporter = WatchProgressReporter(service: service, now: clock.read)

        reporter.begin(WatchingMeta(kind: .live, streamId: 1, videoURL: "http://h/1.m3u8"))
        await reporter.playbackStarted(current: 0, duration: 0)
        clock.advance(600)
        await reporter.positionChanged(current: 600, duration: 0)

        XCTAssertEqual(service.sent.count, 1, "the POST marks the channel watched; repeating says nothing")
    }

    @MainActor
    func testExitReportsWhateverTheIntervalSays() async {
        let service = SpyWatchingService()
        let clock = TestClock()
        let reporter = WatchProgressReporter(service: service, now: clock.read)

        reporter.begin(.movie)
        await reporter.playbackStarted(current: 0, duration: 6_000)
        clock.advance(5)
        await reporter.playbackEnded(current: 42, duration: 6_000)

        XCTAssertEqual(service.sent.count, 2, "exit is the position Resume will offer — it always goes")
        XCTAssertEqual(service.sent.last?.current, 42)
    }

    @MainActor
    func testAfterExitNothingElseIsSent() async {
        let service = SpyWatchingService()
        let clock = TestClock()
        let reporter = WatchProgressReporter(service: service, now: clock.read)

        reporter.begin(.movie)
        await reporter.playbackStarted(current: 0, duration: 6_000)
        await reporter.playbackEnded(current: 42, duration: 6_000)

        clock.advance(6_000)
        await reporter.positionChanged(current: 99, duration: 6_000)
        await reporter.playbackEnded(current: 99, duration: 6_000)

        XCTAssertEqual(service.sent.count, 2, "the session is over")
    }

    @MainActor
    func testATickBeforeTheFirstPlayIsIgnored() async {
        let service = SpyWatchingService()
        let reporter = WatchProgressReporter(service: service, now: TestClock().read)

        reporter.begin(.movie)
        await reporter.positionChanged(current: 10, duration: 100)

        XCTAssertTrue(service.sent.isEmpty, "the periodic rung is gated on the initial one, as React's is")
    }
}

// MARK: - Support

private extension WatchingMeta {
    static let movie = WatchingMeta(kind: .movie, tmdbId: 550, videoURL: "http://h/movie/550.mkv")
}

private final class SpyWatchingService: WatchProgressServiceProtocol, @unchecked Sendable {
    static let assignedId = 13_697

    private(set) var sent: [WatchingPayload] = []
    private(set) var deleted: [String] = []

    func report(_ payload: WatchingPayload) async -> Int? {
        sent.append(payload)
        return Self.assignedId
    }

    func deleteProgress(watchID: String) async throws {
        deleted.append(watchID)
    }
}

/// A clock the test moves by hand. The reporter's interval is two minutes and no test is going to wait.
private final class TestClock: @unchecked Sendable {
    private var seconds: TimeInterval = 0

    var read: @Sendable () -> Date { { [self] in Date(timeIntervalSince1970: seconds) } }

    func advance(_ by: TimeInterval) { seconds += by }
}
