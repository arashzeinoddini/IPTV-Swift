import SwiftUI





struct SimpleVLCPlayerView: View {
    let videoURL: String
    let sourceURL: String?
    let startPositionMs: Int?
    
    let onDismiss: ((Int64, Int64) -> Void)?

    @StateObject private var playerWrapper = VLCPlayerWrapper.shared
    @StateObject private var viewModel = VLCPlayerViewModelWrapper()
    @Environment(\.dismiss) private var dismiss

    @FocusState private var isSeekBarFocused: Bool
    @State private var allowSeekBarFocus: Bool = true
    @State private var vlcController: VLCPlayerViewController?
    @State private var preparedURL: String?

    

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            
            VLCPlayerViewRepresentable(
                vlcControllerRef: $vlcController,
                playerWrapper: playerWrapper,
                onRemotePress: nil,
                onMenuPress: {
                    handleDismiss()
                    return true
                },
                
                shouldDeferPlayPause: { false },
                isSeekBarFocusedCallback: { isSeekBarFocused },
                
                areControlsVisibleCallback: { true }
            )
            .ignoresSafeArea()

            
            if playerWrapper.isBuffering {
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(.white)
                    .scaleEffect(2)
            }

            
            VStack {
                Spacer()
                seekBarArea
                    .padding(.horizontal, 80)
                    .padding(.bottom, 60)
            }
        }
        .onExitCommand { handleDismiss() }
        .task { await loadVideo() }
        .onDisappear { viewModel.stop() }
        .onChange(of: isSeekBarFocused) { _, focused in
            if focused {
                viewModel.beginScrubbing()
            } else {
                viewModel.endScrubbing(isTransitioningToMeta: false)
            }
        }
    }

    

    private var seekBarArea: some View {
        VStack(spacing: 8) {
            VLCSeekBar(
                seekProgress: $viewModel.seekProgress,
                isFocused: $isSeekBarFocused,
                allowFocus: $allowSeekBarFocus,
                bufferProgress: viewModel.bufferProgress(videoURL: videoURL),
                downloadGaps: nil,
                expectedBytes: nil,
                cachedRanges: viewModel.cachedRangeFractions(),
                streamCacheActive: true,
                onSeekAdjustment: { delta, reason in
                    viewModel.handleSeekAdjustment(delta: delta, reason: reason)
                },
                onCommitSeek: {
                    viewModel.commitSeek()
                },
                onJumpToProgress: viewModel.jumpToProgress,
                onMoveUp: {
                    
                },
                onMoveDown: nil,
                onBack: { handleDismiss() }
            )

            HStack {
                Text(formatTime(viewModel.displayedPositionMs))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white)
                Spacer()
                Text(formatTime(viewModel.playbackState.duration))
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
    }

    

    private func loadVideo() async {
        guard preparedURL != videoURL else { return }
        preparedURL = videoURL
        try? await viewModel.prepare(
            url: videoURL,
            sourceURL: sourceURL,
            startPositionMs: startPositionMs
        )
    }

    private func handleDismiss() {
        let pos = viewModel.displayedPositionMs
        let dur = viewModel.playbackState.duration
        viewModel.stop()
        onDismiss?(pos, dur)
        dismiss()
    }

    

    private func formatTime(_ ms: Int64) -> String {
        guard ms > 0 else { return "0:00" }
        let totalSeconds = Int(ms / 1000)
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }
}
