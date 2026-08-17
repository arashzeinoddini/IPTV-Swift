import SwiftUI

/// The resolved surface treatment of `ZebraCard`.
///
/// Pure value, per the T1.5a §2 testability rule — the `body` only applies it.
public struct ZebraCardAppearance: Equatable, Sendable {
    /// **24** — `CornerRadius.xxxLarge`, the shipped modal card (`ErrorModalView.swift:80`).
    /// Was 32 (React's `rounded-[2rem]`) until T1.5f §4.3.
    public let cornerRadius: CGFloat
    /// **White @ 0.3** — the shipped stroke (`ErrorModalView.swift:84`), was `border-white/20`.
    public let borderColor: Color
    /// **2** — the shipped `lineWidth` (`ErrorModalView.swift:84`), was 1.
    public let borderWidth: CGFloat
    /// **`ZebraShadow.modal`** — black @ 0.5, r30, y15 (`ErrorModalView.swift:86`). Was
    /// `shadow-lg`; the shipped card sits much further off its backdrop than the web's.
    public let shadow: ZebraShadow
    /// `p-6`.
    public let padding: CGFloat
    /// ⚠️ **`.clear` since T1.5f §4.3 — the tint is gone.**
    ///
    /// It was the `rgba(255,255,255,0.1)` that React's `legacy-blur` paints over its `blur(18px)`.
    /// The shipped card is a **plain** `.ultraThinMaterial` with no wash
    /// (`ErrorModalView.swift:81`); the extra 10 % white on top of a material that already lightens
    /// what is behind it is what made T1.5's fallback read milkier than the app.
    ///
    /// The property survives (rather than being deleted) because it is the fallback path's only
    /// tint hook: `surface`'s `else` branch still paints it, so restoring a wash is a one-value
    /// change. On the tvOS 26+ glass path it was never used — glass supplies its own.
    public let tint: Color

    public init(
        cornerRadius: CGFloat,
        borderColor: Color,
        borderWidth: CGFloat,
        shadow: ZebraShadow,
        padding: CGFloat,
        tint: Color
    ) {
        self.cornerRadius = cornerRadius
        self.borderColor = borderColor
        self.borderWidth = borderWidth
        self.shadow = shadow
        self.padding = padding
        self.tint = tint
    }

    /// The shipped modal-card surface (T1.5f §4.3, ground rule 4).
    public static func standard(padding: CGFloat = Spacing.xLarge) -> ZebraCardAppearance {
        ZebraCardAppearance(
            cornerRadius: CornerRadius.xxxLarge,
            borderColor: .white.opacity(borderOpacity),
            borderWidth: 2,
            shadow: .modal,
            padding: padding,
            tint: .clear
        )
    }

    /// The alpha of `borderColor`. Exposed so a test can pin it without rebuilding the `Color`.
    public static let borderOpacity: Double = 0.3

    /// Whether the card — and therefore **every modal**, since `ZebraModal` renders on one — is
    /// drawn on SwiftUI's **native glass** rather than the material fallback.
    ///
    /// T1.5d §4, and the reason the owner asked for it: "for modals you must use Swift's own glass
    /// effect; the modal itself should be glassy."
    ///
    /// The SDK in use is `AppleTVSimulator26.5`, whose `SwiftUICore` declares
    /// `glassEffect(_:in:)` as `@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, *)`
    /// (`@available(visionOS, unavailable)`) — so glass **does** exist for tvOS — but the
    /// deployment target is tvOS 18, so the call is runtime-gated. This flag is the gate's answer,
    /// exposed so a test can assert that the branch the body takes is the one the platform
    /// actually supports.
    ///
    /// Deliberately the same shape as `ZebraToastAppearance.usesNativeGlass`, including the
    /// platform list — see that property for why macOS is on it.
    public static var usesNativeGlass: Bool {
        if #available(tvOS 26.0, macOS 26.0, *) {
            return true
        } else {
            return false
        }
    }

    /// Whether the card paints `borderColor` / `borderWidth` itself.
    ///
    /// **False on the glass path** (T1.5e, owner: *"better that only the glass remains"*). T1.5d §7.2
    /// flagged the risk and left the decision open: Liquid Glass draws its own specular rim, so our
    /// flat white hairline sitting just inside it read as a **doubled** edge — most visible on the
    /// card's corners. On tvOS 26+ the surface is now glass and nothing else. T1.5f made the
    /// hairline heavier still (2 pt @ 0.3), so the reasoning only got stronger.
    ///
    /// **True on the fallback path**: `.ultraThinMaterial` has no edge of its own, so tvOS 18–25
    /// draws the stroke itself. T1.5f changed *what* it draws (2 pt white @ 0.3, matching the
    /// shipped card) but not *who* draws it.
    ///
    /// `borderColor` and `borderWidth` on `standard()` describe the fallback, and the tests pin
    /// them. This flag says who draws them, not what they are.
    ///
    /// Deliberately **not** mirrored on `ZebraToastAppearance`: the owner asked for the toasts to be
    /// left exactly as they are (T1.5e §7.5). The toast keeps its hairline on both paths.
    public static var drawsOwnBorder: Bool { !usesNativeGlass }
}

/// The app's plain surface — the shipped modal card, nothing more.
///
/// It has **no focus behavior and no variants**: 25 modal/step files use it purely as a container.
/// Do not add focus treatment here; the focusable thing is whatever the card contains.
///
/// ## T1.5f — the shipped surface (ground rule 4)
///
/// The values are `ErrorModalView.swift:79-87` / `EmailEntryModal.swift:102`, which is the pattern
/// the eleven shipped modals inline: **plain `.ultraThinMaterial`, radius 24, a 2 pt white @ 0.3
/// stroke, and a black @ 0.5 / r30 / y15 shadow.** React's `legacy-blur` recipe
/// (`blur(18px)` + a `rgba(255,255,255,0.1)` wash, radius 32, `shadow-lg`, a 1 pt @ 0.2 hairline) is
/// what T1.5a ported and is now web-only debt — see `ZebraCardAppearance`.
///
/// On tvOS 26+ the fill is native Liquid Glass instead of the material (rule 5);
/// `ZebraCardAppearance.usesNativeGlass` reports which. This is the surface every `ZebraModal`
/// renders on, so it is what makes the modals glassy.
public struct ZebraCard<Content: View>: View {
    /// React's `@supports not (backdrop-filter: blur())` fallback: solid black @ 0.8.
    ///
    /// Exposed as a constant only — tvOS always has the blur, so there is deliberately **no**
    /// runtime capability check. It exists so the parity with React's CSS is documented and
    /// testable, and so a caller that must avoid material (e.g. over video) has the sanctioned
    /// opaque fill to reach for.
    public static var fallbackFill: Color { ZebraColors.overlayScrim }

    private let maxWidth: CGFloat?
    private let appearance: ZebraCardAppearance
    private let content: Content

    public init(
        maxWidth: CGFloat? = nil,
        padding: CGFloat = Spacing.xLarge,
        @ViewBuilder content: () -> Content
    ) {
        self.maxWidth = maxWidth
        self.appearance = .standard(padding: padding)
        self.content = content()
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: appearance.cornerRadius, style: .continuous)
    }

    public var body: some View {
        surface
            .shadow(
                color: appearance.shadow.color,
                radius: appearance.shadow.radius,
                x: appearance.shadow.x,
                y: appearance.shadow.y
            )
    }

    /// The padded content, before any surface treatment. Identical on both rendering paths, so the
    /// glass swap cannot move a single point of any modal's layout.
    private var paddedContent: some View {
        content
            .foregroundStyle(ZebraColors.textPrimary)
            .padding(appearance.padding)
            .frame(maxWidth: maxWidth)
    }

    /// T1.5d §4 — native glass where the OS has it, today's material stack everywhere else.
    ///
    /// Glass replaces the **fill**, and since T1.5e it also replaces the **edge**: on the glass path
    /// the 1 pt white @ 0.2 hairline is gone, so the surface is glass and nothing else. See
    /// `ZebraCardAppearance.drawsOwnBorder` for why, and for why the fallback keeps it.
    /// `ZebraShadow.large` is untouched on both paths — it is applied outside `surface`, so it is
    /// cast identically either way.
    ///
    /// The availability list must match `ZebraCardAppearance.usesNativeGlass` exactly; a test pins
    /// that. The `else` branch is the pre-T1.5d rendering unchanged, because the spec forbids
    /// degrading the fallback.
    ///
    /// No `GlassEffectContainer`: that exists to let *several* glass shapes merge and morph into
    /// one another. A card is a single rounded surface, so the container would be plumbing with
    /// nothing to plumb.
    @ViewBuilder
    private var surface: some View {
        if #available(tvOS 26.0, macOS 26.0, *) {
            paddedContent
                // Clip *before* the glass, not after: the fallback's trailing `clipShape` exists to
                // keep content inside the corners, and doing it here reproduces that without
                // putting a clip over the glass layer's own edge rendering.
                .clipShape(shape)
                .glassEffect(.regular, in: shape)
                // No `.overlay { strokeBorder }` here — T1.5e: the glass supplies the edge.
        } else {
            paddedContent
                .background {
                    shape
                        .fill(.ultraThinMaterial)
                        .overlay { shape.fill(appearance.tint) }
                }
                .overlay {
                    shape.strokeBorder(appearance.borderColor, lineWidth: appearance.borderWidth)
                }
                .clipShape(shape)
        }
    }
}

/// React `CardTitle`: `text-2xl font-semibold leading-none`.
///
/// `leading-none` means line-height == font-size, so this is `bodyLarge` with its 32 pt line height
/// collapsed back onto the 24 pt size. Exists so 25 call sites stop re-deciding their typography.
public struct ZebraCardTitle: View {
    /// `text-2xl font-semibold leading-none`.
    public static let textStyle = ZebraTextStyle(
        font: .system(size: 24, weight: ZebraTypography.Weight.semibold),
        lineHeight: 24,
        size: 24
    )

    private let text: String

    public init(_ text: String) {
        self.text = text
    }

    public var body: some View {
        Text(text)
            .zebraTextStyle(Self.textStyle)
            .foregroundStyle(ZebraColors.textPrimary)
    }
}

/// React `CardDescription`: `text-sm text-gray-400`.
public struct ZebraCardDescription: View {
    public static let textStyle = ZebraTypography.footnote
    public static let color = ZebraColors.textTertiary

    private let text: String

    public init(_ text: String) {
        self.text = text
    }

    public var body: some View {
        Text(text)
            .zebraTextStyle(Self.textStyle)
            .foregroundStyle(Self.color)
    }
}
