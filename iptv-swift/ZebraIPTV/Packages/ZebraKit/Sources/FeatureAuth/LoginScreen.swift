import SwiftUI
import ZebraCore
import ZebraDesignSystem

// MARK: - Focus

/// `LoginScreen`'s two focusables. One `@FocusState` for the screen (focus-playbook rule 1).
public enum LoginFocus: Hashable, Sendable {
    case signIn
    case exploreFirst
}

// MARK: - Screen

/// The intro screen — sign in, or explore as a guest.
///
/// ## Where the visuals come from
///
/// **The shipping tvOS screen, `appleApp-tvOS/Views/Onboarding/Intro/IntroView.swift`** (ground
/// rule 4, owner 2026-08-04). Its column geometry, type sizes, spacing, gradient scrims and button
/// treatment are the reference; this screen is that layout with S1's content in it.
///
/// **React and Figma supply the content**: which strings, which states, and which background image.
/// They do not supply metrics — where the three disagree, the native app wins. The full three-way
/// comparison is in the spec's §8; the short version:
///
/// | | native `IntroView` | React | Figma |
/// |---|---|---|---|
/// | headline | 76 / bold, 96 line height | 72 / bold, 90, tracked −1.8 | ~76 / bold, untracked |
/// | subtitle | 29 / bold, white 80 % | 30 / bold, white | ~28 / bold |
/// | hint | 25 / bold, secondary | 24 / bold, white | ~24 / bold |
/// | buttons | 28 pt label, 24 × 18 padding, capsule | 30 pt label, 32 × 8, 52 pt tall | 872 × 66 |
/// | background | `frame1…8` diagonal cascade | `intro-bg.png` | `intro-bg.png` |
///
/// Figma agrees with the native app almost everywhere — it was evidently drawn from it — which is
/// the strongest argument for ground rule 4 in this slice. The one place all three cannot be
/// reconciled is the background: **`intro-bg` is used here**, because both newer references show it
/// and the `frameN` cascade belongs to the superseded design. That is the single deliberate
/// departure from `IntroView`, and it is the owner's to reverse (the `frameN` assets are still in
/// the catalog).
public struct LoginScreen: View {

    // MARK: Type — `IntroView`'s ramp

    /// `IntroView`: `.font(.system(size: 76, weight: .bold))` with `.lineSpacing(96 - 76)`.
    public static let headlineStyle = ZebraTextStyle(
        font: .system(size: 76, weight: ZebraTypography.Weight.bold),
        lineHeight: 96,
        size: 76
    )

    /// `IntroView`: `.font(.system(size: 29, weight: .bold))`, `.lineSpacing(36 - 29)`,
    /// `.foregroundColor(.white.opacity(0.8))`, `.lineLimit(2)`.
    public static let subtitleStyle = ZebraTextStyle(
        font: .system(size: 29, weight: ZebraTypography.Weight.bold),
        lineHeight: 36,
        size: 29
    )

    /// `IntroView.hintLabel`: `Font.sfPro(size: 25, weight: .bold)` in `textSecondary`, capped at
    /// 520 pt wide. The package uses the system font (master plan: SF, not a bundled face).
    public static let hintStyle = ZebraTextStyle(
        font: .system(size: 25, weight: ZebraTypography.Weight.bold),
        lineHeight: 32,
        size: 25
    )

    /// `IntroView`: `.foregroundColor(.white.opacity(0.8))` on the subtitle.
    public static let subtitleOpacity: Double = 0.8

    // MARK: Content — React and Figma

    public static let headline = "Streaming, Simplified"
    public static let subtitle = "Start with a plan, then make it yours."
    public static let signInTitle = "Sign in"
    public static let exploreTitle = "Explore First"
    /// Shown while `Sign in` holds focus.
    public static let signInHint = "Get started with a plan"
    /// Shown otherwise.
    public static let exploreHint = "Explore Zebra for now"

    // MARK: Layout — `IntroView`'s geometry

    /// `IntroView`: the content column is `.frame(width: geometry.size.width / 2)` — 960 at 1920.
    public static let columnWidthFraction: CGFloat = 0.5
    /// `IntroView`: `.padding(.horizontal, 60)` outside that frame, so the column starts at x = 60.
    public static let columnHorizontalPadding: CGFloat = 60
    /// `IntroView`: `Image("brand-logo") … .frame(width: geometry.size.width * 0.04)` — 76.8 at
    /// 1920, height following the mark's own aspect.
    public static let logoWidthFraction: CGFloat = 0.04
    /// `IntroView`: the logo/headline/subtitle block is `VStack(alignment: .leading, spacing: 32)`.
    public static let headerSpacing: CGFloat = Spacing.xxLarge
    /// `IntroView`: `Spacer().frame(maxHeight: 80)` between the header block and the buttons.
    public static let headerToButtonsSpacing: CGFloat = 80
    /// `IntroView`: the two buttons sit in a `VStack(spacing: 20)`.
    public static let buttonSpacing: CGFloat = Spacing.large
    /// `IntroView`: `hintLabel.padding(.top, Spacing.xSmall)` inside a `VStack(spacing: 16)`, so the
    /// hint clears the buttons by 16 + 8.
    public static let hintTopMargin: CGFloat = Spacing.medium + Spacing.xSmall
    /// `IntroView.hintLabel`: `.frame(maxWidth: 520, alignment: .leading)`.
    public static let hintMaxWidth: CGFloat = 520

    /// `IntroView`'s base field, under the background image and the scrims.
    public static let backgroundColor = Color(hex: "#202020")

    /// React `backdrop-blur-xl` — 24 CSS px, mapped 1 px → 1 pt as `ZebraModalStyle.scrimBlurRadius`
    /// already does.
    ///
    /// ⚠️ **This screen does not use it.** `WizardLogin.screen.tsx:401` lays a full-size
    /// `backdrop-blur-xl` over `intro-bg`; `Login.screen.tsx:108` does not, and neither does the
    /// Figma intro. The constant lives here because `WizardLoginScreen` reads it.
    public static let backgroundBlurRadius: CGFloat = 24

    /// React sets entry focus with a bare `setTimeout(…, 100)`; `IntroView` uses
    /// `asyncAfter(.now() + 1.0)`. React's is the behavioural reference and 100 ms is the one that
    /// does not leave the remote dead for a second — recorded in §8.
    public static let entryFocusDelay: Duration = .milliseconds(100)

    private let logo: Image?
    private let background: Image?
    private let onSignIn: () -> Void
    private let onContinueAsGuest: () -> Void

    @FocusState private var focus: LoginFocus?

    /// - Parameters:
    ///   - logo: the app catalog's `brand-logo` — the asset `IntroView` names. Handed in by the
    ///     host (`AuthAssets`); `nil` renders a placeholder.
    ///   - background: `intro-bg`; defaults to the package's own copy (`AuthAssets`).
    ///   - onContinueAsGuest: the host wires this to `GuestLogin.apply(to:)`.
    public init(
        logo: Image? = nil,
        background: Image? = AuthAssets.introBackground,
        onSignIn: @escaping () -> Void,
        onContinueAsGuest: @escaping () -> Void
    ) {
        self.logo = logo
        self.background = background
        self.onSignIn = onSignIn
        self.onContinueAsGuest = onContinueAsGuest
    }

    public var body: some View {
        GeometryReader { geometry in
            ZStack {
                Self.backgroundColor
                // Sharp, unlike the wizard's — see `backgroundBlurRadius`.
                AuthBackground(image: background, blurred: false)
                scrims
                content(geometry: geometry)
            }
        }
        // `IntroView` ends with `.edgesIgnoringSafeArea(.all)`: the layout is authored against the
        // physical 1920 × 1080 screen, and the tvOS safe area would inset every measurement.
        .ignoresSafeArea()
        // The engine's own initial choice…
        .defaultFocus($focus, .signIn)
        // …plus React's explicit 100 ms `setFocus`, kept because `.defaultFocus` alone could not be
        // verified on hardware. Setting the same value twice is a no-op; recorded in §8.
        .task {
            try? await Task.sleep(for: Self.entryFocusDelay)
            guard !Task.isCancelled else { return }
            focus = .signIn
        }
    }

    /// `IntroView`'s two scrims: black→clear from the leading edge, and black→clear from the
    /// bottom, both at 80 % opacity. They are what keeps the column legible over a busy poster wall
    /// — the reason the native screen reads better than the web one over the same artwork.
    private var scrims: some View {
        ZStack {
            LinearGradient(
                gradient: Gradient(colors: [.black, .clear]),
                startPoint: .leading,
                endPoint: .trailing
            )
            .opacity(0.8)

            LinearGradient(
                gradient: Gradient(colors: [.black, .clear]),
                startPoint: .bottom,
                endPoint: .top
            )
            .opacity(0.8)
        }
        .ignoresSafeArea()
    }

    /// `IntroView.introContent`, verbatim in structure: a leading column half the screen wide, with
    /// the header block and the button block separated by a capped spacer and the whole thing
    /// floated between two flexible spacers.
    private func content(geometry: GeometryProxy) -> some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Spacer()

                VStack(alignment: .leading, spacing: Self.headerSpacing) {
                    logoView(width: geometry.size.width * Self.logoWidthFraction)

                    Text(Self.headline)
                        .zebraTextStyle(Self.headlineStyle)
                        .foregroundStyle(ZebraColors.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(Self.subtitle)
                        .zebraTextStyle(Self.subtitleStyle)
                        .foregroundStyle(ZebraColors.textPrimary.opacity(Self.subtitleOpacity))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer().frame(maxHeight: Self.headerToButtonsSpacing)

                VStack(alignment: .leading, spacing: Spacing.medium) {
                    buttons(width: columnContentWidth(geometry: geometry))

                    Text(hint)
                        .zebraTextStyle(Self.hintStyle)
                        .foregroundStyle(ZebraColors.textSecondary)
                        .frame(maxWidth: Self.hintMaxWidth, alignment: .leading)
                        .padding(.top, Spacing.xSmall)
                }

                Spacer()
            }
            .frame(width: geometry.size.width * Self.columnWidthFraction, alignment: .leading)
            .padding(.horizontal, Self.columnHorizontalPadding)

            Spacer(minLength: 0)
        }
    }

    /// The width the buttons stretch to — `IntroView`'s column, inside its own padding.
    private func columnContentWidth(geometry: GeometryProxy) -> CGFloat {
        geometry.size.width * Self.columnWidthFraction
    }

    /// Two stacked buttons, so the only moves are vertical (focus-playbook rule 3: shape the
    /// geometry, do not intercept directions).
    private func buttons(width: CGFloat) -> some View {
        VStack(spacing: Self.buttonSpacing) {
            LoginActionButton(title: Self.signInTitle, slotWidth: width, action: onSignIn)
                .focused($focus, equals: .signIn)

            LoginActionButton(title: Self.exploreTitle, slotWidth: width, action: onContinueAsGuest)
                .focused($focus, equals: .exploreFirst)
        }
        .focusSection()
    }

    /// React swaps this line on focus, and so does `IntroView` — the only focus-dependent copy in
    /// the app. (`IntroView` animates the swap with a spring and a move transition; that is left to
    /// the S11 pass that brings the screen into the real navigation, since it needs the same
    /// `animateHint` gate the native screen has to avoid firing on first paint.)
    private var hint: String {
        focus == .signIn ? Self.signInHint : Self.exploreHint
    }

    /// `IntroView`: `.resizable().aspectRatio(contentMode: .fit).frame(width:)` — width is given,
    /// height follows the mark's own proportions.
    @ViewBuilder
    private func logoView(width: CGFloat) -> some View {
        if let logo {
            logo
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: width)
        } else {
            AuthAssetPlaceholder(size: width)
        }
    }
}

// MARK: - Shared background

/// The `intro-bg` image, scaled to fill and centred.
///
/// Only the wizard blurs it: `WizardLogin.screen.tsx:401` lays a full-size `backdrop-blur-xl` over
/// the image, `Login.screen.tsx:108` does not, and the Figma intro does not either. `blurred` is
/// that difference and nothing else.
struct AuthBackground: View {
    let image: Image?
    let blurred: Bool

    var body: some View {
        ZStack {
            if let image {
                // `scaledToFill()` alone *reports* the scaled-up size, so in any container that is
                // not 16:9 the enclosing `ZStack` grows past its slot and drags the screen's
                // content sideways with it — which is exactly what happened to the wizard's header
                // (its slot is 1540 pt wide in the debug harness). `GeometryReader` + an explicit
                // frame pins the reported size to the slot; `clipped()` throws away the overflow.
                GeometryReader { geometry in
                    image
                        .resizable()
                        .scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .blur(radius: blurred ? LoginScreen.backgroundBlurRadius : 0)
                        .clipped()
                }
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: - Guest login

/// What `LoginScreen.onContinueAsGuest` is wired to (spec §4.2).
///
/// It lives here rather than inside a view so the host can call it and a test can assert it. The
/// three arguments are all the web client passes: `subscriptionPlan: .clear` is the explicit `null`
/// that `SubscriptionUpdate` exists to express (T1.3 §3.6) — a guest must not inherit a plan.
///
/// Nothing is persisted: `SessionStore.persist()` early-returns for a guest session, which is T1.3's
/// guarantee, not this call's.
@MainActor
public enum GuestLogin {
    public static func apply(to sessionStore: SessionStore) {
        sessionStore.login(
            user: SessionUser(email: SessionStore.guestEmail),
            token: SessionStore.guestToken,
            subscriptionPlan: .clear
        )
    }
}
