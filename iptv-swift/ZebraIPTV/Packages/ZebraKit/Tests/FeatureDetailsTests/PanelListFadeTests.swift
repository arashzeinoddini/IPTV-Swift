import XCTest
import SwiftUI
import ZebraDesignSystem
@testable import FeatureDetails

/// **A fade belongs on an edge where content is actually cut off, and nowhere else.**
///
/// Stated for the feed rows (`PosterRowFade`), for the left column's tail (`ColumnFade`), by React's
/// four-state list mask (`index.css:266-311`) — and, until now, not by the right-hand panels, which faded
/// both ends unconditionally under a 200 pt gradient. The first episode was therefore permanently half
/// dissolved. The owner, beside the Figma board: *"first make that fade thinner, pull it up."*
final class PanelListFadeTests: XCTestCase {

    /// The state the owner was looking at: nothing above the first row, so nothing to dissolve.
    func testAListAtItsStartHasNoTopFade() {
        let fade = PanelListFade(focusedIndex: 0, count: 10)
        XCTAssertFalse(fade.top)
        XCTAssertTrue(fade.bottom, "…and the rest of the list is still cut off below")
    }

    /// Focus away from the panel reads as the start, because that is where the list rests.
    func testNoFocusReadsAsTheStart() {
        XCTAssertFalse(PanelListFade(focusedIndex: nil, count: 10).top)
    }

    func testAListAtItsEndHasNoBottomFade() {
        let fade = PanelListFade(focusedIndex: 9, count: 10)
        XCTAssertTrue(fade.top)
        XCTAssertFalse(fade.bottom)
    }

    func testTheMiddleFadesBothWays() {
        let fade = PanelListFade(focusedIndex: 4, count: 10)
        XCTAssertTrue(fade.top)
        XCTAssertTrue(fade.bottom)
    }

    /// A list short enough to need no scrolling is not dimmed at either end — React's
    /// `.masked-overflow.at-top.at-bottom`, which is a plain `linear-gradient(black, black)`.
    func testAOneRowListIsNotFadedAtAll() {
        let fade = PanelListFade(focusedIndex: 0, count: 1)
        XCTAssertFalse(fade.top)
        XCTAssertFalse(fade.bottom)
    }

    /// The thickness itself: React's `--mask-height`, not the shipped list's 200.
    func testTheDefaultFadeIsReactsMaskHeight() {
        XCTAssertEqual(FadingScrollList<EmptyView>.defaultFadeHeight, 48)
    }
}
