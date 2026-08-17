import SwiftUI
import FeatureAuth
import FeaturePlaylists
import FeaturePayment
import FeatureHome
import ZebraCore
import ZebraDesignSystem
import FeaturePlayerMPV

/// Where the app is, between launch and the main UI.
///
/// The shipping app expressed this with three loosely-coupled `Bool`s (`showingSplash`,
/// `showingIntro`, plus `hasExistingSession` / `useUIKitFork`, which were written eight times and read
/// zero — research R10). One enum makes the states mutually exclusive by construction, which is what
/// removes R2: the old `showingSplash` was only ever cleared by `checkSessionOnLaunch` completing,
/// because `SplashScreenView` never wrote the binding it was handed.
private enum BootPhase: Equatable {
    /// Restoring and validating the session. The splash is up.
    case booting
    /// No usable session: `LoginScreen` (sign in / explore first).
    case login
    /// The magic-link wizard.
    case wizard
    /// First-playlist onboarding, lifted out of the old `IntroView` (spec §5.4).
    case firstPlaylist
    /// `SidebarNavigationView`.
    case mainApp
}

/// **One notification, and the reason it is still a notification.** `FeatureAccount` reports a lost
/// session through an `onSignedOut` closure, but the closure is handed to a screen that lives several
/// levels below the app root — and the teardown belongs to the root. The extension used to declare three
/// names; the other two (`userDidDeleteAccount`, `showIntroForAddPlaylist`) were posted only by Kotlin
/// screens that no longer exist, and their behaviour now travels by closure and by `PlayRoute`.
extension Notification.Name {
    static let userDidLogout = Notification.Name("userDidLogout")

    /// A login that happened **inside** a screen rather than through the app-level wizard — the profile
    /// section's `LoginModal`.
    ///
    /// It needs the same `/v1/me` re-read `completeLogin` does, and for the same reason: a login stores
    /// only the playlist its WS push carried, so the session can end up thinner than the account. That
    /// path had no hook at all — its handler is `case .signedIn: break`, with a comment saying there is
    /// nothing to route, which is true of *routing* and not of the session's completeness. The owner hit
    /// it by signing in from the profile screen and finding `hasPlaylist == false` afterwards.
    ///
    /// A notification rather than a threaded-through closure because the bootstrapper lives on the app
    /// and the modal lives six containers down, and because logout already travels this way.
    static let userDidSignIn = Notification.Name("userDidSignIn")
}

@main
struct tvOSApp: App {

    // MARK: - Session (S1c)

    /// The single session. No singleton: everything below reads it through this instance, and the
    /// screens read the reduced `AuthGate` from the SwiftUI environment.
    @State private var sessionStore: SessionStore
    @State private var wizard: LoginWizardViewModel
    /// The plan grid's model, for the wizard's fourth step.
    ///
    /// **Built lazily and kept**, for the reason `AccountSectionHost` learned the hard way: a view model
    /// constructed in `body` is a new model on every evaluation, and a fresh `PaymentFlowViewModel` starts
    /// at `isLoading` — which on that screen is a grid of shimmer cards replacing a grid of real ones,
    /// every time anything re-renders.
    @State private var payment: PaymentFlowViewModel?
    @State private var phase: BootPhase = .booting
    /// `SplashScreen` reports here after `SplashScreen.duration`. Kept separate from `phase` so a fast
    /// boot cannot flash three screens in 200 ms.
    @State private var splashMinimumElapsed = false
    @State private var didStartBoot = false

    private let authService: AuthService
    private let bootstrapper: SessionBootstrapper

    // MARK: - App-level environment objects (unchanged)

    @StateObject private var navigationViewModel = NavigationViewModel()
    @StateObject private var navigationStateManager = NavigationStateManager()
    /// **One playlists model for the app**, because the add-playlist wizard is a global overlay and the
    /// playlists screen is not the only thing that watches a build. It used to be a Kotlin wrapper.
    /// **The expiry the backend records goes stale.** `expireAt` is written when a playlist syncs; the
    /// user's subscription ends on their provider's clock. React asks the provider directly behind an
    /// hourly gate (`PlayListXtreamCodeCheckProvider.tsx`) and writes the answer over the session's copy.
    /// Nothing did that here, which is why `ProviderAccountStatus.expDate` was ported and read by nobody.
    @State private var playlistExpiry: PlaylistExpiryService?

    /// Built in `init()` rather than here, because `onPlaylistSwitched` needs the bootstrapper.
    @State private var playlists: FeaturePlaylists.PlaylistsViewModel
    @StateObject private var addPlaylistPresenter = AddPlaylistPresenter()

    /// Read by `ContentFeedView:133,497,1405-1426`. The post-login hand-off (spec §3.4, item 2).
    @AppStorage("postLoginWelcomeMode") private var postLoginWelcomeMode = ""
    @AppStorage("postLoginFirstName") private var postLoginFirstName = ""
    @AppStorage("hasSeenWelcomePopup") private var hasSeenWelcomePopup = false

    init() {
        print("ZebraKit \(ZebraKitInfo.version)")
        ZebraWindow.installAsKeyWindow()

        // Composed here rather than in a factory so the dependency graph is visible in one place, and
        // so nothing is a singleton. The order below is construction only — the *launch* order that
        // matters (restore the session, then validate it) is `boot()`.
        let sessionStore = SessionStore()
        let authService = AuthService(
            // The provider reads a locked box, not the store: `APIClient.send` runs off the main
            // actor, where `sessionStore.token` is unreachable without an `await`.
            client: APIClient(tokenProvider: sessionStore.tokenProvider)
        )

        self.authService = authService
        self.bootstrapper = SessionBootstrapper(
            sessionStore: sessionStore,
            authService: authService,
            // The provider credentials have to reach `PlaylistManager`, which lives in this target
            // because the EPG and the expiry check are the only readers and both are here.
            onServerPlaylist: { playlist in
                tvOSApp.storeServerPlaylist(playlist)
            }
        )
        let bootstrapper = self.bootstrapper
        _playlists = State(
            initialValue: FeaturePlaylists.PlaylistsViewModel(
                service: FeedGraph.shared.playlists,
                queryClient: FeedGraph.shared.queryClient,
                makeEventSource: {
                    CentrifugoPlaylistProgressSource(
                        client: CentrifugoClient(transport: URLSessionWebSocketTransport())
                    )
                },
                // React's post-switch step, and the reason the hook exists: re-read `/v1/me` so the
                // session, the Home header and the EPG credentials describe the playlist that is now
                // selected (`Playlist.screen.tsx:96-98`). The sink passed above carries the new provider
                // login through to `PlaylistManager`.
                onPlaylistSwitched: { await bootstrapper.refreshSession() }
            )
        )
        _sessionStore = State(initialValue: sessionStore)
        _wizard = State(
            initialValue: tvOSApp.makeWizard(authService: authService, sessionStore: sessionStore)
        )
    }

    /// `static` because `init()` needs it before `self` exists, and `resetToLogin()` needs it again.
    ///
    /// A fresh `CentrifugoClient` per attempt is required, not a style choice: the client is
    /// single-use, so the wizard builds one on every submit and resend.
    private static func makeWizard(
        authService: AuthService,
        sessionStore: SessionStore
    ) -> LoginWizardViewModel {
        LoginWizardViewModel(
            authService: authService,
            sessionStore: sessionStore,
            makeEventSource: { CentrifugoClient(transport: URLSessionWebSocketTransport()) }
        )
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                if let probeURL = shippedPlayerProbeURL {
                    // The shipped player, no session and no navigation. This is the only way a script
                    // can exercise its Back handling, its track pickers or its remembered tracks — see
                    // `MPVPlayerLaunchArgument.shippedProbeURL`.
                    VLCPlayerWrapperView(
                        videoURL: probeURL.absoluteString,
                        sourceURL: nil,
                        contentTitle: "Player probe",
                        isBuffering: false,
                        thumbnailURL: nil,
                        metadata: PlayerContentMetadata(
                            title: "Player probe",
                            contentType: .movie,
                            tmdbId: 550
                        )
                    )
                } else if let probeURL = mpvProbeURL {
                    // Straight to the player, no session and no navigation — see
                    // `MPVPlayerLaunchArgument.probeURL`. tvOS has no touch, so this is the only way a
                    // script can reach the player at all.
                    MPVPlayerScreen(url: probeURL, title: "mpv probe") { }
                } else if isShowingComponentGallery {
                    ComponentGalleryScreen()
                } else if isShowingAuthPreview {
                    // The package has no access to this target's asset catalog, so the logo is
                    // handed in from here. `brand-logo` is the vector PDF the shipping splash and
                    // intro already use.
                    AuthPreviewHarness(logo: appLogo)
                } else if isShowingSplash {
                    SplashScreen(logo: appLogo) { splashMinimumElapsed = true }
                } else {
                    resolvedContent
                }
            }
            .authGate(sessionStore.authGate())
            // The Account pages read the live session — who is signed in, and the store they log out
            // of. `@Observable`, so this is `.environment`, not `.environmentObject`.
            .environment(sessionStore)
            .environmentObject(navigationViewModel)
            .environmentObject(navigationStateManager)
            .environment(playlists)
            .environmentObject(addPlaylistPresenter)
            .task { await boot() }
            // **React's Router guard, in the one form this app can have it.**
            //
            // `Router.tsx:113` re-checks `isChoosePlanLocked` on *every* route change and bounces a locked
            // account back to the chooser, which is what stops a session that lapses mid-use — the standing
            // `/me` refresh reporting the subscription gone — from leaving the user inside a paid app. This
            // app has phases rather than routes, so the equivalent is to watch the session itself.
            //
            // Only the **locked** state bounces, and that is React's rule exactly: an expired account may
            // stay and see the Renew Plan card, and a guest is never locked.
            .onChange(of: isLockedToPlanChooser) { _, isLocked in
                guard isLocked, phase == .mainApp else { return }
                print("[AUTH] session became locked to the plan chooser → wizard")
                startWizard()
            }
            .task {
                // On launch, and behind the same hourly gate React uses — so a session that has just
                // checked pays nothing.
                if playlistExpiry == nil {
                    playlistExpiry = PlaylistExpiryService(
                        service: FeedGraph.shared.playlists,
                        session: sessionStore
                    )
                }
                await playlistExpiry?.refreshIfNeeded()
            }
            // A different playlist is a different provider account, so its expiry is asked for at once.
            .onChange(of: sessionStore.selectedPlaylist?.id) { _, _ in
                Task { await playlistExpiry?.refreshIfNeeded() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .userDidLogout)) { _ in
                handleLogout()
            }
            // The in-screen login's equivalent of `completeLogin`'s refresh — see `.userDidSignIn`.
            .onReceive(NotificationCenter.default.publisher(for: .userDidSignIn)) { _ in
                print("🎫 [SESSION] in-screen login → refreshing /v1/me")
                Task {
                    await bootstrapper.refreshSession()
                    warmSessionListsAfterLogin()
                }
            }
        }
    }

    // MARK: - Routing

    /// The splash stays up until **all three** are true: the session is restored, the launch check has
    /// produced a destination, and the splash has been on screen for `SplashScreen.duration` (2 s).
    ///
    /// Spec §3.2 asks for `sessionStore.isLoading`, which is guaranteed `false` on every path and is
    /// therefore strictly safer than the old `showingSplash`. It is not sufficient on its own: it goes
    /// `false` when `loadSession()` returns, while `/v1/me` is still in flight — gating on it alone
    /// would flash the login screen at a user who is signed in. The other two conditions close that,
    /// and the 2 s floor keeps a fast boot from strobing. Recorded in the spec's §8.
    private var isShowingSplash: Bool {
        sessionStore.isLoading || phase == .booting || !splashMinimumElapsed
    }

    @ViewBuilder
    private var resolvedContent: some View {
        switch phase {
        case .booting:
            // Unreachable: `isShowingSplash` covers it. Renders the splash rather than nothing so a
            // future edit that breaks the invariant fails visibly instead of showing a black screen.
            SplashScreen(logo: appLogo) { splashMinimumElapsed = true }

        case .login:
            LoginScreen(
                logo: appLogo,
                onSignIn: { startWizard() },
                onContinueAsGuest: { continueAsGuest() }
            )

        case .wizard:
            WizardLoginScreen(
                viewModel: wizard,
                logo: appLogo,
                // **The fourth step, injected.** `FeatureAuth` cannot reach `FeaturePayment`, so the host
                // composes them — see `WizardLoginScreen.init(planChooser:)`. React renders the same thing
                // inline because it has no module boundary to respect
                // (`WizardLogin.screen.tsx:377-393`).
                planChooser: { variant in AnyView(planChooser(variant)) }
            )

        case .firstPlaylist:
            FirstPlaylistFlowView(onFinished: { phase = .mainApp })

        case .mainApp:
            // Untouched by this slice: takes no arguments and reads five environment objects (S11
            // owns the navigation shell).
            SidebarNavigationView()
        }
    }

    /// `brand-logo` — the app catalog entry the old splash and intro both used. The package cannot
    /// reach this target's catalog, so every auth screen receives it from here.
    private var appLogo: Image { Image(AuthAssets.appLogoName) }

    // MARK: - Boot

    /// The launch sequence, in the order spec §3.1 fixes — and the order is the point.
    ///
    /// 1. `loadSession()` restores the Keychain session.
    /// 2. `/v1/me`, whose outcome table lives on `SessionBootstrapper`.
    ///
    /// **`DIHelper.initialize` used to sit between them**, and its placement was the point of this doc:
    /// in the shipping app it ran in `init()` while validation waited five seconds behind the splash, so
    /// Koin could hand out a token `/v1/me` was about to reject (research R1). There is no Koin now.
    ///
    /// No content view model is constructed before step 2 finishes: they all live inside
    /// `SidebarNavigationView`, which only exists once `phase == .mainApp`.
    @MainActor
    /// `-ZebraGuestHome`, DEBUG only — straight into Home as a guest, with the feed holding focus.
    ///
    /// **This exists so shell layout can be looked at rather than reasoned about.** The bug it was built
    /// for — a focused first card being clipped by the rail — is only visible in one state: Home, loaded,
    /// with the *first card of the first row* focused. Reaching that by hand needs a session and a remote;
    /// reaching it from a script needs input injection this environment does not have. This flag is the
    /// state itself, so a screenshot is enough.
    ///
    /// The header-card latch is consumed on purpose. A guest's Home normally opens with the *Get started*
    /// card owning the hero and the focus (`resolveHomeHeaderCard` → `.getStarted`,
    /// `skipFeedAutoFocus`), which is correct and is not the state under test — the feed never takes
    /// focus, so no card is ever focused. Marking the card spent is what the app itself does once focus
    /// reaches the feed, so this is that state, arrived at directly.
    private var isGuestHomeProbe: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-ZebraGuestHome")
        #else
        return false
        #endif
    }

    private func boot() async {
        guard !didStartBoot else { return }
        didStartBoot = true

        if isGuestHomeProbe {
            FeedGraph.shared.adopt(session: sessionStore)
            FeedGraph.shared.headerCardLatch.consume()
            continueAsGuest()
            return
        }

        await sessionStore.loadSession()
        // **The feed graph reads the store from here on, not the Keychain blob.** Before this line there
        // is no live session to read — which is why its cache identity is still seeded from disk.
        FeedGraph.shared.adopt(session: sessionStore)
        installLegacyLoginBridge()

        let outcome = await bootstrapper.resolve()
        apply(outcome)
    }

    /// Restoring a session is **not** a login: it must not reset navigation and must not write the
    /// welcome hand-off. The shipping app only set `hasSeenWelcomePopup` here (`:222`, `:231`), and so
    /// does this.
    private func apply(_ outcome: SessionBootstrapper.Outcome) {
        switch outcome.destination {
        case .home:
            hasSeenWelcomePopup = true
            phase = .mainApp

        // **The flow the earlier ruling was waiting for.** That note read *"S9: route to the
        // plan-selection flow once it exists"* and let `.choosePlan` enter the app, because in August
        // there was nowhere to send anyone. There is now.
        //
        // React's Splash maps this destination to the wizard route unconditionally
        // (`DESTINATION_ROUTE`, `Splash.screen.tsx:14-18`), and the wizard opens on the chooser rather
        // than on the email step, because the account is already proved. Both variants land there; the
        // difference is the escape. A user who has already trialled gets `Not Now` and enters the app
        // with the Renew Plan card; a first-ever user gets no skip control at all, which is
        // `isChoosePlanLocked` and is enforced by `LoginWizardViewModel.canSkipPlanSelection`.
        case .choosePlan:
            hasSeenWelcomePopup = true
            startWizard()

        case .login:
            phase = .login
        }
    }

    /// ⚠️ **Transitional, dies with `AuthSessionStore`.**
    ///
    /// The mid-session login flow (`LoginFlowModifier` from `GuestLoginView`, and `ContentFeedView`'s
    /// own copy) is out of S1c's scope and still finishes a login by writing the legacy `UserDefaults`
    /// keys. Since the thirteen gates now read `SessionStore`, that would leave a user who signed in
    /// from the Account or Live TV screen still gated as a guest — and with nothing in the Keychain, so
    /// the next launch would send them back to the login screen. This forwards the token into the
    /// session so both paths agree. Spec gap, recorded in §8.
    private func installLegacyLoginBridge() {
        AuthSessionStore.shared.onSave = { token, email in
            guard token != sessionStore.token else { return }
            sessionStore.login(
                user: SessionUser(email: email ?? ""),
                token: token
            )
        }
    }


    // MARK: - Login

    private func startWizard() {
        // The wizard outlives one attempt, so re-entering it has to rewind the step. Without this, a
        // user who backed out of `Check your e-mail` (or off the terminal error screen, KI-27) would
        // press `Sign in` and be dropped straight back onto the screen they just left. `changeEmail()`
        // is React's own "back to the form" transition and preserves the typed address.
        wizard.changeEmail()
        wizard.onCancel = { phase = .login }
        wizard.onFinished = { completeLogin() }
        phase = .wizard
        // A session that is already signed in and locked opens **straight on the plan chooser** rather
        // than asking again for an address it has already proved. React decides this from a snapshot taken
        // once at mount (`WizardLogin.screen.tsx:43-46, 64-74`); here `startWizard()` is that moment.
        wizard.startAtChoosePlanIfLocked()
    }

    /// The plan grid, as the wizard's fourth step.
    ///
    /// `onSkip` is handed over **only for the `expired` variant** — `LoginWizardViewModel`'s
    /// `canSkipPlanSelection`, which mirrors `isChoosePlanLocked`: a user who has never trialled has to
    /// choose, and React gives him no skip control at all (`SubscriptionSelectionStep`, `canSkip = variant
    /// === 'expired'`).
    ///
    /// Where completion goes is the wizard's call, not this view's, because it depends on the variant the
    /// flow was *entered* with rather than on the session as it now stands — see `completePlanSelection`.
    @ViewBuilder
    private func planChooser(_ variant: ChoosePlanVariant) -> some View {
        if let payment {
            PaymentFlowScreen(
                model: payment,
            onComplete: {
                switch wizard.completePlanSelection() {
                case .addPlaylist: phase = .firstPlaylist
                case .home: completeLogin()
                }
            },
                onSkip: wizard.canSkipPlanSelection ? { completeLogin() } : nil
            )
        } else {
            // One frame at most: the model needs the session's token provider, which is not `init` work.
            Color.clear
                .background(ZebraColors.background)
                .task { buildPaymentModelIfNeeded() }
        }
    }

    private func buildPaymentModelIfNeeded() {
        guard payment == nil else { return }
        payment = PaymentFlowViewModel(
            service: FeedGraph.shared.payment,
            queryClient: FeedGraph.shared.queryClient,
            hasUsedFreeTrial: sessionStore.hasUsedFreeTrial,
            syncSession: { [sessionStore] in await sessionStore.loadSession() }
        )
    }

    /// The three post-login side effects the shipping `transitionToMainApp` performed (spec §3.4).
    ///
    /// **Storage is written before navigating.** `ContentFeedView` reads the two welcome keys in its
    /// `onAppear`, which fires as soon as the navigation swap mounts it — writing them afterwards is
    /// research R8, a race the shipping app has.
    /// `isChoosePlanLocked` on the live session — the input to the guard above.
    ///
    /// A computed property rather than stored state, so it is read from `SessionStore` (an `@Observable`)
    /// inside `body` and re-evaluates when the session changes. That is the subscription the guard needs.
    private var isLockedToPlanChooser: Bool {
        isChoosePlanLocked(sessionStore.authSnapshot())
    }

    /// Continue-watching and favourites, fetched in the background as soon as a login lands.
    ///
    /// **This is what lets the user stay where they are.** Those two rows are fetched once and cached, and
    /// every other screen reads the cache — so a user who signs in from, say, the Favorites screen and
    /// stays there would see an empty list for an account that has favourites, because nothing had asked.
    /// The alternative considered was routing to Home after login; it costs the collections list *plus*
    /// every visible row, and takes the user away from the screen that asked them to sign in.
    ///
    /// `refreshToken` first: it is what makes the query client adopt the new session's cache identity, and
    /// warming before that would write into the outgoing session's cache.
    private func warmSessionListsAfterLogin() {
        FeedGraph.shared.refreshToken()
        FeedGraph.shared.warmSessionListsNow()
    }

    private func completeLogin() {
        // **(0) Re-read `/v1/me`, because the login payload is allowed to be thinner than it.**
        //
        // A login only stores the playlist the *push* carried, and only when `hasPlaylist` and
        // `hasValidSelectedPlaylist` both agree (`LoginWizardViewModel.applyLogin`). When they do not —
        // a placeholder object, a flag the server has not caught up on — the session ends up with no
        // selected playlist, and **nothing later asks for one**: `setSelectedPlaylist` has no production
        // caller, and `refreshSession` was wired to the playlist-switch hook only. So the account has a
        // playlist and the session does not, for the rest of the session.
        //
        // The owner reached it by signing back in from the profile screen and finding a title's Play
        // button asking to *Manage your playlists* — `PlayAction`'s third rung reading
        // `hasPlaylist == false`. React has no such rung, but it also refreshes from `/v1/me` on every
        // auth change (`useAuthRefresh.ts`, `sync-auth-from-current-user.ts`), so the state never gets
        // this thin.
        //
        // Fire-and-forget, and after the synchronous decisions below on purpose: the wizard's own
        // branches — the first-playlist flow, the welcome toast — are about what just happened, and must
        // not wait on a request or be re-decided by it. Details and Home read the session live, so the
        // answer lands wherever the user has got to.
        print("🎫 [SESSION] login complete → refreshing /v1/me")
        Task {
            await bootstrapper.refreshSession()
            warmSessionListsAfterLogin()
        }

        let snapshot = sessionStore.authSnapshot()
        let firstName = sessionStore.user?.firstName ?? ""
        let runFirstPlaylistFlow = shouldRunFirstPlaylistFlow(snapshot)

        // (2) the `@AppStorage` hand-off — first, deliberately.
        //
        // The old flow derived this from `OnboardingViewModelWrapper.PostLoginAction`, which has no
        // ZebraKit counterpart; `resolveHomeHeaderCard` expresses the same intent from the session
        // (spec §5.2). When the first-playlist flow runs, the hand-off is cleared instead — the two
        // were mutually exclusive in `IntroView:95-100` and stay so here.
        if runFirstPlaylistFlow {
            postLoginWelcomeMode = ""
            postLoginFirstName = firstName
        } else {
            applyWelcomeHandoff(snapshot, firstName: firstName)
        }

        // (1) navigation reset — without it the sidebar lands on a stale page.
        navigationViewModel.selectItem(.home)
        navigationStateManager.replaceRoot(
            NavigationNode(kind: .root, feature: "home", screenId: "home")
        )

        if runFirstPlaylistFlow {
            phase = .firstPlaylist
            return
        }
        phase = .mainApp

        // (3) the welcome-back toast, now gated on the session rather than on a derived action. Copy
        // and trigger both differ from the legacy toast — see the spec's §8.
        if qualifiesForWelcomeBackToast(snapshot) {
            let message = wizard.welcomeBackToast ?? LoginWizardViewModel.welcomeBackToastMessage
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                ToastCenter.shared.show(
                    message,
                    alignment: .topTrailing,
                    duration: 5.0,
                    iconName: "checkmark.circle.fill"
                )
            }
        }
    }

    /// `resolveHomeHeaderCard` → the mode strings `ContentFeedView:1411,1426` switches on.
    ///
    /// `"welcomeSelect"` has no counterpart: it meant "several playlists, at least one usable, none
    /// selected", a state `AuthSnapshot` does not model. Recorded in the spec's §8 rather than
    /// invented here.
    private func applyWelcomeHandoff(_ snapshot: AuthSnapshot, firstName: String) {
        postLoginFirstName = firstName

        switch resolveHomeHeaderCard(snapshot) {
        case .addPlaylist:
            postLoginWelcomeMode = "welcomeAdd"
        case .managePlaylist:
            postLoginWelcomeMode = "welcomeManage"
        case .none:
            // The legacy `.welcomeBack` branch: nothing to nag about, so no popup.
            hasSeenWelcomePopup = true
            postLoginWelcomeMode = ""
        case .renewPlan, .getStarted:
            // `.renewPlan` is S9's plan chooser and `.getStarted` is the guest card; neither is a
            // welcome popup.
            postLoginWelcomeMode = ""
        }
    }

    /// ⚠️ **Off on purpose — do not flip this to `true` casually (KI-37).**
    ///
    /// The lifted first-playlist flow is **dead code in the shipping app**: `IntroView:95` matched
    /// `OnboardingViewModelWrapper.PostLoginAction.showAddPlaylist`, and
    /// `handlePlaylistsFromPayload` (`:213-287`) **never assigned** that case — it only ever produces
    /// `.welcomeAdd`, `.welcomeManage`, `.welcomeBack` or `.welcomeSelect`. A first-time user with no
    /// playlist landed on Home and got `ContentFeedView`'s welcome popup instead.
    ///
    /// So giving the screen a live trigger would be **new behaviour, not preservation**, and S1c's
    /// acceptance bar is "identical to today". `FirstPlaylistFlowView` is kept intact (spec §5.4 —
    /// "lift it, do not rebuild it") and stays unreachable until **S8** wires it deliberately, with a
    /// designed trigger rather than one inferred here. Planner ruling, 2026-08-05.
    private static let firstPlaylistFlowEnabled = false

    /// The trigger the flow *would* use: a first-time login that arrived without a playlist — the
    /// intent behind the legacy `.showAddPlaylist` case, expressed from the session instead of from a
    /// derived action. Kept next to the flag so S8 inherits the reasoning rather than re-deriving it.
    private func shouldRunFirstPlaylistFlow(_ snapshot: AuthSnapshot) -> Bool {
        guard Self.firstPlaylistFlowEnabled else { return false }
        return snapshot.isAuthenticated && sessionStore.isFirstTimeLogin && !snapshot.hasPlaylist
    }

    /// `Explore First`. Writes `guest_token` / `guest@example.com` into the session and persists
    /// nothing (`SessionStore.persist()` early-returns for a guest), so a relaunch is back at the
    /// login screen — same as today, same as React.
    private func continueAsGuest() {
        GuestLogin.apply(to: sessionStore)

        navigationViewModel.selectItem(.home)
        navigationStateManager.replaceRoot(
            NavigationNode(kind: .root, feature: "home", screenId: "home")
        )
        // `enterMainApp(isGuest:)` set `hasSeenWelcomePopup = !isGuest`, so a guest *does* get the
        // welcome popup.
        hasSeenWelcomePopup = false
        postLoginWelcomeMode = ""
        postLoginFirstName = ""

        phase = .mainApp
    }

    // MARK: - Teardown

    /// `SessionStore.logout()` drops the Keychain blob, the token relay, the legacy mirror keys and the
    /// remembered login e-mail; `resetToLogin()` clears the post-login hand-off keys and rebuilds the
    /// wizard. Account screen internals stay untouched (S9).
    ///
    /// ⚠️ **`PlaylistManager.clear()` is here because it had lost its only caller.** It used to be one
    /// line of the deleted `AccountViewModel.clearAllLocalStorage()`, a Kotlin-backed class nothing had
    /// constructed since the Account screen moved to `FeatureAccount` — so the provider credentials
    /// survived a sign-out. `/v1/me` overwrites them for the next user *if that user has a playlist*;
    /// a user who has none would have inherited the previous account's provider, and the EPG would have
    /// called it with their credentials.
    private func handleLogout() {
        PlaylistManager.shared.clear()
        sessionStore.logout()
        resetToLogin()
    }

    private func resetToLogin() {
        // A whole new wizard, not just a rewind: `logout()` clears the remembered login e-mail, and
        // leaving the previous account's address sitting in the live text field would contradict that.
        wizard.disconnect()
        wizard = Self.makeWizard(authService: authService, sessionStore: sessionStore)

        hasSeenWelcomePopup = false
        postLoginWelcomeMode = ""
        postLoginFirstName = ""
        navigationViewModel.selectItem(.home)
        navigationStateManager.replaceRoot(
            NavigationNode(kind: .root, feature: "home", screenId: "home")
        )
        phase = .login
    }

    // MARK: - Launch gates

    /// T1.6 component gallery, gated on the `-ZebraGallery` launch argument. Always `false` in a
    /// release build, so no shipped binary can reach the gallery.
    /// `-ZebraMPVProbe <url>`, DEBUG only — the same gating as the gallery, so no shipped binary can
    /// reach it.
    private var mpvProbeURL: URL? {
        #if DEBUG
        return MPVPlayerLaunchArgument.probeURL()
        #else
        return nil
        #endif
    }

    /// `-ZebraShippedPlayerProbe <url>`, DEBUG only.
    private var shippedPlayerProbeURL: URL? {
        #if DEBUG
        return MPVPlayerLaunchArgument.shippedProbeURL()
        #else
        return nil
        #endif
    }

    private var isShowingComponentGallery: Bool {
        #if DEBUG
        return GalleryLaunchArgument.isPresent()
        #else
        return false
        #endif
    }

    /// S1b auth-screen preview, gated on the `-ZebraAuthPreview` launch argument. Always `false` in
    /// a release build, so no shipped binary can reach it.
    private var isShowingAuthPreview: Bool {
        #if DEBUG
        return AuthPreviewLaunchArgument.isPresent()
        #else
        return false
        #endif
    }

    // MARK: - The provider credentials hand-off

    /// Puts the provider login `/v1/me` reported where the EPG and the expiry check can read it.
    ///
    /// This used to also build a 22-field `Shared.UserPlaylist` from the same three strings and hand it to
    /// a second store. Both stores fed the same two readers; one of them is now enough.
    @MainActor
    private static func storeServerPlaylist(_ playlist: UserSelectedPlaylist) {
        PlaylistManager.shared.remember(
            url: playlist.providerUrl,
            username: playlist.username,
            password: playlist.password
        )
    }
}
