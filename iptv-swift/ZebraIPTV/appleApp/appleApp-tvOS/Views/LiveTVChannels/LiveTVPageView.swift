import SwiftUI
import FeatureLiveTV
import FeatureAuth
import ZebraCore
import FeatureHome

// ─────────────────────────────────────────────────────────────────────────────
// MARK: - Button styles
// ─────────────────────────────────────────────────────────────────────────────

/// ButtonStyle that replicates FocusableCardButtonStyle's border + glow focus look
/// without imposing a fixed frame size — used for the live preview tile.

struct LivePreviewTileButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay(
                RoundedRectangle(cornerRadius: 20)
                    .stroke(
                        isFocused ? ZebraIPTVTheme.Colors.textPrimary.opacity(0.2) : ZebraIPTVTheme.Colors.textPrimary.opacity(0.1),
                        lineWidth: isFocused ? 4 : 1
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20)
                    .stroke(
                        isFocused ? ZebraIPTVTheme.Colors.textPrimary : .clear,
                        lineWidth: isFocused ? 10 : 0
                    )
                    .opacity(isFocused ? 0.7 : 0)
            )
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isFocused)
    }
}
struct EPGPreviewTileButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(
                        isFocused ? ZebraIPTVTheme.Colors.textPrimary.opacity(0.2) : ZebraIPTVTheme.Colors.textPrimary.opacity(0.1),
                        lineWidth: isFocused ? 4 : 1
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(
                        isFocused ? ZebraIPTVTheme.Colors.textPrimary : .clear,
                        lineWidth: isFocused ? 10 : 0
                    )
                    .opacity(isFocused ? 0.7 : 0)
            )
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isFocused)
    }
}
/// Suppresses tvOS default focus shadow/scale; we draw our own background.
private struct CategoryRowButtonStyle: ButtonStyle {
    let isSelected: Bool
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(
                        isFocused
                            ? Color.white
                            : (isSelected ? Color(white: 0.28) : Color.clear)
                    )
            )
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: isFocused)
            .animation(.easeInOut(duration: 0.15), value: isSelected)
    }
}

/// Same focus look as LivePreviewTileButtonStyle (stroke + glow, no OS default) for EPG rows.
private struct EPGRowButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(
                        isFocused ? ZebraIPTVTheme.Colors.textPrimary.opacity(0.1) : ZebraIPTVTheme.Colors.textPrimary.opacity(0.1),
                        lineWidth: isFocused ? 4 : 1
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(
                        isFocused ? ZebraIPTVTheme.Colors.textPrimary : .clear,
                        lineWidth: isFocused ? 10 : 0
                    )
                    .opacity(isFocused ? 0.7 : 0)
            )
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isFocused)
    }
}

/// Same suppression for channel rows.
private struct ChannelRowButtonStyle: ButtonStyle {
    let isSelected: Bool
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(
                        isFocused
                            ? Color.white
                            : (isSelected ? Color(white: 0.28) : Color.clear)
                    )
            )
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: isFocused)
            .animation(.easeInOut(duration: 0.15), value: isSelected)
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// MARK: - Column divider / focus gateway
// ─────────────────────────────────────────────────────────────────────────────
/// A thin vertical rule that also acts as a focus gateway.
/// When tvOS spatial nav lands on the divider instead of a random list row,
/// `onFocused` fires immediately and redirects focus to the correct item —
/// eliminating the "flash to first visible item then jump to selected" effect.
private struct ColumnDivider: View {
    @FocusState.Binding var isFocused: Bool
    var prefersDefault: Bool = false
    var focusNamespace: Namespace.ID
    let onFocused: () -> Void

    var body: some View {
        Rectangle()
            .fill(Color.white.opacity(0.08))
            .frame(width: 1)
            .padding(.vertical, 16)
            .padding(.horizontal, 20)
            .contentShape(Rectangle())
            .focusable()
            .focused($isFocused)
            .prefersDefaultFocus(prefersDefault, in: focusNamespace)
            .onChange(of: isFocused) { _, focused in
                guard focused else { return }
                onFocused()
            }
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// MARK: - Frame placement helper
// ─────────────────────────────────────────────────────────────────────────────
/// Places the view at `globalRect` (in screen space) when inside a container with `containerBounds` in global space.
private extension View {
    func frame(globalRect: CGRect, containerBounds: CGRect) -> some View {
        self
            .frame(width: globalRect.width, height: globalRect.height)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .offset(x: globalRect.minX - containerBounds.minX, y: globalRect.minY - containerBounds.minY)
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// MARK: - Scrolling label (when truncated, smooth horizontal scroll to show full text)
// ─────────────────────────────────────────────────────────────────────────────
private struct TextWidthPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private struct ScrollingLabelView: View {
    let text: String
    let font: Font
    let color: Color
    let isActive: Bool
    /// Fade width at left/right edges when scrolling (Marquee-style).
    var leftFade: CGFloat = 8
    var rightFade: CGFloat = 8
    var startDelay: Double = 0
    var alignment: Alignment = .leading

    @State private var textWidth: CGFloat = 0
    @State private var animate = false

    private let speed: CGFloat = 30 // points per second (like MarqueeText)

    var body: some View {
        GeometryReader { geo in
            let cw = geo.size.width
            let needsScrolling = textWidth > 0 && cw > 0 && textWidth > cw && isActive

            ZStack {
                if needsScrolling {
                    makeMarqueeTexts()
                        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
                        .offset(x: leftFade)
                        .mask(fadeMask(leftFade: leftFade, rightFade: rightFade))
                        .frame(width: geo.size.width + leftFade)
                        .offset(x: -leftFade)
                } else {
                    Text(text)
                        .font(font)
                        .foregroundColor(color)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .background(GeometryReader { g in
                            Color.clear.preference(key: TextWidthPreferenceKey.self, value: g.size.width)
                        })
                        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: alignment)
                }
            }
            .onAppear {
                if needsScrolling { startAnimation() }
            }
            .onChange(of: text) { _ in
                if textWidth > cw && isActive { startAnimation() }
                else { animate = false }
            }
            .onChange(of: isActive) { _, active in
                if active && textWidth > cw { startAnimation() }
                else { animate = false }
            }
            .onChange(of: textWidth) { _, _ in
                if isActive && textWidth > cw { startAnimation() }
                else { animate = false }
            }
            .onPreferenceChange(TextWidthPreferenceKey.self) { textWidth = $0 }
        }
        .frame(maxWidth: .infinity)
    }

    private func startAnimation() {
        animate = false
        DispatchQueue.main.asyncAfter(deadline: .now() + startDelay) {
            animate = true
        }
    }

    @ViewBuilder
    private func makeMarqueeTexts() -> some View {
        let duration = max(0.1, Double(textWidth) / Double(speed))
        let gap = textWidth * 0.1
        let travel = textWidth + gap
        let animation = Animation.linear(duration: duration).repeatForever(autoreverses: false)
        let nullAnimation = Animation.linear(duration: 0)

        Group {
            Text(text)
                .font(font)
                .foregroundColor(color)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .background(GeometryReader { g in
                    Color.clear.preference(key: TextWidthPreferenceKey.self, value: g.size.width)
                })
                .offset(x: animate ? -travel : 0)
                .animation(animate ? animation : nullAnimation, value: animate)

            Text(text)
                .font(font)
                .foregroundColor(color)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .offset(x: animate ? 0 : travel)
                .animation(animate ? animation : nullAnimation, value: animate)
        }
    }

    @ViewBuilder
    private func fadeMask(leftFade: CGFloat, rightFade: CGFloat) -> some View {
        HStack(spacing: 0) {
            Rectangle().frame(width: 2).opacity(0)
            LinearGradient(
                gradient: Gradient(colors: [Color.black.opacity(0), Color.black]),
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: leftFade)
            LinearGradient(
                gradient: Gradient(colors: [Color.black, Color.black]),
                startPoint: .leading,
                endPoint: .trailing
            )
            LinearGradient(
                gradient: Gradient(colors: [Color.black, Color.black.opacity(0)]),
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: rightFade)
            Rectangle().frame(width: 2).opacity(0)
        }
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// MARK: - LiveTVPageView
// ─────────────────────────────────────────────────────────────────────────────
/// The id the empty-category placeholder row answers to.
///
/// It lived as a `static` on `LiveTVChannelGrid` — a 215-line view reachable only from a file that was in
/// no build target — and this one constant was the single thing keeping all 215 lines compiled. A
/// file-level enum because its two readers are two different types.
enum LiveTVPlaceholder {
    static let channelId: Int = -1
}

struct LiveTVPageView: View {

    /// **Swift, and with no timer in it.** This replaced a wrapper that polled a Kotlin
    /// `StateFlow` ten times a second — for the whole life of the app until tonight, and for the life of
    /// this screen after that. `FeatureLiveTV.LiveTVViewModel` has nothing to poll: the state is the
    /// state.
    let viewModel: FeatureLiveTV.LiveTVViewModel
    @EnvironmentObject private var navigationViewModel: NavigationViewModel

    // Focus state
    @FocusState private var focusedCategoryID: Int?
    @FocusState private var focusedChannelID: Int?
    /// Gateway focus states for the column dividers — catch incoming spatial-nav focus
    /// before it lands on a random list item, then redirect to the correct target.
    @FocusState private var isCategoryDividerFocused: Bool
    @FocusState private var isChannelDividerFocused: Bool
    /// Detail column — each real focusable element has its own binding.
    /// Spatial nav (touchpad swipe) moves between them naturally.
    /// Programmatic entry always targets isDetailPlayerFocused.
    @FocusState private var isDetailPlayerFocused: Bool
    @FocusState private var isDetailFavoriteFocused: Bool
    @FocusState private var focusedEPGId: String?
    @FocusState private var isFullscreenPlayerFocused: Bool
    @FocusState private var isSeekBarFocused: Bool
    @FocusState private var isFullscreenFavoriteButtonFocused: Bool

    // Tracks which detail element is active — derived from focus changes, not set directly.
    enum DetailSubFocus: Equatable { case player, favorite, epg(String) }
    @State private var detailSubFocus: DetailSubFocus = .player

    // Last non-nil anchors (survive focus going nil during column transitions)
    @State private var lastCategoryID: Int?
    @State private var lastChannelID: Int?

    // Active column — drives sidebar suppression and guard strip visibility
    enum Column { case categories, channels, details }
    @State private var activeColumn: Column = .categories
    // True when the selected category is scrolled off-screen (sticky header/footer showing)
    @State private var selectedCategoryIsOffScreen: Bool = false

    // Single namespace shared by all columns — no inner focusScopes,
    // so direct @FocusState assignment always works without async tricks.
    @Namespace private var pageNamespace
    /// Traps focus inside fullscreen overlay (arrows/swipes can't escape to categories/channels).
    @Namespace private var fullscreenOverlayNamespace
    /// Isolated namespace for the non-fullscreen VLC player layer.
    /// Keeps the VLC UIView out of pageNamespace's spatial-nav graph so swipe-down
    /// from the player tile reaches the favorite button instead of being blocked by the VLC layer.
    @Namespace private var playerLayerNamespace

    // Detail state
    @State private var playingChannel: LiveChannel?
    @State private var isChannelFavorited: Bool = false
    @State private var isPlayerActive: Bool = false
    @State private var hasRenderedFirstFrame: Bool = false
    @State private var isPlayerFullscreen: Bool = false
    @State private var epgEntries: [EPGEntry] = []
    @State private var isLoadingEPG: Bool = false
    @State private var playerError: String? = nil
    @State private var playerRetryAttempt: Int? = nil
    @State private var playerTileFrame: CGRect = .zero
    @State private var showFullscreenControls = true
    @State private var seekProgress: Double = 1.0
    @State private var controlsHideTask: DispatchWorkItem?
    @State private var epgCurrentTime: Date = Date()
    /// **The favourites call, and only that.** This screen used to instantiate the whole KMP *Details*
    /// view model — with its own `Timer`-based state polling — to make one API request (research B-8).
    /// `FavoritesService` is that request.
    @State private var favorites = FeedGraph.shared.favorites
    // EPG detail modal
    @State private var selectedEPGEntry: EPGEntry? = nil
    @State private var showEPGModal: Bool = false
    @FocusState private var isEPGModalDismissFocused: Bool
    @Namespace private var epgModalNamespace
    /// S1c §4.1: was `AuthSessionStore.shared.token != nil`. `authGate.isAuthenticated` is
    /// `AuthSnapshot.isAuthenticated` — a *real* account — so a guest still gets the guest page even
    /// though a guest now holds `guest_token`.
    @Environment(\.authGate) private var authGate

    private var isAuthenticated: Bool {
        authGate.isAuthenticated
    }

    /// React's three gates, in its order (`Lives.screen.tsx:56-81`). Two of them were missing: a lapsed
    /// subscriber and a user with no usable playlist both reached the full channel grid, which then had
    /// nothing in it and said nothing about why.
    var body: some View {
        if authGate.isGuest || !isAuthenticated {
            guestView
        } else if !authGate.subscriptionActive {
            PageGateView(
                title: "Your subscription has ended",
                subtitle: "Choose a plan to continue watching live channels and content.",
                actionTitle: "Renew Plan",
                // React opens the app-level `SubscriptionEndModal` here, whose *Choose a Plan* pushes the
                // subscription screen. On this platform Subscription lives inside Account, which is the
                // same resolution the shell already makes for a `.subscription` route from Details.
                action: { navigationViewModel.selectItem(.account) }
            )
        } else if !authGate.hasPlaylist {
            PageGateView(
                title: "No channels available yet",
                subtitle: "Add or renew a playlist to start watching again",
                actionTitle: "Manage Playlists",
                action: { navigationViewModel.selectItem(.playLists) }
            )
        } else {
            pageRoot
                .background { focusObservers }
                .background { channelObservers }
                .onDisappear { viewModel.stop() }
                .onAppear {
                    // Starts the Kotlin poll. It used to run from the wrapper's `init`, which the shell
                    // owned it — so it ran for the whole session, on every screen. That wrapper is gone.
                    viewModel.start()
                    // `onLiveViewAppeared` loads the categories and selects the first itself — the
                    // "select the first if none is selected" dance the wrapper needed lived here because
                    // the Kotlin state arrived asynchronously and out of order.
                    Task { await viewModel.onLiveViewAppeared() }
                }

        }
    }

    /// Layout root — overlay + frame. Separate from the observer chains to
    /// keep each type-checker expression well under its complexity budget.
    private var pageRoot: some View {
        mainColumnsView
            .overlay { playerOverlayView }
            .overlay {
                if showEPGModal, let entry = selectedEPGEntry {
                    epgDetailModal(entry: entry)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // ── Observer groups ──────────────────────────────────────────────────────
    // Each group is a small invisible EmptyView that carries a subset of
    // .onChange/.onReceive modifiers. Splitting them across three background
    // layers keeps each expression simple enough for the Swift type checker.

    /// Observers for category/channel selection and sidebar focus resume.
    @ViewBuilder
    private var focusObservers: some View {
        Color.clear
            .onChange(of: focusedCategoryID) { oldId, newId in
                let ts = String(format: "%.3f", Date().timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1000))
                print("[LIVE TV FOCUS] [\(ts)] focusedCategoryID: \(oldId.map { "\($0)" } ?? "nil") → \(newId.map { "\($0)" } ?? "nil")")
                if let id = newId { lastCategoryID = id; activeColumn = .categories }
            }
            .onChange(of: focusedChannelID) { _, id in
                if let id { lastChannelID = id; activeColumn = .channels }
            }
            .onChange(of: navigationViewModel.contentResumeFocusRequest) { _, _ in
                guard navigationViewModel.selectedItem == .liveTvChannel else { return }
                activeColumn = .categories
                navigationViewModel.suppressSidebarExpansionForContentTransition = false
                let target = lastCategoryID ?? viewModel.categories.first?.id
                if let id = target { focusedCategoryID = id }
            }
            .onChange(of: isDetailPlayerFocused) { _, focused in
                if focused { activeColumn = .details; detailSubFocus = .player }
                print("[LIVE TV FOCUS] isDetailPlayerFocused=\(focused) | activeColumn=\(activeColumn)")
            }
            .onChange(of: isDetailFavoriteFocused) { _, focused in
                if focused { activeColumn = .details; detailSubFocus = .favorite }
                print("[LIVE TV FOCUS] isDetailFavoriteFocused=\(focused)")
            }
            .onChange(of: focusedEPGId) { _, id in
                if let id { activeColumn = .details; detailSubFocus = .epg(id) }
                print("[LIVE TV FOCUS] focusedEPGId=\(id ?? "nil")")
            }
    }

    /// Observers for view model channel/category loading and player error handling.
    @ViewBuilder
    private var channelObservers: some View {
        Color.clear
            // When categories are loaded but none is selected, select the first (so channels load). Focus alone is not selection.
            .onChange(of: viewModel.categories.count) { _, count in
                if count > 0, viewModel.selectedCategory == nil, let first = viewModel.categories.first {
                    Task { await viewModel.selectCategory(first) }
                }
            }
            .onChange(of: viewModel.selectedCategory) { _, newCategory in
                lastChannelID = nil
                // When ViewModel selects a category, sync focus to that category.
                if let id = newCategory?.id {
                    focusedCategoryID = id
                }
                guard !viewModel.channels.isEmpty else { return }
                navigationViewModel.suppressSidebarExpansionForContentTransition = true
                activeColumn = .channels
                focusedChannelID = viewModel.channels.first?.streamId
            }
            .onChange(of: viewModel.isLoadingChannels) { _, isLoading in
                guard !isLoading, activeColumn != .details,
                      let first = viewModel.channels.first, lastChannelID == nil else { return }
                navigationViewModel.suppressSidebarExpansionForContentTransition = true
                activeColumn = .channels
                focusedChannelID = first.streamId
            }
            .onChange(of: viewModel.selectedChannel) { oldChannel, newChannel in
                guard let newChannel else { return }
                // Only restart the player when the stream actually changed.
                // Metadata-only updates (e.g. isFavorite toggled) must not
                // reset hasRenderedFirstFrame / isPlayerActive — that would
                // flash the loading spinner and interrupt playback.
                // EPG is fetched in onSelect (explicit user tap), not here,
                // to avoid both double-fetches and the timer-polling race where
                // SwiftUI may batch selectedChannel reassignments and skip this block.
                if newChannel.streamId != oldChannel?.streamId {
                    playingChannel = newChannel
                    hasRenderedFirstFrame = false
                    isPlayerActive = false
                    playerError = nil
                    playerRetryAttempt = nil
                }
                isChannelFavorited = newChannel.isFavorite ?? false
            }
            .onChange(of: playerError) { _, newValue in
                if newValue != nil && isPlayerFullscreen { handleExitFullscreen() }
            }
            .onChange(of: isPlayerActive) { _, isActive in
                if isActive, let channel = playingChannel {
                    Task { await viewModel.trackWatching(streamId: channel.streamId) }
                }
            }
            .onReceive(Timer.publish(every: 10, on: .main, in: .common).autoconnect()) { now in
                epgCurrentTime = now
            }
    }


    // MARK: - Top-level layout sub-views

    /// Three-column layout: categories | divider (gateway→categories) | channels | divider (gateway→channels) | detail.
    private var mainColumnsView: some View {
        HStack(alignment: .top, spacing: 0) {
            categoryPanel
            categoryDivider
            channelsPanel
            channelDivider
            detailPanel
        }
        .padding(.leading, 100)
        .padding(.trailing, 64)
        .padding(.top, 64)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ZebraIPTVTheme.Colors.background.ignoresSafeArea())
        .focusScope(pageNamespace)
    }

    /// Full-screen overlay that positions the VLC player and (when fullscreen) the controls.
    private var playerOverlayView: some View {
        GeometryReader { geo in
            playerChannelOverlay(overlayBounds: geo.frame(in: .global))
        }
    }

    /// Content inside playerOverlayView.
    /// IMPORTANT: `playerLayer` appears exactly ONCE in the view tree regardless of
    /// fullscreen state — SwiftUI keeps the same UIViewRepresentable (VLC) instance alive
    /// and we just animate its frame/corner-radius. The fullscreen controls are a
    /// separate overlay that appears/disappears on top independently.
    @ViewBuilder
    private func playerChannelOverlay(overlayBounds: CGRect) -> some View {
        if playingChannel != nil {
            let tileRect = playerTileFrame.width > 0
                ? playerTileFrame
                : CGRect(x: 0, y: 0, width: 720, height: 405)
            let targetRect = isPlayerFullscreen ? UIScreen.main.bounds : tileRect
            let cornerRadius: CGFloat = isPlayerFullscreen ? 0 : 18

            // ── Single stable player ──────────────────────────────────────────
            ZStack {
                playerLayer
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
                    .allowsHitTesting(false)
                    .focusable(false)
                if playerError != nil && !isPlayerFullscreen { livePlayerErrorOverlay }
                // Error modal on top (tile and fullscreen) — same pattern as VLC player
                if playerError != nil {
                    livePlayerErrorModal
                        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
                        .zIndex(999)
                }
            }
            .frame(globalRect: targetRect, containerBounds: overlayBounds)
            .animation(.easeInOut(duration: 0.25), value: targetRect)
            .animation(.easeInOut(duration: 0.25), value: playerError != nil)
            .focusScope(playerLayerNamespace)

            // ── Fullscreen controls (separate overlay, no player inside) ──────
            if isPlayerFullscreen {
                ZStack {
                    fullscreenOverlayContent
                    // Error modal on top when fullscreen (same as VLC player)
                    if playerError != nil {
                        livePlayerErrorModal
                            .zIndex(999)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
                .focusScope(fullscreenOverlayNamespace)
            }
        }
    }


    /// Controls shown on top of the fullscreen player (EPG info, favorite, seekbar).
    private var fullscreenOverlayContent: some View {
        ZStack {
            if showFullscreenControls {
                fullscreenControlsView
            }
            Button { handleExitFullscreen() } label: {
                Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .buttonStyle(LivePreviewTileButtonStyle())
            .focused($isFullscreenPlayerFocused)
            // While the control strip is visible, this full-screen target must not be in the focus
            // graph — otherwise ↓ / swipe-down from the seek bar jumps here instead of staying on the bar.
            .focusable(!showFullscreenControls)
            .onExitCommand { handleExitFullscreen() }
            .onTapGesture { if !showFullscreenControls { revealControls() } }
            .onMoveCommand { _ in if !showFullscreenControls { revealControls() } }
        }
    }

    /// VStack of fullscreen controls: EPG info strip + favorite button + seekbar + LIVE badge.
    private var fullscreenControlsView: some View {
        VStack {
            Spacer()
            fullscreenEPGInfoView
            fullscreenFavoriteRow
            fullscreenSeekBar
            fullscreenLiveBadge
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            LinearGradient(
                colors: [Color.clear, Color.black.opacity(0.4), Color.black.opacity(0.85)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .contentShape(Rectangle())
        .onTapGesture { revealControls() }
    }

    /// EPG info strip shown at the bottom of the fullscreen player.
    @ViewBuilder
    private var fullscreenEPGInfoView: some View {
        if let currentEPG = fullscreenCurrentEPGEntry {
            HStack(alignment: .top, spacing: 16) {
                fullscreenChannelPoster
                fullscreenEPGTextBlock(epg: currentEPG)
                Spacer()
            }
            .padding(.leading, 80)
        }
    }

    /// Channel poster (or fallback icon) in the fullscreen EPG info strip.
    @ViewBuilder
    private var fullscreenChannelPoster: some View {
        if let posterPath = playingChannel?.poster, !posterPath.isEmpty, let url = URL(string: posterPath) {
            CachedImageView(imageURL: url)
                .scaledToFit()
                .frame(width: 75, height: 75)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        } else {
            ZStack {
                Rectangle().fill(ZebraIPTVTheme.Colors.surface.opacity(0.35))
                Image(systemName: "play.tv")
                    .font(.system(size: 32, weight: .medium))
                    .foregroundColor(ZebraIPTVTheme.Colors.textSecondary)
            }
            .frame(width: 75, height: 75)
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    /// Title + progress bar for the currently-playing EPG entry.
    private func fullscreenEPGTextBlock(epg: EPGEntry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(LiveEPGEntry.decode(epg.title))
                .font(Font.sfPro(size: 48, weight: .bold))
                .foregroundColor(.white)
                .lineLimit(1)
            HStack(spacing: 12) {
                Text(LiveEPGEntry.clockTime(epg.startTimestamp))
                    .font(Font.sfPro(size: 20, weight: .medium))
                    .foregroundColor(.white)
                fullscreenProgressBar(epg: epg)
                Text(LiveEPGEntry.clockTime(epg.stopTimestamp))
                    .font(Font.sfPro(size: 20, weight: .medium))
                    .foregroundColor(.white)
            }
        }
        .frame(maxWidth: 600)
    }

    /// Thin progress bar showing elapsed fraction of the current EPG entry.
    private func fullscreenProgressBar(epg: EPGEntry) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 7.5)
                    .fill(LinearGradient(
                        colors: [Color(red: 0.7059, green: 0.7059, blue: 0.7059),
                                 Color(red: 0.2549, green: 0.2549, blue: 0.2549)],
                        startPoint: .leading, endPoint: .trailing
                    ))
                    .frame(height: 15)
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.white)
                    .frame(width: geo.size.width * fullscreenEPGProgress(entry: epg), height: 15)
            }
        }
        .frame(height: 15)
    }

    /// Trailing HStack containing the fullscreen favourite button.
    private var fullscreenFavoriteRow: some View {
        HStack {
            Spacer()
            PlayerMetaButton(
                icon: isChannelFavorited ? "star.fill" : "star",
                isFocused: isFullscreenFavoriteButtonFocused,
                isActive: isChannelFavorited,
                onTap: {
                    if let ch = playingChannel {
                        isChannelFavorited.toggle()
                        Task { try? await favorites.toggle(FavoriteToggleTarget(streamId: ch.streamId, type: "live")) }
                        patchSwiftFavoritesCache(
                            streamId: ch.streamId,
                            name: ch.name,
                            poster: ch.poster,
                            isFavoriteNow: isChannelFavorited
                        )
                    }
                    scheduleControlsHide()
                }
            )
            .focused($isFullscreenFavoriteButtonFocused)
            .onMoveCommand { dir in
                switch dir {
                case .down:
                    isFullscreenFavoriteButtonFocused = false
                    isSeekBarFocused = true
                    scheduleControlsHide()
                case .up, .left, .right:
                    DispatchQueue.main.async { isFullscreenFavoriteButtonFocused = true }
                @unknown default: break
                }
            }
            .padding(.trailing, 80)
            .padding(.bottom, 12)
        }
    }

    /// Seek bar row in fullscreen controls.
    private var fullscreenSeekBar: some View {
        VLCSeekBar(
            seekProgress: $seekProgress,
            isFocused: $isSeekBarFocused,
            allowFocus: Binding.constant(true),
            bufferProgress: 1.0,
            downloadGaps: nil,
            expectedBytes: nil,
            onSeekAdjustment: { _, _ in },
            onCommitSeek: {},
            onJumpToProgress: { _ in },
            onMoveUp: {
                isSeekBarFocused = false
                isFullscreenFavoriteButtonFocused = true
                scheduleControlsHide()
            },
            onMoveDown: {
                isSeekBarFocused = true
                DispatchQueue.main.async { isSeekBarFocused = true }
            },
            onBack: {
                withAnimation(.easeInOut(duration: 0.2)) { showFullscreenControls = false }
                isSeekBarFocused = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { isFullscreenPlayerFocused = true }
            }
        )
        .padding(.horizontal, 80)
    }

    /// "LIVE" badge in the bottom-right corner of fullscreen controls.
    private var fullscreenLiveBadge: some View {
        HStack {
            Spacer()
            Text("LIVE")
                .font(Font.sfPro(size: 18, weight: .bold))
                .foregroundColor(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 16)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.6)))
        }
        .padding(.horizontal, 80)
        .padding(.bottom, 50)
    }

    /// Single stable player layer — SwiftUI keeps this alive across re-renders
    /// because it is a computed var (same view identity every time).
    /// Frame and clipping are applied by the caller.
    @ViewBuilder
    private var playerLayer: some View {
        if let urlString = playingChannel?.playbackUrl ?? playingChannel?.streamLink,
           let url = URL(string: urlString) {
            ZStack {
                SimpleLiveTVPlayer(
                    streamURL: url,
                    channelName: playingChannel?.name ?? "",
                    isPlaying: $isPlayerActive,
                    errorMessage: $playerError,
                    hasRenderedFirstFrame: $hasRenderedFirstFrame,
                    retryAttempt: $playerRetryAttempt
                )
                // Retrying overlay: loading always; show "Retrying X/3" only from attempt 2 (doc: 3 retries)
                if playerRetryAttempt != nil {
                    Color.black.opacity(0.6)
                    VStack(spacing: 16) {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                            .scaleEffect(1.2)
                        if let attempt = playerRetryAttempt, attempt >= 2 {
                            Text("Retrying \(attempt)/3")
                                .font(Font.sfPro(size: 18, weight: .semibold))
                                .foregroundColor(.white)
                        }
                    }
                }
                // Only show spinner while the very first frame hasn't arrived yet (and not retrying).
                else if playerError == nil && !hasRenderedFirstFrame {
                    Color.black.opacity(0.35)
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        .scaleEffect(1.4)
                }
            }
        } else if playingChannel != nil {
            ZStack {
                Color.black
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    .scaleEffect(1.4)
            }
        }
    }

    // MARK: - Category skeleton (while categories are loading)

    private var categorySkeletonView: some View {
        let rowHeight: CGFloat = 64
        let rowSpacing: CGFloat = 8
        let skeletonCount = 16
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: rowSpacing) {
                ForEach(0..<skeletonCount, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 12)
                        .fill(ZebraIPTVTheme.Colors.surface.opacity(0.35))
                        .frame(height: rowHeight)
                        .shimmer()
                }
            }
            .padding(.vertical, rowSpacing / 2)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: - Channel skeleton (while channels are loading)

    private var channelSkeletonView: some View {
        let rowHeight: CGFloat = 112
        let rowSpacing: CGFloat = 12
        let skeletonCount = 16
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: rowSpacing) {
                ForEach(0..<skeletonCount, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 12)
                        .fill(ZebraIPTVTheme.Colors.surface.opacity(0.35))
                        .frame(height: rowHeight)
                        .shimmer()
                }
            }
            .padding(.vertical, rowSpacing / 2)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: - Category panel

    private var categoryPanel: some View {
        Group {
            if viewModel.isLoading && viewModel.categories.isEmpty {
                categorySkeletonView
            } else {
                CategoryListPanel(
                    categories: viewModel.categories,
                    selectedCategoryID: viewModel.selectedCategory?.id,
                    lastCategoryID: lastCategoryID,
                    focusedCategoryID: $focusedCategoryID,
                    selectedIsOffScreen: $selectedCategoryIsOffScreen,
                    hasMore: viewModel.hasMoreCategories,
                    isLoadingMore: viewModel.isLoadingMore,
                    onLoadMore: { Task { await viewModel.loadMoreCategories() } },
                    onSelect: { cat in
                        Task { await viewModel.selectCategory(cat) }
                    }
                )
            }
        }
        .frame(width: 460)
        .onMoveCommand { dir in
            switch dir {
            case .left:
                print("[LIVE TV FOCUS] categoryPanel onMoveCommand(.left) → sidebar")
                activeColumn = .categories
                navigationViewModel.suppressSidebarExpansionForContentTransition = false
                navigationViewModel.expandSidebar()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    navigationViewModel.isSidebarFocused = true
                }
            case .right:
                guard !viewModel.channels.isEmpty && !viewModel.isLoadingChannels else { return }
                print("[LIVE TV FOCUS] categoryPanel onMoveCommand(.right) → focusedChannelID")
                navigationViewModel.suppressSidebarExpansionForContentTransition = true
                activeColumn = .channels
                let targetID = lastChannelID ?? viewModel.selectedChannel?.streamId ?? viewModel.channels.first?.streamId
                if let id = targetID { focusedChannelID = id }
            case .up, .down:
                break
            @unknown default: break
            }
        }
    }

    // MARK: - Channel context menu (system Menu on long-press)


    /// **A favourite toggled here has to reach the Swift query cache too.**
    ///
    /// `FavoritesService.toggle` is the POST. It updates no local state, which
    /// is why the star lights up and the channel appears in *this* screen's favourites row. The Favorites
    /// screen is `FeatureHome`, and it builds its rows by scanning the Swift cache and makes **no request
    /// of its own** — so nothing Kotlin writes can ever reach it. The owner: favouriting a channel on Live
    /// TV *"seems to go into the favourites list on that same screen, but I go to the Favorites screen
    /// itself and it isn't there."*
    ///
    /// `FavoritesCachePatch` is the same routine the pure-Swift Details screen runs on its own toggle, so
    /// the two agree by construction rather than by two copies staying in step.
    ///
    /// - Parameter isFavoriteNow: the state *after* the toggle. Read before calling, since
    ///   `favorites.toggle` is fire-and-forget here and its own state lands whenever it lands.
    private func patchSwiftFavoritesCache(
        streamId: Int,
        name: String?,
        poster: String?,
        isFavoriteNow: Bool
    ) {
        FavoritesCachePatch.apply(
            item: FavoritesCachePatch.liveChannel(
                streamId: streamId,
                name: name,
                poster: poster
            ),
            isFavorite: isFavoriteNow,
            queryClient: FeedGraph.shared.queryClient
        )
    }

    @ViewBuilder
    private func systemContextMenu(for channel: LiveChannel) -> some View {
        let isInFavorites = viewModel.isStreamIdInFavorites(streamId: channel.streamId)
        Button {
            Task { try? await favorites.toggle(FavoriteToggleTarget(streamId: channel.streamId, type: "live")) }
            patchSwiftFavoritesCache(
                streamId: channel.streamId,
                name: channel.name,
                poster: channel.poster,
                isFavoriteNow: !isInFavorites
            )
        } label: {
            Label(isInFavorites ? "Remove from Favorites" : "Add to Favorites", systemImage: isInFavorites ? "star.slash" : "star")
        }
        Button("Cancel", role: .cancel) {}
    }

    // MARK: - Channels panel

    private var channelsPanel: some View {
        Group {
            if viewModel.selectedCategory == nil {
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.isLoadingChannels {
                channelSkeletonView
            } else {
                ChannelListPanel(
                    channels: viewModel.channels,
                    selectedChannelID: viewModel.selectedChannel?.streamId,
                    focusedChannelID: $focusedChannelID,
                    hasMore: viewModel.hasMoreChannels,
                    isLoadingMore: viewModel.isLoadingMore,
                    onLoadMore: { Task { await viewModel.loadMoreChannels() } },
                    onSelect: { channel in
                        viewModel.selectChannel(channel)
                        playingChannel = channel
                        isChannelFavorited = channel.isFavorite ?? false
                        activeColumn = .details
                        isDetailPlayerFocused = true
                        // Always fetch EPG on explicit user tap — even if the same channel is
                        // re-selected. Doing it here (rather than relying solely on onChange)
                        // avoids the timer-polling race where SwiftUI may batch consecutive
                        // selectedChannel reassignments and skip the streamId-change guard.
                        fetchEPG(for: channel)
                    },
                    systemContextMenu: { ch in AnyView(systemContextMenu(for: ch)) }
                )
            }
        }
        .frame(width: 560)
        .onMoveCommand { dir in
            switch dir {
            case .left:
                print("[LIVE TV FOCUS] channelsPanel onMoveCommand(.left) → focusedCategoryID")
                navigationViewModel.suppressSidebarExpansionForContentTransition = true
                activeColumn = .categories
                let targetID: Int? = selectedCategoryIsOffScreen
                    ? (lastCategoryID ?? viewModel.selectedCategory?.id ?? viewModel.categories.first?.id)
                    : (viewModel.selectedCategory?.id ?? lastCategoryID ?? viewModel.categories.first?.id)
                if let id = targetID { focusedCategoryID = id }
            case .right:
                guard viewModel.selectedChannel != nil else { return }
                print("[LIVE TV FOCUS] channelsPanel onMoveCommand(.right) → detail column")
                navigationViewModel.suppressSidebarExpansionForContentTransition = true
                activeColumn = .details
                isDetailPlayerFocused = true
            case .up, .down:
                break
            @unknown default: break
            }
        }
    }

    // MARK: - Dividers (also act as focus gateways)

    /// Sits between categories and channels.
    /// prefersDefault=true so tvOS prefers it over any category row when
    /// routing focus leftward from the channels column.
    /// When coming FROM channels: redirect to category list (set focusedCategoryID).
    /// When coming FROM categories: push to channel list (set focusedChannelID) so we don't
    /// set focusedCategoryID and trigger scrollTo(center) in the category list.
    private var categoryDivider: some View {
        ColumnDivider(
            isFocused: $isCategoryDividerFocused,
            prefersDefault: true,
            focusNamespace: pageNamespace
        ) {
            if activeColumn == .channels {
                let target = selectedCategoryIsOffScreen
                    ? (lastCategoryID ?? viewModel.selectedCategory?.id ?? viewModel.categories.first?.id)
                    : (viewModel.selectedCategory?.id ?? lastCategoryID ?? viewModel.categories.first?.id)
                if let id = target { focusedCategoryID = id }
            } else if activeColumn == .categories {
                let target = viewModel.selectedChannel?.streamId ?? lastChannelID ?? viewModel.channels.first?.streamId
                if let id = target { focusedChannelID = id }
            }
        }
    }

    /// Sits between channels and detail.
    /// prefersDefault=true so focus coming right from categories lands on the gate first,
    /// then redirects to the correct channel (same behavior as category divider when going left).
    /// When coming FROM detail: redirect to channel list (set focusedChannelID).
    /// When coming FROM channels: push to detail (set isDetailPlayerFocused) so we don't
    /// set focusedChannelID and trigger scrollTo(center) in the channel list.
    private var channelDivider: some View {
        ColumnDivider(
            isFocused: $isChannelDividerFocused,
            prefersDefault: true,
            focusNamespace: pageNamespace
        ) {
            if activeColumn == .details {
                let target = viewModel.selectedChannel?.streamId
                    ?? lastChannelID
                    ?? viewModel.channels.first?.streamId
                if let id = target { focusedChannelID = id }
            } else if activeColumn == .channels {
                isDetailPlayerFocused = true
            }
        }
    }

    // MARK: - Detail panel

    private var detailPanel: some View {
        DetailPanel(
            playingChannel: playingChannel,
            categoryName: playingChannel?.categoryName,
            categoryLabelWhenNoChannel: viewModel.selectedCategory?.categoryName
                ?? viewModel.categories.first(where: { $0.id == (lastCategoryID ?? focusedCategoryID) })?.categoryName,
            playerTileFrame: $playerTileFrame,
            epgEntries: epgEntries,
            epgCurrentTime: epgCurrentTime,
            isLoadingEPG: isLoadingEPG,
            playerError: playerError,
            isPlayerFullscreen: isPlayerFullscreen,
            isChannelFavorited: $isChannelFavorited,
            isDetailPlayerFocused: $isDetailPlayerFocused,
            isDetailFavoriteFocused: $isDetailFavoriteFocused,
            focusedEPGId: $focusedEPGId,
            focusNamespace: pageNamespace,
            onNavigateLeft: handleDetailNavigateLeft,
            onEnterFullscreen: handleEnterFullscreen,
            onToggleFavorite: {
                if let ch = playingChannel {
                    let wasFavorite = viewModel.isStreamIdInFavorites(streamId: ch.streamId)
                    Task { try? await favorites.toggle(FavoriteToggleTarget(streamId: ch.streamId, type: "live")) }
                    patchSwiftFavoritesCache(
                        streamId: ch.streamId,
                        name: ch.name,
                        poster: ch.poster,
                        isFavoriteNow: !wasFavorite
                    )
                }
            },
            onSelectEPG: { entry in
                selectedEPGEntry = entry
                showEPGModal = true
                navigationViewModel.isModalPresented = true
            }
        )
    }

    private func handleDetailNavigateLeft() {
        // No focusScope boundaries between columns — direct assignment works.
        print("[LIVE TV FOCUS] handleDetailNavigateLeft() → focusedChannelID")
        navigationViewModel.suppressSidebarExpansionForContentTransition = true
        activeColumn = .channels
        let targetID = lastChannelID ?? viewModel.selectedChannel?.streamId ?? viewModel.channels.first?.streamId
        if let id = targetID { focusedChannelID = id }
    }

    private func handleEnterFullscreen() {
        navigationViewModel.collapseSidebar()
        navigationViewModel.isSidebarFocused = false
        navigationViewModel.isModalPresented = true
        navigationViewModel.shouldHideSidebarForModal = true
        showFullscreenControls = true
        isFullscreenPlayerFocused = false
        withAnimation(.easeInOut(duration: 0.25)) {
            isPlayerFullscreen = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            isSeekBarFocused = true
        }
        scheduleControlsHide()
    }

    private func handleExitFullscreen() {
        controlsHideTask?.cancel()
        controlsHideTask = nil
        navigationViewModel.isModalPresented = false
        navigationViewModel.shouldHideSidebarForModal = false
        withAnimation(.easeInOut(duration: 0.25)) {
            isPlayerFullscreen = false
        }
        showFullscreenControls = true
        isSeekBarFocused = false
        isFullscreenFavoriteButtonFocused = false
        isFullscreenPlayerFocused = false
        isDetailPlayerFocused = true
    }

    private func scheduleControlsHide() {
        controlsHideTask?.cancel()
        let task = DispatchWorkItem {
            withAnimation(.easeInOut(duration: 0.3)) {
                showFullscreenControls = false
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                isFullscreenPlayerFocused = true
            }
        }
        controlsHideTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 7.0, execute: task)
    }

    private func revealControls() {
        withAnimation(.easeInOut(duration: 0.2)) {
            showFullscreenControls = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            isSeekBarFocused = true
        }
        scheduleControlsHide()
    }

    private func fetchEPG(for channel: LiveChannel) {
        let streamId = channel.streamId
        guard let credentials = PlaylistManager.shared.selectedAccount() else { return }
        let serverURL = credentials.providerUrl
        let username = credentials.username
        let password = credentials.password
        isLoadingEPG = true
        epgEntries = []
        let limit = 7
        guard var urlComponents = URLComponents(string: serverURL) else {
            isLoadingEPG = false
            return
        }
        urlComponents.path = "/player_api.php"
        urlComponents.queryItems = [
            URLQueryItem(name: "username", value: username),
            URLQueryItem(name: "password", value: password),
            URLQueryItem(name: "action", value: "get_short_epg"),
            URLQueryItem(name: "stream_id", value: "\(streamId)"),
            URLQueryItem(name: "limit", value: "\(limit)")
        ]
        guard let url = urlComponents.url else {
            isLoadingEPG = false
            return
        }
        URLSession.shared.dataTask(with: url) { data, _, error in
            DispatchQueue.main.async {
                isLoadingEPG = false
                if error != nil { return }
                guard let data = data else { return }
                do {
                    let decoder = JSONDecoder()
                    let epgResponse = try decoder.decode(EPGResponse.self, from: data)
                    epgEntries = epgResponse.epgListings
                } catch { /* ignore decode errors */ }
            }
        }.resume()
    }

    private var fullscreenCurrentEPGEntry: EPGEntry? {
        let currentTimestamp = Int(epgCurrentTime.timeIntervalSince1970)
        return epgEntries.first { entry in
            guard let start = Int(entry.startTimestamp),
                  let stop = Int(entry.stopTimestamp) else {
                return false
            }
            return currentTimestamp >= start && currentTimestamp <= stop
        }
    }

    private func fullscreenEPGProgress(entry: EPGEntry) -> Double {
        guard let start = Int(entry.startTimestamp),
              let stop = Int(entry.stopTimestamp) else {
            return 0.0
        }
        let currentTimestamp = Int(epgCurrentTime.timeIntervalSince1970)
        let totalDuration = stop - start
        let elapsed = currentTimestamp - start
        guard totalDuration > 0 else { return 0.0 }
        return min(max(Double(elapsed) / Double(totalDuration), 0.0), 1.0)
    }
    
    
    private var guestView: some View {
        GuestLoginView(
            title: "No channels available",
            subtitle: "login and Add a playlist to unlock live channels and content."
        )
    }
    /// Error overlay shown over the player tile only (non-fullscreen) — simple icon + text.
    private var livePlayerErrorOverlay: some View {
        ZStack {
            Color.black.opacity(0.5)
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 38, weight: .semibold))
                    .foregroundColor(ZebraIPTVTheme.Colors.textSecondary)
                Text("Live preview isn’t available ")
                    .foregroundColor(ZebraIPTVTheme.Colors.textSecondary)
                    .foregroundColor(.white)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: isPlayerFullscreen ? 0 : 18))
        .allowsHitTesting(false)
        .focusable(false)
    }

    /// Error modal over SimpleLiveTVPlayer (tile and fullscreen), same pattern as VLC player — on top zIndex.
    private var livePlayerErrorModal: some View {
        ErrorModalView(
            title: "Playback Error",
            message: playerError ?? "The stream could not be played. Please try again.",
            primaryButtonTitle: "OK",
            onPrimary: {
                playerError = nil
                if isPlayerFullscreen { handleExitFullscreen() }
            }, contentWidthFraction: 0.8
        )
        .transition(.opacity.combined(with: .scale(scale: 0.9)))
        .padding(.vertical)
    }


    // MARK: - EPG Detail Modal

    private func epgDetailModal(entry: EPGEntry) -> some View {
        ZStack {
            Color.black.opacity(0.7)
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 24) {
                if let name = playingChannel?.name {
                    Text(name)
                        .font(Font.sfPro(size: 36, weight: .bold))
                        .foregroundColor(ZebraIPTVTheme.Colors.textPrimary)
                }
                if let categoryName = playingChannel?.categoryName {
                    Text(categoryName)
                        .font(Font.sfPro(size: 28, weight: .medium))
                        .foregroundColor(ZebraIPTVTheme.Colors.textSecondary)
                }
                Text(LiveEPGEntry.decode(entry.title))
                    .font(Font.sfPro(size: 32, weight: .bold))
                    .foregroundColor(ZebraIPTVTheme.Colors.textPrimary)
                Text("\(LiveEPGEntry.clockTime(entry.startTimestamp)) - \(LiveEPGEntry.clockTime(entry.stopTimestamp))")
                    .font(Font.sfPro(size: 26, weight: .medium))
                    .foregroundColor(ZebraIPTVTheme.Colors.textSecondary)
                if let desc = entry.description, !desc.isEmpty {
                    ScrollView {
                        Text(LiveEPGEntry.decode(desc))
                            .font(Font.sfPro(size: 24, weight: .regular))
                            .foregroundColor(ZebraIPTVTheme.Colors.textPrimary)
                            .lineSpacing(4)
                    }
                    .frame(maxHeight: 300)
                } else {
                    Text("No description available")
                        .font(Font.sfPro(size: 24, weight: .regular))
                        .foregroundColor(ZebraIPTVTheme.Colors.textSecondary)
                        .italic()
                }

                // **This button used to navigate to Account.** Pressing the only control on the EPG
                // modal took the user to a different tab and left `isModalPresented` set, because
                // `dismissEPGModal()` was wired to `.onExitCommand` and to nothing else — so the sidebar
                // stayed locked out for the rest of the session. React's reads `Close` and closes
                // (`EpgDetailsModal.tsx:135-144`).
                CustomButton(
                    style: .normal,
                    action: dismissEPGModal,
                    title: "Close",
                    alignment: .center
                )
                .focused($isEPGModalDismissFocused)


            }
            .padding(40)
            .frame(width: 800)
            .background(RoundedRectangle(cornerRadius: 20).fill(ZebraIPTVTheme.Colors.background))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(ZebraIPTVTheme.Colors.textPrimary.opacity(0.3), lineWidth: 2))
            .focusScope(epgModalNamespace)
            .focusSection()
            .prefersDefaultFocus(true, in: epgModalNamespace)
        }
        .onAppear { isEPGModalDismissFocused = true }
        .onMoveCommand { _ in isEPGModalDismissFocused = true }
        .onExitCommand { dismissEPGModal() }
    }

    private func dismissEPGModal() {
        showEPGModal = false
        navigationViewModel.isModalPresented = false
        let savedId = selectedEPGEntry?.id
        selectedEPGEntry = nil
        if let id = savedId {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                focusedEPGId = id
            }
        }
    }

}

// ─────────────────────────────────────────────────────────────────────────────
// MARK: - CategoryListPanel
// ─────────────────────────────────────────────────────────────────────────────
private struct CategoryListPanel: View {

    let categories: [LiveCategory]
    let selectedCategoryID: Int?
    let lastCategoryID: Int?
    @FocusState.Binding var focusedCategoryID: Int?
    @Binding var selectedIsOffScreen: Bool
    let hasMore: Bool
    let isLoadingMore: Bool
    let onLoadMore: () -> Void
    let onSelect: (LiveCategory) -> Void

    private let rowHeight: CGFloat = 64
    private let rowSpacing: CGFloat = 8
    /// Show sticky header/footer only when selected category is this many rows above/below focused (avoids showing too soon).
    private let stickyThresholdRows: Int = 7
    private let paginationThreshold = 3

    @State private var showStickyHeader = false
    @State private var showStickyFooter = false
    /// When focus leaves this list, we still use this to decide sticky visibility so both lists can show stickies at once.
    @State private var lastFocusedCategoryIdx: Int?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: rowSpacing) {
                    ForEach(Array(categories.enumerated()), id: \.element.id) { idx, cat in
                        let isSelected = cat.id == selectedCategoryID
                        let isFocused  = cat.id == focusedCategoryID
                        Button { onSelect(cat) } label: {
                            CategoryRowLabel(name: cat.categoryName, count: Int(cat.channelCount), isFocused: isFocused)
                                .frame(height: rowHeight)
                        }
                        .buttonStyle(CategoryRowButtonStyle(isSelected: isSelected))
                        .focused($focusedCategoryID, equals: cat.id)
                        .id(cat.id)
                        .onAppear {
                            let threshold = max(0, categories.count - paginationThreshold)
                            if idx >= threshold && hasMore && !isLoadingMore { onLoadMore() }
                        }
                    }
                    if isLoadingMore {
                        ProgressView().tint(.white)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 8)
                    }
                }
                .padding(.vertical, rowSpacing / 2)
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .overlay(alignment: .top) {
                if showStickyHeader, let cat = categories.first(where: { $0.id == selectedCategoryID }) {
                    ZStack {
                        LinearGradient(
                            colors: [ZebraIPTVTheme.Colors.background, ZebraIPTVTheme.Colors.background.opacity(0)],
                            startPoint: .top, endPoint: .bottom
                        )
                        .frame(height: 64)
                        CategoryRowLabel(name: cat.categoryName, count: Int(cat.channelCount), isFocused: cat.id == focusedCategoryID)
                            .frame(height: rowHeight)
                            .background(RoundedRectangle(cornerRadius: 12).fill(cat.id == focusedCategoryID ? Color.white : Color(hex: "414244")))
                            .padding(.horizontal, 8)
                    }
                    .allowsHitTesting(false)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .overlay(alignment: .bottom) {
                if showStickyFooter, let cat = categories.first(where: { $0.id == selectedCategoryID }) {
                    ZStack {
                        LinearGradient(
                            colors: [ZebraIPTVTheme.Colors.background.opacity(0), ZebraIPTVTheme.Colors.background],
                            startPoint: .bottom, endPoint: .top
                        )
                        .frame(height: 64)
                        CategoryRowLabel(name: cat.categoryName, count: Int(cat.channelCount), isFocused: cat.id == focusedCategoryID)
                            .frame(height: rowHeight)
                            .background(RoundedRectangle(cornerRadius: 12).fill(cat.id == focusedCategoryID ? Color.white : Color(hex: "414244")))
                            .padding(.horizontal, 8)
                    }
                    .allowsHitTesting(false)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .onChange(of: focusedCategoryID) { _, newID in
                if let id = newID {
                    lastFocusedCategoryIdx = categories.firstIndex(where: { $0.id == id })
                    withAnimation(.easeInOut(duration: 0.2)) {
                        proxy.scrollTo(id, anchor: .center)
                    }
                }
                updateStickyVisibility()
            }
            .onChange(of: selectedCategoryID) { _, _ in updateStickyVisibility() }
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    // Focus first category (highlight only) — do not select; selection is separate and no longer auto-set.
                    if focusedCategoryID == nil, let first = categories.first {
                        focusedCategoryID = first.id
                    }
                    if let id = focusedCategoryID, let idx = categories.firstIndex(where: { $0.id == id }) {
                        lastFocusedCategoryIdx = idx
                    }
                    updateStickyVisibility()
                }
            }
        }
    }

    private func updateStickyVisibility() {
        guard let selIdx = categories.firstIndex(where: { $0.id == selectedCategoryID }) else {
            withAnimation(.easeInOut(duration: 0.2)) { showStickyHeader = false; showStickyFooter = false }
            selectedIsOffScreen = false
            return
        }
        let focusedIdx = focusedCategoryID.flatMap { id in categories.firstIndex(where: { $0.id == id }) }
        let effectiveIdx = focusedIdx ?? lastFocusedCategoryIdx
        let header = effectiveIdx.map { selIdx < $0 - stickyThresholdRows } ?? false
        let footer = effectiveIdx.map { selIdx > $0 + stickyThresholdRows } ?? false
        withAnimation(.easeInOut(duration: 0.2)) {
            showStickyHeader = header
            showStickyFooter = footer
        }
        selectedIsOffScreen = header || footer
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// MARK: - ChannelListPanel
// ─────────────────────────────────────────────────────────────────────────────
private struct ChannelListPanel: View {

    let channels: [LiveChannel]
    let selectedChannelID: Int?
    @FocusState.Binding var focusedChannelID: Int?
    let hasMore: Bool
    let isLoadingMore: Bool
    let onLoadMore: () -> Void
    let onSelect: (LiveChannel) -> Void
    /// When non-nil, rows use Menu (long-press shows this content; tap = primaryAction).
    var systemContextMenu: ((LiveChannel) -> AnyView)? = nil

    private let rowHeight: CGFloat = 112
    private let rowSpacing: CGFloat = 12
    /// Show sticky header/footer only when selected channel is this many rows above/below focused (avoids showing too soon).
    private let stickyThresholdRows: Int = 5
    private let paginationThreshold = 3

    @State private var showStickyHeader = false
    @State private var showStickyFooter = false
    /// When focus leaves this list, we still use this to decide sticky visibility so both lists can show stickies at once.
    @State private var lastFocusedChannelIdx: Int?

    var body: some View {
        if channels.isEmpty {
            channelListPlaceholderView
        } else {
            channelListContent
        }
    }

    /// Placeholder when selected category has no channels (same style as LiveTVChannelGrid.placeholderRow).
    private var channelListPlaceholderView: some View {
        ScrollView {
            channelListPlaceholderRow()
                .padding(.horizontal, 20)
                .padding(.top, 8)
        }
        .scrollIndicators(.hidden)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                if focusedChannelID == nil {
                    focusedChannelID = LiveTVPlaceholder.channelId
                }
            }
        }
    }

    private func channelListPlaceholderRow() -> some View {
        let isFocused = focusedChannelID == LiveTVPlaceholder.channelId
        return Button {} label: {
            HStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(ZebraIPTVTheme.Colors.surface.opacity(0.35))
                        .frame(width: 140, height: 80)
                    Image(systemName: "play.tv")
                        .font(.system(size: 32, weight: .medium))
                        .foregroundColor(.white.opacity(0.85))
                }
                Text("#...")
                    .font(Font.sfPro(size: 28, weight: isFocused ? .bold : .semibold))
                    .foregroundColor(isFocused ? .black : ZebraIPTVTheme.Colors.textSecondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(isFocused ? ZebraIPTVTheme.Colors.white100 : ZebraIPTVTheme.Colors.surface.opacity(0.25))
                    )
                Text("No channel available")
                    .font(Font.sfPro(size: 28, weight: isFocused ? .bold : .medium))
                    .foregroundColor(isFocused ? .black : ZebraIPTVTheme.Colors.textSecondary)
                    .lineLimit(1)
                Spacer()
            }
            .frame(height: 112)
            .padding(.horizontal, 16)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isFocused ? ZebraIPTVTheme.Colors.white100 : Color.clear)
            )
        }
        .buttonStyle(NoFocusEffectButtonStyle())
        .focused($focusedChannelID, equals: LiveTVPlaceholder.channelId)
        .scaleEffect(isFocused ? 1.05 : 1.0)
        .shadow(
            color: isFocused ? Color.black.opacity(0.3) : Color.clear,
            radius: isFocused ? 15 : 0,
            x: 0,
            y: isFocused ? 5 : 0
        )
        .animation(.easeInOut(duration: 0.2), value: isFocused)
    }

    private var channelListContent: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: rowSpacing) {
                    ForEach(Array(channels.enumerated()), id: \.element.streamId) { idx, ch in
                        let isSelected = ch.streamId == selectedChannelID
                        let isFocused  = ch.streamId == focusedChannelID
                        let label = ChannelRowLabel(channel: ch, index: idx, isSelected: isSelected, isFocused: isFocused)
                            .frame(height: rowHeight)
                        if let menuContent = systemContextMenu {
                            Menu {
                                menuContent(ch)
                            } label: {
                                label
                            } primaryAction: {
                                onSelect(ch)
                            }
                            .buttonStyle(ChannelRowButtonStyle(isSelected: isSelected))
                            .focused($focusedChannelID, equals: ch.streamId)
                            .id(ch.streamId)
                            .onAppear {
                                let threshold = max(0, channels.count - paginationThreshold)
                                if idx >= threshold && hasMore && !isLoadingMore { onLoadMore() }
                            }
                        } else {
                            Button { onSelect(ch) } label: { label }
                                .buttonStyle(ChannelRowButtonStyle(isSelected: isSelected))
                                .focused($focusedChannelID, equals: ch.streamId)
                                .id(ch.streamId)
                                .onAppear {
                                    let threshold = max(0, channels.count - paginationThreshold)
                                    if idx >= threshold && hasMore && !isLoadingMore { onLoadMore() }
                                }
                        }
                    }
                    if isLoadingMore {
                        ProgressView().tint(.white)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 8)
                    }
                }
                .padding(.vertical, rowSpacing / 2)
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .overlay(alignment: .top) {
                if showStickyHeader, let ch = channels.first(where: { $0.streamId == selectedChannelID }),
                   let idx = channels.firstIndex(where: { $0.streamId == ch.streamId }) {
                    ZStack {
                        LinearGradient(
                            colors: [ZebraIPTVTheme.Colors.background, ZebraIPTVTheme.Colors.background.opacity(0)],
                            startPoint: .top, endPoint: .bottom
                        )
                        .frame(height: 64)
                        ChannelRowLabel(channel: ch, index: idx, isSelected: true, isFocused: ch.streamId == focusedChannelID)
                            .frame(height: rowHeight)
                            .background(RoundedRectangle(cornerRadius: 12).fill(ch.streamId == focusedChannelID ? ZebraIPTVTheme.Colors.white100 : Color(hex: "414244")))
                            .padding(.horizontal, 8)
                    }
                    .allowsHitTesting(false)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .overlay(alignment: .bottom) {
                if showStickyFooter, let ch = channels.first(where: { $0.streamId == selectedChannelID }),
                   let idx = channels.firstIndex(where: { $0.streamId == ch.streamId }) {
                    ZStack {
                        LinearGradient(
                            colors: [ZebraIPTVTheme.Colors.background.opacity(0), ZebraIPTVTheme.Colors.background],
                            startPoint: .bottom, endPoint: .top
                        )
                        .frame(height: 64)
                        ChannelRowLabel(channel: ch, index: idx, isSelected: true, isFocused: ch.streamId == focusedChannelID)
                            .frame(height: rowHeight)
                            .background(RoundedRectangle(cornerRadius: 12).fill(ch.streamId == focusedChannelID ? ZebraIPTVTheme.Colors.white100 : Color(hex: "414244")))
                            .padding(.horizontal, 8)
                    }
                    .allowsHitTesting(false)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .onChange(of: focusedChannelID) { _, newID in
                if let id = newID {
                    lastFocusedChannelIdx = channels.firstIndex(where: { $0.streamId == id })
                    withAnimation(.easeInOut(duration: 0.2)) {
                        proxy.scrollTo(id, anchor: .center)
                    }
                }
                updateStickyVisibility()
            }
            .onChange(of: selectedChannelID) { _, _ in updateStickyVisibility() }
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    let needsFirst = focusedChannelID == nil || focusedChannelID == LiveTVPlaceholder.channelId
                    if needsFirst, let first = channels.first {
                        focusedChannelID = first.streamId
                    }
                    if let id = focusedChannelID, id != LiveTVPlaceholder.channelId,
                       let idx = channels.firstIndex(where: { $0.streamId == id }) {
                        lastFocusedChannelIdx = idx
                    }
                    updateStickyVisibility()
                }
            }
        }
    }

    private func updateStickyVisibility() {
        guard let selIdx = channels.firstIndex(where: { $0.streamId == selectedChannelID }) else {
            withAnimation(.easeInOut(duration: 0.2)) { showStickyHeader = false; showStickyFooter = false }
            return
        }
        let focusedIdx = focusedChannelID.flatMap { id in channels.firstIndex(where: { $0.streamId == id }) }
        let effectiveIdx = focusedIdx ?? lastFocusedChannelIdx
        let header = effectiveIdx.map { selIdx < $0 - stickyThresholdRows } ?? false
        let footer = effectiveIdx.map { selIdx > $0 + stickyThresholdRows } ?? false
        withAnimation(.easeInOut(duration: 0.2)) {
            showStickyHeader = header
            showStickyFooter = footer
        }
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// MARK: - Row labels
// ─────────────────────────────────────────────────────────────────────────────

private struct CategoryRowLabel: View {
    let name: String
    let count: Int
    let isFocused: Bool

    var body: some View {
        HStack {
            Text(name)
                .font(.system(size: 28, weight: isFocused ? .bold : .medium))
                .foregroundStyle(isFocused ? Color.black : Color.white)
                .lineLimit(1)
            Spacer()
            Text("\(count)")
                .font(.system(size: 24, weight: .regular))
                .foregroundStyle(isFocused ? Color.black.opacity(0.55) : Color.white.opacity(0.45))
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ChannelRowLabel: View {
    let channel: LiveChannel
    let index: Int
    let isSelected: Bool
    let isFocused: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            // Poster thumbnail
            ZStack {
                LinearGradient(
                    colors: [
                        isFocused ? .black.opacity(0.2) : .white.opacity(0.15),
                        isFocused ? .black.opacity(0.2) : .white.opacity(0.15)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                if let path = channel.poster, !path.isEmpty, let url = URL(string: path) {
                    CachedImageView(imageURL: url)
                        .scaledToFit()
                        .frame(width: 80, height: 80)
                        .clipped()
                } else {
                    Image(systemName: "play.tv")
                        .font(.system(size: 42, weight: .medium))
                        .foregroundColor(ZebraIPTVTheme.Colors.textSecondary)
                }
            }
            .frame(width: 140, height: 80)
            .clipShape(RoundedRectangle(cornerRadius: 12))

            // Number badge
            Text("\(index + 1)")
                .font(Font.sfPro(size: 28, weight: isFocused ? .bold : .semibold))
                .foregroundColor(isFocused ? .black : ZebraIPTVTheme.Colors.textPrimary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(isFocused ? .black.opacity(0.2) : .white.opacity(0.15))
                )

            // Channel name (scrolls when selected and focused and truncated)
            Group {
                if isSelected && isFocused {
                    ScrollingLabelView(
                        text: channel.name,
                        font: Font.sfPro(size: 28, weight: .bold),
                        color: .black,
                        isActive: true
                    )
                    .frame(height: 30)
                } else {
                    Text(channel.name)
                        .font(Font.sfPro(size: 28, weight: isFocused ? .bold : .medium))
                        .foregroundColor(isFocused ? .black : ZebraIPTVTheme.Colors.textPrimary)
                        .lineLimit(1)
                }
            }

            Spacer()
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// MARK: - DetailPanel (details column)
// ─────────────────────────────────────────────────────────────────────────────
private struct DetailPanel: View {
    let playingChannel: LiveChannel?
    let categoryName: String?
    /// When no channel is selected: show selected category name if any, else focused category name. Shown below "NO CHANNEL SELECTED".
    let categoryLabelWhenNoChannel: String?
    @Binding var playerTileFrame: CGRect
    let epgEntries: [EPGEntry]
    let epgCurrentTime: Date
    let isLoadingEPG: Bool
    let playerError: String?
    let isPlayerFullscreen: Bool
    @Binding var isChannelFavorited: Bool
    // Each real focusable element has its own binding.
    // Spatial nav (touchpad swipe) moves between them naturally on all remote types.
    // Programmatic column entry always targets isDetailPlayerFocused.
    @FocusState.Binding var isDetailPlayerFocused: Bool
    @FocusState.Binding var isDetailFavoriteFocused: Bool
    @FocusState.Binding var focusedEPGId: String?
    var focusNamespace: Namespace.ID
    let onNavigateLeft: () -> Void
    let onEnterFullscreen: () -> Void
    let onToggleFavorite: () -> Void
    let onSelectEPG: (EPGEntry) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            playerTileView
            metadataSection
            epgSection
            Spacer()
        }
        .frame(maxWidth: isPlayerFullscreen ? .infinity : 720, alignment: .topLeading)
    }

    // MARK: - Navigate left (shared by all elements in the column)

    /// Called from .onMoveCommand(.left) on every focusable in this column.
    private func navigateLeft() {
        print("[LIVE TV FOCUS] detail column onMoveCommand(.left) → onNavigateLeft()")
        onNavigateLeft()
    }

    // MARK: - Player tile

    private var playerTileView: some View {
        GeometryReader { geo in
            Button {
                if playingChannel != nil { onEnterFullscreen() }
            } label: {
                playerTileContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .buttonStyle(LivePreviewTileButtonStyle())
            .contentShape(Rectangle())
            .focused($isDetailPlayerFocused)
            .onMoveCommand { dir in
                switch dir {
                case .left: navigateLeft()
                case .down:
                    isDetailPlayerFocused = false
                    isDetailFavoriteFocused = true
                default: break
                }
            }
            .onAppear { playerTileFrame = geo.frame(in: .global) }
        }
        .frame(maxWidth: .infinity)
        .aspectRatio(16 / 9, contentMode: .fit)
    }

    @ViewBuilder
    private var playerTileContent: some View {
        let strokeColor: Color = isDetailPlayerFocused ? .white : .white.opacity(0.3)
        let strokeWidth: CGFloat = isDetailPlayerFocused ? 4 : 1
        let shadowColor: Color = isDetailPlayerFocused ? .white.opacity(0.5) : .clear
        let cornerRadius: CGFloat = isPlayerFullscreen ? 0 : 18
        ZStack {
            RoundedRectangle(cornerRadius: 18).fill(Color.white.opacity(0.10))
            playerTileEmptyState
            playerTileErrorState
        }
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius)
                .stroke(strokeColor, lineWidth: strokeWidth)
                .shadow(color: shadowColor, radius: 12)
        )
    }

    @ViewBuilder
    private var playerTileEmptyState: some View {
        if playingChannel == nil {
            VStack(spacing: 12) {
                Image(systemName: "play.tv")
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundColor(.white.opacity(0.65))
                Text("No channel selected")
                    .font(.headline)
                    .foregroundColor(.white.opacity(0.65))
            }
        }
    }

    @ViewBuilder
    private var playerTileErrorState: some View {
        if playingChannel != nil, playerError != nil {
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 38, weight: .semibold))
                    .foregroundColor(ZebraIPTVTheme.Colors.textSecondary)
                Text("Live preview isn’t available ")
                    .font(.headline)
                    .foregroundColor(ZebraIPTVTheme.Colors.textSecondary)

            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black.opacity(0.5))
        }
    }

    // MARK: - Metadata + Favorite

    @ViewBuilder
    private var metadataSection: some View {
        HStack(spacing: 12) {
            if playingChannel != nil {
                channelPoster
            }
            channelNameBlock
            Spacer()
            if playingChannel != nil {
                favoriteButton
            }
        }
    }

    @ViewBuilder
    private var channelPoster: some View {
        if playingChannel == nil {
            EmptyView()
        } else if let poster = playingChannel?.poster, let url = URL(string: poster), !poster.isEmpty {
            CachedImageView(imageURL: url)
                .frame(width: 100, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        } else {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.white.opacity(0.08))
                .frame(width: 100, height: 56)
                .overlay(Image(systemName: "play.tv").foregroundColor(.white.opacity(0.6)))
        }
    }

    private var channelNameBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(playingChannel?.name ?? "NO CHANNEL SELECTED")
                .font(.system(size: 28, weight: .bold))
                .foregroundColor(.white)
                .lineLimit(1)
            if playingChannel != nil, let categoryName {
                Text(categoryName)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundColor(.white.opacity(0.65))
                    .lineLimit(1)
            } else if playingChannel == nil, let categoryLabelWhenNoChannel {
                Text(categoryLabelWhenNoChannel)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundColor(.white.opacity(0.65))
                    .lineLimit(1)

            }
        }
    }

    /// Real focusable favorite button — spatial nav (touchpad swipe down from player tile)
    /// lands here naturally. .onMoveCommand traps right and routes left out of the column.
    /// Only shown when a channel is selected.
    private var favoriteButton: some View {
        PlayerMetaButton(
            icon: isChannelFavorited ? "star.fill" : "star",
            isFocused: isDetailFavoriteFocused,
            isActive: isChannelFavorited,
            onTap: {
                isChannelFavorited.toggle()
                onToggleFavorite()
            }
        )
        .focused($isDetailFavoriteFocused)
        .onMoveCommand { dir in
            switch dir {
            case .left: navigateLeft()
            case .up:
                isDetailFavoriteFocused = false
                isDetailPlayerFocused = true
            case .down:
                if let firstEPG = epgEntries.first {
                    isDetailFavoriteFocused = false
                    focusedEPGId = firstEPG.id
                }
            default: break
            }
        }
    }

    // MARK: - EPG

    private var currentEPGEntry: EPGEntry? {
        let currentTimestamp = Int(epgCurrentTime.timeIntervalSince1970)
        return epgEntries.first { entry in
            guard let start = Int(entry.startTimestamp),
                  let stop  = Int(entry.stopTimestamp) else { return false }
            return currentTimestamp >= start && currentTimestamp <= stop
        }
    }

    @ViewBuilder
    private var epgSection: some View {
        if playingChannel != nil {
            VStack(alignment: .leading, spacing: 8) {
                epgNowTitle
                epgNowDescription
                Text("Now Playing")
                    .font(Font.sfPro(size: 25, weight: .bold))
                    .foregroundColor(.white.opacity(0.8))
                epgList
            }
        }
    }

    @ViewBuilder
    private var epgNowTitle: some View {
        HStack {
            if let title = currentEPGEntry?.title, !LiveEPGEntry.decode(title).isEmpty {
                Text(LiveEPGEntry.decode(title))
                    .font(Font.sfPro(size: 25, weight: .bold))
                    .foregroundColor(.white)
            } else {
                Text("NO EPG Available")
                    .font(Font.sfPro(size: 25, weight: .bold))
                    .foregroundColor(.white)
            }
            Spacer()
        }
    }

    @ViewBuilder
    private var epgNowDescription: some View {
        if let desc = currentEPGEntry?.description, !LiveEPGEntry.decode(desc).isEmpty {
            Text(LiveEPGEntry.decode(desc))
                .font(Font.sfPro(size: 21, weight: .medium))
                .foregroundColor(.white)
                .multilineTextAlignment(.leading)
                .lineLimit(3)
                .frame(maxWidth: .infinity, minHeight: 103, maxHeight: 103, alignment: .topLeading)
        } else {
            Text("")
                .font(Font.sfPro(size: 25, weight: .bold))
                .foregroundColor(.white)
                .lineLimit(3)
                .frame(height: 103)
                .multilineTextAlignment(.leading)
        }
    }

    /// Placeholder entries when EPG is empty — 4 rows, same style as real entries, each 1 hour after the previous.
    private var emptyEPGPlaceholderEntries: [EPGEntry] {
        let now = Int(epgCurrentTime.timeIntervalSince1970)
        return (0..<4).map { index in
            let start = now + Int(index) * 3600
            let stop = start + 3600
            return EPGEntry(
                id: "epg-empty-placeholder-\(index)",
                epgId: "",
                title: "EPG Not Available",
                lang: "",
                start: "",
                end: "",
                description: nil,
                channelId: "",
                startTimestamp: String(start),
                stopTimestamp: String(stop)
            )
        }
    }

    @ViewBuilder
    private var epgList: some View {
        if isLoadingEPG {
            ProgressView().tint(.white)
        } else if epgEntries.isEmpty {
            ForEach(emptyEPGPlaceholderEntries, id: \.id) { entry in
                epgItemView(entry: entry)
            }
            .disabled(true)
            .allowsHitTesting(false)
        } else {
            ForEach(epgEntries, id: \.id) { entry in
                epgItemView(entry: entry)
            }
        }
    }

    /// Each EPG row is a real focusable Button so touchpad swipe-down from
    /// the favorite button reaches them naturally. Left arrow exits the column.
    private func epgItemView(entry: EPGEntry) -> some View {
        let isFocused        = focusedEPGId == entry.id
        let isCurrentlyPlaying = currentEPGEntry?.id == entry.id
        let cornerRadius: CGFloat = 12
        let textColor: Color = isFocused ? .black : (isCurrentlyPlaying ? .white : .white.opacity(0.7))
        let fillColor: Color = isFocused
            ? ZebraIPTVTheme.Colors.white100
            : (isCurrentlyPlaying ? Color.white.opacity(0.20) : Color.white.opacity(0.10))

        let isPlaceholder = entry.id.hasPrefix("epg-empty-placeholder")
        return Button(action: {
            guard !isPlaceholder else { return }
            onSelectEPG(entry)
        }) {
            HStack(spacing: 12) {
                epgTimeStack(
                    startTime: LiveEPGEntry.clockTime(entry.startTimestamp),
                    endTime:   LiveEPGEntry.clockTime(entry.stopTimestamp),
                    textColor: textColor, isCurrentlyPlaying: isCurrentlyPlaying
                )
                epgTitleView(
                    title: LiveEPGEntry.decode(entry.title),
                    isCurrentlyPlaying: isCurrentlyPlaying, isFocused: isFocused
                )
                Spacer()
            }
            .padding(.horizontal, 16)
            .frame(height: 66)
            .background(epgBackground(cornerRadius: cornerRadius, fillColor: fillColor, isFocused: isFocused, isCurrentlyPlaying: isCurrentlyPlaying))
        }
        .buttonStyle(EPGRowButtonStyle())
        .focusEffectDisabled(true)
        .focused($focusedEPGId, equals: entry.id)
        .onMoveCommand { dir in
            switch dir {
            case .left: navigateLeft()
            case .up:
                // First EPG row → go back to favorite button
                if epgEntries.first?.id == entry.id {
                    focusedEPGId = nil
                    isDetailFavoriteFocused = true
                }
                // Other rows → let spatial nav move up naturally
            default: break
            }
        }
    }

    @ViewBuilder
    private func epgTimeStack(startTime: String, endTime: String, textColor: Color, isCurrentlyPlaying: Bool) -> some View {
        HStack(spacing: 6) {
            Text(startTime)
                .font(Font.sfPro(size: 23, weight: .bold)).foregroundColor(textColor)
            Text("-")
                .font(Font.sfPro(size: 23, weight: .bold)).foregroundColor(textColor)
            ZStack(alignment: .topTrailing) {
                Text(endTime)
                    .font(Font.sfPro(size: 23, weight: .bold)).foregroundColor(textColor)
                if isCurrentlyPlaying {
                    Circle().fill(Color.red).frame(width: 12, height: 12).offset(x: 6, y: -6)
                }
            }
        }
        .fixedSize()
    }

    @ViewBuilder
    private func epgTitleView(title: String, isCurrentlyPlaying: Bool, isFocused: Bool) -> some View {
        if isCurrentlyPlaying {
            ScrollingLabelView(text: title, font: Font.sfPro(size: 23, weight: .bold),
                               color: isFocused ? .black : .white, isActive: true)
                .frame(height: 30)
        } else {
            Text(title)
                .font(Font.sfPro(size: 23, weight: .bold))
                .foregroundColor(isFocused ? .black : .white.opacity(0.7))
                .lineLimit(1).truncationMode(.tail)
        }
    }

    @ViewBuilder
    private func epgBackground(cornerRadius: CGFloat, fillColor: Color, isFocused: Bool, isCurrentlyPlaying: Bool) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius).fill(fillColor)
            // Focused: same stroke + glow look as the player tile
            RoundedRectangle(cornerRadius: cornerRadius)
                .stroke(
                    isFocused ? ZebraIPTVTheme.Colors.textPrimary.opacity(0.1) : ZebraIPTVTheme.Colors.textPrimary.opacity(0.1),
                    lineWidth: isFocused ? 4 : 1
                )
            if isFocused {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(ZebraIPTVTheme.Colors.textPrimary, lineWidth: 10)
                    .opacity(0.7)
            }
            // Currently-playing inner border
            if isCurrentlyPlaying && !isFocused {
                RoundedRectangle(cornerRadius: cornerRadius - 1.5)
                    .stroke(Color.white.opacity(0.2), lineWidth: 3).padding(1.5)
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isFocused)
    }

    // MARK: - Helpers

}

private struct NoFocusEffectButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color.clear)
            .contentShape(Rectangle())
    }
}
struct EPGEntry: Codable, Identifiable, Equatable {
    let id: String
    let epgId: String
    let title: String
    let lang: String
    let start: String
    let end: String
    let description: String?
    let channelId: String
    let startTimestamp: String
    let stopTimestamp: String

    enum CodingKeys: String, CodingKey {
        case id, title, lang, start, end, description
        case epgId = "epg_id"
        case channelId = "channel_id"
        case startTimestamp = "start_timestamp"
        case stopTimestamp = "stop_timestamp"
    }
}

struct EPGResponse: Codable {
    let epgListings: [EPGEntry]

    enum CodingKeys: String, CodingKey {
        case epgListings = "epg_listings"
    }
}


