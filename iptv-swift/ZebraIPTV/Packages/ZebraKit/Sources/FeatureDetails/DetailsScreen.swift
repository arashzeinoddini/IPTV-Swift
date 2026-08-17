import SwiftUI
import ZebraCore
import ZebraDesignSystem
import ZebraHero

/// Details — movie or series.
///
/// ## The shape (design, 2026-08-06)
///
/// Full-bleed backdrop artwork over the right half, darkening leftwards — the *same* hero backdrop the
/// feed screens use, not a second picture. Over it, two columns that float: **no card, no container, no
/// divider**. The left column is the hero's own text block (title, meta, genres + rating, overview),
/// then the current version's name, then a wide Play capsule with a caption belonging to it, then the
/// action list. The right column is the panel, under a small grey heading.
///
/// A **movie is the same screen without the season rows**. Nothing else changes.
///
/// ## Two rules that surprise people
///
/// 1. **The tabs switch on focus, not on Enter.** Moving down the left column changes the right panel as
///    you go. Both apps do this deliberately: on a TV "look at it" is cheaper than "select it", which
///    makes the right panel a preview rather than a destination.
/// 2. **The hero swaps to its progress variant only while Play holds focus.** The episode still and the
///    bar are an answer to "what happens if I press this" (`DetailsActionButtons.tsx:370-375`), and the
///    owner ruled in D3 that Details keeps the feed hero's progress treatment. ⚠️ The 2026-08-06 design
///    shows the plain meta line under a focused, resuming Play button, so the two may disagree — flagged
///    for the owner rather than decided here, because it is a *behaviour* and this round is the layout.
///
/// ## What the host supplies
///
/// The package cannot reach the app's player, its person screen or its navigation, so those are
/// parameters — the same seam `HomeScreen.detailDestination` is.
@MainActor
public struct DetailsScreen: View {
    @FocusState private var focus: DetailsFocus?

    @State private var model: DetailsViewModel
    /// Which panel the right side is showing. Driven by tab **focus**, and held separately from `focus`
    /// so that moving Right into the panel does not blank it.
    @State private var activeTabID: String?
    /// The row each panel was last left on, so returning to a tab restores it. The shipped app does this
    /// (`:1588-1596`) and React does not.
    @State private var panelRowMemory: [String: Int] = [:]
    @State private var hasTakenEntryFocus = false
    @State private var trailerModalURL: String?
    /// **The left column's own memory** — the row focus was last on over there.
    ///
    /// The panels have `panelRowMemory`; this is its counterpart, and its absence was the owner's third
    /// report: *"when I come back to the left column it should focus the item that was there before."*
    /// Left from the panel is a plain focus move, so without a named default the engine picks by geometry
    /// — the tab nearest the row you were standing on, which is rarely the one you left.
    @State private var lastColumnFocus: DetailsFocus = .play

    /// Bumped by the host when Right is pressed in the sidebar
    /// (`NavigationViewModel.contentResumeFocusRequest`) — the counter every other content screen in the
    /// app answers (`HomeScreen`, `ContentFeedView.swift:590`, `AccountContentView.swift:137`,
    /// `LiveTVPageView.swift:426`). Details did not, which is the owner's first report: *"on the Details
    /// screen, once you go to the sidebar focus never comes back."* It cannot come back on its own — the
    /// shell disables the whole content view while the rail holds focus, so nothing inside can claim it.
    private var resumeFocusRequest: Int = 0

    private let onPlay: (PlayerHandoff) -> Void
    private let onPlayTrailer: (String, String) -> Void
    private let onOpenPerson: (Int) -> Void
    private let onOpenSimilar: (SimilarContent, ContentKind) -> Void
    private let onRoute: (PlayRoute) -> Void

    /// - Parameters:
    ///   - onPlay: present the existing player. The call site lives in the app target, which keeps this
    ///     package free of the player dependency and compiling on macOS.
    ///   - onPlayTrailer: `(videoURL, title)`. Same player, same reason.
    ///   - onOpenSimilar: the recommended title's kind is **the current screen's** — see `openSimilar`.
    ///   - onRoute: `.playlists` / `.subscription`, when Play is a call to action rather than a play.
    public init(
        model: DetailsViewModel,
        resumeFocusRequest: Int = 0,
        onPlay: @escaping (PlayerHandoff) -> Void,
        onPlayTrailer: @escaping (String, String) -> Void = { _, _ in },
        onOpenPerson: @escaping (Int) -> Void = { _ in },
        onOpenSimilar: @escaping (SimilarContent, ContentKind) -> Void = { _, _ in },
        onRoute: @escaping (PlayRoute) -> Void = { _ in }
    ) {
        _model = State(initialValue: model)
        self.resumeFocusRequest = resumeFocusRequest
        self.onPlay = onPlay
        self.onPlayTrailer = onPlayTrailer
        self.onOpenPerson = onOpenPerson
        self.onOpenSimilar = onOpenSimilar
        self.onRoute = onRoute
    }

    // MARK: - Body

    public var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                HeroBackdropView(source: backdropSource, defaultImage: nil)

                columns(screenWidth: geometry.size.width)
                    .padding(.leading, Self.leadingInset)
                    .padding(.top, Self.topInset)
                    .padding(.trailing, Self.trailingInset)
                    .padding(.bottom, Self.bottomInset)

                toastOverlay
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
        }
        .background(ZebraColors.background)
        .ignoresSafeArea()
        .task { await appear() }
        .onChange(of: focus) { _, newValue in focusChanged(to: newValue) }
        // Right from the sidebar. `resumeFocus` puts it back where the user left it, which on this screen
        // is the left column's last row — never a panel row, because Right from the rail arrives at the
        // left edge of the content.
        .onChange(of: resumeFocusRequest) { _, _ in Task { await resumeFocus() } }
        // An overlay rather than a `fullScreenCover`: the cover modifier does not exist on macOS, and
        // this package builds for the host so `swift test` stays the fast half of the verify gate. On
        // tvOS the two render the same — full-bleed, focus trapped inside by `.focusSection()`.
        .overlay {
            if let trailerModalURL {
                TrailerModal(
                    url: trailerModalURL,
                    metadata: model.trailerMetadata[trailerModalURL],
                    onPlay: {
                        onPlayTrailer(
                            trailerModalURL,
                            model.trailerMetadata[trailerModalURL]?.title ?? DetailsStrings.trailers
                        )
                    },
                    onClose: closeTrailerModal
                )
                .transition(.opacity)
            }
        }
    }

    /// **The hero is a band across the top, and the two columns are below it.**
    ///
    /// React: a `space-y-6` block holding `DetailsHero` and `DetailsVersionTitle`, and *then* a
    /// `flex-1 flex` row with the left and right columns (`Details.screen.tsx:81-97`). The previous
    /// round put the hero text inside the left column, which is what let the right panel run up beside
    /// it — the owner's report: *"the right column … is stretched all the way up and has gone into the
    /// hero's territory."*
    @ViewBuilder
    private func columns(screenWidth: CGFloat) -> some View {
        // `UIScreen.main.bounds.width * 0.38` is the shipped left column
        // (`DetailContentViewRefactored.swift:831`), so the fraction is taken of the **screen**, not of
        // the padded content, or the column would come out ~50 pt narrow.
        let leftWidth = max(Self.minimumLeftColumnWidth, screenWidth * Self.leftColumnWidthFraction)

        VStack(alignment: .leading, spacing: Spacing.large) {
            heroBand

            HStack(alignment: .top, spacing: Spacing.xxLarge) {
                if model.isShowingSkeleton {
                    DetailsSkeleton(width: leftWidth, focus: $focus)
                } else {
                    leftColumn(width: leftWidth)
                        // **Where Left from the panel lands.** The column is already one focus section
                        // (`DetailsActionColumn`), so this only names the row inside it — the one focus
                        // was last on over here. Without a name the engine picks by geometry, which from
                        // a row halfway down the panel is whatever tab happens to sit at that height.
                        //
                        // `.userInitiated`, not the default: the geometric candidate is a real one, and at
                        // `.automatic` the default is a suggestion rather than an answer.
                        .defaultFocus($focus, lastColumnFocus, priority: .userInitiated)
                }

                // No divider and no box: both columns float on the backdrop.
                //
                // **The versions panel shimmers too.** The right side used to be hidden outright while the
                // screen was a skeleton (`.opacity(0)`), so the first frames showed a shimmering left
                // column beside an empty half-screen — the owner: *"the versions shimmer should show in
                // the initial skeleton as well; right now only the left-hand shimmers appear."* Versions is
                // what the panel opens on, so its own loading state is the honest placeholder, and it
                // carries the headings and the card heights the loaded panel has.
                Group {
                    if model.isShowingSkeleton {
                        DetailsVersionsPanel(
                            versions: [],
                            selected: nil,
                            isLoading: true,
                            onSelect: { _ in },
                            focus: $focus
                        )
                    } else {
                        rightPanelSection
                    }
                }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    // **The per-panel focus memory, declaratively.** `.focusSection()` makes the panel
                    // one destination for a Right press, and `.defaultFocus` names the row it lands on
                    // — the row the user left, or its first row on a panel never visited, which is the
                    // owner's second report: *"when I go from Season 1 to its episodes it should land on
                    // the first item."* `rememberedRowFocus` answers 0 for exactly that case.
                    //
                    // Same `.userInitiated` as the column, and for the same reason.
                    .focusSection()
                    .defaultFocus($focus, rememberedRowFocus, priority: .userInitiated)
                    .animation(DetailsPanelMetrics.panelSwitch, value: activeTabID)
            }
        }
    }

    /// The hero's text and, under it, the selected version's name — React's `space-y-6` pair.
    private var heroBand: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            // The band shimmers with the rest of the screen, from the **same** metrics its loaded twin
            // reads — S2 §4.6's rule, and the reason `HeroTextColumnShimmer` takes a metrics value.
            if model.isShowingSkeleton {
                HeroTextColumnShimmer(metrics: Self.heroMetrics(width: nil))
            } else {
                HeroTextColumn(presentation: heroPresentation, metrics: Self.heroMetrics(width: nil))
            }

            // Hidden, **not collapsed**: the columns below must not move when a version resolves a beat
            // after the hero does. React renders `null` until then (`DetailsVersionTitle.tsx:11`), but
            // React's hero is a fixed `h-[27rem]`, so nothing moves there either.
            Text(model.selectedVersion?.title ?? " ")
                .zebraTextStyle(ZebraTypography.body)
                .foregroundStyle(ZebraColors.textTertiary)
                .lineLimit(1)
                .opacity(model.selectedVersion == nil ? 0 : 1)
        }
        .frame(maxWidth: HeroMetrics.standard.maxWidth, alignment: .leading)
        // **The band takes its own height and no more.**
        //
        // `HeroColumnFrame` ends in a `Spacer(minLength: 0)` — it is what pins the slots to the top of the
        // reservation instead of spreading them through it. That Spacer also makes the band *flexible*, and
        // a flexible child of this `VStack` is handed a share of whatever vertical space the screen has
        // left over. The band therefore grew past its reservation and pushed the two columns down with it.
        //
        // The arithmetic, for the owner's two lines: Re:ZERO's column is a two-line title (2 × 96) + the
        // progress meta line (28) + the episode name (28) + the overview's three reserved lines (84) +
        // three 12 pt gaps = 368, and with `Spacing.small` and the version line above `Spacing.large` the
        // columns belong at 70 + 368 + 12 + 24 + 20 = **494** — the green line. They were at 577, and the
        // 83 pt difference was exactly this share.
        //
        // React cannot have the bug: its hero is a fixed `h-[27rem]` box with the text clamped inside it
        // (`DetailsHero.tsx:91`, `HeroCommonUi.tsx:157` / `:297`), so the columns start at the same place
        // whatever the title does. `fixedSize` is that promise expressed the SwiftUI way — the reservation
        // is still `heroPanelHeight`, and it is still the shimmer's, so nothing moves when the data lands.
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Left column

    private func leftColumn(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            DetailsActionColumn(
                play: model.playAction,
                subLine: model.playSubLine,
                showsFavorite: !model.gate.isGuest,
                isFavorite: model.isFavorite,
                isTogglingFavorite: model.isTogglingFavorite,
                showsPlayFromBeginning: model.showsPlayFromBeginning,
                tabs: model.tabs,
                activeTabID: activeTabID,
                onPlay: play,
                onPlayFromBeginning: playFromBeginning,
                onToggleFavorite: { Task { await model.toggleFavorite() } },
                focus: $focus
            )
        }
        .frame(width: width, alignment: .leading)
        // **Bounded by the row, exactly as the right column is.**
        //
        // Without this the column is only as tall as it wants to be, and the tail's `GeometryReader` —
        // which reports whatever height it is proposed — measured a viewport larger than the screen has
        // room for. `ColumnFocusStop` then had nothing to push against: its bottom requirement
        // (`itemOrigin + itemHeight + bottomReserve - viewportHeight`) came out negative, so the tail
        // stayed where it was and the focused row sat on the screen's bottom edge with the next one cut
        // off below it. The rule was right and its input was wrong — the owner's *"when it isn't the last
        // item, focus should lock one from the end"*, which is what the stop already computes.
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// The hero, filled from Details' own payload. Same component, same metrics, same animation as Home.
    private var heroPresentation: HeroPresentation {
        guard let content = model.content else {
            return HeroPresentation(
                title: "",
                titleStyle: HeroPresentation.titleStyle(for: ""),
                metaSegments: [],
                genresText: nil,
                ratingText: nil,
                overview: nil,
                progress: nil,
                coverPath: nil,
                isPlayable: true
            )
        }
        return HeroPresentation(
            content: content,
            watchProgress: model.watchProgress,
            showProgress: focus == .play,
            episode: model.currentEpisode,
            isPlayable: model.isPlayable
        )
    }

    /// **The cover shimmers with the rest of the screen**, which is the same rule Home follows and the
    /// owner asked for here: *"add the cover shimmer to the details skeleton — it goes on the hero."*
    ///
    /// Keyed on `isShowingSkeleton`, not on `content == nil`. Those differ by `isLoadingStatic`, which is
    /// true on a revisit whose payload is being refreshed behind a cached copy — the screen shows its
    /// skeleton then, and a sharp cover over shimmering text is the mismatch S2 §4.6 exists to prevent.
    private var backdropSource: HeroBackdropSource {
        guard !model.isShowingSkeleton else { return .loading }
        return .cover(FeedImageURL.make(from: heroPresentation.coverPath))
    }

    // MARK: - The right panel

    /// The panel, under its small grey heading.
    ///
    /// The Versions panel supplies **two** headings of its own — `Current Version` and `Other Versions`,
    /// which is what the design shows — so it is the one case that opts out of this one.
    @ViewBuilder
    private var rightPanelSection: some View {
        if case .versions = resolvedPanel {
            rightPanel
        } else {
            VStack(alignment: .leading, spacing: Spacing.small) {
                if let heading = panelHeading {
                    PanelHeading(heading)
                }
                rightPanel
            }
        }
    }

    private var panelHeading: String? {
        switch resolvedPanel {
        case .versions, .notAvailable: return nil
        case let .season(number): return DetailsStrings.seasonTitle(number)
        case .trailers: return DetailsStrings.trailers
        case .castCrew: return DetailsStrings.castAndCrew
        case .similar: return DetailsStrings.moreLikeThis
        }
    }

    @ViewBuilder
    private var rightPanel: some View {
        switch resolvedPanel {
        case .versions:
            DetailsVersionsPanel(
                versions: model.versions,
                selected: model.selectedVersionHandle,
                isLoading: model.isLoadingVersions,
                onSelect: selectVersion,
                focus: $focus
            )
        case let .season(number):
            DetailsEpisodesPanel(
                season: model.seasons.first { $0.seasonNumber == number },
                seasonNumber: number,
                isLoading: model.isLoadingSeasons,
                watchProgress: model.watchProgress,
                onSelect: playEpisode,
                focus: $focus
            )
        case .trailers:
            DetailsTrailersPanel(
                urls: model.trailerURLs,
                visibleURLs: model.visibleTrailerURLs,
                metadata: model.trailerMetadata,
                onSelect: { trailerModalURL = $0 },
                onRowAppear: model.trailerRowAppeared,
                focus: $focus
            )
        case .castCrew:
            DetailsCastCrewPanel(
                castCrew: model.castCrew,
                isLoading: model.isLoadingCastCrew,
                onSelect: onOpenPerson,
                focus: $focus
            )
        case .similar:
            DetailsSimilarPanel(
                similar: model.similar,
                isLoading: model.isLoadingSimilar,
                onSelect: openSimilar,
                focus: $focus
            )
        case .notAvailable:
            PanelEmptyState(DetailsStrings.notAvailableForPlayback)
        }
    }

    private enum Panel: Equatable {
        case versions
        case season(Int)
        case trailers
        case castCrew
        case similar
        case notAvailable
    }

    /// The focused tab's panel, or the default one.
    ///
    /// The default is the Versions list when the title is playable and the user is not a guest, and the
    /// "not available for playback" copy otherwise (`DetailsContentDisplay.tsx:30-41`). Up on the first
    /// tab clears `activeTabID` and returns here.
    private var resolvedPanel: Panel {
        guard let activeTabID, let tab = model.tabs.first(where: { $0.id == activeTabID }) else {
            return DetailsTabs.showsVersionsByDefault(isPlayable: model.isPlayable, isGuest: model.gate.isGuest)
                ? .versions
                : .notAvailable
        }
        switch tab {
        case .versions: return .versions
        case let .season(number, _): return .season(number)
        case .trailers: return .trailers
        case .castCrew: return .castCrew
        case .moreLikeThis: return .similar
        case .seasonPlaceholder: return .notAvailable
        }
    }

    /// Which row the current panel should hand focus to when it is entered from the left.
    ///
    /// The row the user was last on in *this* panel, or its first row. Keyed by tab id rather than by
    /// panel case, so the seasons of two different versions do not share a memory.
    private var rememberedRowFocus: DetailsFocus {
        let index = activeTabID.flatMap { panelRowMemory[$0] } ?? 0
        switch resolvedPanel {
        case .versions, .notAvailable: return .version(index)
        case .season: return .episode(index)
        case .trailers: return .trailer(index)
        case .castCrew: return .person(index)
        case .similar: return .similar(index)
        }
    }

    // MARK: - Toast

    /// Two lines — `Server switched to:` and the version's name — in the design-system capsule, whose
    /// `messageLineLimit` is already 2.
    @ViewBuilder
    private var toastOverlay: some View {
        if let toast = model.toast {
            ZebraToast(message: toast)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(Spacing.xxLarge)
                .transition(.opacity)
                .task(id: toast) {
                    try? await Task.sleep(for: Self.toastDuration)
                    model.dismissToast()
                }
        }
    }

    // MARK: - Focus

    private func appear() async {
        // **Before the first suspension.** Nothing claimed focus while the content was in flight, so on
        // a screen entered from the rail the engine simply left focus where it was — on the sidebar —
        // and the owner had to press Right to get into a page that was already drawn. The skeleton's own
        // `.task { focus = .skeleton }` cannot fix it: `.task` is asynchronous, and while the rail holds
        // focus the shell disables this whole subtree, so that write names a view that cannot take focus
        // and is dropped in silence (KI-54). This one runs synchronously on the first body of the task,
        // in the same frame the screen is built.
        if focus == nil { focus = .skeleton }

        await model.appear()
        model.reappear()
        await takeEntryFocus()
    }

    /// Entry focus is the **Play button**, once per `(tmdbId, kind)`, ~50 ms after the content resolves
    /// (React's `useScreenFocusPolicy`). While the screen is still a skeleton the skeleton holds focus,
    /// so the remote is never dead — the shipped app's eight overlapping timers are not ported.
    private func takeEntryFocus() async {
        guard !hasTakenEntryFocus, model.content != nil else { return }
        hasTakenEntryFocus = true
        try? await Task.sleep(for: Self.entryFocusDelay)
        focus = .play
    }

    /// Focus, back from the sidebar.
    ///
    /// The delay is `takeEntryFocus`'s, for the same reason: a `@FocusState` write lands on nothing while
    /// the shell still has the content view disabled, and it re-enables it in the same turn as the bump.
    ///
    /// It does **not** guard on `focus == nil`. Coming back from the rail, this screen's `focus` is
    /// already nil — the sidebar had it — so a guard would be the whole of the fix undone.
    private func resumeFocus() async {
        try? await Task.sleep(for: Self.entryFocusDelay)
        focus = lastColumnFocus
    }

    private func focusChanged(to newValue: DetailsFocus?) {
        guard let newValue else { return }

        if let tabID = newValue.tabID {
            // **Tabs switch on focus.** This is the whole mechanism.
            activeTabID = tabID
            if let tab = model.tabs.first(where: { $0.id == tabID }) {
                if case let .season(number, _) = tab { model.selectSeason(number) }
            }
            loadPanelPayloadIfNeeded(for: tabID)
        } else if !newValue.isInRightPanel {
            // Play / Favorites / Play from Beginning: the panel returns to its default, which is what
            // Up on the first tab does in React (`DetailsTabs.tsx:200-208`).
            activeTabID = nil
        }

        if let index = newValue.rowIndex, let activeTabID {
            panelRowMemory[activeTabID] = index
        } else if !newValue.isInRightPanel {
            // The left column's counterpart to `panelRowMemory`, and what Left from the panel comes back
            // to. Written for every left-column position, tabs included.
            lastColumnFocus = newValue
        }
    }

    private func loadPanelPayloadIfNeeded(for tabID: String) {
        switch tabID {
        case DetailsTab.castCrew.id:
            Task { await model.loadCastCrewIfNeeded() }
        case DetailsTab.moreLikeThis.id:
            Task { await model.loadSimilarIfNeeded() }
        case DetailsTab.trailers.id:
            for url in model.visibleTrailerURLs {
                Task { await model.loadTrailerMetadataIfNeeded(url: url) }
            }
        default:
            break
        }
    }

    // MARK: - Actions

    private func play() {
        switch model.playAction.route {
        case .play:
            guard let handoff = model.handoff(source: .playButton) else { return }
            onPlay(handoff)
        case .playlists, .subscription:
            onRoute(model.playAction.route)
        case .none:
            break
        }
    }

    private func playFromBeginning() {
        guard let handoff = model.handoff(source: .playFromBeginning) else { return }
        onPlay(handoff)
    }

    private func playEpisode(_ episode: SeasonEpisode) {
        model.selectEpisode(episode)
        guard let handoff = model.handoff(source: .episodeRow, episode: episode) else { return }
        onPlay(handoff)
    }

    /// React's `handleItemSelect`, in its order (`Versions.tsx:100-136`):
    ///
    /// 1. write the local selection — which clears the seasons, so the tabs fall back to their shimmer
    ///    (`useContentDetails.store.ts:78-95`);
    /// 2. **move focus to the Play button** — `SpatialNavigation.setFocus(…BUTTONS.PLAY)` at `:125`,
    ///    synchronously and *before* the request;
    /// 3. fire `POST /v2/contents/select-version` (`:127`);
    /// 4. show the toast (`:130-135`).
    ///
    /// Steps 3 and 4 are not ordered against each other — the toast is shown before the request resolves
    /// and a failure is never surfaced (**KI-48**).
    ///
    /// The focus move is re-asserted a frame later because the panel it was on is being torn down in the
    /// same update: a `@FocusState` write that lands while its target is mid-rebuild is dropped silently,
    /// which is the same hazard `HomeScreen.entryFocusDelay` and `closeTrailerModal` guard against.
    private func selectVersion(_ version: ContentVersion) {
        focus = .play
        activeTabID = nil
        Task {
            await model.select(version)
            try? await Task.sleep(for: Self.entryFocusDelay)
            focus = .play
        }
    }

    /// **KI-50.1.** The recommended title opens with the *current screen's* kind, not its own — so a
    /// series recommended from a movie page opens as a movie and its `/static` 404s
    /// (`MoreLikeThis.tsx:48-57`, whose own comment admits the guess). Reproduced on the owner's D4
    /// ruling; `SimilarContent` does not even carry a kind, which is the same gap one layer down.
    private func openSimilar(_ item: SimilarContent) {
        onOpenSimilar(item, model.kind)
    }

    private func closeTrailerModal() {
        trailerModalURL = nil
        // React restores focus to the Trailers tab 50 ms after the modal closes (`Trailers.tsx:164-170`);
        // the same delay is needed here for the same reason — a `@FocusState` write lands on nothing
        // while the cover is still on screen.
        Task {
            try? await Task.sleep(for: Self.entryFocusDelay)
            focus = .tab(DetailsTab.trailers.id)
        }
    }

    // MARK: - Constants

    /// `.padding(.leading, 124)` and `.padding(.top, 70)` — the shipped layout
    /// (`DetailContentViewRefactored.swift:545,552`).
    static let leadingInset: CGFloat = 124
    static let topInset: CGFloat = 70
    /// The panel must not run into the bezel. `tvSafeAreaHorizontalInset` is the system's own number,
    /// reused rather than guessed, because this view `ignoresSafeArea` to let the backdrop bleed.
    static var trailingInset: CGFloat { ZebraLayout.tvSafeAreaHorizontalInset }

    /// **Where the tail's viewport ends — and it has to end where the screen is still visible.**
    ///
    /// The column ran to the display's physical bottom, so the last 66 pt of its viewport — the bottom
    /// gradient, the thing that says *the list goes on* — were off screen. `ColumnFocusStop` was then
    /// perfectly right about a row being visible below the focused one while the display was cutting that
    /// row in half with a hard edge. The owner, on the second screenshot: *"I think it's because there is
    /// an item under the mask too, and it counts that one, so it doesn't work."* There was: the maths
    /// counted room the viewer could not see.
    ///
    /// `tvSafeAreaVerticalInset` is the system's own bottom inset, which this view gave up when it took
    /// `ignoresSafeArea` for the backdrop — the same reason `trailingInset` exists, and the same number
    /// reused rather than a new one chosen. Home reclaims its bottom inset deliberately
    /// (`HomeScreen.rowsColumn`); it can, because its rows fade *inside* the visible area.
    static var bottomInset: CGFloat { ZebraLayout.tvSafeAreaVerticalInset }
    /// `UIScreen.main.bounds.width * 0.38` in the shipped screen.
    static let leftColumnWidthFraction: CGFloat = 0.38
    /// A floor, so a preview or a narrow window cannot collapse the column to nothing.
    static let minimumLeftColumnWidth: CGFloat = 520
    static var entryFocusDelay: Duration { .milliseconds(50) }
    /// The shipped toast's 4 s (`DetailContentViewRefactored.swift:960`).
    static var toastDuration: Duration { .seconds(4) }

    /// The hero column's metrics on Details: Home's, hugged to their content. `nil` keeps Home's own
    /// 870 pt panel width, which is right again now that the hero is a band across the top rather than
    /// the head of the left column.
    static func heroMetrics(width: CGFloat?) -> HeroMetrics {
        HeroMetrics.standard.hugging(maxWidth: width)
    }
}

// MARK: - Panel heading

/// The small grey title over the right panel.
struct PanelHeading: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .zebraTextStyle(ZebraTypography.bodyLarge)
            .foregroundStyle(ZebraColors.textTertiary)
            .lineLimit(1)
            .padding(.bottom, Spacing.xxSmall)
    }
}

// MARK: - Trailer modal

/// React's two-step trailer modal: a poster with a **Play Trailer** button, and only then the video
/// (`Trailers.tsx:355-421`). The second step is the host's — the player is out of this slice.
private struct TrailerModal: View {
    let url: String
    let metadata: YouTubeMetadata?
    let onPlay: () -> Void
    let onClose: () -> Void

    @FocusState private var isPlayFocused: Bool

    var body: some View {
        ZStack {
            ZebraColors.overlayScrim.ignoresSafeArea()

            VStack(spacing: Spacing.xLarge) {
                LazyImageView(
                    url: FeedImageURL.make(from: metadata?.thumbnailUrl ?? YouTubeVideoID.thumbnailURL(for: url))
                ) { Color.clear }
                .frame(width: Self.posterWidth, height: Self.posterHeight)
                .clipShape(RoundedRectangle(cornerRadius: CornerRadius.xxLarge, style: .continuous))

                Text(metadata?.title ?? DetailsStrings.trailers)
                    .zebraTextStyle(ZebraTypography.title)
                    .foregroundStyle(ZebraColors.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)

                FocusableButton(DetailsStrings.playTrailer, systemImage: "play.fill", variant: .primary) {
                    onPlay()
                }
                .focused($isPlayFocused)
            }
            .padding(Spacing.xxxLarge)
        }
        .focusSection()
        .onExitCommand(perform: onClose)
        .task { isPlayFocused = true }
    }

    static let posterWidth: CGFloat = 960
    static let posterHeight: CGFloat = 540
}

// MARK: - Skeleton

/// The whole-page skeleton — **the left column's real layout, in bars**.
///
/// The owner rejected the previous one. The rule it broke is the one `HeroMetrics` was written for
/// (S2 §4.6): *a skeleton that under-promises is as wrong as one that shifts the layout.* So every bar
/// here comes from the thing that will replace it — the text block is `HeroTextColumnShimmer` reading the
/// **same** `HeroMetrics` the real column is given, the capsule is `ZebraLayout.controlHeight` tall and
/// as wide as the column, and the action rows are `DetailsActionColumn.rowHeight` at the row's own
/// spacing. There is no number in this view that its loaded twin does not also read.
///
/// It is **focusable**, and that is the point: while it is up there is nothing else to focus, and a
/// screen with no focus candidate on tvOS swallows Back as well as everything else.
struct DetailsSkeleton: View {
    let width: CGFloat
    @FocusState.Binding var focus: DetailsFocus?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            // The Play capsule — full width, full height, fully round, exactly where it will be.
            ShimmerBox(width: width, height: ZebraLayout.controlHeight, cornerRadius: CornerRadius.circle)

            VStack(alignment: .leading, spacing: DetailsActionColumn.rowSpacing) {
                ForEach(0..<Self.rowCount, id: \.self) { _ in
                    ShimmerBox(
                        width: width,
                        height: DetailsActionColumn.rowHeight,
                        cornerRadius: CornerRadius.circle
                    )
                }
            }
        }
        .frame(width: width, alignment: .leading)
        .focusable()
        .focused($focus, equals: .skeleton)
        // Only if nothing has focus. `appear()` claims it a frame earlier and the user may already have
        // moved on by the time a slow skeleton mounts; an unguarded write here would drag them back.
        .task { if focus == nil { focus = .skeleton } }
    }

    /// Favorites, Play From Beginning, Available Versions, and the three static rows. A series adds its
    /// seasons on top, but the seasons have their own staggered shimmer in the loaded column, so six is
    /// the honest promise here.
    static let rowCount = 6
}
