import XCTest
@testable import ZebraCore

final class ResumeTimeTests: XCTestCase {

    private func progress(current: Double?, season: Int? = nil, episode: Int? = nil) -> WatchProgress {
        WatchProgress(current: current, duration: 3_000, season: season, episode: episode)
    }

    func testFromBeginningBeatsEverything() {
        XCTAssertEqual(
            ResumeTime.resolve(
                kind: .movie, fromBeginning: true, localPosition: 900, watchProgress: progress(current: 600)
            ),
            0
        )
    }

    func testTheLocalBufferBeatsTheApiValue() {
        XCTAssertEqual(
            ResumeTime.resolve(kind: .movie, localPosition: 900, watchProgress: progress(current: 600)),
            900
        )
    }

    func testAZeroLocalBufferIsNotAPosition() {
        XCTAssertEqual(
            ResumeTime.resolve(kind: .movie, localPosition: 0, watchProgress: progress(current: 600)),
            600
        )
    }

    /// A movie's position is title-scoped on purpose, so switching version keeps it.
    func testMovieResumesWithoutAnySeasonOrEpisodeMatching() {
        XCTAssertEqual(ResumeTime.resolve(kind: .movie, watchProgress: progress(current: 600)), 600)
    }

    func testSeriesResumesOnlyWhenSeasonAndEpisodeBothMatch() {
        let record = progress(current: 600, season: 2, episode: 4)
        XCTAssertEqual(
            ResumeTime.resolve(kind: .series, season: 2, episode: 4, watchProgress: record), 600
        )
        XCTAssertNil(ResumeTime.resolve(kind: .series, season: 2, episode: 5, watchProgress: record))
        XCTAssertNil(ResumeTime.resolve(kind: .series, season: 3, episode: 4, watchProgress: record))
        XCTAssertNil(ResumeTime.resolve(kind: .series, watchProgress: record))
    }

    /// A record with no episode cannot say which episode it belongs to; guessing would resume the wrong
    /// one.
    func testSeriesProgressWithoutAnEpisodeNeverMatches() {
        XCTAssertNil(
            ResumeTime.resolve(
                kind: .series, season: 2, episode: 4, watchProgress: progress(current: 600, season: 2)
            )
        )
    }

    func testNoProgressYieldsNil() {
        XCTAssertNil(ResumeTime.resolve(kind: .movie, watchProgress: nil))
        XCTAssertNil(ResumeTime.resolve(kind: .movie, watchProgress: progress(current: 0)))
        XCTAssertNil(ResumeTime.resolve(kind: .movie, watchProgress: progress(current: nil)))
    }
}
