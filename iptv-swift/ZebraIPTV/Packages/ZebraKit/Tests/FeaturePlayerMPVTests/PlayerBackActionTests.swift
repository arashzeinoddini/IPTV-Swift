import XCTest
@testable import FeaturePlayerMPV

/// The two lines the owner asked for, and the layers above them.
final class PlayerBackActionTests: XCTestCase {

    private func action(
        infoPanel: Bool = false,
        metaPopup: Bool = false,
        controls: Bool = false
    ) -> PlayerBackAction {
        PlayerBackAction.resolve(
            isInfoPanelVisible: infoPanel,
            isMetaPopupVisible: metaPopup,
            areControlsVisible: controls
        )
    }

    func testOpenControlsClose() {
        XCTAssertEqual(action(controls: true), .hideControls)
    }

    func testClosedControlsLeaveThePlayer() {
        XCTAssertEqual(action(controls: false), .exit)
    }

    /// **The regression this file exists for.** Back used to return without doing anything whenever a meta
    /// button held focus — which is the normal state once the user moves down from the seek bar — so the
    /// controls would not close and the player would not exit. Focus is no longer an input at all, so the
    /// only way to reintroduce it is to add a parameter, and this test is why you would not.
    func testFocusInsideTheControlsChangesNothing() {
        // There is no focus parameter to pass; the assertion is that these are the only three inputs.
        XCTAssertEqual(action(controls: true), .hideControls)
        XCTAssertEqual(action(controls: false), .exit)
    }

    // MARK: - Layering

    func testTheInfoPanelClosesBeforeTheControls() {
        XCTAssertEqual(action(infoPanel: true, controls: true), .closeInfoPanel)
    }

    func testTheMetaPopupClosesBeforeTheControls() {
        XCTAssertEqual(action(metaPopup: true, controls: true), .closeMetaPopup)
    }

    /// The panel is drawn over the popup, so it wins when both are somehow up.
    func testTheInfoPanelOutranksThePopup() {
        XCTAssertEqual(action(infoPanel: true, metaPopup: true, controls: true), .closeInfoPanel)
    }

    /// One Back press does one thing. Nothing here ever both closes a layer and exits.
    func testExitIsOnlyReachedWithEverythingClosed() {
        for infoPanel in [true, false] {
            for metaPopup in [true, false] {
                for controls in [true, false] {
                    let result = action(infoPanel: infoPanel, metaPopup: metaPopup, controls: controls)
                    XCTAssertEqual(
                        result == .exit,
                        !infoPanel && !metaPopup && !controls,
                        "exit must mean nothing was open (panel=\(infoPanel) popup=\(metaPopup) controls=\(controls))"
                    )
                }
            }
        }
    }
}
