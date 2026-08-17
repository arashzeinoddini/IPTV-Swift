import SwiftUI
import XCTest
@testable import ZebraDesignSystem

/// T1.5a §5 bullets 13–15, **rewritten by T1.5f §4.4**.
///
/// Every assertion in this file used to pin React's dark, horizontally-translating, 4 s gradient.
/// The shipped `ShimmerEffect` is a white shine whose gradient endpoints travel diagonally over 1 s,
/// so the pins move with it rather than being deleted.
final class ShimmerPhaseTests: XCTestCase {

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// Replaces `testOffsetEndpointsAndMidpoint`. There is no offset any more: the gradient is the
    /// size of the tile and its `startPoint` / `endPoint` are what move.
    func testGradientEndpointsTravelDiagonally() {
        XCTAssertEqual(ShimmerPhase.startPoint(at: 0), ShimmerPhase.startPointBegin)
        XCTAssertEqual(ShimmerPhase.startPoint(at: 1), ShimmerPhase.startPointEnd)
        XCTAssertEqual(ShimmerPhase.endPoint(at: 0), ShimmerPhase.endPointBegin)
        XCTAssertEqual(ShimmerPhase.endPoint(at: 1), ShimmerPhase.endPointEnd)

        // The shipped constants, verbatim (`ShimmerEffect.swift:6-7,99-100`).
        XCTAssertEqual(ShimmerPhase.startPointBegin, UnitPoint(x: -1.8, y: -1.2))
        XCTAssertEqual(ShimmerPhase.startPointEnd, UnitPoint(x: 1, y: 1))
        XCTAssertEqual(ShimmerPhase.endPointBegin, UnitPoint(x: 0, y: -0.2))
        XCTAssertEqual(ShimmerPhase.endPointEnd, UnitPoint(x: 2.2, y: 2.2))

        // Diagonal, not horizontal: both axes move. This is the property the old model lacked.
        XCTAssertNotEqual(ShimmerPhase.startPointBegin.y, ShimmerPhase.startPointEnd.y)
        XCTAssertNotEqual(ShimmerPhase.endPointBegin.y, ShimmerPhase.endPointEnd.y)
    }

    /// Replaces `testOffsetIsLinear`. The interpolation itself must not ease — the easing is the
    /// `Animation`'s job — and it must clamp, so no caller can send the shine off the tile.
    func testEndpointInterpolationIsLinearAndClamped() {
        let mid = ShimmerPhase.startPoint(at: 0.5)
        XCTAssertEqual(mid.x, (-1.8 + 1) / 2, accuracy: 0.0001)
        XCTAssertEqual(mid.y, (-1.2 + 1) / 2, accuracy: 0.0001)

        let quarter = ShimmerPhase.endPoint(at: 0.25)
        XCTAssertEqual(quarter.x, 0 + (2.2 - 0) * 0.25, accuracy: 0.0001)

        XCTAssertEqual(ShimmerPhase.startPoint(at: -5), ShimmerPhase.startPointBegin)
        XCTAssertEqual(ShimmerPhase.endPoint(at: 99), ShimmerPhase.endPointEnd)
    }

    /// §5.14 — the `animated: false` escape hatch really does disable the repeating animation.
    ///
    /// Asserted through the public style value rather than by inspecting the view tree (T1.5a §2).
    func testAnimatedFlagIsCarriedOnTheStyle() {
        XCTAssertFalse(ShimmerBox(height: 100, animated: false).style.isAnimating)
        XCTAssertTrue(ShimmerBox(height: 100, animated: true).style.isAnimating)
    }

    /// ⚠️ The default is `true` **everywhere**, including the poster-card and hero placeholders that
    /// React marks `no-animate`. That class is a webOS compositing workaround, not design intent
    /// (owner-confirmed 2026-08-04, MASTER_PLAN ground rule 3) — ten animated gradients per feed row
    /// cost frames on weak TV hardware, and Apple TV can afford them. Do not "restore React parity".
    func testShimmerAnimatesByDefault() {
        XCTAssertTrue(ShimmerBox(height: 100).style.isAnimating)
        XCTAssertTrue(ShimmerStyle.standard(animated: true).isAnimating)
    }

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// Replaces `testShimmerUsesTheFourSecondDuration`. **1 s**, not 4 — and not the Tailwind
    /// config's 2 s either. Both of those are the web's.
    func testShimmerUsesTheOneSecondShippedDuration() {
        XCTAssertEqual(ZebraMotion.shimmerDuration, 1.0)
        XCTAssertEqual(ShimmerStyle.standard(animated: true).duration, 1.0)
        XCTAssertEqual(ShimmerBox(height: 100).style.duration, ZebraMotion.shimmerDuration)
    }

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// Replaces `testShimmerGradientStopsComeFromTokens`. The stops are **white**, 0.82 / 0.9 / 0.82,
    /// and they ride over a `shimmerMid @ 0.3` tile — the inverse of the dark start/mid/end gradient
    /// this test used to assert.
    func testShimmerIsAWhiteShineOverASurfaceTile() {
        let style = ShimmerStyle.standard(animated: true)

        // **The stops carry the mask's alpha.** The shipped effect is `LinearGradient(…).mask(content)`
        // and the content is filled at `baseOpacity`, so the mask scales the whole shine down with it
        // (`ShimmerEffect.swift:34-46`, `:97`). Ported without that, the audited *colours* became
        // opacities and the skeletons came out nearly white — the owner's report, 2026-08-05.
        XCTAssertEqual(style.startColor, .white.opacity(0.82 * 0.3))
        XCTAssertEqual(style.midColor, .white.opacity(0.9 * 0.3))
        XCTAssertEqual(style.endColor, .white.opacity(0.82 * 0.3))
        XCTAssertEqual(style.startColor, style.endColor, "the shine is symmetric about its crest")

        XCTAssertEqual(ShimmerStyle.edgeOpacity, 0.82, "the shipped stop colour, before the mask")
        XCTAssertEqual(ShimmerStyle.crestOpacity, 0.9)
        XCTAssertEqual(ShimmerStyle.baseOpacity, 0.3)
        XCTAssertEqual(ShimmerStyle.effectiveEdgeOpacity, 0.246, accuracy: 0.0001)
        XCTAssertEqual(ShimmerStyle.effectiveCrestOpacity, 0.27, accuracy: 0.0001)
        XCTAssertLessThan(
            ShimmerStyle.effectiveCrestOpacity,
            0.35,
            "a skeleton is a dark tile with a sheen crossing it, never a white block"
        )

        XCTAssertEqual(style.baseColor, ZebraColors.shimmerMid.opacity(ShimmerStyle.baseOpacity))
        XCTAssertEqual(
            ZebraColors.shimmerMid,
            ZebraColors.surface,
            "the shimmer base is still coupled to `surface` — T1.5f changed the value, not the link"
        )
    }

    /// ground rule 4: shipped tvOS value, see research/tvos-ui-reconciliation.md
    ///
    /// The default skeleton radius is 20 (`ShimmerContentCard.swift:8`), not 24.
    func testShimmerBoxDefaultRadiusIsTheCardRadius() {
        XCTAssertEqual(CornerRadius.xxLarge, 20)
    }
}
