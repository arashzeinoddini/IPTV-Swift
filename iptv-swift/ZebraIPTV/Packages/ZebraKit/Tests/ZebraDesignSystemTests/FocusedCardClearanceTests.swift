import XCTest
@testable import ZebraDesignSystem

/// A focused card must not touch the rail, and must not touch its neighbour.
///
/// Both are the same fact about the same geometry: a card grows about its own centre
/// (`PosterCardLayout`), so it reaches `focusOverhang` past its footprint on each side, and whatever sits
/// there — the sidebar on the left, the next card in the lane — is what it lands on. The owner reported
/// each separately and both come back to that one number.
final class FocusedCardClearanceTests: XCTestCase {

    /// Every shape a feed lane can hold. `topTen` is excluded on purpose: it is the one shape whose growth
    /// is *meant* to reach its neighbour, and `testTopTenStillReachesItsNeighboursBand` covers it.
    private let laneShapes: [PosterShape] = [.portrait, .landscape, .genre, .person]

    // MARK: - Clear of the rail

    /// **The reported bug.** *"When focus lands on the first item it grows, and that makes it go under the
    /// sidebar and get cut. I want it over, not under."*
    ///
    /// The eventual answer was not to lift it over but to keep it out: 8 pt of daylight between the rail's
    /// painted edge and the widest-growing card.
    func testNoFocusedFirstCardReachesTheRail() {
        for shape in laneShapes {
            let edge = ZebraLayout.homeFocusedCardLeadingEdge1080p(focusOverhang: shape.focusOverhang)

            XCTAssertGreaterThanOrEqual(
                edge - ZebraLayout.sidebarRailPaintedWidth,
                ZebraLayout.focusedCardRailClearance,
                "\(shape) clears the rail by at least the gap the owner asked for"
            )
        }
    }

    /// The inset is sized on the **worst** shape, which is the one whose growth has already swallowed the
    /// lane's own padding — a genre or live tile. It gets exactly the 8, and nothing gets less.
    func testTheWidestGrowingShapeIsTheOneTheInsetIsSizedOn() {
        let genre = ZebraLayout.homeFocusedCardLeadingEdge1080p(focusOverhang: PosterShape.genre.focusOverhang)

        XCTAssertEqual(
            genre,
            ZebraLayout.sidebarRailPaintedWidth + ZebraLayout.focusedCardRailClearance,
            accuracy: 0.001
        )

        for shape in laneShapes {
            XCTAssertGreaterThanOrEqual(
                ZebraLayout.homeFocusedCardLeadingEdge1080p(focusOverhang: shape.focusOverhang),
                genre,
                "\(shape) cannot sit further left than the shape the inset was sized on"
            )
        }
    }

    /// **Every one of these used to be negative** — under the rail by 8, 10 and 26 points. Kept as the
    /// record of what the inset is worth, and as the thing that fails loudly if it goes back to 0.
    func testTheRowsAreNoLongerFlushAgainstTheRail() {
        XCTAssertGreaterThan(ZebraLayout.homeRowsLeadingInset, 0)
    }

    // MARK: - Clear of the neighbour

    /// **The second report.** *"For the genres, give them a bit more room between each other so the
    /// focused item doesn't stick to the one next to it."*
    ///
    /// A genre tile grows 48 pt each way into a 40 pt gutter, so it did not merely touch its neighbour —
    /// it overlapped it by 8.
    func testAFocusedCardLeavesAGapToItsNeighbour() {
        for shape in laneShapes {
            let gutter = ZebraLayout.laneItemSpacing(focusOverhang: shape.focusOverhang)

            XCTAssertGreaterThanOrEqual(
                gutter - shape.focusOverhang,
                ZebraLayout.focusedCardNeighbourGap,
                "\(shape) keeps a gap while focused"
            )
        }
    }

    /// The shapes that already fitted are untouched — this widens the gutter, it does not reset it.
    func testAPosterRowsGutterIsUnchanged() {
        XCTAssertEqual(
            ZebraLayout.laneItemSpacing(focusOverhang: PosterShape.portrait.focusOverhang),
            ZebraLayout.feedRowItemSpacing
        )
        XCTAssertEqual(
            ZebraLayout.laneItemSpacing(focusOverhang: PosterShape.person.focusOverhang),
            ZebraLayout.feedRowItemSpacing
        )
    }

    /// Only the wide tiles move, and by exactly the overlap they had.
    func testAGenreRowsGutterWidensByTheOverlap() {
        XCTAssertEqual(
            ZebraLayout.laneItemSpacing(focusOverhang: PosterShape.genre.focusOverhang),
            PosterShape.genre.focusOverhang + ZebraLayout.focusedCardNeighbourGap,
            accuracy: 0.001
        )
    }

    /// Top-10 needs no widening either, and it matters more here than anywhere: a wider gutter is a wider
    /// gap for the focused poster's overhang to *not* cross, and the guarantee that has always held is
    /// that it stops inside the gutter without touching the next item's numeral band.
    func testTopTenStillStopsInsideItsGutter() {
        XCTAssertEqual(
            ZebraLayout.laneItemSpacing(focusOverhang: PosterShape.topTen.focusOverhang),
            ZebraLayout.feedRowItemSpacing
        )
        XCTAssertLessThanOrEqual(TopTenBadge.trailingOverhang, ZebraLayout.feedRowItemSpacing)
    }

    // MARK: - The lane agrees with itself

    /// The row draws its gutter from the focus stop, not from `PosterRowMetrics`, so the spacing the cards
    /// are laid out with and the spacing every origin is computed from are one value.
    func testTheFocusStopCarriesTheShapesOwnGutter() {
        for shape in laneShapes {
            XCTAssertEqual(
                PosterRowFocusStop(shape: shape).itemSpacing,
                ZebraLayout.laneItemSpacing(focusOverhang: shape.focusOverhang),
                accuracy: 0.001,
                "\(shape)"
            )
        }
    }

    /// The hero panel is the other layer of Home's `ZStack` and does not inherit the rows' inset, so its
    /// own has to carry it — or the header card stops sharing a left edge with the row titles.
    func testTheHeroPanelKeepsTheRowTitlesLeftEdge() {
        XCTAssertEqual(
            ZebraLayout.tvSafeAreaHorizontalInset + ZebraLayout.heroPanelLeadingInset,
            ZebraLayout.tvSafeAreaHorizontalInset
                + ZebraLayout.homeRowsLeadingInset
                + ZebraLayout.feedRowHorizontalPadding
        )
    }
}
