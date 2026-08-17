import SwiftUI

/// Player seek/progress bar (tvOS + macOS, remote/keyboard-driven).
///
/// This is a port of the Flutter native player's `PlayerProgressBar`
/// (`apps/zebra_flutter/lib/player/components/progress_bar.dart`) — see
/// `docs/player/PROGRESS_BAR_PORT.md` for the full visual/behavioral spec
/// this was ported from and the mapping between the two implementations.
///
/// Visual layers, bottom → top, all clipped to a single pill shape:
/// background track → cached-range segments → buffered progress → played
/// fill (white) → cached-range inset marks (drawn over the played fill so
/// already-cached parts stay visible behind the playhead) → thumb.
struct VLCSeekBar: View {
    @Binding var seekProgress: Double
    @FocusState.Binding var isFocused: Bool
    @Binding var allowFocus: Bool

    let bufferProgress: Double

    /// Legacy byte-range gap markers. Always `nil` at every current call
    /// site — superseded by `cachedRanges` below — kept only so existing
    /// call sites don't need to change their argument list.
    let downloadGaps: [(start: Int64, end: Int64)]?
    let expectedBytes: Int64?

    /// Stream-cache coverage as fractions (0...1) of the timeline: detached
    /// segments (NOT one contiguous bar) marking parts of the file that are
    /// already available and will play/seek instantly. Ahead of the
    /// playhead they render as full-height 35%-white segments; behind the
    /// playhead (where the solid white played fill would hide them) as
    /// thin translucent-black inset strips on top of the fill. Empty
    /// (default) → the bar renders exactly as it did before this port.
    ///
    /// TODO(zebra-proxy-cache-core): callers currently derive this from
    /// `PlaybackState.bufferedRanges` (VLC's own network buffer — see
    /// `VLCPlayerViewModelWrapper.cachedRangeFractions()`). Once the Rust
    /// stream-cache proxy core (`zebra-proxy-cache-core`, already used by
    /// the Windows/Flutter player) ships a native Apple binding, feed its
    /// exact byte→time cached spans here instead — this parameter is the
    /// intended integration point and should not need to change shape.
    var cachedRanges: [ClosedRange<Double>] = []

    /// True while `cachedRanges` should be the single source of buffering
    /// truth, hiding the plain `bufferProgress` layer (mirrors the Flutter
    /// player's `streamCacheActive`). Defaults to false.
    var streamCacheActive: Bool = false

    let onSeekAdjustment: (Double, String) -> Void
    let onCommitSeek: () -> Void
    let onJumpToProgress: (Double) -> Void
    let onMoveUp: () -> Void
    let onMoveDown: (() -> Void)?
    let onBack: () -> Void

    /// Track height: 16pt normal, 20pt while focused — matches the shared
    /// player design tokens (`docs/bridge/PLAYER_DESIGN_TOKENS.md`).
    private var barHeight: CGFloat { isFocused ? 20 : 16 }
    private let thumbSize: CGFloat = 20

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let played = min(max(seekProgress, 0), 1)

            ZStack(alignment: .leading) {
                // Bar body: this Capsule clip is the pill CLIP for every
                // inner layer, guaranteeing clean rounded caps at any
                // progress (a bare width-only Rectangle would paint a
                // near-square corner at very small fill widths).
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(ZebraIPTVTheme.Colors.textSecondary.opacity(0.25))

                    // Stream-cache coverage (z-order: background < cached < buffered < played).
                    ForEach(Array(cachedRanges.enumerated()), id: \.offset) { _, range in
                        cachedSegment(range, width: width)
                    }

                    // Buffered progress — hidden while the stream-cache
                    // proxy is the single source of buffering truth.
                    if !streamCacheActive {
                        Capsule()
                            .fill(ZebraIPTVTheme.Colors.textSecondary.opacity(0.45))
                            .frame(width: width * bufferProgress)
                    }

                    // Legacy byte-gap markers (superseded by cachedRanges; always empty today).
                    if let gaps = downloadGaps, let expectedBytes = expectedBytes, expectedBytes > 0 {
                        ForEach(Array(gaps.enumerated()), id: \.offset) { _, gap in
                            let gapStart = Double(gap.start) / Double(expectedBytes)
                            let gapEnd = Double(gap.end) / Double(expectedBytes)
                            let gapWidth = max(0, gapEnd - gapStart)
                            Capsule()
                                .fill(ZebraIPTVTheme.Colors.textSecondary.opacity(0.15))
                                .frame(width: width * gapWidth)
                                .offset(x: width * gapStart)
                        }
                    }

                    // Played fill
                    Capsule()
                        .fill(ZebraIPTVTheme.Colors.white100)
                        .frame(width: width * played)

                    // Cached-on-disk marks inside the played region: the
                    // solid white fill above hides the full-height cached
                    // segments there, so redraw them as a thin (1/3-height,
                    // vertically centered) translucent-black inset strip on
                    // top of the fill.
                    ForEach(Array(cachedRanges.enumerated()), id: \.offset) { _, range in
                        cachedInsetMark(range, played: played, width: width)
                    }
                }
                .frame(height: barHeight)
                .clipShape(Capsule())
                .animation(.easeInOut(duration: 0.15), value: barHeight)

                // Seek thumb — flat, borderless-shadow style to match the
                // web/Flutter players' thumb (border only, no drop shadow).
                if isFocused {
                    Circle()
                        .fill(ZebraIPTVTheme.Colors.white100)
                        .overlay(
                            Circle().stroke(Color.black.opacity(0.6), lineWidth: 2)
                        )
                        .frame(width: thumbSize, height: thumbSize)
                        .offset(x: width * played - thumbSize / 2)
                }
            }
            .contentShape(Rectangle())
            .overlay(
                SeekBarTouchOverlay {
                    let width = geometry.size.width
                    guard width > 0 else { return }
                    let rawProgress = $0.x / width
                    let clamped = min(max(0, rawProgress), 1)
                    onJumpToProgress(clamped)
                }
            )
        }
        .frame(height: 32)
        .focusable(allowFocus)
        .focused($isFocused)
        .focusEffectDisabled(true)
        .onExitCommand {
            onBack()
        }
        .onMoveCommand { direction in


            switch direction {
            case .up:


                onMoveUp()
            case .down:

                if let onMoveDown = onMoveDown {

                    onMoveDown()
                } else {

                }
            case .left, .right:

                guard isFocused else {

                    return
                }
                if direction == .left {
                    onSeekAdjustment(-0.01, "MoveCommand LEFT")
                } else {
                    onSeekAdjustment(0.01, "MoveCommand RIGHT")
                }
            default:
                break
            }
        }
        .onPlayPauseCommand {
            onCommitSeek()
        }
    }

    /// Full-height detached "on disk" segment, ahead-of-playhead visible
    /// (behind-playhead portion is covered by the played fill above it —
    /// see `cachedInsetMark` for how that portion is redrawn).
    private func cachedSegment(_ range: ClosedRange<Double>, width: CGFloat) -> some View {
        let start = min(max(range.lowerBound, 0), 1)
        let end = min(max(range.upperBound, 0), 1)
        let segmentWidth = max(0, end - start)
        return Capsule()
            .fill(ZebraIPTVTheme.Colors.white100.opacity(0.35))
            .frame(width: width * segmentWidth)
            .offset(x: width * start)
            .opacity(segmentWidth >= 0.005 ? 1 : 0)
    }

    private func cachedInsetMark(_ range: ClosedRange<Double>, played: Double, width: CGFloat) -> some View {
        let start = min(max(range.lowerBound, 0), played)
        let end = min(max(range.upperBound, 0), played)
        let segmentWidth = max(0, end - start)
        return Capsule()
            .fill(Color.black.opacity(0.25))
            .frame(width: width * segmentWidth, height: barHeight / 3)
            .offset(x: width * start)
            .opacity(segmentWidth >= 0.005 ? 1 : 0)
    }
}

private struct SeekBarTouchOverlay: UIViewRepresentable {
    let onTouch: (CGPoint) -> Void

    func makeUIView(context: Context) -> TouchPassthroughView {
        let view = TouchPassthroughView()
        view.onTouch = onTouch
        return view
    }

    func updateUIView(_ uiView: TouchPassthroughView, context: Context) {
        uiView.onTouch = onTouch
    }

    final class TouchPassthroughView: UIView {
        var onTouch: ((CGPoint) -> Void)?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = true
            backgroundColor = .clear
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            guard let point = touches.first?.location(in: self) else { return }
            onTouch?(point)
        }
    }
}
