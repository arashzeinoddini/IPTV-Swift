import XCTest
@testable import FeatureAccount

/// The guide's chapter model, pinned.
///
/// Worth its own file because **every visible state on that screen is a function of one number** — the
/// clock. The bullet each row draws, the copy under the divider, and whether Previous/Next are pressable
/// all come out of `HelpChapterIndex.resolve`, so a mistake in four lines of arithmetic is a mistake in
/// the whole screen.
final class HelpGuideTests: XCTestCase {

    private let chapters = HelpFeaturesGuide.fallback.chapters

    // MARK: - The index

    func testTheClockPicksTheLastChapterThatHasStarted() {
        // React's rule, verbatim: "the last chapter with startTime <= t" (`guide-playback.ts:5-15`).
        XCTAssertEqual(HelpChapterIndex.resolve(chapters, at: 0), 0)
        XCTAssertEqual(HelpChapterIndex.resolve(chapters, at: 14.9), 0)
        XCTAssertEqual(HelpChapterIndex.resolve(chapters, at: 15), 1, "a boundary belongs to the chapter it opens")
        XCTAssertEqual(HelpChapterIndex.resolve(chapters, at: 44), 2)
        XCTAssertEqual(HelpChapterIndex.resolve(chapters, at: 75), 5)
    }

    func testPastTheLastChapterTheLadderStays() {
        XCTAssertEqual(HelpChapterIndex.resolve(chapters, at: 6_000), chapters.count - 1)
    }

    func testAnEmptyGuideResolvesToZeroRatherThanCrashing() {
        XCTAssertEqual(HelpChapterIndex.resolve([], at: 42), 0)
    }

    /// The scan stops at the first chapter past the instant, so it is only correct on a sorted list —
    /// which is what `normalized` is for.
    func testTheGuideIsSortedOnLoad() {
        let scrambled = HelpFeaturesGuide(
            videoUrl: "x",
            chapters: [
                HelpGuideChapter(title: "third", startTime: 30, description: ""),
                HelpGuideChapter(title: "first", startTime: 0, description: ""),
                HelpGuideChapter(title: "second", startTime: 15, description: "")
            ]
        )
        XCTAssertEqual(scrambled.normalized.chapters.map(\.title), ["first", "second", "third"])
    }

    // MARK: - The two states

    @MainActor
    func testBeforeStartEveryChapterReadsAsAheadAndNeitherButtonWorks() async {
        let model = HelpFeaturesViewModel()
        await model.load()

        XCTAssertFalse(model.hasStarted)
        for index in model.chapters.indices {
            XCTAssertEqual(model.state(of: index), .ahead, "row \(index) before the guide runs")
        }
        XCTAssertFalse(model.canGoPrevious)
        XCTAssertFalse(model.canGoNext, "there is nothing to advance until Start Guide is pressed")
    }

    @MainActor
    func testStartOpensOnTheFirstChapter() async {
        let model = HelpFeaturesViewModel()
        await model.load()
        model.start()

        XCTAssertTrue(model.hasStarted)
        XCTAssertEqual(model.playbackIndex, 0)
        XCTAssertEqual(model.state(of: 0), .current)
        XCTAssertEqual(model.state(of: 1), .ahead)
        XCTAssertFalse(model.canGoPrevious, "React disables Previous on the first chapter")
        XCTAssertTrue(model.canGoNext)
    }

    @MainActor
    func testTheLadderShowsProgressOnceTheClockHasPassedAChapter() async {
        let model = HelpFeaturesViewModel()
        await model.load()
        model.start()
        model.report(time: 31)

        XCTAssertEqual(model.playbackIndex, 2)
        XCTAssertEqual(model.state(of: 0), .passed)
        XCTAssertEqual(model.state(of: 1), .passed)
        XCTAssertEqual(model.state(of: 2), .current)
        XCTAssertEqual(model.state(of: 3), .ahead)
        XCTAssertEqual(model.currentChapter?.title, "Audio & Subtitles")
    }

    @MainActor
    func testSeekingMovesTheLadderBeforeThePlayerReportsAnything() async {
        let model = HelpFeaturesViewModel()
        await model.load()
        model.start()

        let before = model.seekRequest
        model.seek(to: 4)

        XCTAssertEqual(model.currentTime, 60, "React mirrors the time into state so the ladder updates now")
        XCTAssertEqual(model.playbackIndex, 4)
        XCTAssertGreaterThan(model.seekRequest, before, "the view needs to be told to move the player")
    }

    @MainActor
    func testPreviousAndNextAreClampedToTheEnds() async {
        let model = HelpFeaturesViewModel()
        await model.load()
        model.start()

        model.goPrevious()
        XCTAssertEqual(model.playbackIndex, 0, "already at the start")

        for _ in 0..<10 { model.goNext() }
        XCTAssertEqual(model.playbackIndex, model.chapters.count - 1)
        XCTAssertFalse(model.canGoNext)
        XCTAssertTrue(model.canGoPrevious)
    }

    @MainActor
    func testASeekOutsideTheListIsIgnored() async {
        let model = HelpFeaturesViewModel()
        await model.load()
        model.start()
        model.report(time: 15)

        model.seek(to: 99)
        XCTAssertEqual(model.playbackIndex, 1, "an out-of-range index must not move the ladder")
    }

    // MARK: - Reported values

    @MainActor
    func testTheClockRejectsWhatAPlayerReportsBeforeItKnowsAnything() async {
        let model = HelpFeaturesViewModel()
        await model.load()

        // `AVPlayerItem.duration` is `indefinite` until the asset loads, and `.seconds` on that is NaN.
        model.report(duration: .nan)
        model.report(time: .nan)
        XCTAssertEqual(model.duration, 0, "React hides its clock until the length is positive")
        XCTAssertEqual(model.currentTime, 0)

        model.report(duration: 0)
        XCTAssertEqual(model.duration, 0)
    }

    func testTheClockReadsAsMinutesUntilAnHour() {
        XCTAssertEqual(HelpGuideClock.text(0), "0:00")
        XCTAssertEqual(HelpGuideClock.text(9), "0:09")
        XCTAssertEqual(HelpGuideClock.text(75), "1:15")
        XCTAssertEqual(HelpGuideClock.text(3_600), "1:00:00")
        XCTAssertEqual(HelpGuideClock.text(3_725), "1:02:05")
        XCTAssertEqual(HelpGuideClock.text(.nan), "0:00")
        XCTAssertEqual(HelpGuideClock.text(-5), "0:00")
    }
}
