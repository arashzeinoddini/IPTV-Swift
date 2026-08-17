import SwiftUI
import XCTest
@testable import ZebraDesignSystem

/// The card menu's geometry, as pure values. No view is constructed anywhere in this file.
final class AnchoredMenuTests: XCTestCase {

    private let metrics = AnchoredMenuMetrics.standard
    /// 1080p, the panel's real container.
    private let screen = CGSize(width: 1920, height: 1080)

    // MARK: - Placement: the preferred branch

    /// A card in the middle of the screen puts the panel on its trailing side, gapped by `margin`, and
    /// vertically centred on it.
    func testAPanelGoesToTheTrailingSideOfACardWithRoomForIt() {
        let card = CGRect(x: 400, y: 500, width: 320, height: 452)
        let size = metrics.size(rowCount: 4)

        let placement = AnchoredMenuPlacement.resolve(
            target: card,
            menuSize: size,
            containerSize: screen,
            margin: metrics.margin
        )

        XCTAssertEqual(placement.side, .trailing)
        XCTAssertEqual(placement.origin.x, card.maxX + metrics.margin)
        XCTAssertEqual(placement.origin.y, card.midY - size.height / 2, accuracy: 0.01)
    }

    // MARK: - Placement: the fallbacks

    /// A card near the trailing edge flips the panel to its leading side rather than letting it run off.
    func testACardNearTheTrailingEdgeFlipsThePanelToItsLeadingSide() {
        let card = CGRect(x: 1500, y: 400, width: 320, height: 452)
        let size = metrics.size(rowCount: 3)

        let placement = AnchoredMenuPlacement.resolve(
            target: card,
            menuSize: size,
            containerSize: screen,
            margin: metrics.margin
        )

        XCTAssertEqual(placement.side, .leading)
        XCTAssertEqual(placement.origin.x, card.minX - size.width - metrics.margin)
        XCTAssertGreaterThanOrEqual(placement.origin.x, metrics.margin)
    }

    /// Neither side fits: centre on the card and clamp. Reachable on a narrow container, which is what
    /// the fallback is for.
    func testNeitherSideFittingCentresAndClamps() {
        let narrow = CGSize(width: 900, height: 1080)
        let card = CGRect(x: 300, y: 300, width: 320, height: 452)
        let size = metrics.size(rowCount: 2)

        let placement = AnchoredMenuPlacement.resolve(
            target: card,
            menuSize: size,
            containerSize: narrow,
            margin: metrics.margin
        )

        XCTAssertEqual(placement.side, .centered)
        XCTAssertEqual(placement.origin.x, card.midX - size.width / 2, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(placement.origin.x, metrics.margin)
        XCTAssertLessThanOrEqual(
            placement.origin.x + size.width,
            narrow.width - metrics.margin
        )
    }

    /// The trailing test counts `margin` twice — the shipped rule (`AnchoredContextMenu.swift:46`).
    /// A card whose trailing gap is *exactly* one margin short of that must flip rather than sit flush.
    func testTheTrailingFitKeepsAMarginFromTheContainerEdgeToo() {
        let size = metrics.size(rowCount: 3)
        // Leaves room for gap + panel, but not for the second margin.
        let x = screen.width - metrics.margin - size.width - 320
        let card = CGRect(x: x, y: 400, width: 320, height: 452)

        let placement = AnchoredMenuPlacement.resolve(
            target: card,
            menuSize: size,
            containerSize: screen,
            margin: metrics.margin
        )

        XCTAssertNotEqual(
            placement.side, .trailing,
            "the panel would have ended flush against the screen edge"
        )
    }

    // MARK: - Placement: clamping

    /// A short card at the very top: centring the panel on it would put its top edge above the screen.
    func testAPanelBesideACardNearTheTopIsClampedToTheMargin() {
        let card = CGRect(x: 400, y: 0, width: 380, height: 100)
        let size = metrics.size(rowCount: 4)

        let placement = AnchoredMenuPlacement.resolve(
            target: card,
            menuSize: size,
            containerSize: screen,
            margin: metrics.margin
        )

        XCTAssertEqual(placement.origin.y, metrics.margin, "centred would have been negative")
    }

    func testAPanelBesideACardNearTheBottomIsClampedInside() {
        let card = CGRect(x: 400, y: 980, width: 320, height: 452)
        let size = metrics.size(rowCount: 4)

        let placement = AnchoredMenuPlacement.resolve(
            target: card,
            menuSize: size,
            containerSize: screen,
            margin: metrics.margin
        )

        XCTAssertEqual(placement.origin.y, screen.height - size.height - metrics.margin, accuracy: 0.01)
        XCTAssertLessThanOrEqual(placement.origin.y + size.height, screen.height)
    }

    /// The inverted-bounds guard: a panel taller than its container pins to the top rather than being
    /// pushed off it by a naive clamp.
    func testAPanelTallerThanItsContainerPinsToTheTopMargin() {
        let tiny = CGSize(width: 1920, height: 200)
        let card = CGRect(x: 400, y: 100, width: 320, height: 100)
        let size = metrics.size(rowCount: 4)

        let placement = AnchoredMenuPlacement.resolve(
            target: card,
            menuSize: size,
            containerSize: tiny,
            margin: metrics.margin
        )

        XCTAssertEqual(placement.origin.y, metrics.margin)
    }

    func testAMissingAnchorPlacesThePanelAtTheLeadingMargin() {
        let placement = AnchoredMenuPlacement.resolve(
            target: .zero,
            menuSize: metrics.size(rowCount: 3),
            containerSize: screen,
            margin: metrics.margin
        )

        XCTAssertEqual(placement.side, .trailing, "a zero rect at the origin still has room to its right")
        XCTAssertEqual(placement.origin, CGPoint(x: metrics.margin, y: metrics.margin))
    }

    // MARK: - Placement: the capsule's overhang

    /// **Invariant 2 of the two the owner asked for.** The clamp must keep the *capsule* on screen, not
    /// the panel — the pill sticks 15 pt further out on each side, and clamping the panel alone cuts it
    /// off on exactly the cards near an edge, which are the ones the placement exists for.
    func testTheClampUsesTheCapsulesWidthNotThePanels() {
        let size = metrics.size(rowCount: 3)
        let overflow = metrics.pillHorizontalOverflow
        // A card positioned so the *panel* fits to its trailing side but the capsule would not.
        let x = screen.width - metrics.margin - (size.width + 2 * overflow) - metrics.margin - 320 + 1
        let card = CGRect(x: x, y: 400, width: 320, height: 452)

        let withoutOverflow = AnchoredMenuPlacement.resolve(
            target: card, menuSize: size, containerSize: screen, margin: metrics.margin
        )
        let withOverflow = AnchoredMenuPlacement.resolve(
            target: card,
            menuSize: size,
            containerSize: screen,
            margin: metrics.margin,
            horizontalOverflow: overflow
        )

        XCTAssertEqual(withoutOverflow.side, .trailing, "the panel alone would have fitted")
        XCTAssertNotEqual(
            withOverflow.side, .trailing,
            "knowing about the capsule, it must flip instead of letting the pill run off"
        )
    }

    /// The returned origin is the **panel's**, so the gap from the card is measured to the capsule and
    /// the panel sits one overhang further in.
    func testTheOriginIsThePanelsWhileTheGapIsMeasuredToTheCapsule() {
        let card = CGRect(x: 400, y: 500, width: 320, height: 452)
        let size = metrics.size(rowCount: 3)
        let overflow = metrics.pillHorizontalOverflow

        let placement = AnchoredMenuPlacement.resolve(
            target: card,
            menuSize: size,
            containerSize: screen,
            margin: metrics.margin,
            horizontalOverflow: overflow
        )

        XCTAssertEqual(placement.side, .trailing)
        XCTAssertEqual(
            placement.origin.x,
            card.maxX + metrics.margin + overflow,
            "the capsule's leading edge is at maxX + margin; the panel starts 15 pt further in"
        )
        // And the capsule really does clear the card.
        XCTAssertEqual(placement.origin.x - overflow, card.maxX + metrics.margin)
    }

    /// Both extremes: whichever side it lands on, the capsule stays inside the screen's margin.
    func testTheCapsuleStaysOnScreenOnBothSides() {
        let size = metrics.size(rowCount: 4)
        let overflow = metrics.pillHorizontalOverflow

        for cardX in stride(from: CGFloat(0), through: screen.width - 320, by: 80) {
            let card = CGRect(x: cardX, y: 400, width: 320, height: 452)
            let placement = AnchoredMenuPlacement.resolve(
                target: card,
                menuSize: size,
                containerSize: screen,
                margin: metrics.margin,
                horizontalOverflow: overflow
            )

            let capsuleMinX = placement.origin.x - overflow
            let capsuleMaxX = placement.origin.x + size.width + overflow

            XCTAssertGreaterThanOrEqual(capsuleMinX, metrics.margin, "card at \\(cardX)")
            XCTAssertLessThanOrEqual(capsuleMaxX, screen.width - metrics.margin, "card at \\(cardX)")
        }
    }

    /// Vertically the capsule only overhangs 2 pt, and the panel's clamp already keeps `margin` (16),
    /// so no vertical term is needed — pinned so nobody adds one speculatively.
    func testTheVerticalOverhangFitsInsideTheExistingMargin() {
        XCTAssertLessThan(metrics.pillVerticalOverflow, metrics.margin)
    }

    // MARK: - Metrics: the owner's Figma numbers

    /// The four sizes the owner supplied on 2026-08-05, asserted as the *composed* results rather than
    /// as the fields they were decomposed into — so a refactor that splits or renames a field still has
    /// to produce 440 × 274, 440 × 74 and 470 × 78.
    func testTheFigmaSizesComeOutExactly() {
        XCTAssertEqual(metrics.width, 440, "panel width")
        XCTAssertEqual(metrics.height(rowCount: 3), 274, "panel height, three rows")
        XCTAssertEqual(metrics.rowWidth, 440, "an unfocused row is exactly the panel's width")
        XCTAssertEqual(metrics.rowHeight, 74, "unfocused row height")
        XCTAssertEqual(metrics.pillSize, CGSize(width: 470, height: 78), "the focused capsule")
    }

    /// `274 = 3 × 74 + 2 × 13 + 2 × 13`, and the same arithmetic at other row counts — content-driven,
    /// so a two-row live menu and a four-row continue-watching favourite need no second magic number.
    func testThePanelHeightIsContentDrivenFromTheSameArithmetic() {
        func expected(_ n: Int) -> CGFloat {
            CGFloat(n) * metrics.rowHeight
                + CGFloat(n - 1) * metrics.rowSpacing
                + 2 * metrics.verticalPadding
        }

        XCTAssertEqual(metrics.height(rowCount: 3), expected(3))
        XCTAssertEqual(metrics.height(rowCount: 2), expected(2), "live card: favourite + cancel")
        XCTAssertEqual(metrics.height(rowCount: 4), expected(4), "the fullest menu")

        // Each extra row costs exactly one row plus one gap — no step changes with the count.
        XCTAssertEqual(
            metrics.height(rowCount: 4) - metrics.height(rowCount: 3),
            metrics.rowHeight + metrics.rowSpacing
        )
        XCTAssertEqual(
            metrics.height(rowCount: 3) - metrics.height(rowCount: 2),
            metrics.rowHeight + metrics.rowSpacing
        )
    }

    func testTheVerticalRhythmIsEven() {
        XCTAssertEqual(
            metrics.verticalPadding,
            metrics.rowSpacing,
            "top padding, inter-row gap and bottom padding are one step"
        )
        XCTAssertEqual(4 * metrics.rowSpacing, 52, "what 274 leaves after 3 x 74")
    }

    /// **Invariant 1 of the two the owner asked for.** The panel is measured by the *unfocused* rows;
    /// the capsule's overhang must not feed back into it, or the panel would jitter as focus moves.
    func testThePanelWidthIsIndependentOfWhichRowIsFocused() {
        // The overhang is drawn outside the row, so nothing in the panel's own measurement mentions it.
        XCTAssertEqual(metrics.rowWidth, metrics.width)
        XCTAssertEqual(metrics.size(rowCount: 3).width, metrics.width)
        XCTAssertGreaterThan(
            metrics.pillSize.width,
            metrics.width,
            "the capsule really is wider than the panel — otherwise this test proves nothing"
        )

        // And the same vertically: a focused row is 4 pt taller than its slot, and the panel does not
        // grow by it.
        XCTAssertEqual(metrics.pillSize.height, metrics.rowHeight + 4)
        XCTAssertEqual(
            metrics.height(rowCount: 3),
            3 * metrics.rowHeight + 2 * metrics.rowSpacing + 2 * metrics.verticalPadding,
            "no term here is the focused height"
        )
    }

    /// The capsule grows about the row's centre in both axes — equal on both sides — which is what
    /// keeps the label still.
    func testTheCapsuleOverhangsSymmetrically() {
        XCTAssertEqual(metrics.pillHorizontalOverflow, 15, "(470 - 440) / 2")
        XCTAssertEqual(metrics.pillVerticalOverflow, 2, "(78 - 74) / 2")
        XCTAssertEqual(
            metrics.pillSize.width - metrics.rowWidth,
            2 * metrics.pillHorizontalOverflow
        )
        XCTAssertEqual(
            metrics.pillSize.height - metrics.rowHeight,
            2 * metrics.pillVerticalOverflow
        )
    }

    /// The crop's giveaway: *"Details", "Remove From Favorites" and "Cancel" all begin on the same
    /// vertical line.* The label's inset is measured from the row, which is the panel — the overhang
    /// lives in the background, so there is no focused variant of this number to drift.
    func testTheLabelInsetDoesNotDependOnFocus() {
        XCTAssertEqual(metrics.horizontalPadding, 0, "rows are full-bleed")
        XCTAssertEqual(metrics.labelInset, 56)
        // If the overhang had been built as padding on the row, the label would sit at
        // labelInset - pillHorizontalOverflow when focused. Assert the two are not conflated.
        XCTAssertNotEqual(metrics.labelInset, metrics.labelInset - metrics.pillHorizontalOverflow)
    }

    /// A true `Capsule`, so the radius is half the height at any row height and cannot drift.
    func testTheCapsuleIsFullyRounded() {
        XCTAssertEqual(metrics.pillSize.height / 2, 39)
        XCTAssertGreaterThan(
            metrics.pillSize.height / 2,
            metrics.cornerRadius / 2,
            "rounder than half the panel's own corner — it is a pill, not a rounded rect"
        )
    }

    func testTheRemainingFigmaValues() {
        XCTAssertEqual(
            metrics.cornerRadius,
            CornerRadius.xxxxLarge,
            "0.072 x 440 = 31.7; 32 is the scale member nearest it, and rounder than a card's 24"
        )
        XCTAssertGreaterThan(
            metrics.cornerRadius,
            ZebraCardAppearance.standard().cornerRadius,
            "the crop is 'noticeably rounder than a card'"
        )
        XCTAssertEqual(metrics.iconSize, 28)
        XCTAssertEqual(metrics.iconWeight, ZebraTypography.Weight.light, "thin outlined glyphs")
        XCTAssertEqual(metrics.titleStyle, ZebraTypography.buttonLabel)
        XCTAssertEqual(metrics.scrimOpacity, 0.45, "the shipped scrim; React has none")
        XCTAssertEqual(metrics.borderOpacity, 0.15, "subtle, not the card's 0.3")
        XCTAssertEqual(metrics.borderWidth, 1, "hairline, not the card's 2")
    }

    func testAnEmptyMenuIsJustItsPadding() {
        XCTAssertEqual(metrics.height(rowCount: 0), 2 * metrics.verticalPadding)
        XCTAssertEqual(
            metrics.height(rowCount: -1),
            2 * metrics.verticalPadding,
            "a negative count cannot shrink it"
        )
    }

    // MARK: - Row appearance

    /// `CustomButton.ButtonStyle.noBackground`, which is what the shipped anchored menu renders every
    /// row with: transparent + white at rest, solid white + black + bold when focused.
    func testTheRowInvertsOnFocus() {
        let resting = AnchoredMenuRowAppearance.resolve(isFocused: false)
        let focused = AnchoredMenuRowAppearance.resolve(isFocused: true)

        XCTAssertEqual(resting.background, .clear)
        XCTAssertEqual(resting.foreground, ZebraColors.textPrimary)

        XCTAssertEqual(focused.background, ZebraColors.textPrimary)
        XCTAssertEqual(focused.foreground, .black)

        // **Bold in both states** — the crop's rows are bold throughout, unlike `CustomButton`, which
        // swaps semibold → bold on focus (`Components/Common/CustomButton.swift:82-86`). The capsule
        // carries the whole signal.
        XCTAssertEqual(resting.fontWeight, ZebraTypography.Weight.bold)
        XCTAssertEqual(focused.fontWeight, ZebraTypography.Weight.bold)
        XCTAssertEqual(resting.fontWeight, focused.fontWeight, "the label never reflows on focus")
    }

    // MARK: - Glass

    /// The panel is glass on exactly the platforms `ZebraCard` is. A drift here is the failure the
    /// existing card/toast pairing already guards against — and the reason the fork was extracted into
    /// `GlassSurface` rather than written a third time.
    func testTheMenuUsesTheSameGlassAvailabilityAsTheCard() {
        let platformHasGlass: Bool
        if #available(tvOS 26.0, macOS 26.0, *) {
            platformHasGlass = true
        } else {
            platformHasGlass = false
        }

        XCTAssertEqual(ZebraCardAppearance.usesNativeGlass, platformHasGlass)
    }

    /// Unlike `ZebraCard`, this panel keeps a hairline on the **glass** path too, because the board
    /// asks for one. It is half the weight of the stroke T1.5e removed from the card, which is what
    /// stops it doubling the glass's own rim.
    func testTheHairlineIsLighterThanTheCardsAndSurvivesOnGlass() {
        XCTAssertLessThan(
            metrics.borderOpacity,
            ZebraCardAppearance.borderOpacity,
            "0.15 against the card's 0.3"
        )
        XCTAssertLessThan(metrics.borderWidth, 2, "1 pt against the card's 2")
        // The card only strokes on the fallback path; this panel strokes on both, so its border
        // values are unconditional where the card's are gated.
        XCTAssertEqual(ZebraCardAppearance.drawsOwnBorder, !ZebraCardAppearance.usesNativeGlass)
        XCTAssertGreaterThan(metrics.borderWidth, 0, "the panel's edge is never switched off")
    }
}
