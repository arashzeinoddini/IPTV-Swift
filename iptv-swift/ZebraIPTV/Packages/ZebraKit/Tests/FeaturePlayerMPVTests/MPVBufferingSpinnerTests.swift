import XCTest
@testable import FeaturePlayerMPV

/// The spinner's angle, which is computed from the clock rather than animated.
///
/// A `.repeatForever` rotation lives on a transaction, so anything re-rendering the view restarts it —
/// and a stalling stream re-renders constantly, which is precisely when this is on screen. Deriving the
/// angle from `TimelineView`'s date removes the transaction entirely. `ShimmerView` reached the same
/// conclusion after three attempts; this pins it so nobody has to reach it a fourth time.
final class MPVBufferingSpinnerTests: XCTestCase {

    private let epoch = Date(timeIntervalSinceReferenceDate: 0)

    func testItStartsAtZero() {
        XCTAssertEqual(MPVBufferingSpinner.angle(at: epoch), 0, accuracy: 0.001)
    }

    /// `animate-spin` is one turn per second, linear.
    func testAQuarterSecondIsAQuarterTurn() {
        let quarter = Date(timeIntervalSinceReferenceDate: 0.25)
        XCTAssertEqual(MPVBufferingSpinner.angle(at: quarter), 90, accuracy: 0.001)
    }

    /// It must wrap rather than grow without bound — an angle that climbs forever loses precision and,
    /// in a `rotationEffect`, eventually visibly jitters.
    func testItWrapsEverySecond() {
        let oneSecond = Date(timeIntervalSinceReferenceDate: 1)
        let anHour = Date(timeIntervalSinceReferenceDate: 3600)
        XCTAssertEqual(MPVBufferingSpinner.angle(at: oneSecond), 0, accuracy: 0.001)
        XCTAssertEqual(MPVBufferingSpinner.angle(at: anHour), 0, accuracy: 0.001)
    }

    /// The same instant always gives the same angle: no hidden state, so two spinners on screen agree
    /// and a re-render changes nothing.
    func testItIsPure() {
        let instant = Date(timeIntervalSinceReferenceDate: 12.345)
        XCTAssertEqual(
            MPVBufferingSpinner.angle(at: instant),
            MPVBufferingSpinner.angle(at: instant),
            accuracy: 0.0001
        )
    }
}
