import XCTest
import ZebraCore
@testable import FeatureDetails

/// The versions panel's two rules, as values (owner, 2026-08-06).
final class VersionsPanelSplitTests: XCTestCase {

    private let a = Fx.movieVersion(streamId: 1, title: "A")
    private let b = Fx.movieVersion(streamId: 2, title: "B")
    private let c = Fx.movieVersion(streamId: 3, title: "C")

    /// **Rule 1: `Current Version` is a display, not a target.** It is the one card outside the
    /// focusable set — React's `focusable: !isActive` (`VersionCardItem.tsx:69`).
    func testTheSelectedVersionIsCurrentAndIsNotAmongTheFocusableRows() {
        let split = VersionsPanelSplit(versions: [a, b, c], selected: .stream(2))
        XCTAssertEqual(split.current?.handle, .stream(2))
        XCTAssertEqual(split.others.map(\.handle), [.stream(1), .stream(3)])
        XCTAssertFalse(split.others.contains { $0.handle == .stream(2) })
    }

    /// **Rule 2: only the other cards scroll.** The count in the heading is therefore the *others'*
    /// count, not the whole list's — `Other Versions (${otherVersions.length})` (`Versions.tsx:188`).
    func testTheHeadingCountsTheOthersNotTheWholeList() {
        XCTAssertEqual(VersionsPanelSplit(versions: [a, b, c], selected: .stream(2)).otherCount, 2)
        XCTAssertEqual(DetailsStrings.otherVersions(2), "Other Versions (2)")
    }

    /// Nothing selected yet: every card is focusable and there is no current one. React's ladder always
    /// resolves a selection before the panel is reachable, but the panel must not lose a card if it does
    /// not — which is what a `filter` on a `nil` handle would have done.
    func testNoSelectionLeavesEveryCardFocusable() {
        let split = VersionsPanelSplit(versions: [a, b, c], selected: nil)
        XCTAssertNil(split.current)
        XCTAssertEqual(split.others.count, 3)
    }

    /// A selection that is not in the list — a stale handle after a playlist switch — behaves the same
    /// way rather than hiding a row.
    func testAStaleSelectionHidesNothing() {
        let split = VersionsPanelSplit(versions: [a, b], selected: .stream(99))
        XCTAssertNil(split.current)
        XCTAssertEqual(split.others.count, 2)
    }

    func testAnEmptyListDrawsNothing() {
        XCTAssertTrue(VersionsPanelSplit(versions: [], selected: nil).isEmpty)
        XCTAssertFalse(VersionsPanelSplit(versions: [a], selected: nil).isEmpty)
    }

    /// A series' handles never cross a movie's: the two id spaces overlap numerically.
    func testASeriesHandleNeverMatchesAStreamOfTheSameNumber() {
        let series = Fx.seriesVersion(seriesId: 1, title: "S")
        let split = VersionsPanelSplit(versions: [a, series], selected: .series(1))
        XCTAssertEqual(split.current?.handle, .series(1))
        XCTAssertEqual(split.others.map(\.handle), [.stream(1)])
    }
}
