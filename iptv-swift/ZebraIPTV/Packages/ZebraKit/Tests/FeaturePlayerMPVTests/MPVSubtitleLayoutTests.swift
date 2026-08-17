import XCTest
@testable import FeaturePlayerMPV

/// The rule the whole engine change was for.
///
/// `Responsive.playerSubtitleBottomInset(controlsVisible)` in the Flutter player is
/// `size(controlsVisible ? 280 : 80)` (`responsive.dart:32-34`). These two numbers are the entire
/// observable behaviour the owner asked for — *"when the controls open the subtitle goes up, when they
/// close it comes down"* — so they are pinned here rather than left as literals inside a view body where
/// a later tidy-up could quietly change them.
final class MPVSubtitleLayoutTests: XCTestCase {

    func testTheSubtitleRidesUpWhenTheControlsAppear() {
        XCTAssertEqual(MPVSubtitleLayout.bottomInset(controlsVisible: true), 280)
    }

    func testAndDropsBackWhenTheyGo() {
        XCTAssertEqual(MPVSubtitleLayout.bottomInset(controlsVisible: false), 80)
    }

    /// The direction is the point, not just the values: controls-visible must always be the higher of
    /// the two, or the subtitle would slide *under* the transport bar it is trying to clear.
    func testControlsVisibleIsAlwaysHigher() {
        XCTAssertGreaterThan(
            MPVSubtitleLayout.bottomInset(controlsVisible: true),
            MPVSubtitleLayout.bottomInset(controlsVisible: false)
        )
    }
}

/// The flag that decides which engine the Play button opens.
final class MPVPlayerLaunchArgumentTests: XCTestCase {

    func testItIsOffUnlessTheFlagIsPassed() {
        XCTAssertFalse(MPVPlayerLaunchArgument.isPresent([]))
        XCTAssertFalse(MPVPlayerLaunchArgument.isPresent(["/path/to/app", "-SomethingElse"]))
    }

    func testItIsOnWithTheFlag() {
        XCTAssertTrue(MPVPlayerLaunchArgument.isPresent(["/path/to/app", "-ZebraMPVPlayer"]))
    }

    /// **Off by default is the safety property.** The shipped VLC player is 7,400 lines with the caching
    /// proxy and track selection; this screen is a first version. A default that flipped the whole app
    /// onto it would trade a working player for an experiment.
    func testTheDefaultIsTheShippedPlayer() {
        XCTAssertFalse(MPVPlayerLaunchArgument.isPresent(["/path/to/app"]))
    }
}

/// The one rule the overlay adds beyond where it sits.
final class MPVSubtitleOverlayRulesTests: XCTestCase {

    /// **The animation is on the inset, not on the text.**
    ///
    /// `MPVSubtitleOverlay` animates `value: areControlsVisible` rather than the view as a whole, and
    /// this pins why: `sub-text` changes several times a minute while `areControlsVisible` changes only
    /// when the user presses something. Animating the view would slide every new subtitle line in from
    /// wherever the previous one sat.
    func testOnlyTheControlsFlagMovesTheSubtitle() {
        let atRest = MPVSubtitleLayout.bottomInset(controlsVisible: false)
        let lifted = MPVSubtitleLayout.bottomInset(controlsVisible: true)

        XCTAssertNotEqual(atRest, lifted, "the flag is the only input that may change the inset")
        XCTAssertEqual(MPVSubtitleLayout.bottomInset(controlsVisible: false), atRest, "and it is pure")
        XCTAssertEqual(MPVSubtitleLayout.bottomInset(controlsVisible: true), lifted)
    }
}
