import SwiftUI
import ZebraCore
import ZebraDesignSystem
import ZebraHero

/// The Person screen: a hero, an overview, and one lane per credit list.
///
/// ## What it replaces
///
/// The KMP `PersonContentView`, which drove the 2 000-line shared `ContentFeedView` through a section
/// builder. That screen could not show an error or an empty person at all (KI-57), and its details
/// request went to a path the backend answers with 404 — see `PersonService`. Both are fixed here by
/// construction rather than by patch: the three states are an enum, and the URL is the one React
/// documents.
///
/// ## The shape, from React
///
/// `Person.screen.tsx:73-86` is a **fixed** hero above a scroller holding the overview and then the
/// collections: the page is `overflow-hidden`, the hero is its own div outside the scroller, and the
/// scroller is `overflow-y-auto` at `h-[calc(100vh-25rem)]` — `25rem` being 400 pt, exactly
/// `PersonMetrics.heroHeight`. `page(_:)` reproduces that.
///
/// ⚠️ It did not, until the owner asked for it. This comment used to argue the hero should scroll with
/// the content "because the lanes own their horizontal offset and a sticky header fights the focus
/// engine" — a judgement about scroll ownership standing in for a reading of the source. Neither
/// concern turned out to be real here: the hero holds nothing focusable, so it cannot fight anything.
public struct PersonScreen: View {
    @State private var model: PersonViewModel
    @FocusState private var focus: PersonFocus?
    @State private var isShowingBiography = false

    private let onSelect: (FeedItem) -> Void
    /// Told when the biography modal opens and closes.
    ///
    /// Disabling this screen keeps focus off the page behind the modal, but the **sidebar is not on
    /// this screen** — it is the shell's, and nothing here can disable it, so Left would still jump
    /// out of an open modal. The shell already has the switch for this
    /// (`NavigationViewModel.isModalPresented`, which is what the shipped account modals set); the
    /// package cannot reach it, so the host is told instead.
    private let onModalPresented: (Bool) -> Void

    /// Bumped by the host when Right is pressed in the sidebar
    /// (`NavigationViewModel.contentResumeFocusRequest`) — the counter every content screen in this app
    /// answers. A screen that does not answer it is a screen focus never returns to: while the rail
    /// holds focus the shell disables the content, so nothing inside can claim it back on its own.
    private var resumeFocusRequest: Int = 0

    /// Where focus was when the user left for the rail, so Right puts it back rather than guessing by
    /// geometry. Entry and the first return are both the biography card.
    @State private var lastFocus: PersonFocus = .biography
    /// Once per screen. A second entry write would fight the user after they had already moved.
    @State private var hasTakenEntryFocus = false

    /// - Parameter onSelect: a credit was chosen. The host pushes Details; this screen does not know how.
    public init(
        model: PersonViewModel,
        resumeFocusRequest: Int = 0,
        onModalPresented: @escaping (Bool) -> Void = { _ in },
        onSelect: @escaping (FeedItem) -> Void
    ) {
        _model = State(wrappedValue: model)
        self.resumeFocusRequest = resumeFocusRequest
        self.onModalPresented = onModalPresented
        self.onSelect = onSelect
    }

    public var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(ZebraColors.background)
            .task {
                PersonLog.event("screen task start tmdbId=\(model.tmdbId) resumeCounter=\(resumeFocusRequest)")
                // **Before the request, not after it.** The skeleton takes focus immediately so the
                // content never goes a frame without a focusable view — see `PersonFocus.skeleton`.
                await claimSkeletonFocus()
                await model.load()
                await takeEntryFocus()
            }
            .onDisappear {
                PersonLog.event("screen gone")
                // A screen that vanishes mid-modal would otherwise leave the shell's latch set and the
                // sidebar unreachable for the rest of the session.
                if isShowingBiography { onModalPresented(false) }
            }
            // Right from the sidebar.
            .onChange(of: resumeFocusRequest) { _, new in
                PersonLog.event("resume request \(new) — focus is \(Self.label(focus))")
                Task { await resumeFocus() }
            }
            .onChange(of: focus) { old, newValue in
                PersonLog.event("focus \(Self.label(old)) → \(Self.label(newValue))")
                // Only remember a real position. `nil` is the rail having taken focus, and remembering
                // *that* is what would send Right nowhere.
                if let newValue { lastFocus = newValue }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading:
            PersonSkeleton(focus: $focus)
        case .failed:
            // React's single line, no retry (`Person.screen.tsx:62-68`).
            PersonMessage(PersonStrings.loadFailed)
        case let .loaded(details):
            loaded(details)
        }
    }

    private func loaded(_ details: PersonDetails) -> some View {
        ZStack {
            page(details)
            biographyModal(details)
        }
    }

    /// **The hero does not scroll.** It sits above the scroller rather than inside it, and only the
    /// overview and the credit rows move underneath.
    ///
    /// This is React's structure, read literally (`Person.screen.tsx:73-86`): the page itself is
    /// `overflow-hidden`, the hero is its own div outside the scroller, and the scroller is
    /// `overflow-y-auto` at `h-[calc(100vh-25rem)]` — `25rem` being 400 pt, which is exactly
    /// `PersonMetrics.heroHeight`. The comment at the top of this file used to say the hero scrolls
    /// with the content on tvOS "because the lanes own their horizontal scrolling"; that was a
    /// judgement about scroll ownership, and it answered a question nobody asked. The owner asked for
    /// React's layout.
    ///
    /// It matters more here than it would elsewhere, because this hero *changes*: it swaps between the
    /// person and whichever credit has focus. A hero that both swaps its content and slides off the
    /// top is two motions at once, and the swap is the one carrying meaning.
    /// **The Home screen's shape, because this screen is one.**
    ///
    /// `HomeScreen.body` is a `ZStack` of the hero — full-bleed and unclipped — with the feed scrolling
    /// **over** it, and the feed reserves the hero's height with a clear spacer rather than sitting in a
    /// box beneath it (`rowsColumn:197-199`). React says the same in its own idiom: the person page
    /// mounts `<BackgroundFader image={profilePath} />` at its root behind everything
    /// (`Person.screen.tsx:73`), and `ActiveHero` mounts its own when a credit takes over
    /// (`ActiveHero.tsx:107-109`). Either way the backdrop is the **page**, not a band at the top of it.
    ///
    /// The first attempt stacked a 400 pt hero above the scroller in a `VStack`. That is what produced
    /// the hard horizontal seam across the middle of the owner's screenshot, and why the screen did not
    /// read as part of the same app — *"خوشگل و یک‌دست نشد"*. Nothing about the seam was fixable from
    /// inside the band; it was the band.
    ///
    /// The hero is still fixed, and now by construction rather than by a `zIndex`: it is a layer, so
    /// there is nothing for it to scroll with.
    private func page(_ details: PersonDetails) -> some View {
        ZStack(alignment: .topLeading) {
            heroLayer(details)

            VStack(alignment: .leading, spacing: 0) {
                // **The hero's reservation, short by the gradient's height** — Home's three-part
                // construction, copied because this screen is the same shape (`HomeScreen.rowsColumn`).
                // The runway below puts the first row back at exactly `heroHeight`; all that moves is
                // where the scroll view begins, which is what gives the gradient a strip to rest over.
                Color.clear
                    .frame(height: PersonMetrics.heroHeight - ZebraLayout.homeRowsTopFadeHeight)
                    .allowsHitTesting(false)

                ScrollView(.vertical, showsIndicators: false) {
                    // **One flat stack, because every scroll target has to be a child of it.**
                    //
                    // The credit rows used to live in a nested `collections` stack, so this stack had
                    // three children — runway, overview, and *the whole block of rows as one*. A block
                    // is a single target: `viewAligned` had nothing to snap between and moving focus
                    // down a row scrolled nothing at all. `HomeScreen.rowsContent` is one `LazyVStack`
                    // holding its rows directly for exactly this reason.
                    LazyVStack(alignment: .leading, spacing: 0) {
                        // The runway the gradient sits over. Empty at rest, which is exactly when there
                        // is nothing leaving to dissolve.
                        Color.clear
                            .frame(height: ZebraLayout.homeRowsTopFadeHeight)
                            .allowsHitTesting(false)

                        // Home's first row is a poster lane; this screen's is the overview. That is the
                        // only difference in the column, and it is a difference of content, not of shape.
                        PersonOverviewView(
                            details: details,
                            onOpenBiography: {
                                PersonLog.event("biography pressed — opening modal")
                                isShowingBiography = true
                                onModalPresented(true)
                            },
                            focus: $focus
                        )
                        .padding(.bottom, PersonMetrics.collectionsTopPadding)

                        ForEach(Array(model.visibleCollections.enumerated()), id: \.element.kind) { rowIndex, row in
                            PersonCollectionRow(
                                row: row,
                                rowIndex: rowIndex,
                                focus: $focus,
                                onSelect: onSelect,
                                onNearEnd: { await model.loadNextPageIfNeeded(for: row.kind) }
                            )
                        }

                        // Clearance at the end, so the last row can still come to the top.
                        Color.clear
                            .frame(height: ZebraLayout.homeRowsBottomInset)
                            .allowsHitTesting(false)
                    }
                    // Each child of this stack is a scroll target. Applied to the stack, not to the
                    // scroll view.
                    .scrollTargetLayout()
                }
                // **How a focused row comes to rest against the top of the region.**
                //
                // tvOS's default is to scroll the minimum that makes a focused row visible, which parks
                // it wherever that happens to be and leaves the previous row's remnant above it. Home
                // answers that by telling the scroll view what its *targets* are rather than by moving
                // anything itself: `scrollTargetLayout` marks each row, `viewAligned` snaps to one, and
                // `.top` says which edge it snaps to (`HomeScreen:229-230`, from the shipped
                // `VerticalFadingList.swift:60,71,72`).
                //
                // Nothing here is programmatic, which is the point: KI-40's hazard was a `@State` write
                // during a focus-driven scroll, and there is none. The scrolling and its animation stay
                // entirely the system's.
                .scrollTargetBehavior(.viewAligned(limitBehavior: .never))
                .defaultScrollAnchor(.top)
                // **This is what stops the overview landing on the hero**, and it is Home's answer, not
                // a new one. `.scrollClipDisabled()` was here so a focused card could grow past its
                // lane — but with the hero above, "does not clip" also meant the biography card and the
                // credit rows drew straight over it, which is the yellow poster on the backdrop in the
                // owner's screenshot.
                //
                // A `mask` both clips to the scroller and dissolves the top strip, so an outgoing row
                // fades under the hero instead of being cut off by a hard edge. Home applies exactly
                // this and no `scrollClipDisabled` at all (`HomeScreen:231`); the cards still have room
                // to grow because the scroller reaches the screen's edges.
                .verticalScrollFade()
            }
            // The same clearance Home's rows keep from the rail — this screen has the identical
            // geometry, so without it a focused first credit slides under the sidebar exactly as Home's
            // first card did (`ZebraLayout.homeRowsLeadingInset`).
            .padding(.leading, ZebraLayout.homeRowsLeadingInset)
            // **The rows run to the screen's trailing and bottom edges**, exactly as Home's do
            // (`HomeScreen:250`). tvOS insets content for title safety, and on those two sides the inset
            // reads as a dead strip the rows stop short of. Reclaiming the bottom is also what makes the
            // viewport tall enough to show part of the next row, which is the affordance that tells the
            // user there is more below. The top belongs to the hero and keeps its inset.
            .ignoresSafeArea(edges: [.trailing, .bottom])
        }
        // **The hero follows focus, and only the cards feed it.** Focus on the biography — or anywhere
        // that is not a credit — puts the person back, which is what `PersonOverview`'s `onFocus`
        // does in React by calling `clearMovieDetails()` (`PersonOverview.tsx:33-35`).
        .onChange(of: focus) { _, newValue in
            guard case let .card(row: rowIndex, item: itemIndex) = newValue else {
                model.hero.clear()
                return
            }
            let rows = model.visibleCollections
            guard rowIndex < rows.count, itemIndex < rows[rowIndex].items.count else { return }
            model.hero.focus(rows[rowIndex].items[itemIndex])
        }
        // **The modal is a trap, and this is what makes it one.**
        //
        // The device log caught focus leaving the open modal and landing on the biography card behind
        // it — `focus nil → biography` with the modal still up. Okay is the only focusable view inside
        // the card, so a Down press sends the engine looking outside it, and everything on this screen
        // was still a candidate. `.focusSection()` does not prevent that: it marks a *destination*, not
        // a boundary.
        //
        // A disabled subtree holds no focus candidates at all, which is the only reliable trap on this
        // platform. `allowsHitTesting` is belt-and-braces for the same reason the shell pairs them.
        .disabled(isShowingBiography)
        .allowsHitTesting(!isShowingBiography)
    }

    /// The modal, as a **sibling** of the page rather than an overlay on it.
    ///
    /// `.overlay` content is a child, so it inherits the environment of the view it decorates —
    /// including the `.disabled(isShowingBiography)` that traps focus. Attached that way, the trap
    /// would close on the modal too and there would be nothing focusable anywhere. As a second child
    /// of a `ZStack` it is disabled by nothing.
    ///
    /// Not a `fullScreenCover` for the usual reason: that modifier does not exist on macOS, and this
    /// package builds for the host so `swift test` stays the fast half of the verify gate.
    @ViewBuilder
    private func biographyModal(_ details: PersonDetails) -> some View {
        if isShowingBiography {
            PersonBiographyModal(
                name: details.name,
                biography: details.overview ?? "",
                onClose: {
                    PersonLog.event("modal closed")
                    isShowingBiography = false
                    onModalPresented(false)
                }
            )
        }
    }

    /// Entry focus is the **biography card**, which is React's too — it focuses it on mount
    /// (`PersonOverview.tsx:43`), and without an explicit entry the engine picks the topmost-leading
    /// focusable, which on this screen means a credit row: the page would open already scrolled past
    /// its own header.
    ///
    /// A `.defaultFocus` was tried first and is not enough here. It names a value rather than driving
    /// one, so it only ever binds if the target happens to be mounted and focusable at the moment the
    /// scope resolves — and this screen's content arrives from a request. An explicit write after the
    /// same 50 ms `DetailsScreen` uses is the pattern that works, for the reason KI-54 records: the
    /// view has to exist before the write, not after it.
    /// Focus, from the first frame. Deliberately unguarded by `hasTakenEntryFocus`: this is not the
    /// entry position, it is a placeholder for it.
    private func claimSkeletonFocus() async {
        guard case .loading = model.phase else {
            PersonLog.event("skeleton focus skipped — already loaded")
            return
        }
        try? await Task.sleep(for: Self.entryFocusDelay)
        guard case .loading = model.phase, focus == nil else {
            PersonLog.event("skeleton focus dropped — phase moved on, or focus is \(Self.label(focus))")
            return
        }
        PersonLog.event("skeleton focus ← writing")
        focus = .skeleton
    }

    private func takeEntryFocus() async {
        guard !hasTakenEntryFocus, case .loaded = model.phase else {
            PersonLog.event("entry focus skipped — taken=\(hasTakenEntryFocus) phase not loaded")
            return
        }
        hasTakenEntryFocus = true
        try? await Task.sleep(for: Self.entryFocusDelay)
        PersonLog.event("entry focus ← biography (was \(Self.label(focus)))")
        focus = .biography
    }

    /// Focus, back from the sidebar — to wherever it was, which on arrival is the card.
    private func resumeFocus() async {
        // The page is disabled while the modal is up, so restoring a page position would write to a
        // view that cannot take focus — dropped in silence, and focus left wherever it was.
        guard !isShowingBiography else {
            PersonLog.event("resume ignored — modal is open")
            return
        }
        try? await Task.sleep(for: Self.entryFocusDelay)
        PersonLog.event("resume ← \(Self.label(lastFocus)) (was \(Self.label(focus)))")
        focus = lastFocus
    }

    /// Short, so a focus line reads at a glance.
    static func label(_ focus: PersonFocus?) -> String {
        switch focus {
        case nil: return "nil"
        case .skeleton: return "skeleton"
        case .biography: return "biography"
        case let .card(row, item): return "card(\(row),\(item))"
        }
    }

    /// `DetailsScreen.entryFocusDelay`, and the same reason: a `@FocusState` write lands on nothing
    /// while the layout it names is still being built.
    static var entryFocusDelay: Duration { .milliseconds(50) }

    /// The backdrop and whichever column belongs on it — the screen's only hero, in one layer.
    ///
    /// **One `HeroBackdropView`, not one per variant.** The person and the focused credit differ only in
    /// which picture and which column; giving each its own backdrop view would make SwiftUI insert and
    /// remove the whole layer on every swap, which is a re-render of the most expensive thing on the
    /// screen. `HomeHeroView` keeps one backdrop and switches only its `source` for exactly this reason
    /// (S2 §4.3.3), and so does this.
    ///
    /// React's variant switch is `PersonHero`: `ActiveHero` when the store holds a focused item, its own
    /// content otherwise (`PersonHero.tsx:20-30`). The credit's column is `HeroTextColumn` — the very
    /// same one Home draws — so a film looks identical here and there, which is the point.
    private func heroLayer(_ details: PersonDetails) -> some View {
        ZStack(alignment: .topLeading) {
            HeroBackdropView(source: heroBackdrop(details))

            heroColumn(details)
                .padding(.leading, ZebraLayout.heroPanelLeadingInset)
                .padding(.top, ZebraLayout.heroPanelTopInset)
        }
    }

    /// The focused credit's artwork, or the person's portrait.
    private func heroBackdrop(_ details: PersonDetails) -> HeroBackdropSource {
        guard let subject = model.hero.subject else {
            return .cover(FeedImageURL.make(from: details.profilePath))
        }
        return .cover(FeedImageURL.make(from: HeroPresentation(subject: subject).coverPath))
    }

    @ViewBuilder
    private func heroColumn(_ details: PersonDetails) -> some View {
        if let subject = model.hero.subject {
            HeroTextColumn(presentation: HeroPresentation(subject: subject))
        } else {
            PersonHeroColumn(details: details)
        }
    }

}

// MARK: - Message

/// The error copy, centred. Also the shape an empty person would take if the server ever returned one.
struct PersonMessage: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .zebraTextStyle(ZebraTypography.title)
            .foregroundStyle(ZebraColors.textPrimary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

enum PersonStrings {
    /// `Person.screen.tsx:65`, verbatim.
    static let loadFailed = "Failed to load person details"
    /// `PersonOverview.tsx:54`.
    static let overview = "Overview"
    /// `PersonOverview.tsx:80`.
    static let readMore = "Read More"
    /// `PersonBiographyModal.tsx:93`. The board writes it "Ok"; the board wins on wording it owns.
    static let okay = "Ok"
    /// The board's subtitle under the name.
    static let biography = "Biography"
}
