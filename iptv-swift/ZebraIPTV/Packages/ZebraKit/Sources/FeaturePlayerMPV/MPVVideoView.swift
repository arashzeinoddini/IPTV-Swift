#if os(tvOS) || os(iOS)
import SwiftUI
import UIKit
import QuartzCore
import Libmpv

/// Where mpv's frames land.
///
/// ## ⚠️ Not OpenGL, and not the render API
///
/// The first version of this file used `mpv_render_context_create` with `MPV_RENDER_API_TYPE_OPENGL` and
/// a `GLKView`, which is how libmpv is usually embedded. On tvOS that call returns
/// `MPV_ERROR_NOT_IMPLEMENTED` — *"operation not implemented"* — and the app vanished the instant Play
/// was pressed, with no crash dialog, which is what a crash looks like on tvOS.
/// `MPVRenderAttachTests` is what pinned it down, without needing a signed-in session or a live stream.
///
/// The reason is in the build: this libmpv compiles **`gpu-next` and nothing else** — no `vo_gpu`, and
/// the only GL context is ANGLE — so the OpenGL render backend genuinely is not there. Which also
/// corrects an earlier reading of the 150 MB payload: MoltenVK and shaderc are not dead weight to strip,
/// **they are the renderer**.
///
/// So mpv draws for itself, into a `CAMetalLayer` handed over as `wid`, exactly as MPVKit's own tvOS demo
/// does (`Demo-tvOS/.../MPVMetalViewController.swift:67-73`). No render context, no draw callback, no GL,
/// and none of the pointer-lifetime hazards that came with them.
///
/// **`wid` must be set before `mpv_initialize`**, so the layer has to exist before the player starts —
/// which is why `MPVPlayer.start(layer:)` takes it instead of the view attaching afterwards.
public struct MPVVideoView: UIViewRepresentable {
    private let player: MPVPlayer

    public init(player: MPVPlayer) {
        self.player = player
    }

    public func makeUIView(context: Context) -> MPVMetalView {
        let view = MPVMetalView()
        // The ordering above, and the reason this is not in the screen's `onAppear`: `makeUIView` is the
        // first moment a layer exists, and `mpv_initialize` must come after it.
        player.start(layer: view.metalLayer)
        return view
    }

    public func updateUIView(_ view: MPVMetalView, context: Context) {}
}

/// A plain `UIView` whose only job is to own the layer mpv renders into.
public final class MPVMetalView: UIView {
    public let metalLayer = MPVMetalLayer()

    public init() {
        super.init(frame: .zero)
        backgroundColor = .black
        metalLayer.contentsScale = UIScreen.main.nativeScale
        metalLayer.framebufferOnly = true
        metalLayer.backgroundColor = UIColor.black.cgColor
        layer.addSublayer(metalLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    public override func layoutSubviews() {
        super.layoutSubviews()
        // A sublayer does not follow its view, and a stale frame is a picture in the wrong place.
        metalLayer.frame = bounds
    }
}

/// `CAMetalLayer`, with mpv's own workaround.
///
/// MoltenVK forces a presentation through by setting `drawableSize` to 1×1, which makes the picture
/// flicker and can leave the layer stuck at that size. mpv carries this guard (mpv-player/mpv#13651) and
/// so does MPVKit's demo; without it the video is intermittently one black pixel stretched over the
/// screen.
public final class MPVMetalLayer: CAMetalLayer {
    public override var drawableSize: CGSize {
        get { super.drawableSize }
        set {
            guard Int(newValue.width) > 1, Int(newValue.height) > 1 else { return }
            super.drawableSize = newValue
        }
    }
}
#endif
