import SwiftUI
import ZebraDesignSystem

struct VLCMetaButtons: View {
    @FocusState.Binding var focusedButton: MetaButton?

    let hasAudioTracks: Bool
    let hasSubtitleTracks: Bool
    let showPopup: Bool
    let activePopupType: MetaPopupType?
    let onButtonTap: (MetaButton) -> Void
    let onMoveToSeekBar: () -> Void
    let onBack: () -> Void
    let onUserInteraction: () -> Void
    let onPlayPause: () -> Void
    let contentTitle: String
    /// `S1 . E2 - "Episode Name"`, drawn **above** the title — or `nil` for a film, which has no such
    /// line. Built by the player from its metadata; see `VLCPlayerWrapperView.episodeLine`.
    let episodeLine: String?
    /// Runs the next episode, or `nil` when there is none — a movie, or the last episode of the last
    /// season. `nil` is what removes the button, exactly as it does in `PlayerInfoPanel`.
    let onNextEpisode: (() -> Void)?

    /// The board draws two lines here, not one: the episode over the series.
    ///
    /// Which is what the title needs to mean the series — a player showing one episode of one season had
    /// no way of saying which, and `contentTitle` is the series' name on every series path
    /// (`PlayerHandoff` sends the episode as `subtitle`/`episodeName`, never as `title`).
    private var titleRow: some View {
        VStack(alignment: .leading, spacing: Spacing.xxSmall) {
            if let episodeLine {
                Text(episodeLine)
                    .font(Font.sfPro(size: 28, weight: .regular))
                    .foregroundColor(ZebraIPTVTheme.Colors.textPrimary)
                    .lineLimit(1)
            }

            Text(contentTitle)
                .font(Font.sfPro(size: 48, weight: .bold))
                .foregroundColor(ZebraIPTVTheme.Colors.textPrimary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }


    var body: some View {
        HStack(spacing: Spacing.medium) {
            titleRow
            Spacer()

            // **Leading, and only for a series that has a next episode** — the Figma board draws the row
            // as next, subtitles, audio, which is also why audio moved to the trailing end. The board
            // shows it beside the other controls *as well as* in the info panel, and so does React
            // (`PlayerControls.tsx:374` and `InfoBar.tsx:137`); the panel alone was one press too deep to
            // find.
            if let onNextEpisode {
                PlayerMetaButton(
                    icon: "forward.end.fill",
                    isFocused: focusedButton == .nextEpisode,
                    isActive: false,
                    onTap: { onNextEpisode() }
                )
                .focused($focusedButton, equals: .nextEpisode)
                .allowsHitTesting(!showPopup)
                .onMoveCommand { direction in handleMoveCommand(direction, for: .nextEpisode) }
                .onExitCommand { onBack() }
                .onPlayPauseCommand { onMoveToSeekBar(); onPlayPause() }
                .onChange(of: focusedButton) { _ in
                    if focusedButton != nil { onUserInteraction() }
                }
            }

            PlayerMetaButton(
                icon: "captions.bubble",
                isFocused: focusedButton == .subtitle,
                isActive: activePopupType == .subtitle,
                onTap: { onButtonTap(.subtitle) }
            )
            .focused($focusedButton, equals: .subtitle)
            .allowsHitTesting(!showPopup)
            .onMoveCommand { direction in handleMoveCommand(direction, for: .subtitle) }
            // Always `onBack`. This used to move focus to the seek bar when no popup was open, which is
            // a third opinion about what Back means — the owner's rule has only two, and neither
            // mentions focus. The parent decides; this just reports the press.
            .onExitCommand { onBack() }
            .onPlayPauseCommand { onMoveToSeekBar(); onPlayPause() }
            .onChange(of: focusedButton) { _ in
                if focusedButton != nil { onUserInteraction() }
            }
            PlayerMetaButton(
                icon: "waveform.circle",
                isFocused: focusedButton == .audio,
                isActive: activePopupType == .audio,
                onTap: { onButtonTap(.audio) }
            )
            .focused($focusedButton, equals: .audio)
            .allowsHitTesting(!showPopup)
            .onMoveCommand { direction in handleMoveCommand(direction, for: .audio) }
            // Always `onBack`. This used to move focus to the seek bar when no popup was open, which is
            // a third opinion about what Back means — the owner's rule has only two, and neither
            // mentions focus. The parent decides; this just reports the press.
            .onExitCommand { onBack() }
            .onPlayPauseCommand { onMoveToSeekBar(); onPlayPause() }
            .onChange(of: focusedButton) { _ in
                if focusedButton != nil { onUserInteraction() }
            }

        }
        // **`minHeight`, not `height`.** The title is two lines now — the episode over the series — and
        // a hard 56 squeezed both of them against the seek bar below. The buttons still set the floor.
        .frame(minHeight: 56)
        .onAppear {
            
        }
    }

    private func handleMoveCommand(_ direction: MoveCommandDirection, for type: MetaButton) {
        

        let buttons = availableButtons
        

        guard !buttons.isEmpty else {
            
            return
        }

        guard let index = buttons.firstIndex(of: type) else {
            
            focusedButton = buttons.first
            return
        }

        
        let previousFocus = focusedButton

        switch direction {
        case .left where index > 0:
            
            focusedButton = buttons[index - 1]
            
        case .left:
            
            focusedButton = type
        case .right where index < buttons.count - 1:
            
            focusedButton = buttons[index + 1]
            
        case .right:
            
            focusedButton = type
        case .up:
            
            focusedButton = type
            
        case .down:
            
            onMoveToSeekBar()
        default:
            
            break
        }

        
        if focusedButton == nil {
            
            focusedButton = previousFocus
        }

        
    }

    private var availableButtons: [MetaButton] {
        MetaButton.row(hasNextEpisode: onNextEpisode != nil)
    }
}
