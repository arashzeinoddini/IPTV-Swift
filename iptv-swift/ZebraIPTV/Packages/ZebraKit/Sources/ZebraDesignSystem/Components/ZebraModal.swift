import SwiftUI

/// `ZebraModal`'s non-generic namespace: sizes, defaults and the animation constants.
///
/// These live outside the generic `ZebraModal<Content>` so they can be referenced (and asserted)
/// without spelling a `Content` type. `ZebraModal.Width` is a type alias onto `Width` here, so the
/// name in the spec still exists.
public enum ZebraModalStyle {

    /// Modal width, as a **fraction of the screen** (T1.5f §4.3).
    ///
    /// The shipped modals size themselves off a `GeometryReader`
    /// (`geometry.size.width * contentWidthFraction`), not off a fixed point value — React's
    /// `max-w-5xl` / `max-w-6xl` are the outlier. The raw value is therefore the fraction.
    public enum Width: CGFloat, CaseIterable, Sendable {
        /// 0.6 × screen width — the common case (was `max-w-5xl`, 1024 pt).
        case medium = 0.6
        /// 0.7 × screen width — the wide modals (was `max-w-6xl`, 1152 pt).
        case large = 0.7

        public var fraction: CGFloat { rawValue }

        /// The width in points for a given container width.
        public func points(inWidth containerWidth: CGFloat) -> CGFloat {
            containerWidth * fraction
        }

        /// The width in points on a 1920-pt TV screen — `points(inWidth:)` against
        /// `ZebraModalStyle.referenceScreenWidth`.
        ///
        /// Kept because callers that cannot reach a `GeometryReader` already spell it (e.g.
        /// `WizardLoginScreen.cardMaxWidth`), and because gallery captions want a number. Prefer
        /// `points(inWidth:)` anywhere a container width is available. ⚠️ The values moved with the
        /// switch to fractions: `medium` 1024 → 1152, `large` 1152 → 1344. Logged in T1.5f §7.
        public var points: CGFloat { points(inWidth: ZebraModalStyle.referenceScreenWidth) }
    }

    /// tvOS is 1920×1080 points. Only `Width.points` reads this — a real modal measures its own
    /// container.
    public static let referenceScreenWidth: CGFloat = 1920

    /// Backdrop opacity — **0.7**, applied to a **plain `.ultraThinMaterial`** rather than to a
    /// black scrim (T1.5f §4.3, `AnimatedModalView.swift:29-32`).
    ///
    /// ⚠️ Was 0.8 *of black*, over a material. The difference matters: the shipped backdrop lets the
    /// screen behind stay legible (it is a blur, not a dim), which is why the modals read as
    /// floating glass rather than as a new page. React's black @ 0.8 is now web debt.
    public static let defaultScrimOpacity: Double = 0.7

    /// React autofocuses 50 ms after mount in most modals (100 ms in `LoginModal` and the player's
    /// error modal — those callers pass their own value).
    public static let defaultAutofocusDelay: Duration = .milliseconds(50)

    /// The blur behind the scrim — React's `backdrop-blur-sm`.
    public static let scrimBlurRadius: CGFloat = 4

    // MARK: - Enter / exit animation
    //
    // ⚠️ **T1.5f replaced this wholesale.** React modals appear and vanish instantly (a webOS
    // compositing workaround, not intent — ground rule 3), so T1.5a restored "a little animation":
    // a 2 % scale-up cross-fade, with an explicit "do not add spring, bounce or slide" note.
    //
    // The shipping app turned out to *have* the slide and the spring
    // (`AnimatedModalView.swift:36-60`): the card enters with `.move(edge: .bottom)` driven by
    // `interpolatingSpring(stiffness: 170, damping: 15)`, while the backdrop cross-fades. Ground
    // rule 4 makes that the answer, and it is not in conflict with the owner's "not much" — a
    // damped 170/15 spring settles in about a third of a second.

    /// The card's entrance: `.move(edge: .bottom)` on `springModal`.
    public static let enterAnimation: Animation = ZebraMotion.springModal

    /// The backdrop's cross-fade, and the card's exit. The shipped `AnimatedModalView` only ever
    /// animates *in* (it is created per presentation and torn down with its host), so the exit is
    /// ours: a plain fade over `exitDuration`, because sliding a modal back down after the caller
    /// has already dismissed it reads as lag.
    public static let exitDuration: TimeInterval = ZebraMotion.durationFast
    public static let exitAnimation: Animation = ZebraMotion.curveSmoothOut(duration: exitDuration)

    // MARK: - Brand header (T1.5f §4.3)
    //
    // `AnimatedModalView.swift:64-76` — a persistent logo + wordmark above the card, fading in with
    // the modal. Optional here: it belongs to the login/onboarding modals, not to every dialog.

    /// The wordmark beside the logo.
    public static let brandTitle = "IPTV zebra"
    /// `Image` + wordmark spacing (`AnimatedModalView.swift:56`).
    public static let brandHeaderSpacing: CGFloat = Spacing.medium
    /// Inset of the whole header from the top-leading corner (`:71-72`). Not on the 4-pt grid, so it
    /// is not a `Spacing` member.
    public static let brandHeaderPadding: CGFloat = 60
    /// The logo's width, as a fraction of the container (`:54`) — 2.5 %, i.e. 48 pt on a 1920 screen.
    public static let brandLogoWidthFraction: CGFloat = 0.025
}

/// The app's modal: a centred card that rises over a blurred backdrop, with an optional brand
/// header — the shipped `AnimatedModalView` pattern (T1.5f §4.3).
///
/// Mirrors React's `Modal.tsx`, which conditionally renders (`if (!isOpen) return null`) into a
/// `fixed inset-0 z-50` flex-centred overlay.
///
/// Focus, per the focus playbook:
/// - the container is a `.focusSection()` — a grouping, not itself focusable — matching React's
///   `useFocusable({ focusable: false, trackChildren: true, isFocusBoundary: true })`;
/// - the modal **never owns screen focus**. The caller keeps its `@FocusState`; `onAutofocus` fires
///   after `autofocusDelay` so the caller can set it;
/// - `.onExitCommand` always provides an exit path — never present this without one.
///
/// ⚠️ **Nothing in React restores focus to the opener when a modal closes** (only the dropdown
/// does). That gap is React's, recorded in `REACT_DESIGN_DEBT.md`; `onClose` is exposed so a caller
/// can do the right thing without this component inventing a policy.
public struct ZebraModal<Content: View>: View {
    public typealias Width = ZebraModalStyle.Width

    @Binding private var isPresented: Bool
    private let width: Width
    private let scrimOpacity: Double
    private let autofocusDelay: Duration
    private let onClose: (() -> Void)?
    private let onAutofocus: (() -> Void)?
    private let brandLogo: Image?
    private let content: Content

    /// True while a `ZebraTextField` inside the modal has editing focus.
    @State private var isTextEditing = false

    /// - Parameters:
    ///   - brandLogo: pass an image to show the shipped brand header above the card (logo +
    ///     `ZebraModalStyle.brandTitle`). `nil` — the default — renders no header, which is what a
    ///     plain dialog wants. The package carries no asset catalog, so the host supplies the image
    ///     (the app's is `Image("brand-logo")`), exactly as `FeatureAuth`'s `AuthAssets` already does.
    public init(
        isPresented: Binding<Bool>,
        width: Width = .medium,
        scrimOpacity: Double = ZebraModalStyle.defaultScrimOpacity,
        autofocusDelay: Duration = ZebraModalStyle.defaultAutofocusDelay,
        brandLogo: Image? = nil,
        onClose: (() -> Void)? = nil,
        onAutofocus: (() -> Void)? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self._isPresented = isPresented
        self.width = width
        self.scrimOpacity = scrimOpacity
        self.autofocusDelay = autofocusDelay
        self.brandLogo = brandLogo
        self.onClose = onClose
        self.onAutofocus = onAutofocus
        self.content = content()
    }

    /// A `GeometryReader` wraps the whole overlay because the card's width is now a *fraction* of
    /// the container (`Width.fraction`) and the brand logo's is too — matching the shipped
    /// `AnimatedModalView`, which does the same.
    public var body: some View {
        GeometryReader { proxy in
            ZStack {
                if isPresented {
                    scrim
                    card(containerWidth: proxy.size.width)
                    if let brandLogo {
                        brandHeader(logo: brandLogo, containerWidth: proxy.size.width)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .animation(ZebraModalStyle.enterAnimation, value: isPresented)
    }

    /// Blur, not dim: a plain `.ultraThinMaterial` at `scrimOpacity`. See
    /// `ZebraModalStyle.defaultScrimOpacity` for why the black scrim went away.
    private var scrim: some View {
        Rectangle()
            .fill(.ultraThinMaterial)
            .opacity(scrimOpacity)
            .ignoresSafeArea()
            .transition(.opacity.animation(ZebraModalStyle.exitAnimation))
    }

    private func card(containerWidth: CGFloat) -> some View {
        ZebraCard(maxWidth: width.points(inWidth: containerWidth)) {
            content
        }
        // Grouping only — the section itself is not focusable, its children are.
        .focusSection()
        .onPreferenceChange(ZebraTextEditingPreferenceKey.self) { editing in
            Task { @MainActor in isTextEditing = editing }
        }
        .onExitCommand(perform: handleExitCommand)
        // Back is caught at the window in this app — see `ZebraDismissStack` — so the shell has to be
        // told what is open. `onExitCommand` above stays for the day that is no longer true.
        .dismissRegistration(isActive: isPresented, onDismiss: handleExitCommand)
        .task(id: isPresented) {
            guard isPresented else { return }
            try? await Task.sleep(for: autofocusDelay)
            guard !Task.isCancelled else { return }
            onAutofocus?()
        }
        .transition(
            .asymmetric(
                // T1.5f: rises from the bottom on `springModal`.
                insertion: .move(edge: .bottom).animation(ZebraModalStyle.enterAnimation),
                // Fades on the way out — see `ZebraModalStyle.exitAnimation`.
                removal: .opacity.animation(ZebraModalStyle.exitAnimation)
            )
        )
    }

    /// The shipped brand header: logo + wordmark pinned top-leading, fading in with the modal.
    /// Purely decorative — no hit testing, so it can never take focus from the card.
    private func brandHeader(logo: Image, containerWidth: CGFloat) -> some View {
        VStack {
            HStack(spacing: ZebraModalStyle.brandHeaderSpacing) {
                logo
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: containerWidth * ZebraModalStyle.brandLogoWidthFraction)

                Text(ZebraModalStyle.brandTitle)
                    .zebraTextStyle(ZebraTypography.brandWordmark)
                    .foregroundStyle(ZebraColors.textPrimary)

                Spacer()
            }
            .padding(.horizontal, ZebraModalStyle.brandHeaderPadding)
            .padding(.top, ZebraModalStyle.brandHeaderPadding)

            Spacer()
        }
        .allowsHitTesting(false)
        .transition(.opacity.animation(ZebraModalStyle.exitAnimation))
    }

    /// React's `useModalBackButton` installs a **capture-phase** keydown handler that stops
    /// propagation — but it returns early when `document.activeElement` is an INPUT, TEXTAREA or a
    /// contenteditable, so Back inside a text field belongs to the field, not the modal.
    ///
    /// That exemption is reproduced here. Note for T1.6 simulator validation: on tvOS the system
    /// text-entry surface consumes Menu itself, so this branch should rarely be reached; if it ever
    /// leaves a modal unclosable while a field holds focus, that is a focus trap and the exemption
    /// has to be revisited.
    private func handleExitCommand() {
        guard !isTextEditing else { return }
        isPresented = false
        onClose?()
    }
}
