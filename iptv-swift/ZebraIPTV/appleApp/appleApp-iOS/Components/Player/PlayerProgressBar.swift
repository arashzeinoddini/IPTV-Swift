import SwiftUI

/// Player progress/seek bar (iOS, tap/drag-driven).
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
struct PlayerProgressBar: View {
    let progress: Double
    let bufferedRanges: [BufferedRange]
    let duration: Int64
    let onSeek: (Double) -> Void

    /// Stream-cache coverage as fractions (0...1) of the timeline: detached
    /// segments (NOT one contiguous bar). Empty (default) → the bar falls
    /// back to `bufferedRanges` only, same look as before this port.
    ///
    /// TODO(zebra-proxy-cache-core): today `PlayerControlsView` derives this
    /// from `bufferedRanges` (the KMP player's own network buffer). Once the
    /// Rust stream-cache proxy core (`zebra-proxy-cache-core`, already used
    /// by the Windows/Flutter player) ships a native Apple binding, feed its
    /// exact byte→time cached spans here instead — this parameter is the
    /// intended integration point and should not need to change shape.
    var cachedRanges: [ClosedRange<Double>] = []

    /// True while `cachedRanges` should be the single source of buffering
    /// truth, hiding the plain `bufferedRanges` layer (mirrors the Flutter
    /// player's `streamCacheActive`). Defaults to false.
    var streamCacheActive: Bool = false

    @State private var isDragging = false
    @State private var dragValue: Double = 0

    /// Track height: 16pt normal, 20pt while dragging — matches the shared
    /// player design tokens (`docs/bridge/PLAYER_DESIGN_TOKENS.md`).
    private var barHeight: CGFloat { isDragging ? 20 : 16 }
    private let thumbSize: CGFloat = 20

    private var displayProgress: Double {
        isDragging ? dragValue : progress
    }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let played = min(max(displayProgress, 0), 1)

            ZStack(alignment: .leading) {
                // Bar body: this Capsule clip is the pill CLIP for every
                // inner layer, guaranteeing clean rounded caps at any
                // progress (a bare width-only Rectangle would paint a
                // near-square corner at very small fill widths).
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.2))

                    // Stream-cache coverage (z-order: background < cached < buffered < played).
                    ForEach(Array(cachedRanges.enumerated()), id: \.offset) { _, range in
                        cachedSegment(range, width: width)
                    }

                    // Buffered progress — hidden while the stream-cache
                    // proxy is the single source of buffering truth.
                    if !streamCacheActive {
                        ForEach(Array(bufferedRanges.enumerated()), id: \.offset) { _, range in
                            bufferedRangeView(range: range, width: width)
                        }
                    }

                    // Played fill
                    Capsule()
                        .fill(Color.white)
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
                // Only shown while actively dragging (iOS has no
                // hover/focus affordance to keep it visible otherwise).
                if isDragging {
                    Circle()
                        .fill(Color.white)
                        .overlay(
                            Circle().stroke(Color.black.opacity(0.6), lineWidth: 2)
                        )
                        .frame(width: thumbSize, height: thumbSize)
                        .offset(x: width * played - thumbSize / 2)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        isDragging = true
                        let newProgress = max(0, min(1, value.location.x / width))
                        dragValue = newProgress
                    }
                    .onEnded { value in
                        isDragging = false
                        let newProgress = max(0, min(1, value.location.x / width))
                        onSeek(newProgress)
                    }
            )
        }
        .frame(height: 32)
    }

    /// Full-height detached "on disk" segment, ahead-of-playhead visible
    /// (behind-playhead portion is covered by the played fill above it —
    /// see `cachedInsetMark` for how that portion is redrawn).
    private func cachedSegment(_ range: ClosedRange<Double>, width: CGFloat) -> some View {
        let start = min(max(range.lowerBound, 0), 1)
        let end = min(max(range.upperBound, 0), 1)
        let segmentWidth = max(0, end - start)
        return Capsule()
            .fill(Color.white.opacity(0.35))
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

    private func bufferedRangeView(range: BufferedRange, width: CGFloat) -> some View {
        let startProgress = duration > 0 ? Double(range.startMs) / Double(duration) : 0
        let endProgress = duration > 0 ? Double(range.endMs) / Double(duration) : 0
        let segmentWidth = max(0, endProgress - startProgress)

        return Capsule()
            .fill(Color.white.opacity(0.5))
            .frame(width: width * segmentWidth)
            .offset(x: width * startProgress)
    }
}

#Preview {
    VStack(spacing: 20) {
        PlayerProgressBar(
            progress: 0.4,
            bufferedRanges: [
                BufferedRange(startMs: 0, endMs: 120000)
            ],
            duration: 300000,
            onSeek: { progress in
                print("Seek to: \(progress)")
            }
        )
        .padding()

        PlayerProgressBar(
            progress: 0.6,
            bufferedRanges: [
                BufferedRange(startMs: 0, endMs: 100000),
                BufferedRange(startMs: 150000, endMs: 200000)
            ],
            duration: 300000,
            onSeek: { progress in
                print("Seek to: \(progress)")
            }
        )
        .padding()

        // Stream-cache "on disk" segments example: mostly cached, with a
        // gap and a small already-played cached stretch (inset mark).
        PlayerProgressBar(
            progress: 0.35,
            bufferedRanges: [],
            duration: 300000,
            onSeek: { progress in
                print("Seek to: \(progress)")
            },
            cachedRanges: [0.0...0.2, 0.3...0.9],
            streamCacheActive: true
        )
        .padding()
    }
    .background(Color.black)
}
