import XCTest
@testable import ZebraCore

/// The rule that decides whether focus landing on the sidebar means anything.
///
/// Pinned because the failure it prevents is the one the owner hit on every screen and reported three
/// times: the focus engine fills a momentary vacuum in the content with the nearest candidate — the rail —
/// and the shell then *confirms* that guess by expanding the rail and settling focus on it.
final class RailArrivalTests: XCTestCase {

    func testMovementInsideTheRailIsNeverInQuestion() {
        // Stepping from one tab to the next is not an arrival; the user is plainly in the rail.
        for expected in [true, false] {
            for settled in [true, false] {
                XCTAssertEqual(
                    RailArrival.resolve(
                        isExpected: expected, hasContentTakenFocus: settled, isEnteringRail: false
                    ),
                    .accept
                )
            }
        }
    }

    func testTheShellsOwnWriteIsAlwaysHonoured() {
        // A tab press, Back resolving to `focusSidebar`, the redirect that corrects a geometric landing.
        // These are the app asking, and the content's state is irrelevant to them.
        XCTAssertEqual(
            RailArrival.resolve(isExpected: true, hasContentTakenFocus: false, isEnteringRail: true),
            .accept
        )
    }

    /// The bug, exactly: `focusedItem: nil → favorites` during the feed fetch, which the log shows at
    /// boot and after every Right press, with nobody having written it.
    func testAnUnaskedArrivalBeforeTheContentSettlesIsBouncedBack() {
        XCTAssertEqual(
            RailArrival.resolve(isExpected: false, hasContentTakenFocus: false, isEnteringRail: true),
            .bounceToContent
        )
    }

    /// The other half, and the reason this cannot simply reject every unasked arrival: pressing Left is
    /// also unasked — the app is never told about it — and it must work.
    func testLeftOutOfASettledScreenIsAccepted() {
        XCTAssertEqual(
            RailArrival.resolve(isExpected: false, hasContentTakenFocus: true, isEnteringRail: true),
            .accept
        )
    }

    /// Stated as a table so the whole rule is readable at once — four inputs, four answers.
    func testTheWholeTruthTableForAnArrival() {
        let cases: [(expected: Bool, settled: Bool, result: RailArrival)] = [
            (true,  true,  .accept),
            (true,  false, .accept),
            (false, true,  .accept),
            (false, false, .bounceToContent)
        ]
        for c in cases {
            XCTAssertEqual(
                RailArrival.resolve(
                    isExpected: c.expected, hasContentTakenFocus: c.settled, isEnteringRail: true
                ),
                c.result,
                "expected=\(c.expected) settled=\(c.settled)"
            )
        }
    }
}
