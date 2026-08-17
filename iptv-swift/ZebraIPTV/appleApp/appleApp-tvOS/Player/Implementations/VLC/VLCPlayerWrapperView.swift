import SwiftUI
import FeaturePlayerMPV
import ZebraCore
import FeatureHome
import ZebraDesignSystem


struct VLCPlayerWrapperView: View {
    let videoURL: String
    let sourceURL: String?
    let contentTitle: String
    let isBuffering: Bool
    let thumbnailURL: String?
    let startPositionMs: Int?
    let onDismiss: ((Int64, Int64, MediaInfo) -> Void)?
    let onProgressUpdate: ((Int64, Int64) -> Void)?
    let metadata: PlayerContentMetadata?
    let onNextEpisode: (() -> Void)?
    var  isSeason: Bool = false
    init(
        videoURL: String,
        sourceURL: String?,
        contentTitle: String,
        isBuffering: Bool,
        thumbnailURL: String?,
        startPositionMs: Int? = nil,
        onDismiss: ((Int64, Int64, MediaInfo) -> Void)? = nil,
        onProgressUpdate: ((Int64, Int64) -> Void)? = nil,
        metadata: PlayerContentMetadata? = nil,
        onNextEpisode: (() -> Void)? = nil,
        isSeason: Bool = false
    ) {
        self.videoURL = videoURL
        self.sourceURL = sourceURL
        self.contentTitle = contentTitle
        self.isBuffering = isBuffering
        self.thumbnailURL = thumbnailURL
        self.startPositionMs = startPositionMs
        self.onDismiss = onDismiss
        self.onProgressUpdate = onProgressUpdate
        self.metadata = metadata
        self.onNextEpisode = onNextEpisode
        self.isSeason = isSeason
    }

    @StateObject private var playerWrapper = VLCPlayerWrapper.shared
    @StateObject private var viewModel = VLCPlayerViewModelWrapper()
    @Environment(\.dismiss) private var dismiss

    
    @State private var isControlsVisible: Bool = true
    @State private var showMetaPopup: Bool = false
    @State private var metaPopupType: MetaPopupType?
    @State private var hideControlsTimer: Timer?
    @State private var showPlayerInfoPanel: Bool = false
    @State private var isAnyInfoPanelButtonFocused: Bool = false

    
    @FocusState private var isSeekBarFocused: Bool
    @FocusState private var focusedMetaButton: MetaButton?
    @FocusState private var focusedTrackIndex: Int?
    @FocusState private var isOverlayFocused: Bool
    @Namespace private var overlayFocusNamespace
    @State private var lastFocusedMetaButton: MetaButton?
    @State private var allowSeekBarFocus: Bool = false
    @State private var isTransitioningSeekToMeta: Bool = false
    @State private var preparedURL: String?
    @State private var playerViewID = UUID()
    @State private var isPlayerBuffering: Bool = false
    /// True from the moment `videoURL` changes until the new stream draws its first frame.
    ///
    /// **Next Episode is the only thing that changes a live player's URL**, and during the swap the
    /// buffering overlay preferred `lastRenderedFrame` — the last frame of the episode being *left* —
    /// and, once the teardown cleared it, nothing at all. So the switch read as the player closing.
    /// While this is true the overlay uses the artwork instead, which is the new episode's.
    @State private var isSwitchingStream: Bool = false
    @State private var firstFrameRendered: Bool = false
    @State private var vlcPlayerController: VLCPlayerViewController?
    @State private var lastPlayerError: String?
    @State private var hasCalledDismissCallback = false
    @State private var progressTimer: Timer?
    /// When Back was last acted on — see `handleBackPress`.
    @State private var lastBackPressAt: Date?

    var body: some View {
        ZStack {
            ZebraIPTVTheme.Colors.background
                .ignoresSafeArea()

            playerView

            // **Above the video, below the controls.** The controls draw their own gradient scrim, and a
            // subtitle painted over that would sit on top of the seek bar rather than lifting clear of
            // it. `MPVSubtitleOverlay` takes `isControlsVisible` for exactly that lift — 80 pt at rest,
            // 280 pt while the controls are up, which is the Flutter player's rule
            // (`responsive.dart:32-34`).
            MPVSubtitleOverlay(
                text: playerWrapper.subtitleText,
                areControlsVisible: isControlsVisible
            )
            .ignoresSafeArea()

            overlayInteraction
            controlsOverlay
            playerInfoPanelView
            bufferingIndicator
            // Error modal must be on top of everything — including the buffering overlay,
            // which stays visible (firstFrameRendered=false) when playback never starts.
            errorModal
                .zIndex(999)
        }
        .animation(.easeInOut(duration: 0.25), value: playerWrapper.showErrorModal)
        .animation(.easeInOut(duration: 0.25), value: playerWrapper.showError458Modal)
        .onAppear(perform: handleAppear)
        .onChange(of: isBuffering) { oldValue, newValue in
            handleBufferingChange(oldValue: oldValue, newValue: newValue)
        }
        .onChange(of: videoURL) { oldValue, newValue in
            handleVideoURLChange(oldValue: oldValue, newValue: newValue)
        }
        .onChange(of: focusedMetaButton) { _, newValue in
            if let newValue {
                lastFocusedMetaButton = newValue
            }
        }
        .onChange(of: isControlsVisible) { oldValue, newValue in
            
            if !oldValue && newValue && !showPlayerInfoPanel {
                
                focusedMetaButton = nil
                allowSeekBarFocus = true
                isSeekBarFocused = true
                isOverlayFocused = false  
            }
            
            else if oldValue && !newValue && !showPlayerInfoPanel {
                
                isSeekBarFocused = false
                allowSeekBarFocus = false
                focusedMetaButton = nil
                
                vlcPlayerController?.becomeFirstResponder()
                ensureOverlayImmediateFocus(reason: "controlsHidden")
            }
        }
        .onReceive(playerWrapper.$isBuffering) { isPlayerBuffering = $0 }
        .onReceive(playerWrapper.$firstFrameRendered) { firstFrameRendered = $0 }
        .onChange(of: firstFrameRendered) { _, rendered in
            if rendered { isSwitchingStream = false }
            if rendered {
                allowSeekBarFocus = true
                isSeekBarFocused = true
                resetHideControlsTimer()
            }
        }
        .onReceive(playerWrapper.$error) { err in
            if let err = err {
                if case let .source(message) = err {
                    lastPlayerError = message
                    
                }
            } else {
                lastPlayerError = nil
            }
        }
        .onReceive(playerWrapper.$showErrorModal) { showModal in
            guard showModal else { return }
            
            
            isSeekBarFocused = false
            allowSeekBarFocus = false
            focusedMetaButton = nil
            isOverlayFocused = false
            isControlsVisible = false
            hideControlsTimer?.invalidate()
            hideControlsTimer = nil
        }
        .onReceive(playerWrapper.$showError458Modal) { showModal in
            guard showModal else { return }
            isSeekBarFocused = false
            allowSeekBarFocus = false
            focusedMetaButton = nil
            isOverlayFocused = false
            isControlsVisible = false
            hideControlsTimer?.invalidate()
            hideControlsTimer = nil
        }
        .onReceive(playerWrapper.$errorMessage) { message in
            if let message = message {
                
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            
            dismissPlayer()
        }
        .onChange(of: viewModel.playbackState.isPlaying) { _, _ in
            reportProgress()
        }
        .onChange(of: viewModel.isScrubbing) { _, isScrubbing in
            if isScrubbing {
                // User started scrubbing — cancel the auto-hide timer immediately so
                // controls stay visible for as long as they're on the seek bar.
                hideControlsTimer?.invalidate()
                hideControlsTimer = nil
            } else {
                // User finished scrubbing — restart the auto-hide timer now.
                resetHideControlsTimer()
            }
        }
        .onDisappear(perform: handleDisappear)
        // **The press never reaches the responder chain, so this is where Back actually arrives.**
        //
        // `ZebraWindow.sendEvent` catches Menu *above everything* — above every `onExitCommand` in the
        // tree and above `pressesBegan`, because `sendEvent` runs before the event is dispatched into
        // the chain at all. It hands the press to the shell's `handleBack()`, which asks
        // `ZebraDismissStack` first. A view that does not register there is invisible to Back.
        //
        // The player never registered. That is why Esc on an open track picker left the player: the
        // press was answered by the shell, which knows nothing about a picker, while all four of the
        // player's own handlers sat waiting for an event that could not reach them. Unifying them was
        // right and changed nothing on its own — the ladder was correct and unreachable.
        //
        // One registration puts the whole ladder back in the path. `dismissTop()` deliberately does not
        // pop its entry, so a press that only closes the picker leaves the player registered for the
        // next one.
        .dismissRegistration { handleBackPress() }
        // Kept for the paths that do reach the chain — a press delivered while the window hook is not
        // installed, and the simulator's own Esc in some configurations. Both end in the same ladder,
        // and `handleBackPress` is idempotent per press because only one of them can win.
        .onExitCommand(perform: handleBackPress)
    }

    
    private var playerView: some View {
        
        VLCPlayerViewRepresentable(
            vlcControllerRef: $vlcPlayerController,
            playerWrapper: playerWrapper,
            onRemotePress: {
                
                onUserInteraction()
            },
            // This closure used to call `dismissPlayer()` unconditionally. It is one of four Back
            // handlers that all now ask `PlayerBackAction` — though in practice none of them sees the
            // press at all, because `ZebraWindow.sendEvent` catches Menu above the whole chain; see the
            // `dismissRegistration` on the body. `true` means handled, so the press stops here.
            onMenuPress: {
                handleBackPress()
                return true
            },
            shouldDeferPlayPause: {
                isSeekBarFocused
            },
            isSeekBarFocusedCallback: {
                isSeekBarFocused
            },
            areControlsVisibleCallback: {
                isControlsVisible
            },
            onSeekLeft: {
                viewModel.handleSeekAdjustment(delta: -0.01, reason: "Controller LEFT")
            },
            onSeekRight: {
                viewModel.handleSeekAdjustment(delta: 0.01, reason: "Controller RIGHT")
            }
        )
        .id(playerViewID)
        .ignoresSafeArea()
    }

    
    private var isShowingErrorModal: Bool {
        playerWrapper.showErrorModal || playerWrapper.showError458Modal
    }

    
    private var overlayInteraction: some View {
        
        
        let isFocusable = !isControlsVisible && !showPlayerInfoPanel && !isShowingErrorModal

        return Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .focusable(isFocusable)  
            .focused($isOverlayFocused)
            #if os(tvOS)
            
            .prefersDefaultFocus(isFocusable, in: overlayFocusNamespace)
            .focusScope(overlayFocusNamespace)
            #endif
            .onChange(of: isOverlayFocused) { oldValue, newValue in
                
                
                
                
                
                
            }
            .onMoveCommand { direction in
                
                
                ensureOverlayImmediateFocus(reason: "moveCommand-\(direction)")

                if direction == .down {
                    
                    
                    onUserInteraction()
                    enableSeekBarFocus()
                } else {
                    
                    
                    onUserInteraction()

                    
                    enableSeekBarFocus()
                }
            }
            .onPlayPauseCommand {
                
                ensureOverlayFocusForRemoteCommand()
                if !isControlsVisible {
                    
                    
                    viewModel.togglePlayPause()
                    
                    onUserInteraction()
                    return
                }

                
                if !isSeekBarFocused {
                    
                    
                    viewModel.togglePlayPause()
                }
                
                onUserInteraction()
            }
            #if os(tvOS)
            .onTapGesture {
                
                
                
                
                
                
                
                
                viewModel.togglePlayPause()
                
                onUserInteraction()
                
                
            }
            #endif
            .onAppear {
                resetHideControlsTimer()
            }
    }

    
    private var controlsOverlay: some View {
        GeometryReader { geometry in
            VStack {
                Spacer()

                if isControlsVisible && !showPlayerInfoPanel {
                    // **20, was `Spacing.medium` (16)** — owner, on the player: *"the gap between the
                    // main title and the buttons and the progress bar has to be 20 px; right now it is
                    // far too small."* It is the same stack that sets the seek bar's gap to the time
                    // row, and they read as one block, so both move together.
                    VStack(spacing: Self.controlsStackSpacing) {

                        VLCMetaButtons(
                            focusedButton: $focusedMetaButton,
                            hasAudioTracks: !viewModel.getMediaInfo().audioTracks.isEmpty,
                            hasSubtitleTracks: !viewModel.getMediaInfo().subtitleTracks.isEmpty,
                            showPopup: showMetaPopup,
                            activePopupType: metaPopupType,
                            onButtonTap: handleMetaButtonTap,
                            onMoveToSeekBar: moveToSeekBar,
                            onBack: handleMetaButtonBack,
                            onUserInteraction: onUserInteraction,
                            onPlayPause: handleMetaPlayPause,
                            contentTitle: contentTitle,
                            episodeLine: episodeLine,
                            onNextEpisode: onNextEpisode
                        )

                        VLCSeekBar(
                            seekProgress: $viewModel.seekProgress,
                            isFocused: $isSeekBarFocused,
                            allowFocus: $allowSeekBarFocus,
                            bufferProgress: viewModel.bufferProgress(videoURL: videoURL),
                            downloadGaps: nil,
                            expectedBytes: nil,
                            cachedRanges: viewModel.cachedRangeFractions(),
                            streamCacheActive: true,
                            onSeekAdjustment: { viewModel.handleSeekAdjustment(delta: $0, reason: $1) },
                            onCommitSeek: handleSeekBarCommit,
                            onJumpToProgress: viewModel.jumpToProgress,
                            onMoveUp: moveToMetaButtons,
                            onMoveDown: showPlayerInfoPanelFromSeekBar,
                            onBack: handleSeekBarBack
                        )
                        .onChange(of: isSeekBarFocused) { oldValue, newValue in
                            PlayerArrowPressInterceptor.shared.isSeekBarFocused = newValue
                            handleSeekBarFocusChange(oldValue: oldValue, newValue: newValue)
                        }

                        timeRow
                    }
                    .disabled(!firstFrameRendered)
                    .focusSection()
                    .padding(Spacing.large)
                    .frame(maxWidth: .infinity)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .overlay(alignment: .bottomTrailing) {
                        if showMetaPopup, let popupType = metaPopupType {
                            VLCTrackSelectionModal(
                                popupType: popupType,
                                audioTracks: viewModel.getMediaInfo().audioTracks,
                                subtitleTracks: viewModel.getMediaInfo().subtitleTracks,
                                deviceWidth: geometry.size.width,
                                focusedTrackIndex: $focusedTrackIndex,
                                onAudioTrackSelect: { trackId in
                                    viewModel.selectAudioTrack(trackId)
                                    rememberAudioChoice(trackId)
                                    reportProgress()
                                },
                                onSubtitleTrackSelect: { trackId in
                                    viewModel.selectSubtitleTrack(trackId)
                                    // **Only from here.** This closure is the track picker, so reaching it
                                    // means the user chose — which is the one thing worth remembering.
                                    // The auto-apply inside the wrapper must never write back, or a
                                    // stream missing the remembered language would quietly overwrite the
                                    // preference with "off" and lose it for every later episode. React
                                    // draws the same line (`player.store.ts:558-562`).
                                    rememberSubtitleChoice(trackId)
                                    reportProgress()
                                },
                                onDismiss: { dismissMetaPopup() },
                                onNavigateLeft: handlePopupNavigateLeft,
                                onNavigateRight: handlePopupNavigateRight
                            )
                            .offset(x: -Spacing.large, y: calculatePopupOffset())
                            .transition(.scale.combined(with: .opacity))
                        }
                    }
                }
            }
        }
    }

    
    private var titleRow: some View {
        HStack {
            Text(contentTitle)
                .font(Font.sfPro(size: 48, weight: .bold))
                .foregroundColor(ZebraIPTVTheme.Colors.textPrimary)
            Spacer()
            
        }
    }

    
    private var timeRow: some View {
        GeometryReader { geometry in
            HStack(alignment: .center) {
                HStack(spacing: Spacing.small) {
                    Text(formattedTime(seconds: currentSeconds))
                        .font(Font.sfPro(size: 23, weight: .bold))
                        .foregroundColor(ZebraIPTVTheme.Colors.textPrimary)

                    ZStack {
                        if let dir = viewModel.seekDirection {
                            // User is actively pressing left/right — show FF/rewind arrow
                            Image(systemName: dir == "right" ? "forward.fill" : "backward.fill")
                                .font(Font.sfPro(size: 23, weight: .bold))
                                .foregroundColor(ZebraIPTVTheme.Colors.textPrimary)
                                .transition(.opacity.combined(with: .scale))
                        } else if viewModel.isBufferingAfterSeek {
                            ProgressView()
                                .scaleEffect(0.8)
                                .progressViewStyle(CircularProgressViewStyle())
                                .foregroundStyle(ZebraIPTVTheme.Colors.textPrimary)
                                .transition(.opacity.combined(with: .scale))
                        } else if !viewModel.playbackState.isPlaying {
                            Image(systemName: "pause.circle.fill")
                                .font(Font.sfPro(size: 23, weight: .bold))
                                .foregroundColor(ZebraIPTVTheme.Colors.textPrimary)
                                .transition(.opacity.combined(with: .scale))
                        }
                    }
                    .frame(width: 28, height: 28)
                    .animation(.easeInOut(duration: 0.15), value: viewModel.seekDirection)
                    .animation(.easeInOut(duration: 0.3), value: viewModel.playbackState.isPlaying)
                    .animation(.easeInOut(duration: 0.3), value: viewModel.isBufferingAfterSeek)
                }
                .fixedSize()
                .offset(x: currentTimeLabelOffset(totalWidth: geometry.size.width))

                Spacer()

                Text(formattedTime(seconds: durationSeconds))
                    .font(Font.sfPro(size: 23, weight: .bold))
                    .foregroundColor(ZebraIPTVTheme.Colors.textSecondary)
            }
        }
        .frame(height: 30)
    }

    
    private var bufferingIndicator: some View {
        Group {
            // Never show the buffering overlay while an error modal is visible — the modal
            // sits on top in z-order but the buffering spinner dims the screen behind it.
            if !isShowingErrorModal && ((!firstFrameRendered) || isPlayerBuffering || viewModel.isBufferingAfterSeek || playerWrapper.isLoadingSegment || playerWrapper.isWaitingForSegmentRestart || viewModel.soughtBeyondBufferInProgress) {
                ZStack {
                    
                    
                    
                    // `!isSwitchingStream`: mid-swap the last frame belongs to the previous episode.
                    if !isSwitchingStream, let lastFrame = playerWrapper.lastRenderedFrame {
                        Image(uiImage: lastFrame)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .clipped()
                            .overlay(ZebraIPTVTheme.Colors.background.opacity(0.3))
                            .ignoresSafeArea()
                    } else if let thumbnailURL = thumbnailURL, let url = URL(string: thumbnailURL) {
                        AsyncImage(url: url) { image in
                            image
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .clipped()
                                .overlay(
                                    ZebraIPTVTheme.Colors.background.opacity(0.5)
                                )
                        } placeholder: {
                            ZebraIPTVTheme.Colors.background
                        }
                        .ignoresSafeArea()
                    }

                    // **The Flutter player's spinner, not the system's.** All three clients show the
                    // same ring while a stream stalls — it comes from the web client's
                    // `BufferingSpinner.tsx` through `buffering_spinner.dart`.
                    //
                    // The title and the "Loading video..." line that used to sit here are gone with it:
                    // Flutter shows the ring and one label, and the title is already on the controls
                    // overlay a moment later. Retries keep their own wording, which is the only thing
                    // this state has to say that the user cannot see for themselves.
                    MPVBufferingSpinner(
                        isRetrying: playerWrapper.retryStatusMessage != nil,
                        retryCount: playerWrapper.downloaderRetryCount,
                        maxRetries: playerWrapper.maxDownloaderRetries
                    )
                }
            }
        }
    }

    
    
    
    
    private var errorModal: some View {
        ZStack {
            if playerWrapper.showErrorModal {
                // Use errorMessage if set; fall back to a generic message so the modal
                // always appears even if errorMessage was cleared by a race condition.
                let message = playerWrapper.errorMessage
                    ?? "The stream could not be played. Please try again."
                ErrorModalView(
                    title: "Provider playlist is not responding",
                    message: message,
                    primaryButtonTitle: "Retry",
                    onPrimary: { retryPlayback() },
                    secondaryButtonTitle: "Switch version",
                    onSecondary: { dismissErrorModal() }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
        }
    }

    
    private var playerInfoPanelView: some View {
        Group {
            if showPlayerInfoPanel {
                PlayerInfoPanel(
                    metadata: metadata ?? PlayerContentMetadata(
                        title: contentTitle,
                        description: nil,
                        thumbnailUrl: thumbnailURL,
                        contentType: .movie
                    ),
                    isAnyButtonFocused: $isAnyInfoPanelButtonFocused,
                    onPlayFromBeginning: handlePlayFromBeginning,
                    onNextEpisode: onNextEpisode,
                    onMore: handleMoreInfo,
                    onDismiss: dismissPlayerInfoPanel
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    
    /// Stores the user's manual subtitle pick for this title.
    ///
    /// Language and title, never the id: mpv's `sid` is positional and changes between episodes of the
    /// same series and between two versions of the same film, so a remembered id would select whatever
    /// happened to sit in that slot. All three clients agree on this.
    private func rememberSubtitleChoice(_ trackId: Int?) {
        guard let key = metadata?.subtitlePreferenceKey else { return }

        let preference: SubtitlePreference
        if let trackId, let track = viewModel.getMediaInfo().subtitleTracks.first(where: { $0.id == trackId }) {
            preference = SubtitlePreference(off: false, language: track.language, title: track.title)
        } else {
            // No id — the picker's *Off* row. A remembered off is a choice, not the absence of one.
            preference = SubtitlePreference(off: true)
        }

        SubtitlePreferenceStore.save(preference, for: key, in: FeedGraph.shared.queryClient)
    }

    /// Stores the user's manual audio pick for this title. Language and title, never the id — same
    /// reason as the subtitle: mpv's `aid` is positional.
    ///
    /// A track carrying neither a language nor a name is not stored at all: there would be nothing to
    /// match on next time, and an empty preference would only mask the absence of a real one.
    private func rememberAudioChoice(_ trackId: Int) {
        guard let key = metadata?.subtitlePreferenceKey,
              let track = viewModel.getMediaInfo().audioTracks.first(where: { $0.id == trackId }),
              let preference = AudioTrackPreference(
                  language: track.language,
                  title: track.title,
                  requiringSomething: true
              )
        else { return }

        SubtitlePreferenceStore.save(preference, for: key, in: FeedGraph.shared.queryClient)
    }

    private func handleAppear() {
        registerArrowPressInterceptor()

        // **Before `teardown`/`prepare`, because `slang` is read when the engine initialises.** Naming
        // the remembered language up front lets mpv select that track as the file opens; setting `sid`
        // afterwards would work too, but only by flushing the demuxer cache and re-reading — the stall
        // that shows as a black frame. See `MPVEngine.preferredSubtitleLanguage`.
        let preferenceKey = metadata?.subtitlePreferenceKey
        playerWrapper.preferredSubtitle = SubtitlePreferenceStore.preference(
            for: preferenceKey,
            in: FeedGraph.shared.queryClient
        )
        playerWrapper.preferredAudio = SubtitlePreferenceStore.audioPreference(
            for: preferenceKey,
            in: FeedGraph.shared.queryClient
        )

        playerViewID = UUID()
        playerWrapper.teardown()
        viewModel.stop()
        preparedURL = nil
        firstFrameRendered = false
        isPlayerBuffering = true

        UIApplication.shared.isIdleTimerDisabled = true
        
        startProgressTimer()

        isControlsVisible = true
        allowSeekBarFocus = false
        isSeekBarFocused = false

        if !isBuffering && !videoURL.isEmpty {
            Task {
                guard preparedURL != videoURL else { return }
                try? await viewModel.prepare(url: videoURL, sourceURL: sourceURL, startPositionMs: startPositionMs)
                preparedURL = videoURL
            }
        }
    }

    private func handleBufferingChange(oldValue: Bool, newValue: Bool) {
        if oldValue && !newValue && !videoURL.isEmpty && !viewModel.hasStartedPlayback {
            Task {
                guard preparedURL != videoURL else { return }
                try? await viewModel.prepare(url: videoURL, sourceURL: sourceURL, startPositionMs: startPositionMs)
                preparedURL = videoURL
            }
        }
    }

    private func handleVideoURLChange(oldValue: String, newValue: String) {
        guard !newValue.isEmpty, oldValue != newValue else { return }
        // Set before the hop, so the overlay covers the teardown rather than the frame after it.
        isSwitchingStream = true
        Task {
            
            playerViewID = UUID()
            playerWrapper.teardown()
            viewModel.stop()
            viewModel.cleanup()
            preparedURL = nil
            firstFrameRendered = false
            isPlayerBuffering = true
            try? await viewModel.prepare(url: newValue, sourceURL: sourceURL, startPositionMs: startPositionMs)
            preparedURL = newValue
        }
    }

    private func unregisterArrowPressInterceptor() {
        PlayerArrowPressInterceptor.shared.isSeekBarFocused = false
        PlayerArrowPressInterceptor.shared.onPressBegan = nil
        PlayerArrowPressInterceptor.shared.onPressRepeat = nil
        PlayerArrowPressInterceptor.shared.onPressEnded = nil
    }

    private func registerArrowPressInterceptor() {
        let seek: (Bool, Bool) -> Void = { isRight, isRepeat in
            if isRight {
                viewModel.handleSeekAdjustment(delta: 0.01, reason: "Interceptor RIGHT", isRepeat: isRepeat)
            } else {
                viewModel.handleSeekAdjustment(delta: -0.01, reason: "Interceptor LEFT", isRepeat: isRepeat)
            }
        }

        PlayerArrowPressInterceptor.shared.onPressBegan = { isRight in
            guard !showPlayerInfoPanel, !isShowingErrorModal else { return false }
            guard PlayerArrowPressInterceptor.shared.isSeekBarFocused else { return false }
            print("🕹️ [INTERCEPTOR] \(isRight ? "RIGHT" : "LEFT") began")
            onUserInteraction()
            seek(isRight, false)  // initial press → always +10s
            return true
        }

        PlayerArrowPressInterceptor.shared.onPressRepeat = { isRight in
            guard !showPlayerInfoPanel, !isShowingErrorModal else { return }
            guard PlayerArrowPressInterceptor.shared.isSeekBarFocused else { return }
            seek(isRight, true)   // repeat while held → accelerate 20, 30 … 90s
        }

        PlayerArrowPressInterceptor.shared.onPressEnded = { _ in
            // step index reset is handled by the 1s timer in VLCPlayerViewModelWrapper
        }
    }

    private func handleDisappear() {
        unregisterArrowPressInterceptor()

        
        if !hasCalledDismissCallback {
            hasCalledDismissCallback = true

            let currentPositionMs = viewModel.playbackState.position
            let durationMs = viewModel.playbackState.duration
            let currentPositionSec = Int64(currentPositionMs / 1000)
            let durationSec = Int64(durationMs / 1000)

            
            

            if let callback = onDismiss {
                
                callback(currentPositionSec, durationSec, viewModel.getMediaInfo())
                
            } else {
                
            }
        } else {
            
        }

        viewModel.stop()
        viewModel.cleanup()
        preparedURL = nil
        firstFrameRendered = false
        isPlayerBuffering = false
        playerWrapper.teardown()
        UIApplication.shared.isIdleTimerDisabled = false
        hideControlsTimer?.invalidate()
        hideControlsTimer = nil
        progressTimer?.invalidate()
        progressTimer = nil
        
    }

    
    private func handleSeekBarFocusChange(oldValue: Bool, newValue: Bool) {
        
        if newValue {
            viewModel.beginScrubbing()
            onUserInteraction()
        } else {
            
            if isTransitioningSeekToMeta {
                
                isTransitioningSeekToMeta = false
                viewModel.endScrubbing(isTransitioningToMeta: true)
                return
            }

            
            DispatchQueue.main.async {
                

                
                if focusedMetaButton != nil {
                    
                    viewModel.endScrubbing(isTransitioningToMeta: true)
                    return
                }

                
                if viewModel.checkSeekFocusBounce() {
                    
                    allowSeekBarFocus = true
                    isSeekBarFocused = true
                    return
                }

                
                viewModel.endScrubbing(isTransitioningToMeta: false)
            }
        }
    }

    private func handleSeekBarCommit() {
        if viewModel.isScrubbing && viewModel.hasSeekDelta {
            viewModel.commitSeek()
            reportProgress()
        } else {
            viewModel.togglePlayPause()
        }
    }

    /// The seek bar's own Back, which reaches this before the root's `onExitCommand` does.
    ///
    /// Same outcome as `handleBackPress` on visible controls, and delegating says so — when these were two
    /// bodies they could drift, and Back landing in one place or the other depending on focus is exactly
    /// the class of bug that was here.
    private func handleSeekBarBack() {
        isSeekBarFocused = false
        handleBackPress()
    }

    /// The gap above and below the seek bar — see `controlsOverlay`.
    private static let controlsStackSpacing: CGFloat = 20

    private func moveToMetaButtons() {
        let buttons = availableMetaButtons
        if let firstButton = buttons.first {
            
            isTransitioningSeekToMeta = true
            allowSeekBarFocus = false
            
            focusedMetaButton = firstButton
        }
    }

    private func moveToSeekBar() {
        focusedMetaButton = nil
        allowSeekBarFocus = true
        isSeekBarFocused = true
        onUserInteraction()
    }

    private func enableSeekBarFocus() {
        allowSeekBarFocus = true
        isSeekBarFocused = true
        onUserInteraction()
    }

    
    /// `S1 . E2 - "Episode Name"` for the row above the title, or `nil` for anything that is not an
    /// episode. The board's punctuation, which is not the `S1 · E2 — "…"` the *hand-off* builds for its
    /// own `subtitle` field — that one is shown by the info panel, this one by the controls.
    private var episodeLine: String? {
        guard let metadata,
              let season = metadata.seasonNumber,
              let episode = metadata.episodeNumber
        else { return nil }

        let stem = "S\(season) . E\(episode)"
        guard let name = metadata.episodeTitle, !name.isEmpty else { return stem }
        return "\(stem) - \u{201C}\(name)\u{201D}"
    }

    private func handleMetaButtonTap(_ type: MetaButton) {
        metaPopupType = type == .audio ? .audio : .subtitle
        focusedMetaButton = type
        showMetaPopup = true
        focusedTrackIndex = -1
        onUserInteraction()
    }

    private func handleMetaPlayPause() {
        moveToSeekBar()
        onUserInteraction()
        viewModel.togglePlayPause()
    }

    /// Back with focus on one of the meta buttons.
    ///
    /// Delegates like every other entry point. It used to fork on `showMetaPopup` and otherwise move
    /// focus to the seek bar — so from the meta buttons, Back neither closed the controls nor left. Four
    /// handlers with four opinions is how Back ended up doing something different depending on where
    /// focus happened to be; there is one opinion now, in `PlayerBackAction`.
    private func handleMetaButtonBack() {
        handleBackPress()
    }

    private func dismissMetaPopup(restoreFocus: Bool = true) {
        let lastPopupType = metaPopupType
        showMetaPopup = false
        metaPopupType = nil
        focusedTrackIndex = nil

        
        if restoreFocus {
            switch lastPopupType {
            case .audio:
                if availableMetaButtons.contains(.audio) {
                    focusedMetaButton = .audio
                }
            case .subtitle:
                if availableMetaButtons.contains(.subtitle) {
                    focusedMetaButton = .subtitle
                }
            case .none:
                break
            }
        }

        
        resetHideControlsTimer()
    }

    private func handlePopupNavigateLeft() {
        
        let buttons = availableMetaButtons
        guard let currentType = metaPopupType else { return }

        
        let currentButton: MetaButton = currentType == .audio ? .audio : .subtitle
        guard let currentIndex = buttons.firstIndex(of: currentButton) else { return }

        
        if currentIndex > 0 {
            let previousButton = buttons[currentIndex - 1]
            

            
            dismissMetaPopup(restoreFocus: false)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                focusedMetaButton = previousButton
                handleMetaButtonTap(previousButton)
            }
        } else {
            
        }
    }

    private func handlePopupNavigateRight() {
        
        let buttons = availableMetaButtons
        guard let currentType = metaPopupType else { return }

        
        let currentButton: MetaButton = currentType == .audio ? .audio : .subtitle
        guard let currentIndex = buttons.firstIndex(of: currentButton) else { return }

        
        if currentIndex < buttons.count - 1 {
            let nextButton = buttons[currentIndex + 1]
            

            
            dismissMetaPopup(restoreFocus: false)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                focusedMetaButton = nextButton
                handleMetaButtonTap(nextButton)
            }
        } else {
            
        }
    }

    
    /// Back, decided by `PlayerBackAction` — the shape Flutter uses (`player_page_platform.dart:1592`).
    ///
    /// **What was here before had a hole.** Two branches sat above the controls check and keyed off focus:
    /// `isSeekBarFocused` sent Back down a separate path, and `focusedMetaButton != nil` returned having
    /// done *nothing at all*. That second one is the reported bug. Opening the controls puts focus on the
    /// seek bar and one Down moves it to the meta buttons, so for most of the time the controls are up,
    /// Back neither closed them nor left the player — it was simply dead. Flutter has no focus branch, and
    /// the rule the owner stated has no room for one, so the decision now takes only what is on screen.
    /// **One press, one rung.**
    ///
    /// Four things can deliver Back to this screen — the root `onExitCommand`, the track modal's own,
    /// the seek bar's, and `VLCPlayerViewController.pressesBegan` — and making them all call *this*
    /// function was only half a fix. They now agree about what Back means, but if two of them see the
    /// same press the ladder advances twice: the picker closes and the controls hide together, or the
    /// controls hide and the player exits. Three deliveries and an open picker exits outright, which is
    /// what the owner kept seeing.
    ///
    /// A press cannot be identified across those four paths — SwiftUI's `onExitCommand` carries no event
    /// — so the guard is temporal: a second Back inside `backPressCoalescingWindow` is the same press
    /// arriving again, not the user pressing twice. 300 ms is far longer than the few milliseconds
    /// separating two deliveries of one event and far shorter than a deliberate double-press.
    private func handleBackPress() {
        let now = Date()
        if let last = lastBackPressAt, now.timeIntervalSince(last) < Self.backPressCoalescingWindow {
            print("⏮️ [VLC] Back ignored — same press, \(Int(now.timeIntervalSince(last) * 1000))ms after the first")
            return
        }
        lastBackPressAt = now

        print("⏮️ [VLC] Back — infoPanel=\(showPlayerInfoPanel) popup=\(showMetaPopup) "
              + "controls=\(isControlsVisible) → \(PlayerBackAction.resolve(isInfoPanelVisible: showPlayerInfoPanel, isMetaPopupVisible: showMetaPopup, areControlsVisible: isControlsVisible))")

        switch PlayerBackAction.resolve(
            isInfoPanelVisible: showPlayerInfoPanel,
            isMetaPopupVisible: showMetaPopup,
            areControlsVisible: isControlsVisible
        ) {
        case .closeInfoPanel:
            dismissPlayerInfoPanel()
        case .closeMetaPopup:
            dismissMetaPopup()
        case .hideControls:
            hideControls()
        case .exit:
            dismissPlayer()
        }
    }

    /// Hides the transport controls. The focus teardown — seek bar, meta button, `allowSeekBarFocus` — is
    /// `.onChange(of: isControlsVisible)`'s job, so this only has to stop the auto-hide timer from firing
    /// into a bar that is already gone.
    /// How long after acting on Back a further Back is treated as the same press.
    static let backPressCoalescingWindow: TimeInterval = 0.3

    private func hideControls() {
        isControlsVisible = false
        hideControlsTimer?.invalidate()
        hideControlsTimer = nil
        allowSeekBarFocus = false
    }

    private func dismissPlayer() {
        if !hasCalledDismissCallback {
            hasCalledDismissCallback = true
            let currentPositionMs = viewModel.playbackState.position
            let durationMs = viewModel.playbackState.duration
            let currentPositionSec = Int64(currentPositionMs / 1000)
            let durationSec = Int64(durationMs / 1000)
            if let callback = onDismiss {
                callback(currentPositionSec, durationSec, viewModel.getMediaInfo())
            }
        }
        viewModel.stop()
        viewModel.cleanup()
        playerWrapper.teardown()
        dismiss()
    }

    
    private func dismissError458Modal() {
        withAnimation {
            playerWrapper.showError458Modal = false
        }
        dismissPlayer()
    }

    private func retryPlaybackAfter458() {
        withAnimation {
            playerWrapper.showError458Modal = false
        }
        
        guard !videoURL.isEmpty else { return }
        let currentURL = videoURL
        Task { @MainActor in
            try? await viewModel.prepare(url: currentURL, sourceURL: sourceURL, startPositionMs: startPositionMs)
        }
    }
    
    private func dismissErrorModal() {
        withAnimation {
            playerWrapper.showErrorModal = false
        }
        dismissPlayer()
    }
    
    private func retryPlayback() {
        withAnimation {
            playerWrapper.showErrorModal = false
        }
        
        guard !videoURL.isEmpty else { return }
        let currentURL = videoURL
        Task { @MainActor in
            
            
            try? await viewModel.prepare(url: currentURL, sourceURL: sourceURL, startPositionMs: startPositionMs)
        }
    }

    private func onUserInteraction() {
        
        
        
        
        
        isControlsVisible = true
        
        
        resetHideControlsTimer()
        
        
    }

    private func resetHideControlsTimer() {
        hideControlsTimer?.invalidate()
        hideControlsTimer = nil
        guard firstFrameRendered else { return }
        guard !viewModel.isScrubbing else { return }
        hideControlsTimer = Timer.scheduledTimer(withTimeInterval: 10.0, repeats: false) { _ in
            Task { @MainActor in
                if self.showMetaPopup {
                    return
                }
                self.isControlsVisible = false
                self.isSeekBarFocused = false
                self.allowSeekBarFocus = false
                self.focusedMetaButton = nil
            }
        }
    }

    private func ensureOverlayImmediateFocus(reason: String) {
        
        isOverlayFocused = true
        
        DispatchQueue.main.async {
            isOverlayFocused = true
            
        }
    }

    private func ensureOverlayFocusForRemoteCommand() {
        
        guard !isControlsVisible, !showPlayerInfoPanel else { return }
        ensureOverlayImmediateFocus(reason: "remoteCommand")
    }

    private func calculatePopupOffset() -> CGFloat {
        
        
        
        
        let metaButtonsHeight: CGFloat = 56 + Spacing.medium
        let seekBarHeight: CGFloat = 40 + Spacing.medium
        let timeRowHeight: CGFloat = 40 + Spacing.medium

        
        return -(metaButtonsHeight + seekBarHeight + timeRowHeight + Spacing.medium)
    }

    /// The same list the row draws — see `MetaButton.row`. This used to be its own `[.audio, .subtitle]`
    /// and that is what made focus land on one button and move to another.
    private var availableMetaButtons: [MetaButton] {
        MetaButton.row(hasNextEpisode: onNextEpisode != nil)
    }

    private var durationSeconds: Double {
        Double(viewModel.playbackState.duration) / 1000.0
    }

    private var currentSeconds: Double {
        Double(viewModel.displayedPositionMs) / 1000.0
    }

    private func formattedTime(seconds: Double) -> String {
        guard seconds.isFinite else { return "00:00" }
        let totalSeconds = max(0, Int(seconds.rounded()))
        let minutes = totalSeconds / 60
        let secs = totalSeconds % 60
        return String(format: "%02d:%02d", minutes, secs)
    }

    private func currentTimeLabelOffset(totalWidth: CGFloat) -> CGFloat {
        let clampedProgress = min(max(viewModel.seekProgress, 0), 1)
        let labelWidth: CGFloat = 80
        let available = totalWidth - labelWidth - 40
        return max(0, min(available, available * CGFloat(clampedProgress)))
    }

    

    private func showPlayerInfoPanelFromSeekBar() {
        
        withAnimation {
            showPlayerInfoPanel = true
        }
        
        isSeekBarFocused = false
        allowSeekBarFocus = false
        
        onUserInteraction()
    }

    private func dismissPlayerInfoPanel() {
        
        withAnimation {
            showPlayerInfoPanel = false
        }
        
        allowSeekBarFocus = true
        isSeekBarFocused = true
        onUserInteraction()
    }

    private func handlePlayFromBeginning() {
        
        dismissPlayerInfoPanel()
        
        playerWrapper.seekTo(positionMs: 0)
        
        if !playerWrapper.playbackState.isPlaying {
            playerWrapper.play()
        }
    }

    

    private func reportProgress() {
        let durationMs = viewModel.playbackState.duration
        guard durationMs > 0 else { return }
        let currentPositionSec = viewModel.displayedPositionMs / 1000
        let durationSec = Int64(durationMs / 1000)
        onProgressUpdate?(currentPositionSec, durationSec)
    }

    private func startProgressTimer() {
        progressTimer?.invalidate()
        progressTimer = Timer.scheduledTimer(withTimeInterval: 30.0, repeats: true) { _ in
            Task { @MainActor in
                self.reportProgress()
            }
        }
    }

    private func handleMoreInfo() {
        

        
        let currentPositionMs = viewModel.playbackState.position
        let durationMs = viewModel.playbackState.duration
        let currentPositionSec = Int64(currentPositionMs / 1000)
        let durationSec = Int64(durationMs / 1000)

        if !hasCalledDismissCallback {
            hasCalledDismissCallback = true
            onDismiss?(currentPositionSec, durationSec, viewModel.getMediaInfo())
        }
        viewModel.stop()
        viewModel.cleanup()
        playerWrapper.teardown()
        dismiss()
    }
}

#Preview {
    VLCPlayerWrapperView(
        videoURL: "https://example.com/video.mkv",
        sourceURL: nil,
        contentTitle: "Preview",
        isBuffering: false,
        thumbnailURL: nil
    )
}
