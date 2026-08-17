import SwiftUI

struct PlayerControlsView: View {
    @ObservedObject var playbackState: PlaybackStateWrapper

    /// `PlayerProgressBar.cachedRanges` data source — see that property's
    /// doc comment for the full port notes and the future
    /// `zebra-proxy-cache-core` integration point this is meant to be
    /// replaced by. For now this simply reprojects the KMP player's own
    /// multi-segment network buffer (`bufferedRanges`, in ms) as fractions
    /// (0...1) of the timeline.
    private var cachedRangeFractions: [ClosedRange<Double>] {
        let durationMs = playbackState.playbackState.duration
        guard durationMs > 0 else { return [] }
        let totalMs = Double(durationMs)
        return playbackState.playbackState.bufferedRanges.compactMap { range in
            let start = min(max(Double(range.startMs) / totalMs, 0), 1)
            let end = min(max(Double(range.endMs) / totalMs, 0), 1)
            guard end > start else { return nil }
            return start...end
        }
    }

    var body: some View {
        VStack(spacing: 16) {
            PlayerProgressBar(
                progress: playbackState.progress,
                bufferedRanges: playbackState.playbackState.bufferedRanges,
                duration: playbackState.playbackState.duration,
                onSeek: { progress in
                    let positionMs = Int64(progress * Double(playbackState.playbackState.duration))
                    playbackState.seekTo(positionMs: positionMs)
                },
                cachedRanges: cachedRangeFractions,
                streamCacheActive: true
            )
            .padding(.horizontal)
            
            HStack(spacing: 20) {
                PlayerPlayButton(
                    isPlaying: playbackState.playbackState.isPlaying
                ) {
                    if playbackState.playbackState.isPlaying {
                        playbackState.pause()
                    } else {
                        playbackState.resume()
                    }
                }
                
                PlayerTimeTracker(
                    currentTime: playbackState.formattedCurrentTime,
                    totalTime: playbackState.formattedTotalTime
                )
                
                Spacer()
            }
            .padding(.horizontal)
        }
        .padding(.vertical, 20)
        .background(
            LinearGradient(
                gradient: Gradient(colors: [
                    Color.black.opacity(0.8),
                    Color.clear
                ]),
                startPoint: .bottom,
                endPoint: .top
            )
        )
    }
}

#Preview {
    let wrapper = PlaybackStateWrapper()
    wrapper.playbackState = PlaybackState(
        state: .playing,
        position: 83000,
        duration: 165000,
        bufferedPosition: 120000,
        bufferedRanges: [
            BufferedRange(startMs: 0, endMs: 120000)
        ],
        isPlaying: true,
        playbackSpeed: 1.0,
        error: nil
    )
    
    return PlayerControlsView(playbackState: wrapper)
        .background(Color.black)
}
