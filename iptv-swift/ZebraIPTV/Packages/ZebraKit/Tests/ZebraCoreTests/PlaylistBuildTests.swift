import XCTest
@testable import ZebraCore

/// The build screen's derived state.
///
/// Worth pinning because every visible thing on that step comes out of one number, the thresholds are
/// strict, and the one place this port **diverges from React on purpose** — checking `playlistId` — is
/// invisible until two builds overlap.
final class PlaylistBuildTests: XCTestCase {

    private let id = "pl_1"

    private func update(
        id: String? = "pl_1",
        status: String? = "syncing",
        progress: Int? = nil,
        message: String? = nil,
        vod: Int? = nil,
        series: Int? = nil,
        live: Int? = nil,
        error: String? = nil
    ) -> PlaylistProgressUpdate {
        let json: [String: Any?] = [
            "playlistId": id, "status": status, "progress": progress, "message": message,
            "vodCount": vod, "seriesCount": series, "liveCount": live, "errorMessage": error
        ]
        let data = try! JSONSerialization.data(withJSONObject: json.compactMapValues { $0 })
        return try! JSONDecoder().decode(PlaylistProgressUpdate.self, from: data)
    }

    // MARK: - The checklist

    func testTheFourRowsTickOnStrictThresholds() {
        func rows(_ p: Int) -> [Bool] {
            PlaylistBuildState(status: .syncing, progress: p, message: "", isConnected: true).checklist
        }
        XCTAssertEqual(rows(0), [false, false, false, false])
        XCTAssertEqual(rows(1), [true, false, false, false])
        XCTAssertEqual(rows(25), [true, false, false, false], "the threshold is > 25, not >=")
        XCTAssertEqual(rows(26), [true, true, false, false])
        XCTAssertEqual(rows(76), [true, true, true, true])
    }

    // MARK: - Applying pushes

    func testAPushMovesTheBarAndKeepsTheServersWords() {
        let next = PlaylistBuildState.waiting.applying(
            update(status: "syncing", progress: 40, message: "Importing series…"),
            forPlaylist: id
        )
        XCTAssertEqual(next.progress, 40)
        XCTAssertEqual(next.message, "Importing series…")
        XCTAssertEqual(next.status, .syncing)
    }

    /// The divergence, stated as a test: React would take this push and move the bar.
    func testAPushForAnotherPlaylistIsIgnored() {
        let state = PlaylistBuildState.waiting.applying(update(progress: 50), forPlaylist: id)
        let intruder = state.applying(update(id: "pl_other", progress: 99), forPlaylist: id)
        XCTAssertEqual(intruder.progress, 50, "another build's progress must not drive this bar")
    }

    /// A push with no id at all is accepted — the server omits it on some frames and refusing those
    /// would stall the bar for the common case.
    func testAPushWithNoIdIsAccepted() {
        let next = PlaylistBuildState.waiting.applying(update(id: nil, progress: 10), forPlaylist: id)
        XCTAssertEqual(next.progress, 10)
    }

    func testProgressIsClamped() {
        let over = PlaylistBuildState.waiting.applying(update(progress: 150), forPlaylist: id)
        let under = PlaylistBuildState.waiting.applying(update(progress: -5), forPlaylist: id)
        XCTAssertEqual(over.progress, 100)
        XCTAssertEqual(under.progress, 0)
    }

    /// Absent fields must not erase what an earlier push established: the counts arrive once, near the
    /// end, and later frames omit them.
    func testAnAbsentFieldDoesNotWipeAKnownOne() {
        let withCounts = PlaylistBuildState.waiting.applying(
            update(progress: 90, vod: 1_200, series: 300, live: 40),
            forPlaylist: id
        )
        let after = withCounts.applying(update(progress: 95), forPlaylist: id)
        XCTAssertEqual(after.vodCount, 1_200)
        XCTAssertEqual(after.seriesCount, 300)
        XCTAssertEqual(after.liveCount, 40)
    }

    func testAnUnknownStatusReadsAsPendingRatherThanCrashing() {
        let next = PlaylistBuildState.waiting.applying(update(status: "who knows"), forPlaylist: id)
        XCTAssertEqual(next.status, .pending)
    }

    // MARK: - The outcome

    func testSuccessCarriesTheCounts() {
        let state = PlaylistBuildState.waiting.applying(
            update(status: "success", progress: 100, vod: 10, series: 2, live: 3),
            forPlaylist: id
        )
        XCTAssertEqual(PlaylistBuildOutcome.resolve(state), .succeeded(vod: 10, series: 2, live: 3))
    }

    func testAFailurePrefersTheExplicitErrorThenTheMessage() {
        let explicit = PlaylistBuildState.waiting.applying(
            update(status: "failed", message: "gave up", error: "bad credentials"),
            forPlaylist: id
        )
        XCTAssertEqual(PlaylistBuildOutcome.resolve(explicit), .failed("bad credentials"))

        let fromMessage = PlaylistBuildState.waiting.applying(
            update(status: "failed", message: "gave up"),
            forPlaylist: id
        )
        XCTAssertEqual(PlaylistBuildOutcome.resolve(fromMessage), .failed("gave up"))
    }

    /// React can reach its failure screen with nothing to say — both fields absent and the initial
    /// message still in place. A blank failure tells the user nothing, so there is a third fallback.
    func testAFailureWithNothingToSayStillSaysSomething() {
        var state = PlaylistBuildState.waiting
        state.message = "   "
        let failed = state.applying(update(status: "failed", message: nil), forPlaylist: id)
        XCTAssertEqual(PlaylistBuildOutcome.resolve(failed), .failed(PlaylistBuildStrings.genericFailure))
    }

    func testWhileSyncingTheOutcomeIsRunning() {
        XCTAssertEqual(PlaylistBuildOutcome.resolve(.waiting), .running)
    }

    // MARK: - The waiting state

    func testTheInitialStateIsReactsAndSaysSoOnScreen() {
        XCTAssertEqual(PlaylistBuildState.waiting.progress, 0)
        XCTAssertEqual(PlaylistBuildState.waiting.message, PlaylistBuildStrings.waiting)
        XCTAssertFalse(PlaylistBuildState.waiting.isConnected, "so the connecting line shows")
        XCTAssertNil(PlaylistBuildState.waiting.connectionError)
    }

    // MARK: - The trial quirk

    /// Kept because React does it: `is_trial` is a `String` tested for truthiness, so every non-empty
    /// value — `"0"` included — prints **Yes**.
    func testTheTrialFlagIsTruthyForAnyNonEmptyString() {
        XCTAssertTrue(PlaylistTrial.isOn("1"))
        XCTAssertTrue(PlaylistTrial.isOn("0"), "React prints Yes for \"0\" — this is not an oversight")
        XCTAssertTrue(PlaylistTrial.isOn("false"))
        XCTAssertFalse(PlaylistTrial.isOn(""))
        XCTAssertFalse(PlaylistTrial.isOn(nil))
    }

    // MARK: - The create request

    func testABlankTitleIsOmittedRatherThanSentEmpty() throws {
        let blank = CreatePlaylistRequest(url: "http://h", username: "u", password: "p", title: "   ")
        XCTAssertNil(blank.title)

        let json = try XCTUnwrap(String(data: try JSONEncoder().encode(blank), encoding: .utf8))
        XCTAssertFalse(json.contains("title"))

        let named = CreatePlaylistRequest(url: "http://h", username: "u", password: "p", title: " Home ")
        XCTAssertEqual(named.title, "Home", "and it is trimmed")
    }
}
