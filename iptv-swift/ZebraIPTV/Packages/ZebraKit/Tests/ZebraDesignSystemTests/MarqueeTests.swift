import SwiftUI
import XCTest
@testable import ZebraDesignSystem

/// T1.5b §5, bullets 12–16.
final class MarqueeTests: XCTestCase {

    /// §5.12 — scroll only on genuine overflow; equal widths sit still.
    func testShouldScrollOnlyWhenTextOverflows() {
        XCTAssertFalse(MarqueeGeometry.shouldScroll(textWidth: 100, containerWidth: 200))
        XCTAssertTrue(MarqueeGeometry.shouldScroll(textWidth: 300, containerWidth: 200))
        XCTAssertFalse(MarqueeGeometry.shouldScroll(textWidth: 200, containerWidth: 200))
    }

    /// §5.13 — duration is width ÷ speed.
    ///
    /// A non-positive speed (or width) returns **0**, the documented safe degenerate value: no
    /// division by zero, no reversed animation, and every caller reads 0 as "do not scroll"
    /// (`MarqueeState.resolve` maps it to `.still`).
    func testDurationAndDegenerateSpeeds() {
        XCTAssertEqual(MarqueeGeometry.duration(textWidth: 500, speed: 50), 10)
        XCTAssertEqual(MarqueeGeometry.duration(textWidth: 500, speed: 0), 0)
        XCTAssertEqual(MarqueeGeometry.duration(textWidth: 500, speed: -50), 0)
        XCTAssertEqual(MarqueeGeometry.duration(textWidth: 0, speed: 50), 0)

        // …and a zero-speed marquee must not end up in `.scrolling`.
        XCTAssertEqual(
            MarqueeState.resolve(isActive: true, textWidth: 500, containerWidth: 200, speed: 0),
            .still
        )
    }

    /// §5.14 — the pair travels one copy plus the gap, leftwards, which is what makes the loop seamless.
    func testTravelIsOneCopyPlusTheGap() {
        XCTAssertEqual(MarqueeGeometry.travel(textWidth: 500, gap: 16), -516)
        XCTAssertEqual(MarqueeGeometry.gap, Spacing.medium)
        XCTAssertEqual(MarqueeGeometry.gap, 16)
        // The default gap argument is the same 16 pt (React's `px-4` on each copy).
        XCTAssertEqual(MarqueeGeometry.travel(textWidth: 500), -516)
    }

    /// §5.15 — 50 px/s, not React's declared-but-never-passed 40.
    func testDefaultSpeedIsFifty() {
        XCTAssertEqual(MarqueeGeometry.defaultSpeed, 50)
        XCTAssertEqual(Marquee.defaultSpeed, 50)
        XCTAssertNotEqual(Marquee.defaultSpeed, 40)
        // The view's own default argument, not just the constant.
        XCTAssertEqual(
            Marquee("x", isActive: true).state,
            MarqueeState.resolve(isActive: true, textWidth: nil, containerWidth: nil)
        )
    }

    /// §5.16 — inactive means **no measurement at all**.
    ///
    /// This is the deliberate, owner-confirmed design (`skills/react-quirk-triage.md`): text
    /// scrolls only while its item is focused, because everything scrolling at once looks
    /// cluttered. `resolve` returns `.inactive` before it reads either width — passing `nil` for
    /// both proves the geometry helpers are never consulted — and `.inactive` carries no
    /// measurement to animate from.
    func testInactiveSkipsMeasurementEntirely() {
        let inactive = MarqueeState.resolve(isActive: false, textWidth: nil, containerWidth: nil)
        XCTAssertEqual(inactive, .inactive)
        XCTAssertNil(inactive.measurement)

        // Even when widths happen to be known and would overflow, inactive stays inactive.
        XCTAssertEqual(
            MarqueeState.resolve(isActive: false, textWidth: 900, containerWidth: 100),
            .inactive
        )
        XCTAssertNil(Marquee("a very long title", isActive: false).state.measurement)
        XCTAssertEqual(Marquee("a very long title", isActive: false).state, .inactive)

        // Active but unmeasured is a distinct state — one frame of `.measuring`, not `.inactive`.
        XCTAssertEqual(
            MarqueeState.resolve(isActive: true, textWidth: nil, containerWidth: 200),
            .measuring
        )
        XCTAssertNil(MarqueeState.measuring.measurement)
        XCTAssertNil(MarqueeState.still.measurement)

        // And the one state that does carry measurement.
        XCTAssertEqual(
            MarqueeState.resolve(isActive: true, textWidth: 500, containerWidth: 200, speed: 50, gap: 16),
            .scrolling(MarqueeMeasurement(duration: 10, travel: -516))
        )
        XCTAssertEqual(
            MarqueeState.resolve(isActive: true, textWidth: 500, containerWidth: 200).measurement,
            MarqueeMeasurement(duration: 10, travel: -516)
        )
    }
}
