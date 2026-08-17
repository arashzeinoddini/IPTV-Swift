import SwiftUI
import ZebraDesignSystem

/// The launch splash.
///
/// ## Where the visuals come from
///
/// **The shipping tvOS screen, `appleApp-tvOS/Views/Onboarding/SplashScreenView.swift`** (ground
/// rule 4, owner 2026-08-04: where the app already renders a screen, that implementation is the
/// reference — not a fresh translation of the web's CSS). Every metric below is lifted from it:
/// the `#202020` field, the logo sized at a seventh of the screen and aspect-fitted, the 30 pt
/// gap, the 48 pt heavy wordmark, and the half-second ease-in fade.
///
/// **Behaviour still comes from React** (`src/app/splash/Splash.screen.tsx`): the screen reports
/// completion after 2000 ms. The native screen's `SplashConfig.default` says 5 s, but that is the
/// KMP-era value and S1's research pinned React's flat 2 s per branch — see the note on `duration`.
///
/// **Nothing here is focusable**, matching both implementations. It is safe as a *transient* screen
/// precisely because it leaves on its own; it must never become a destination the user can be
/// parked on.
///
/// ⚠️ **KI-31, not reproduced.** React's effect depends on state it mutates itself, so it can re-run
/// and schedule a *second* uncancelled 2 s navigation timer. This uses one structured `Task` owned
/// by `.task`, which SwiftUI cancels on disappear and which cannot double-fire. That difference is a
/// lifecycle artifact rather than product behavior — recorded in the spec's §8.
public struct SplashScreen: View {

    /// `SplashScreenView`: `.font(.system(size: 48, weight: .heavy))`.
    ///
    /// React draws this at `text-7xl` (72). The native size wins; the divergence is in §8.
    public static let wordmarkFontSize: CGFloat = 48

    /// The string React and Figma use. The native screen spells it `IPTV zebra` (lower-case z) —
    /// content comes from the web references, so the capital stays. Recorded in §8.
    public static let wordmark = "IPTV Zebra"

    /// `SplashScreenView`: `let logoSize = geometry.size.width / 7` — 274.3 at 1920.
    public static let logoWidthFraction: CGFloat = 1.0 / 7.0

    /// `SplashScreenView`: `VStack(spacing: 30)`.
    public static let wordmarkTopMargin: CGFloat = 30

    /// `SplashScreenView`: `Color(hex: "202020")`. Not `ZebraColors.gray900` (`#1f1f1f`, React's
    /// `bg-gray-900`) — one point of grey apart, and the native value is the reference.
    public static let backgroundColor = Color(hex: "#202020")

    /// `SplashScreenView`: `withAnimation(.easeIn(duration: 0.5))` on the whole column.
    public static let fadeInDuration: TimeInterval = 0.5

    /// How long the splash stays up before it reports completion.
    ///
    /// **React's 2000 ms, not the native screen's 5 s.** Timing is behaviour, and S1's research
    /// pinned React's flat two-second delay on every branch; `SplashConfig.default.duration = 5.0`
    /// is the value the KMP-era flow used while it waited on `Shared`. Recorded in §8.
    public static let duration: Duration = .milliseconds(2000)

    private let logo: Image?
    private let onFinished: () -> Void

    @State private var opacity: Double = 0

    /// - Parameters:
    ///   - logo: the app catalog's `brand-logo` — the same asset `SplashScreenView` names. The
    ///     package cannot reach the app's catalog, so the host passes it in (`AuthAssets`); `nil`
    ///     renders a neutral placeholder at the same footprint.
    ///   - onFinished: called once, `duration` after the screen appears. **The destination is the
    ///     host's business** — S11 owns routing, so this screen only reports "done" rather than
    ///     resolving an `AuthDestination` itself (spec §4.1 allows either; §8 records the choice).
    public init(logo: Image? = nil, onFinished: @escaping () -> Void) {
        self.logo = logo
        self.onFinished = onFinished
    }

    public var body: some View {
        GeometryReader { geometry in
            let logoSize = geometry.size.width * Self.logoWidthFraction

            VStack(spacing: Self.wordmarkTopMargin) {
                logoView(size: logoSize)

                Text(Self.wordmark)
                    .font(.system(size: Self.wordmarkFontSize, weight: ZebraTypography.Weight.extrabold))
                    .foregroundStyle(ZebraColors.textPrimary)
            }
            .opacity(opacity)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Self.backgroundColor)
        // The design positions against the physical 1920 × 1080 screen, exactly as
        // `SplashScreenView` does with `.ignoresSafeArea()` on its background.
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeIn(duration: Self.fadeInDuration)) { opacity = 1 }
        }
        .task {
            try? await Task.sleep(for: Self.duration)
            guard !Task.isCancelled else { return }
            onFinished()
        }
    }

    /// `SplashScreenView`: `.resizable().aspectRatio(contentMode: .fit)` inside a square — so the
    /// mark keeps its own proportions and the square is a bounding box, not a stretch target.
    @ViewBuilder
    private func logoView(size: CGFloat) -> some View {
        if let logo {
            logo
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        } else {
            AuthAssetPlaceholder(size: size)
        }
    }
}

/// Stands in for `brand-logo` when the host passes no image — a package-only SwiftUI preview, or a
/// build where the catalog entry has gone missing.
///
/// Deliberately mute: a neutral rounded square that occupies exactly the real asset's footprint, so
/// every measurement on these screens stays reviewable.
struct AuthAssetPlaceholder: View {
    let size: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: CornerRadius.xxxxLarge, style: .continuous)
            .fill(ZebraColors.gray800)
            .overlay {
                RoundedRectangle(cornerRadius: CornerRadius.xxxxLarge, style: .continuous)
                    .strokeBorder(.white.opacity(0.2), lineWidth: 1)
            }
            .frame(width: size, height: size)
    }
}
