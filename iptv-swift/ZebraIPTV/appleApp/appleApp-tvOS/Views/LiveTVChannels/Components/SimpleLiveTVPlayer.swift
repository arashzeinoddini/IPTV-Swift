import SwiftUI
import UIKit


/// A UIView subclass that is permanently excluded from the tvOS focus system.
/// Without this, VLC's active video layer causes tvOS to keep snapping focus
/// back to the nearest focusable (the player tile Button) every time spatial
/// nav tries to move away — even with .focusable(false) on the SwiftUI side.
private final class NonFocusableView: UIView {
    override var canBecomeFocused: Bool { false }
    override var preferredFocusEnvironments: [UIFocusEnvironment] { [] }
}

struct SimpleLiveTVPlayer: UIViewRepresentable {
    let streamURL: URL
    let channelName: String
    @Binding var isPlaying: Bool
    @Binding var errorMessage: String?
    @Binding var hasRenderedFirstFrame: Bool
    /// When non-nil (1...5), parent should show "Retrying X/5" overlay. Nil when not retrying or after final error.
    @Binding var retryAttempt: Int?

    func makeUIView(context: Context) -> UIView {
        let containerView = NonFocusableView()
        containerView.backgroundColor = .black
        containerView.clipsToBounds = true
        containerView.isUserInteractionEnabled = false

        let player = MPVEngine()
        let videoView = NonFocusableView()
        videoView.backgroundColor = .black
        videoView.translatesAutoresizingMaskIntoConstraints = false
        videoView.isUserInteractionEnabled = false

        containerView.addSubview(videoView)

        
        NSLayoutConstraint.activate([
            videoView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            videoView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            videoView.topAnchor.constraint(equalTo: containerView.topAnchor),
            videoView.bottomAnchor.constraint(equalTo: containerView.bottomAnchor)
        ])

        player.drawable = videoView

        
        context.coordinator.player = player
        context.coordinator.videoView = videoView
        context.coordinator.hasRenderedFirstFrameBinding = $hasRenderedFirstFrame

        print("[SIMPLE LIVE TV] 🎬 Created player for \(channelName)")

        return containerView
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        if let videoView = context.coordinator.videoView {
            videoView.frame = uiView.bounds
        }

        // Always keep bindings fresh so coordinator callbacks write to current state.
        context.coordinator.isPlayingBinding = $isPlaying
        context.coordinator.errorMessageBinding = $errorMessage
        context.coordinator.hasRenderedFirstFrameBinding = $hasRenderedFirstFrame
        context.coordinator.retryAttemptBinding = $retryAttempt

        let currentURL = context.coordinator.currentURL
        if currentURL != streamURL {
            print("[SIMPLE LIVE TV] 📺 Starting playback: \(streamURL.absoluteString)")
            context.coordinator.currentURL = streamURL
            context.coordinator.startPlayback(
                url: streamURL,
                channelName: channelName,
                isPlaying: $isPlaying,
                errorMessage: $errorMessage,
                hasRenderedFirstFrame: $hasRenderedFirstFrame,
                retryAttempt: $retryAttempt
            )
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        print("[SIMPLE LIVE TV] 🛑 Dismantling player")
        coordinator.stop()
    }

    class Coordinator: NSObject {
        /// Doc: retry up to 3 times (M3U8 and MPEG-TS).
        static let maxRetries = 3
        /// Doc: incremental backoff — first retry 2s, second 4s, third 6s.
        private func retryDelayForAttempt(_ attempt: Int) -> TimeInterval {
            TimeInterval(2 * attempt)
        }

        var player: MPVEngine?
        var videoView: UIView?
        var currentURL: URL?
        var isPlayingBinding: Binding<Bool>?
        var errorMessageBinding: Binding<String?>?
        var hasRenderedFirstFrameBinding: Binding<Bool>?
        var retryAttemptBinding: Binding<Int?>?
        var firstFrameTimer: Timer?
        /// Fallback: some streams never set hasVideoOut; after this delay we hide the spinner if we're still playing.
        var firstFrameFallbackWorkItem: DispatchWorkItem?
        /// Unconditional fallback from play(): hide spinner after this delay even if watchdog never started (e.g. state stayed buffering).
        var playbackStartedFallbackWorkItem: DispatchWorkItem?
        var retryCount = 0
        var didReachPlayingOnce = false
        var pendingRetryWorkItem: DispatchWorkItem?
        var failureAlreadyScheduled = false

        /// `@MainActor` because `MPVEngine` is: libmpv's handle is driven from one thread and its event
        /// pump owns the other. Both call sites were already on main.
        @MainActor
        func startPlayback(
            url: URL,
            channelName: String,
            isPlaying: Binding<Bool>,
            errorMessage: Binding<String?>,
            hasRenderedFirstFrame: Binding<Bool>,
            retryAttempt: Binding<Int?>
        ) {
            self.isPlayingBinding = isPlaying
            self.errorMessageBinding = errorMessage
            self.hasRenderedFirstFrameBinding = hasRenderedFirstFrame
            self.retryAttemptBinding = retryAttempt

            pendingRetryWorkItem?.cancel()
            pendingRetryWorkItem = nil
            firstFrameFallbackWorkItem?.cancel()
            firstFrameFallbackWorkItem = nil
            playbackStartedFallbackWorkItem?.cancel()
            playbackStartedFallbackWorkItem = nil
            retryCount = 0
            didReachPlayingOnce = false
            failureAlreadyScheduled = false

            DispatchQueue.main.async {
                errorMessage.wrappedValue = nil
                hasRenderedFirstFrame.wrappedValue = false
                retryAttempt.wrappedValue = nil
            }

            guard let player = player else {
                print("[SIMPLE LIVE TV] ❌ No player available")
                DispatchQueue.main.async {
                    errorMessage.wrappedValue = "Player not initialized"
                    hasRenderedFirstFrame.wrappedValue = false
                }
                return
            }

            player.onStateChange = { [weak self] state in self?.handleState(state) }
            firstFrameTimer?.invalidate()
            firstFrameTimer = nil

            player.stop()

            playMedia(url: url, channelName: channelName)
        }

        private func playMedia(url: URL, channelName: String) {
            guard let player = player else { return }

            let media = MPVMedia(url: url)
            media.addOption("--network-caching=2000")
            media.addOption("--live-caching=2000")
            media.addOption("--http-user-agent=Mozilla/5.0 (AppleTV; CPU OS 15_0 like Mac OS X) AppleWebKit/605.1.15")
            media.addOption("--http-reconnect")
            media.addOption("--http-continuous")
            media.addOption("--http-referrer=")
            media.addOption("--no-http-forward-cookies")

            // Already on main — the engine is main-actor bound because libmpv's handle must be driven
            // from one thread while its event pump owns the other.
            MainActor.assumeIsolated {
                player.media = media
                print("[SIMPLE LIVE TV] ▶️ Starting playback\(retryCount > 0 ? " (retry \(retryCount)/\(Self.maxRetries))" : "")...")
                player.play()
            }

            // Unconditional fallback: hide spinner after 2s if we're not in error/stopped. Handles streams where
            // hasVideoOut never becomes true or the 1s check / delegate don't run the watchdog.
            playbackStartedFallbackWorkItem?.cancel()
            let playbackFallback = DispatchWorkItem { [weak self] in
                guard let self = self, let player = self.player else { return }
                DispatchQueue.main.async {
                    guard player.state != .error, player.state != .stopped else { return }
                    if self.hasRenderedFirstFrameBinding?.wrappedValue == false {
                        print("[SIMPLE LIVE TV] 🖼️ Playback fallback: hiding spinner after 2s (state=\(player.state.rawValue))")
                        self.hasRenderedFirstFrameBinding?.wrappedValue = true
                    }
                    self.playbackStartedFallbackWorkItem = nil
                }
            }
            playbackStartedFallbackWorkItem = playbackFallback
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: playbackFallback)

            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                guard let self = self, let player = self.player else { return }
                print("[SIMPLE LIVE TV] 📊 State: \(player.state.rawValue), isPlaying: \(player.isPlaying)")

                if player.state == .error {
                    self.scheduleRetryOrShowError(reason: "ERROR state")
                } else if player.isPlaying || player.state == .playing {
                    print("[SIMPLE LIVE TV] ✅ Playback confirmed!")
                    DispatchQueue.main.async {
                        self.retryAttemptBinding?.wrappedValue = nil
                        self.isPlayingBinding?.wrappedValue = true
                    }
                    self.didReachPlayingOnce = true
                    self.startFirstFrameWatchdog()
                } else if player.state == .stopped {
                    self.scheduleRetryOrShowError(reason: "stopped before playing")
                }
            }
        }

        private func scheduleRetryOrShowError(reason: String) {
            guard !failureAlreadyScheduled else { return }
            failureAlreadyScheduled = true
            pendingRetryWorkItem?.cancel()
            retryCount += 1

            if retryCount <= Self.maxRetries {
                print("[SIMPLE LIVE TV] 🔁 \(reason) — retry \(retryCount)/\(Self.maxRetries)")
                let attempt = retryCount
                DispatchQueue.main.async {
                    self.retryAttemptBinding?.wrappedValue = attempt
                    self.hasRenderedFirstFrameBinding?.wrappedValue = false
                }
                let delay = retryDelayForAttempt(retryCount)
                let work = DispatchWorkItem { [weak self] in
                    guard let self = self, let url = self.currentURL else { return }
                    self.failureAlreadyScheduled = false
                    self.playMedia(url: url, channelName: "")
                }
                pendingRetryWorkItem = work
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
            } else {
                print("[SIMPLE LIVE TV] ❌ All \(Self.maxRetries) retries exhausted — showing error")
                DispatchQueue.main.async {
                    self.retryAttemptBinding?.wrappedValue = nil
                    self.errorMessageBinding?.wrappedValue = "Connection error: The stream could not be loaded. Please try again or select a different channel."
                    self.hasRenderedFirstFrameBinding?.wrappedValue = false
                }
            }
        }

        private func startFirstFrameWatchdog() {
            firstFrameFallbackWorkItem?.cancel()
            firstFrameFallbackWorkItem = nil
            DispatchQueue.main.async {
                self.firstFrameTimer?.invalidate()
                let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] t in
                    guard let self = self, let player = self.player else { return }
                    if player.isPlaying, player.isPlaying {
                        self.hasRenderedFirstFrameBinding?.wrappedValue = true
                        t.invalidate()
                        self.firstFrameTimer = nil
                        self.firstFrameFallbackWorkItem?.cancel()
                        self.firstFrameFallbackWorkItem = nil
                        self.playbackStartedFallbackWorkItem?.cancel()
                        self.playbackStartedFallbackWorkItem = nil
                    }
                }
                RunLoop.main.add(timer, forMode: .common)
                self.firstFrameTimer = timer

                // Fallback: some streams never set hasVideoOut even when frames are visible. After 1.2s hide the spinner.
                let fallback = DispatchWorkItem { [weak self] in
                    guard let self = self, let player = self.player else { return }
                    DispatchQueue.main.async {
                        guard player.isPlaying else { return }
                        if self.hasRenderedFirstFrameBinding?.wrappedValue == false {
                            print("[SIMPLE LIVE TV] 🖼️ First frame fallback: hiding spinner (hasVideoOut=\(player.isPlaying))")
                            self.hasRenderedFirstFrameBinding?.wrappedValue = true
                        }
                        self.firstFrameTimer?.invalidate()
                        self.firstFrameTimer = nil
                        self.firstFrameFallbackWorkItem = nil
                        self.playbackStartedFallbackWorkItem?.cancel()
                        self.playbackStartedFallbackWorkItem = nil
                    }
                }
                self.firstFrameFallbackWorkItem = fallback
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: fallback)
            }
        }

        

        /// mpv's engine reports straight to this — VLCKit went through a `Notification` and a delegate.
        @MainActor
        func handleState(_ state: MPVEngine.State) {
            Task { @MainActor in
                print("[SIMPLE LIVE TV] 🔔 State changed to: \(state.rawValue)")

                if state == .error {
                    print("[SIMPLE LIVE TV] ❌ VLC reported ERROR state")
                    self.isPlayingBinding?.wrappedValue = false
                    self.scheduleRetryOrShowError(reason: "VLC ERROR state")
                } else if state == .playing {
                    print("[SIMPLE LIVE TV] ✅ VLC reported PLAYING state")
                    self.retryAttemptBinding?.wrappedValue = nil
                    self.errorMessageBinding?.wrappedValue = nil
                    self.isPlayingBinding?.wrappedValue = true
                    self.didReachPlayingOnce = true
                    self.startFirstFrameWatchdog()
                } else if state == .stopped {
                    print("[SIMPLE LIVE TV] ⚠️ VLC reported ENDED state")
                    self.isPlayingBinding?.wrappedValue = false
                    self.hasRenderedFirstFrameBinding?.wrappedValue = false
                    // Only retry on stopped if we never reached playing (e.g. stream failed to start)
                    if !self.didReachPlayingOnce {
                        self.scheduleRetryOrShowError(reason: "VLC STOPPED before playing")
                    }
                }
            }
        }

        func stop() {
            pendingRetryWorkItem?.cancel()
            pendingRetryWorkItem = nil
            firstFrameFallbackWorkItem?.cancel()
            firstFrameFallbackWorkItem = nil
            playbackStartedFallbackWorkItem?.cancel()
            playbackStartedFallbackWorkItem = nil
            DispatchQueue.main.async {
                self.firstFrameTimer?.invalidate()
                self.firstFrameTimer = nil
                self.retryAttemptBinding?.wrappedValue = nil
            }
            if let player {
                MainActor.assumeIsolated {
                    player.stop()
                    player.shutdown()
                }
            }
            player = nil
            videoView = nil
            currentURL = nil
            isPlayingBinding = nil
            errorMessageBinding = nil
            hasRenderedFirstFrameBinding = nil
            retryAttemptBinding = nil
        }
    }
}
