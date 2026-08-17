#if os(tvOS)
import SwiftUI
import ZebraCore
import ZebraDesignSystem

/// The mpv player screen.
///
/// **A first version, deliberately narrow.** It plays, pauses, seeks, shows the subtitle the way the
/// owner asked for, and leaves. Track selection, the info panel, the meta buttons and the caching proxy
/// are all in the shipped `Player/**` and are not duplicated here — the point of this screen is to prove
/// the engine and the subtitle behaviour in the real app, on a real stream, with the real remote.
///
/// The controls auto-hide, and **the subtitle's position is driven from the same flag** — which is the
/// whole demonstration.
public struct MPVPlayerScreen: View {
    private let url: URL
    private let title: String?
    private let startPositionSeconds: Double
    private let onDismiss: () -> Void

    @State private var player = MPVPlayer()
    @State private var areControlsVisible = true
    @State private var hideTask: Task<Void, Never>?
    @FocusState private var isPlayButtonFocused: Bool

    public init(
        url: URL,
        title: String? = nil,
        startPositionSeconds: Double = 0,
        onDismiss: @escaping () -> Void
    ) {
        self.url = url
        self.title = title
        self.startPositionSeconds = startPositionSeconds
        self.onDismiss = onDismiss
    }

    public var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            MPVVideoView(player: player)
                .ignoresSafeArea()

            MPVSubtitleOverlay(text: player.subtitleText, areControlsVisible: areControlsVisible)
                .ignoresSafeArea()

            if player.isBuffering {
                ProgressView().tint(.white).scaleEffect(2)
            }

            if let errorMessage = player.errorMessage {
                errorView(errorMessage)
            }

            if areControlsVisible {
                controls
                    .transition(.opacity)
            }
        }
        .onAppear {
            // The engine is started by `MPVVideoView.makeUIView`, which is the first moment a Metal
            // layer exists — mpv needs it as `wid` before `mpv_initialize`.
            player.load(url: url)
            if startPositionSeconds > 0 {
                // mpv refuses a seek before the file is open; the first `time-pos` is the signal that it
                // is, and `.task(id:)` below is what waits for it.
                Task { await seekOnceLoaded() }
            }
            scheduleHide()
        }
        .onDisappear {
            hideTask?.cancel()
            player.shutdown()
        }
        // Any remote press reveals the controls — and therefore lifts the subtitle.
        .onMoveCommand { _ in reveal() }
        .onPlayPauseCommand { player.togglePlayPause(); reveal() }
        .onExitCommand { onDismiss() }
    }

    // MARK: - Pieces

    private var controls: some View {
        VStack {
            if let title {
                HStack {
                    Text(title)
                        .zebraTextStyle(ZebraTypography.titleLarge)
                        .foregroundStyle(.white)
                    Spacer()
                }
                .padding(48)
            }

            Spacer()

            VStack(spacing: 16) {
                ProgressView(value: player.progress)
                    .tint(.white)

                HStack(spacing: 24) {
                    Button {
                        player.togglePlayPause()
                        reveal()
                    } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 36, weight: .bold))
                    }
                    .focused($isPlayButtonFocused)

                    Text(Self.clock(player.currentTime) + " / " + Self.clock(player.duration))
                        .zebraTextStyle(ZebraTypography.body)
                        .foregroundStyle(.white.opacity(0.8))

                    Spacer()
                }
            }
            .padding(.horizontal, 64)
            .padding(.bottom, 64)
            .background(
                LinearGradient(
                    colors: [.black.opacity(0.85), .clear],
                    startPoint: .bottom,
                    endPoint: .top
                )
                .ignoresSafeArea()
            )
        }
        .onAppear { isPlayButtonFocused = true }
    }

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 64))
                .foregroundStyle(ZebraColors.warning)
            Text(message)
                .zebraTextStyle(ZebraTypography.bodyLarge)
                .foregroundStyle(.white)
        }
    }

    // MARK: - Controls visibility

    private func reveal() {
        withAnimation(.easeInOut(duration: 0.2)) { areControlsVisible = true }
        scheduleHide()
    }

    /// Four seconds of no input hides them again — and the subtitle drops back down with them.
    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.2)) { areControlsVisible = false }
        }
    }

    private func seekOnceLoaded() async {
        // Poll rather than observe: `MPV_EVENT_FILE_LOADED` already clears `isBuffering`, and one extra
        // observer for a one-shot resume is more machinery than the wait is worth.
        for _ in 0..<100 {
            if !player.isBuffering {
                player.seek(to: startPositionSeconds)
                return
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    static func clock(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let total = Int(seconds)
        let s = total % 60, m = (total / 60) % 60, h = total / 3600
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}
#endif
