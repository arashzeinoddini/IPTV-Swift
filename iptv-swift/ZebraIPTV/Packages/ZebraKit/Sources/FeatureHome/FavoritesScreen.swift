import SwiftUI
import ZebraCore
import ZebraDesignSystem

/// Favorites.
///
/// ## The shape, and why it is this one
///
/// The owner's report was that *"the favorites page hasn't been built like Home"*. It is now built like
/// Home in the most literal sense available: when there is anything to show, **this view renders
/// `HomeScreen`** — the same hero, the same rows, the same cards, the same card menu, the same focus and
/// scroll behaviour — over a fourth `HomeEnvironment`. Nothing about the feed is re-implemented here.
///
/// What this type adds is the only thing React's Favorites screen has that Home's does not: a ladder of
/// non-feed states in front of the feed (`Favorites.screen.tsx:171-207`). Those are a *different screen*,
/// not a variant of the feed one — React returns early and renders no hero and no rows at all — so they
/// live in a wrapper rather than as branches inside `HomeScreen`. That also keeps `HomeScreen` untouched
/// by this slice.
///
/// ## Where the rows come from
///
/// Nowhere new. `FeedScreenType.favorites` makes `HomeViewModel.load()` read the cached favourites list
/// instead of fetching (`loadFavoritesFromCache`), so opening this tab issues no request. See
/// `FavoritesScreenRows` for the owner's reasoning and the evidence from the device's own cache.
///
/// ## What the host supplies
///
/// The same seams `HomeScreen` needs, plus two this screen's empty states need — a destination for their
/// button, and a way back to the sidebar. Both are routes, and routes belong to the app.
@MainActor
public struct FavoritesScreen<Detail: View>: View {

    private let environment: HomeEnvironment
    /// Bumped by the host when Right is pressed in the sidebar
    /// (`NavigationViewModel.contentResumeFocusRequest`). Passed straight through to `HomeScreen` when the
    /// feed is showing, and answered here when it is not — an empty Favorites page still has to catch the
    /// remote, which is exactly what the shipped screen's invisible focus trap is for
    /// (`FavoritesContentView.swift:40-58`).
    private let resumeFocusRequest: Int
    private let detailDestination: (FeedItem) -> Detail
    private let onHeaderCardAction: (HomeHeaderCard) -> Void
    private let defaultHeroBackdrop: () -> Image?
    /// The empty states' button. `.signIn` and `.managePlaylists` are routes; see `FavoritesEmptyAction`.
    private let onEmptyAction: (FavoritesEmptyAction) -> Void
    /// Left, pressed on a state that has nowhere else to send focus.
    ///
    /// The shipped screen does this by hand for the same reason (`FavoritesContentView.swift:47-57`):
    /// the trap fills the window, so the focus engine has no leftward candidate to find and Left would
    /// otherwise be dead. The feed state needs none of this — a row's first card has the sidebar to its
    /// left and the engine finds it.
    private let onExitToSidebar: () -> Void
    /// Whether the screen currently has rows.
    ///
    /// Wired to `NavigationViewModel.favoritesHasItems`, which the **sidebar** reads to decide whether to
    /// expand when Favorites is focused (`SidebarNavigationView.swift:185`, `:256`) and to bounce focus
    /// back to the content when it is not (`:278-283`). The shipped screen sets the same flag from five
    /// places (`FavoritesContentView.swift:99`, `:119`, `:147`, `:174`, `:188`); one derived value replaces
    /// all five. S11 owns the sidebar and should delete this seam along with the flag.
    private let onContentAvailabilityChange: (Bool) -> Void

    /// The session, once read. `nil` is `.loading` — see `FavoritesScreenState.resolve`.
    @State private var snapshot: AuthSnapshot?

    public init(
        environment: HomeEnvironment? = nil,
        resumeFocusRequest: Int = 0,
        defaultHeroBackdrop: @escaping () -> Image? = { nil },
        onHeaderCardAction: @escaping (HomeHeaderCard) -> Void = { _ in },
        onEmptyAction: @escaping (FavoritesEmptyAction) -> Void = { _ in },
        onExitToSidebar: @escaping () -> Void = {},
        onContentAvailabilityChange: @escaping (Bool) -> Void = { _ in },
        @ViewBuilder detailDestination: @escaping (FeedItem) -> Detail
    ) {
        self.environment = environment ?? .favorites
        self.resumeFocusRequest = resumeFocusRequest
        self.defaultHeroBackdrop = defaultHeroBackdrop
        self.onHeaderCardAction = onHeaderCardAction
        self.onEmptyAction = onEmptyAction
        self.onExitToSidebar = onExitToSidebar
        self.onContentAvailabilityChange = onContentAvailabilityChange
        self.detailDestination = detailDestination
    }

    private var model: HomeViewModel { environment.viewModel }

    /// Reading `model.rows` here is what subscribes this view to the view model: unfavouriting the last
    /// card takes the row count to zero, and the screen flips to `.empty` in the same update that removes
    /// the card. That is the whole of "unfavouriting from here leaves the screen consistent" at this level;
    /// the row-level half is `HomeViewModel.applyFavoriteToRows`.
    /// `snapshot` is `nil` on **every** appearance, not just the first: the sidebar wraps its content in
    /// `.id(selectionCounter)`, so a tab switch destroys this view and its `@State` with it. Falling back
    /// to `HomeEnvironment.lastAuthSnapshot` — which lives beside the view model and survives — is what
    /// keeps a return to a screen we already know the contents of from spending its first frame drawing a
    /// black rectangle over them.
    private var state: FavoritesScreenState {
        FavoritesScreenState.resolve(
            snapshot: snapshot ?? environment.lastAuthSnapshot,
            rowCount: model.rows.count
        )
    }

    public var body: some View {
        let state = state

        Group {
            if state == .content {
                HomeScreen(
                    environment: environment,
                    resumeFocusRequest: resumeFocusRequest,
                    // No Top-10 row can exist here — the row titles are this screen's own
                    // (`FavoritesScreenRows.sections`) and none contains "Top 10" — so no rank art is
                    // needed and the default `nil` badge is never asked for.
                    defaultHeroBackdrop: defaultHeroBackdrop,
                    onHeaderCardAction: onHeaderCardAction,
                    detailDestination: detailDestination
                )
            } else {
                FavoritesPlaceholderView(
                    message: state.message,
                    resumeFocusRequest: resumeFocusRequest,
                    onAction: onEmptyAction,
                    onExitToSidebar: onExitToSidebar
                )
            }
        }
        .task { await prepare() }
        .onChange(of: state) { _, newValue in
            onContentAvailabilityChange(newValue == .content)
        }
    }

    /// Reads the session and builds the rows, before anything is drawn.
    ///
    /// Deliberately does the same three things `HomeScreen.appear()` does, in the same order, because when
    /// the feed *is* showing `HomeScreen` will run its own `.task` too and both must agree. All three are
    /// idempotent — `refreshToken` is a no-op unless the token changed, `restoreCacheIfNeeded` has a
    /// once-per-session guard, and `HomeViewModel.appear` has `hasAppeared` — so the second run costs
    /// nothing.
    ///
    /// The reason this cannot simply be left to `HomeScreen` is the ordering: the wrapper has to know
    /// whether there are rows *before* it decides to mount `HomeScreen` at all, and a screen that is not
    /// mounted never runs its `.task`. Without this the empty state would be self-fulfilling.
    private func prepare() async {
        environment.refreshToken()
        await environment.restoreCacheIfNeeded()

        let snapshot = environment.authSnapshot()
        if model.hasAppeared {
            model.resyncSessionListRows()
        } else {
            await model.appear(snapshot: snapshot)
        }
        // Written last: it is what lifts the screen out of `.loading`, and the rows have to be there by
        // then or the user sees "no favorites yet" for a frame before the feed appears.
        self.snapshot = snapshot
    }
}

// MARK: - The states with no feed

/// Guest, no playlist, nothing saved — and the moment before the cache has been read.
///
/// ## Construction, and why it looks like this
///
/// Lifted from the shipped `FavoritesContentView.favoritesEmptyState` (`:274-325`) under ground rule 4:
/// a centred title and description over the background, with a **full-window invisible focusable button**
/// behind them. That trap is not decoration. On tvOS a screen with nothing focusable is a screen the
/// remote cannot reach, and the sidebar's Right press (`contentResumeFocusRequest`) has to land somewhere;
/// the shipped screen learned this and every one of its four states carries the same trap.
///
/// The type sizes are the shipped ones — 31 bold and 23 bold (`:307`, `:311`) — reached through the
/// design-system tokens that already carry exactly those values rather than as fresh literals:
/// `ZebraTypography.rowTitle` is 31 bold and `heroMeta` is 23 bold. The names read oddly at this call
/// site, and that is the honest trade: two more aliases for two values the system already has would be
/// worse than a comment. A test pins the pairing so a future rename cannot silently resize this screen.
///
/// Where this goes beyond the shipped view is the **button**, which React has and tvOS dropped: the tvOS
/// config declares `buttonTitle`/`buttonAction` (`FavoritesModels.swift:104-122`) and the view never reads
/// them, leaving a guest with an explanation and no way to act on it. React renders both
/// (`IsGuestUser.tsx:74`, `IsEmptyPage.tsx:50`), so they are restored — and when there is a button, it,
/// not the trap, takes the focus.
struct FavoritesPlaceholderView: View {
    let message: FavoritesEmptyMessage?
    let resumeFocusRequest: Int
    let onAction: (FavoritesEmptyAction) -> Void
    let onExitToSidebar: () -> Void

    @FocusState private var focus: Focus?

    enum Focus: Hashable {
        case trap
        case action
    }

    var body: some View {
        ZStack {
            focusTrap

            if let message {
                VStack(spacing: Spacing.medium) {
                    Text(message.title)
                        .zebraTextStyle(ZebraTypography.rowTitle)
                        .foregroundStyle(ZebraColors.textPrimary)

                    Text(message.body)
                        .zebraTextStyle(ZebraTypography.heroMeta)
                        .foregroundStyle(ZebraColors.textSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: Self.descriptionWidth)

                    if let action = message.action {
                        FocusableButton(action.title, variant: .primary) {
                            onAction(action)
                        }
                        .focused($focus, equals: .action)
                        .padding(.top, Spacing.xxLarge)
                    }
                }
                .padding(Spacing.xxxLarge)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ZebraColors.background)
        .task { await takeFocus() }
        .onChange(of: resumeFocusRequest) { _, _ in
            Task { await takeFocus() }
        }
    }

    /// The full-window focusable nothing. `Color` is not focusable on tvOS, which is why this has to be a
    /// `Button` with a clear label and a style that draws no chrome — the shipped screen's
    /// `InvisibleFocusTrapButtonStyle` (`FavoritesContentView.swift:6-11`), which exists for this and only
    /// this.
    private var focusTrap: some View {
        Button {} label: {
            Color.clear.contentShape(Rectangle())
        }
        .buttonStyle(InvisibleFocusTrapButtonStyle())
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .focused($focus, equals: .trap)
        .accessibilityHidden(true)
        .onMoveCommand { direction in
            if direction == .left { onExitToSidebar() }
        }
    }

    /// The button when there is one, the trap otherwise.
    ///
    /// The delay is the same one every entry-focus site in this package uses and for the same reason —
    /// a `@FocusState` write before the target exists in the layout is dropped silently
    /// (`HomeScreen.entryFocusDelay`).
    private func takeFocus() async {
        try? await Task.sleep(for: Self.entryFocusDelay)
        focus = message?.action == nil ? .trap : .action
    }

    /// The shipped view's `frame(maxWidth: 600)` (`FavoritesContentView.swift:314`).
    static let descriptionWidth: CGFloat = 600
    static var entryFocusDelay: Duration { .milliseconds(100) }
}

/// A `ButtonStyle` that renders its label and nothing else.
///
/// Named after — and doing exactly what — the shipped app's own
/// (`FavoritesContentView.swift:6-11`). Its purpose is negative: supplying *any* custom style is what
/// stops SwiftUI resolving a system one, and a system one would paint tvOS's focus plate over what is
/// supposed to be an invisible target. `HomeFeedRowView`'s `FeedCardButtonStyle` records the same finding
/// at length.
struct InvisibleFocusTrapButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}
