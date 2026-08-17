import XCTest
@testable import FeaturePlayerMPV

/// Does libmpv actually start on this platform?
///
/// Separate from `MPVSubtitleLayoutTests` because this one only means anything when it is run on a
/// **tvOS simulator** — on the macOS host it proves nothing about the Apple TV. Run it with:
/// `xcodebuild test -scheme ZebraKit -destination 'platform=tvOS Simulator,name=Apple TV'`.
@MainActor
final class MPVEngineStartTests: XCTestCase {

    func testTheEngineInitialises() {
        let player = MPVPlayer()
        player.start()
        XCTAssertNil(player.errorMessage, "mpv_create/mpv_initialize failed on this platform")
    }

    /// `start()` is called from `onAppear`, which SwiftUI may run more than once for the same screen.
    func testStartingTwiceIsHarmless() {
        let player = MPVPlayer()
        player.start()
        player.start()
        XCTAssertNil(player.errorMessage)
    }
}
