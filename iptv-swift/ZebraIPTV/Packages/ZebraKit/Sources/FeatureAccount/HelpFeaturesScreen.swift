import AVKit
import SwiftUI
import ZebraCore
import ZebraDesignSystem

/// Help & Features: the guide video on the left, its chapters on the right.
///
/// React's `HelpFeatures.screen.tsx`, and now actually its logic rather than an approximation of it.
///
/// ## The one idea the earlier version got wrong
///
/// The ladder is **not** a menu whose selection is remembered. Every visible state on this screen is a
/// function of one number — where playback is: `getChapterIndexForTime` returns the last chapter whose
/// `startTime` is at or before the current instant (`guide-playback.ts:5-15`). Picking a chapter, or
/// pressing Previous/Next, does not *select* anything; it seeks the video, and the ladder moves because
/// the clock moved (`:171-189`). That is why this screen plays the video inline instead of handing it to
/// the host player: a full-screen hand-off leaves the ladder with nothing to track, which is exactly the
/// concession the previous version had written into its own doc comment.
///
/// `AVPlayer` rather than anything in `Player/**`: that tree is frozen (ground rule 1) and is a VLC
/// stack for IPTV streams. The guide is one plain MP4, which is what AVKit is for.
///
/// ## Two states, one screen
///
/// `hasStarted` splits it (`:100`). Before: the branded panel, the ladder drawn entirely as *ahead*, and
/// a single `Start Guide`. After: the video, the live ladder, and Previous/Next. One-way.
public struct HelpFeaturesScreen: View {
    @State private var model: HelpFeaturesViewModel
    @State private var player = AVPlayer()
    private let logo: Image?
    @FocusState private var focus: Focus?

    /// The screen's focusable things, in the order they are laid out.
    private enum Focus: Hashable {
        case start
        case video
        case chapter(Int)
        case previous
        case next
    }

    /// - Parameter logo: the host's brand mark. Required rather than defaulted, for the reason
    ///   `ZebraLogo` records: an omission is invisible until someone looks at the screen.
    public init(model: HelpFeaturesViewModel, logo: Image?) {
        _model = State(wrappedValue: model)
        self.logo = logo
    }

    public var body: some View {
        VStack(spacing: 0) {
            header
            content
            controls
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(ZebraColors.background)
        // **Focus before the guide loads.** The rail holds focus when this screen is pushed, and while it
        // does the shell disables the content — a `@FocusState` write naming a disabled subtree is
        // dropped in silence (KI-54). Claimed synchronously here, in the frame the screen is built, which
        // is what Details and Subscription needed for the same reason.
        .task {
            if focus == nil { focus = .start }
            await model.load()
        }
        .entryFocus($focus, Focus.start)
        // React's, at `:144-154`: `START` before the guide runs, the **first chapter** once it does.
        .onChange(of: model.hasStarted) { _, started in
            guard started else { return }
            focus = .chapter(0)
        }
        .onChange(of: model.seekRequest) { _, _ in
            player.seek(to: CMTime(seconds: model.currentTime, preferredTimescale: 600))
            player.play()
        }
        .onDisappear { player.pause() }
    }

    // MARK: - Header

    /// The board's header, which is the settings pages' — title over a grey line of description. React's
    /// screen has the `h1` alone (`:210`); the board adds the description every other page in this
    /// section carries, so this uses the shared header rather than a second one that drifts.
    private var header: some View {
        SettingsPageHeader(
            title: AccountStrings.helpAndFeatures,
            description: AccountStrings.helpPageDescription
        )
    }

    // MARK: - Body

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading:
            message(HelpStrings.loading, tint: ZebraColors.textTertiary)
        case let .failed(text):
            message(text, tint: ZebraColors.destructiveFill)
        case let .loaded(guide):
            HStack(alignment: .top, spacing: HelpGuideMetrics.columnSpacing) {
                panel(guide)
                ladder(guide)
            }
            .frame(maxWidth: HelpGuideMetrics.bodyMaxWidth)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.top, SettingsPageMetrics.bodyTopPadding)
            .padding(.horizontal, HelpGuideMetrics.horizontalPadding)
        }
    }

    private func message(_ text: String, tint: Color) -> some View {
        Text(text)
            .zebraTextStyle(ZebraTypography.bodyLarge)
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - The left panel

    @ViewBuilder
    private func panel(_ guide: HelpFeaturesGuide) -> some View {
        VStack(spacing: HelpGuideMetrics.clockSpacing) {
            if model.hasStarted {
                video(guide)
                if model.duration > 0 {
                    // React's clock, and only once the player knows the length (`:297-301`).
                    Text("\(HelpGuideClock.text(model.currentTime)) / \(HelpGuideClock.text(model.duration))")
                        .zebraTextStyle(ZebraTypography.body)
                        .foregroundStyle(ZebraColors.textTertiary)
                }
            } else {
                brandPanel
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// The intro panel: the logo over the wordmark, in a bordered 16:9 box (`:224-227`).
    private var brandPanel: some View {
        VStack(spacing: HelpGuideMetrics.brandSpacing) {
            ZebraLogo(image: logo)
                .frame(width: HelpGuideMetrics.brandLogoSize, height: HelpGuideMetrics.brandLogoSize)
            Text(SettingsPageStrings.brandName)
                .zebraTextStyle(ZebraTypography.settingsBrandWordmark)
                .foregroundStyle(ZebraColors.textPrimary)
        }
        .frame(maxWidth: .infinity)
        .aspectRatio(HelpGuideMetrics.panelAspectRatio, contentMode: .fit)
        .background(
            RoundedRectangle(cornerRadius: HelpGuideMetrics.introCornerRadius, style: .continuous)
                .fill(ZebraColors.background.opacity(HelpGuideMetrics.panelFillOpacity))
        )
        .overlay(
            RoundedRectangle(cornerRadius: HelpGuideMetrics.introCornerRadius, style: .continuous)
                .strokeBorder(
                    ZebraColors.textPrimary.opacity(HelpGuideMetrics.introStrokeOpacity),
                    lineWidth: SettingsPageMetrics.brandCardStrokeWidth
                )
        )
    }

    /// The player, focusable, with Enter as play/pause — React's, at `:262-296`.
    private func video(_ guide: HelpFeaturesGuide) -> some View {
        Button {
            if player.timeControlStatus == .paused { player.play() } else { player.pause() }
        } label: {
            VideoPlayer(player: player)
                .disabled(true)
                .aspectRatio(HelpGuideMetrics.panelAspectRatio, contentMode: .fit)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(HelpVideoButtonStyle())
        .focused($focus, equals: .video)
        .task(id: guide.videoUrl) {
            guard let url = URL(string: guide.videoUrl) else { return }
            player.replaceCurrentItem(with: AVPlayerItem(url: url))
            observePlayer()
            if model.hasStarted { player.play() }
        }
    }

    /// `timeupdate` and `loadedmetadata`, as AVFoundation spells them (`:191-203`).
    ///
    /// The period is a quarter of a second rather than a frame: the ladder only changes when the clock
    /// crosses a chapter boundary, and a per-frame observer would write `@Observable` state sixty times a
    /// second for no visible difference — the shape of KI-40.
    private func observePlayer() {
        player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: HelpGuideMetrics.clockTick, preferredTimescale: 600),
            queue: .main
        ) { time in
            MainActor.assumeIsolated {
                model.report(time: time.seconds)
                if let item = player.currentItem {
                    model.report(duration: item.duration.seconds)
                }
            }
        }
    }

    // MARK: - The ladder

    private func ladder(_ guide: HelpFeaturesGuide) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: HelpGuideMetrics.rowSpacing) {
                ForEach(Array(guide.chapters.enumerated()), id: \.offset) { index, chapter in
                    HelpChapterRow(
                        title: chapter.title,
                        state: model.state(of: index),
                        // **Not focusable until the guide runs.** React swaps `IntroChapterLine` for
                        // `ChapterRow` at `:233` / `:310`, and only the latter is a button. A row that
                        // takes focus before there is a video to seek is a control that answers to
                        // nothing — focus-playbook rule 4.
                        isEnabled: model.hasStarted,
                        action: { model.seek(to: index) }
                    )
                    .focused($focus, equals: .chapter(index))
                }
            }

            Divider()
                .overlay(ZebraColors.textPrimary.opacity(HelpGuideMetrics.dividerOpacity))
                .padding(.vertical, HelpGuideMetrics.dividerSpacing)

            caption
        }
        .frame(width: HelpGuideMetrics.ladderWidth, alignment: .leading)
    }

    /// Under the divider: the intro's two lines before the guide runs, and the current chapter's title
    /// over its description once it does (`:237-240` / `:322-327`).
    @ViewBuilder
    private var caption: some View {
        VStack(alignment: .leading, spacing: HelpGuideMetrics.captionSpacing) {
            if model.hasStarted {
                Text(model.currentChapter?.title ?? "")
                    .zebraTextStyle(ZebraTypography.bodyLarge)
                    .foregroundStyle(ZebraColors.textPrimary)
                Text(model.currentChapter?.description ?? "")
                    .zebraTextStyle(ZebraTypography.brandCaption)
                    .foregroundStyle(ZebraColors.textSecondary)
            } else {
                Text(HelpStrings.introHeading)
                    .zebraTextStyle(ZebraTypography.rowTitle)
                    .foregroundStyle(ZebraColors.textPrimary)
                Text(HelpStrings.introSubheading)
                    .zebraTextStyle(ZebraTypography.brandCaption)
                    .foregroundStyle(ZebraColors.textPrimary)
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Controls

    @ViewBuilder
    private var controls: some View {
        if case .loaded = model.phase {
            HStack(spacing: HelpGuideMetrics.buttonSpacing) {
                if model.hasStarted {
                    // **Both buttons are the same variant**, and React says so: it asks for `primary` on
                    // Previous and `default` on Next (`:334`, `:344`), which this design system records
                    // as having identical class lists. The white `Next Chapter` on the board is that
                    // button holding **focus**, not a second style.
                    //
                    // React disables Previous on the first chapter (`:337`). `isEnabled` rather than
                    // removed: a control that vanishes moves the one beside it, and the row is centred.
                    FocusableButton(
                        HelpStrings.previousChapter,
                        variant: .default,
                        size: .large,
                        isEnabled: model.canGoPrevious,
                        action: model.goPrevious
                    )
                    .focused($focus, equals: .previous)

                    FocusableButton(
                        HelpStrings.nextChapter,
                        variant: .default,
                        size: .large,
                        isEnabled: model.canGoNext,
                        action: model.goNext
                    )
                    .focused($focus, equals: .next)
                } else {
                    FocusableButton(
                        HelpStrings.startGuide,
                        variant: .primary,
                        size: .large,
                        action: model.start
                    )
                    .focused($focus, equals: .start)
                }
            }
            .padding(.top, HelpGuideMetrics.controlsTopPadding)
            .padding(.bottom, HelpGuideMetrics.controlsBottomPadding)
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - One row

/// One line of the ladder: the bullet, then the title.
///
/// A `Button` even while disabled, so the two states are the same view in the same position and turning
/// the guide on cannot reshuffle the list — the identity rule S2 §4.3.3 applies here for the same reason
/// it applies to the hero's text column.
struct HelpChapterRow: View {
    let title: String
    let state: HelpChapterState
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: HelpGuideMetrics.bulletSpacing) {
                HelpChapterBullet(state: state)
                Text(title)
                    .zebraTextStyle(ZebraTypography.rowTitle)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(HelpChapterRowStyle(state: state))
        .disabled(!isEnabled)
    }
}

/// `bg-white/10` behind the focused row, and the title grey while the chapter is still ahead
/// (`HelpFeatures.screen.tsx:81-85`).
private struct HelpChapterRowStyle: ButtonStyle {
    let state: HelpChapterState

    func makeBody(configuration: Configuration) -> some View {
        HelpChapterRowBody(configuration: configuration, state: state)
    }

    private struct HelpChapterRowBody: View {
        let configuration: Configuration
        let state: HelpChapterState
        @Environment(\.isFocused) private var isFocused

        var body: some View {
            configuration.label
                .foregroundStyle(state == .ahead ? ZebraColors.textTertiary : ZebraColors.textPrimary)
                .padding(.horizontal, HelpGuideMetrics.rowHorizontalPadding)
                .padding(.vertical, HelpGuideMetrics.rowVerticalPadding)
                .background(
                    RoundedRectangle(cornerRadius: HelpGuideMetrics.rowCornerRadius, style: .continuous)
                        .fill(
                            ZebraColors.textPrimary
                                .opacity(isFocused ? HelpGuideMetrics.rowFocusFillOpacity : 0)
                        )
                )
                .animation(ZebraMotion.control, value: isFocused)
        }
    }
}

/// The three bullet states (`HelpFeatures.screen.tsx:26-44`).
///
/// **A passed chapter carries a tick.** The Figma board draws every inactive chapter as a hollow ring,
/// which would make the ladder show progress in one place only; React's three states are the answer the
/// owner chose — *"React is the source of truth."*
struct HelpChapterBullet: View {
    let state: HelpChapterState

    var body: some View {
        switch state {
        case .passed:
            Circle()
                .fill(ZebraColors.textPrimary)
                .frame(width: HelpGuideMetrics.bulletSize, height: HelpGuideMetrics.bulletSize)
                .overlay(
                    Image(systemName: "checkmark")
                        .font(.system(size: HelpGuideMetrics.bulletTickSize, weight: .heavy))
                        .foregroundStyle(ZebraColors.background)
                )
        case .current:
            Circle()
                .fill(ZebraColors.textPrimary)
                .frame(width: HelpGuideMetrics.bulletSize, height: HelpGuideMetrics.bulletSize)
                .overlay(
                    Circle()
                        .strokeBorder(
                            ZebraColors.textPrimary.opacity(HelpGuideMetrics.bulletRingOpacity),
                            lineWidth: HelpGuideMetrics.bulletStroke
                        )
                        .padding(-HelpGuideMetrics.bulletStroke)
                )
        case .ahead:
            Circle()
                .strokeBorder(
                    ZebraColors.textPrimary.opacity(HelpGuideMetrics.bulletAheadOpacity),
                    lineWidth: HelpGuideMetrics.bulletStroke
                )
                .frame(width: HelpGuideMetrics.bulletSize, height: HelpGuideMetrics.bulletSize)
        }
    }
}

/// The focus treatment on the video: a white ring, as React's `ring-2 ring-white` (`:274`). No scale —
/// a resampled video frame is worse than no growth at all.
private struct HelpVideoButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        HelpVideoBody(configuration: configuration)
    }

    private struct HelpVideoBody: View {
        let configuration: Configuration
        @Environment(\.isFocused) private var isFocused

        var body: some View {
            configuration.label
                .clipShape(RoundedRectangle(cornerRadius: HelpGuideMetrics.videoCornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: HelpGuideMetrics.videoCornerRadius, style: .continuous)
                        .strokeBorder(
                            ZebraColors.textPrimary.opacity(
                                isFocused ? 1 : HelpGuideMetrics.introStrokeOpacity
                            ),
                            lineWidth: isFocused
                                ? HelpGuideMetrics.videoFocusStroke
                                : SettingsPageMetrics.brandCardStrokeWidth
                        )
                )
                .animation(ZebraMotion.control, value: isFocused)
        }
    }
}

// MARK: - Strings

enum HelpStrings {
    /// `HelpFeatures.screen.tsx:217`.
    static let loading = "Loading…"
    static let loadFailed = "Failed to load the guide"
    /// `:18-19`.
    static let introHeading = "Getting Started With Zebra"
    static let introSubheading = "Learn How Zebra Works In A Few Minutes"
    /// `:252`, `:340`, `:350`.
    static let startGuide = "Start Guide"
    static let previousChapter = "Previous Chapter"
    static let nextChapter = "Next Chapter"
}
