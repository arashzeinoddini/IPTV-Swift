#if os(tvOS) || os(iOS)
import XCTest
@testable import FeaturePlayerMPV

/// The layer that was taking the app off screen.
///
/// Pressing Play made the app disappear with no dialog — which on tvOS is exactly what a crash looks
/// like. `MPVEngineStartTests` had already shown the engine starts cleanly, so the fault was in the video
/// output, and these tests are what reached it without a signed-in session or a live stream.
///
/// **What they caught:** `mpv_render_context_create` with `MPV_RENDER_API_TYPE_OPENGL` answers
/// *"operation not implemented"* on tvOS, because this libmpv compiles only `gpu-next` and reaches the
/// GPU through MoltenVK. The fix was to stop using the render API and let mpv draw into a `CAMetalLayer`
/// passed as `wid`.
///
/// Only meaningful on a **tvOS simulator or device** — on the macOS host the whole file is compiled out.
@MainActor
final class MPVRenderAttachTests: XCTestCase {

    func testTheEngineStartsWithAMetalLayer() {
        let view = MPVMetalView()
        let player = MPVPlayer()

        player.start(layer: view.metalLayer)

        XCTAssertNil(player.errorMessage, "mpv refused the Metal layer")
        XCTAssertTrue(player.isRunning)
    }

    /// `makeUIView` runs once per screen, but SwiftUI is free to rebuild the representable.
    func testStartingTwiceWithALayerIsHarmless() {
        let view = MPVMetalView()
        let player = MPVPlayer()

        player.start(layer: view.metalLayer)
        player.start(layer: view.metalLayer)

        XCTAssertNil(player.errorMessage)
        XCTAssertTrue(player.isRunning)
    }

    /// ⚠️ **The guard that stops the picture flickering.** MoltenVK forces a presentation through by
    /// setting `drawableSize` to 1×1, and without this the layer can stay there — one black pixel
    /// stretched over the screen (mpv-player/mpv#13651).
    func testTheLayerRefusesADegenerateDrawableSize() {
        let layer = MPVMetalLayer()
        layer.drawableSize = CGSize(width: 1920, height: 1080)
        XCTAssertEqual(layer.drawableSize, CGSize(width: 1920, height: 1080))

        layer.drawableSize = CGSize(width: 1, height: 1)
        XCTAssertEqual(
            layer.drawableSize,
            CGSize(width: 1920, height: 1080),
            "a 1x1 drawable must be ignored, not stored"
        )
    }

    /// The layer has to follow its view or the picture lands in the wrong place.
    func testTheLayerTracksTheViewBounds() {
        let view = MPVMetalView()
        view.frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        view.layoutIfNeeded()
        XCTAssertEqual(view.metalLayer.frame, view.bounds)
    }
}
#endif
