import XCTest
import ZebraDesignSystem
@testable import FeatureDetails

/// The owner's rule for the left column's tail: *"focus must lock one item from the end of the visible
/// area, so that when the list continues there is always something visible past the focused row."*
/// `PosterRowFocusStop`'s horizontal rule, turned on its side.
final class ColumnFocusStopTests: XCTestCase {

    /// Round numbers, so the assertions read as arithmetic rather than as measurements.
    private let stop = ColumnFocusStop(itemHeight: 60, itemSpacing: 10, topFade: 60, bottomFade: 60)
    /// Five slots of 70 fit in 350; the viewport shows four and a half.
    private let viewport: CGFloat = 300

    // MARK: - The reserves come from the gradients

    /// A `[clear, black]` fade is opaque for its second half, so only half of it is a band a focused row
    /// must stay out of — the same derivation as `PosterRowFocusStop.fadeFalloff(of:)`.
    func testTheReservesAreTheGutterPlusHalfTheGradient() {
        XCTAssertEqual(ColumnFocusStop.fadeFalloff(of: 60), 30)
        XCTAssertEqual(stop.bottomReserve, 40)
        XCTAssertEqual(stop.topReserve, 40)
    }

    /// The column's real value derives its fades from the row, so a change to the button's height moves
    /// the reserve with it rather than leaving a hand-typed number behind.
    func testTheStandardStopIsDerivedFromTheRowItProtects() {
        XCTAssertEqual(ColumnFocusStop.standard.itemHeight, DetailsActionColumn.rowHeight)
        XCTAssertEqual(ColumnFocusStop.standard.topFade, DetailsActionColumn.rowHeight)
        XCTAssertEqual(
            ColumnFocusStop.standard.bottomReserve,
            DetailsActionColumn.rowSpacing + DetailsActionColumn.rowHeight / 2
        )
    }

    // MARK: - The rule

    /// **The lock, as arithmetic.** A row is centred: its own centre goes on the viewport's.
    /// Row 3 spans 210…270, centre 240, so the tail moves 240 − 150 = 90; row 4's centre is 310, so 160.
    func testTheFocusedRowIsCentredInTheViewport() {
        XCTAssertEqual(stop.advance(from: 0, focusedIndex: 3, itemCount: 8, viewportHeight: viewport), 90)
        XCTAssertEqual(stop.advance(from: 0, focusedIndex: 4, itemCount: 8, viewportHeight: viewport), 160)

        for index in 3...4 {
            let advance = stop.advance(
                from: 0, focusedIndex: index, itemCount: 8, viewportHeight: viewport
            )
            let centre = stop.itemMinY(index, advance: advance) + stop.itemHeight / 2
            XCTAssertEqual(centre, viewport / 2, accuracy: 0.001, "row \(index)")
        }
    }

    /// The two ends are where centring gives way: the list may not be pulled off its own start or end, so
    /// the early rows sit where they are and the late ones ride the tail's last position.
    func testTheEndsClampInsteadOfCentring() {
        for index in 0...1 {
            XCTAssertEqual(
                stop.advance(from: 0, focusedIndex: index, itemCount: 8, viewportHeight: viewport),
                0,
                "row \(index) cannot be centred without pulling the list above its start"
            )
        }

        let end = stop.maxAdvance(itemCount: 8, viewportHeight: viewport)
        for index in 6...7 {
            XCTAssertEqual(
                stop.advance(from: 0, focusedIndex: index, itemCount: 8, viewportHeight: viewport),
                end,
                "row \(index) cannot be centred without pulling the list past its end"
            )
        }
    }

    /// **Where it does not matter what the viewport misjudges.** The rule the centring replaced asked
    /// whether a particular band at the bottom edge was visible, and a viewport measured too tall made
    /// every such question answer "yes, there is room" — so the tail never moved at all. This one asks
    /// only how tall the viewport is: get that wrong and the resting place is off by half the error, which
    /// is a different and much smaller kind of wrong.
    func testAMismeasuredViewportStillMovesTheTail() {
        for overstated in [viewport, viewport * 1.5, viewport * 2] {
            XCTAssertGreaterThan(
                stop.advance(from: 0, focusedIndex: 6, itemCount: 12, viewportHeight: overstated),
                0,
                "viewport \(overstated)"
            )
        }
    }

    /// Centring is a position, not a direction: arriving at a row from below rests it where arriving from
    /// above does. The hysteresis of the old minimal move is what pays for that.
    func testTheRestingPlaceDoesNotDependOnWhereTheTailWas() {
        let end = stop.maxAdvance(itemCount: 8, viewportHeight: viewport)
        for start: CGFloat in [0, 90, end] {
            XCTAssertEqual(
                stop.advance(from: start, focusedIndex: 4, itemCount: 8, viewportHeight: viewport),
                160,
                "from \(start)"
            )
        }
    }

    /// A centred row is clear of both gradients — the reserves are not what places it any more, but they
    /// are still what a dimmed focused row would violate.
    func testACentredRowIsClearOfEveryGradientThatIsDrawn() {
        for index in 0..<8 {
            let advance = stop.advance(
                from: 0, focusedIndex: index, itemCount: 8, viewportHeight: viewport
            )
            XCTAssertTrue(
                stop.isClearOfFades(index, advance: advance, itemCount: 8, viewportHeight: viewport),
                "row \(index) must not come to rest inside a gradient that is drawn"
            )
        }
    }

    /// Focus leaving the tail — onto Play, or out to the sidebar — leaves it exactly where it was. A list
    /// does not rewind when you look away from it.
    func testTheTailDoesNotRewindWhenFocusLeavesIt() {
        XCTAssertEqual(
            stop.advance(from: 130, focusedIndex: nil, itemCount: 8, viewportHeight: viewport),
            130
        )
    }

    // MARK: - Which gradients are drawn

    /// A fade belongs on an edge where content is actually cut off, and nowhere else — `PosterRowFade`'s
    /// rule. At rest the first row must not be dimmed for nothing.
    func testTheTopFadeIsOffUntilTheTailHasActuallyMoved() {
        XCTAssertEqual(
            stop.fade(advance: 0, itemCount: 8, viewportHeight: viewport),
            ColumnFade(top: false, bottom: true)
        )
        XCTAssertEqual(
            stop.fade(advance: 80, itemCount: 8, viewportHeight: viewport),
            ColumnFade(top: true, bottom: true)
        )
    }

    /// …and the bottom one goes off at the end, so the last row is not dimmed either.
    func testTheBottomFadeIsOffAtTheEnd() {
        let end = stop.maxAdvance(itemCount: 8, viewportHeight: viewport)
        XCTAssertEqual(
            stop.fade(advance: end, itemCount: 8, viewportHeight: viewport),
            ColumnFade(top: true, bottom: false)
        )
    }

    /// A list that never scrolls is never faded at either end.
    func testAListThatFitsIsNeverFaded() {
        XCTAssertEqual(
            stop.fade(advance: 0, itemCount: 3, viewportHeight: viewport),
            ColumnFade(top: false, bottom: false)
        )
    }

    /// A list that fits needs no travel, whichever row is focused.
    func testAShortListNeverScrolls() {
        XCTAssertEqual(stop.maxAdvance(itemCount: 3, viewportHeight: viewport), 0)
        XCTAssertEqual(stop.advance(from: 0, focusedIndex: 2, itemCount: 3, viewportHeight: viewport), 0)
    }

    /// Before the tail has been measured there is nothing to decide.
    func testAnUnmeasuredViewportLeavesTheTailAlone() {
        XCTAssertEqual(stop.advance(from: 0, focusedIndex: 5, itemCount: 8, viewportHeight: 0), 0)
    }

    /// An index past the end is clamped rather than sending the tail off into space — the tab list
    /// changes shape underneath focus when the seasons land.
    func testAnOutOfRangeIndexIsClamped() {
        XCTAssertEqual(
            stop.advance(from: 0, focusedIndex: 99, itemCount: 8, viewportHeight: viewport),
            stop.advance(from: 0, focusedIndex: 7, itemCount: 8, viewportHeight: viewport)
        )
    }
}

/// The tail's mask, and the one thing it must **not** bound.
///
/// A `.mask` bounds the view on every side, not only where it draws a gradient — its frame is the masked
/// view's frame. The tail's rows are full width, and a focused one is `ZebraFocus.scaleButton` wider than
/// that and casts `ZebraShadow.focusedControl` beyond even that, so the mask cut both off: the focused row
/// came out with a squared-off left edge while the same button in the pinned head, which nothing masks,
/// grew properly. The owner, comparing screenshots of the two halves: *"the container that does the
/// scrolling is cutting the buttons — on the left and right."*
///
/// `focusRelief` is what the mask is widened by, per side. These assertions are about its *composition*,
/// so that a retune of either token keeps the relief honest instead of leaving a row clipped again.
final class DetailsActionColumnFocusReliefTests: XCTestCase {

    /// A representative row: the left column at 1080p is a little over 700 pt wide.
    private let rowWidth: CGFloat = 760

    @MainActor
    func testTheReliefCoversTheGrowthAndTheShadowThatReachesPastIt() {
        let relief = DetailsActionColumn.focusRelief(rowWidth: rowWidth)

        // The growth is centred, so a row that is 5 % wider reaches half of that on each side.
        let growthPerSide = rowWidth * (ZebraFocus.scaleButton - 1) / 2
        XCTAssertGreaterThan(
            relief,
            growthPerSide,
            "clearing the grown edge is not enough — the shadow is drawn outside it"
        )
        XCTAssertEqual(relief, growthPerSide + ZebraShadow.focusedControl.radius, accuracy: 0.001)
    }

    /// It scales with the column, because the growth does: a wider row overhangs by more.
    @MainActor
    func testAWiderRowNeedsMoreRelief() {
        XCTAssertGreaterThan(
            DetailsActionColumn.focusRelief(rowWidth: rowWidth * 2),
            DetailsActionColumn.focusRelief(rowWidth: rowWidth)
        )
    }

    /// And a row of no width still clears the shadow — the term that is not a fraction of anything.
    @MainActor
    func testTheShadowIsClearedEvenAtZeroWidth() {
        XCTAssertEqual(
            DetailsActionColumn.focusRelief(rowWidth: 0),
            ZebraShadow.focusedControl.radius,
            accuracy: 0.001
        )
    }
}

/// The lock, at the column's **own** numbers and against the viewport it is really given.
///
/// `ColumnFocusStopTests` above proves the rule on round numbers; these use `ColumnFocusStop.standard`,
/// so a retune of the row height or the fades has to keep them true.
///
/// The history is worth keeping, because it is why the rule is what it is. The tail used to lock focus one
/// row from the end, and twice the arithmetic was right while the input was not: the left column was sized
/// to its own ideal rather than to the row it sits in, so the viewport measured taller than the screen had
/// room for; and the column ran to the display's physical bottom, so the gradient that says *the list goes
/// on* was drawn off screen. Both were fixed and it still did not work — the owner: *"it doesn't work at
/// all. Forget it, lock it in the middle."*
final class DetailsTailLockTests: XCTestCase {
    private let stop = ColumnFocusStop.standard
    /// Eight rows — Available Versions, four seasons, Trailers, Cast & Crew, More Like This.
    private let itemCount = 8
    /// About what is left under the pinned buttons on a 1080 p screen: four slots and a little.
    private let viewport: CGFloat = 300

    @MainActor
    func testAFocusedRowRestsInTheMiddleWhereverTheListAllowsIt() {
        let end = stop.maxAdvance(itemCount: itemCount, viewportHeight: viewport)

        for index in 0..<itemCount {
            let advance = stop.advance(
                from: 0, focusedIndex: index, itemCount: itemCount, viewportHeight: viewport
            )
            let centre = stop.itemMinY(index, advance: advance) + stop.itemHeight / 2

            // Clamped at either end, the row cannot be centred — the list is against its own edge.
            if advance > 0, advance < end {
                XCTAssertEqual(centre, viewport / 2, accuracy: 0.001, "row \(index)")
            } else {
                XCTAssertTrue(advance == 0 || advance == end, "row \(index) rests at one of the ends")
            }
        }
    }

    /// Whatever is focused, it is never dimmed by a gradient that is drawn — the one promise the reserves
    /// still make now that they no longer place the row.
    @MainActor
    func testNoFocusedRowComesToRestInsideADrawnGradient() {
        for index in 0..<itemCount {
            let advance = stop.advance(
                from: 0, focusedIndex: index, itemCount: itemCount, viewportHeight: viewport
            )
            XCTAssertTrue(
                stop.isClearOfFades(index, advance: advance, itemCount: itemCount, viewportHeight: viewport),
                "row \(index)"
            )
        }
    }

    /// And the middle of the column is where the list is visibly a list: rows above *and* below the
    /// focused one are on screen, which is what the centring buys over resting against an edge.
    @MainActor
    func testTheRowsOnEitherSideOfACentredRowAreOnScreen() {
        let index = 4
        let advance = stop.advance(
            from: 0, focusedIndex: index, itemCount: itemCount, viewportHeight: viewport
        )

        XCTAssertGreaterThan(advance, 0, "a row this far down cannot be reached without the tail moving")
        XCTAssertGreaterThan(
            stop.itemMinY(index - 1, advance: advance) + stop.itemHeight, 0, "the row above has not left"
        )
        XCTAssertLessThan(stop.itemMinY(index + 1, advance: advance), viewport, "the row below has started")
    }
}
