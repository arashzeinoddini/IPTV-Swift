import SwiftUI

/// The resolved geometry of the inset focus glow.
///
/// Pure value so the styling decision is unit-testable without a snapshot dependency
/// (T1.5a §2 "Testability rule"). `FocusGlow`'s `body` only applies it.
public struct FocusGlowAppearance: Equatable, Sendable {
    /// `rgba(255,255,255,0.7)` — `ZebraFocus.glowColor`.
    public let color: Color
    /// The width of the **centred** stroke that becomes the glow — `FocusGlow.strokeWidth`.
    ///
    /// Centred, so half of it lies outside the shape and is clipped away; the visible band is
    /// therefore `lineWidth / 2` deep before blurring. Not `ZebraFocus.glowSpread` — see the note
    /// on `FocusGlow`.
    public let lineWidth: CGFloat
    /// How far the stroke is smeared — `FocusGlow.blurRadius`, not `ZebraFocus.glowBlur`.
    public let blurRadius: CGFloat
    /// Must match the host view's corner radius, otherwise the clip leaks at the corners.
    public let cornerRadius: CGFloat
    /// How the glow and the hairline animate. `.easeInOut(ZebraFocus.glowFadeDuration)` for
    /// controls; `ZebraMotion.springCard` for feed cards, so the halo grows with the frame instead of
    /// fading independently of it (T1.5f §4.5).
    ///
    /// Replaces T1.5a–e's `fadeDuration: TimeInterval`: a duration cannot express a spring, and the
    /// shipped card's halo is spring-driven.
    public let animation: Animation
    /// The permanent outline **under** the glow — white @ 0.1, present focused *and* resting
    /// (`ZebraFocus.hairlineColor`). `.clear` opts out, which is what a control does.
    public let hairlineColor: Color
    /// Resting hairline width.
    public let hairlineWidth: CGFloat
    /// Focused hairline width — thicker, which is the whole effect (1 → 4 on a shipped card).
    public let hairlineFocusedWidth: CGFloat

    public init(
        color: Color,
        lineWidth: CGFloat,
        blurRadius: CGFloat,
        cornerRadius: CGFloat,
        animation: Animation,
        hairlineColor: Color = .clear,
        hairlineWidth: CGFloat = 0,
        hairlineFocusedWidth: CGFloat = 0
    ) {
        self.color = color
        self.lineWidth = lineWidth
        self.blurRadius = blurRadius
        self.cornerRadius = cornerRadius
        self.animation = animation
        self.hairlineColor = hairlineColor
        self.hairlineWidth = hairlineWidth
        self.hairlineFocusedWidth = hairlineFocusedWidth
    }

    /// The glow on a **control** — no hairline, eased over `ZebraFocus.glowFadeDuration`.
    ///
    /// Colour and fade come from `ZebraFocus`; the two geometry numbers come from the shipping
    /// tvOS implementation (see `FocusGlow`), because the CSS values do not survive the translation
    /// to SwiftUI's blur.
    public static func standard(cornerRadius: CGFloat) -> FocusGlowAppearance {
        FocusGlowAppearance(
            color: ZebraFocus.glowColor,
            lineWidth: FocusGlow.strokeWidth,
            blurRadius: FocusGlow.blurRadius,
            cornerRadius: cornerRadius,
            animation: .easeInOut(duration: ZebraFocus.glowFadeDuration)
        )
    }

    /// The glow on a **feed card** — `standard` plus the shipped hairline, on the card spring
    /// (`FocusableCardButtonStyle.swift:130-151`).
    public static func card(cornerRadius: CGFloat) -> FocusGlowAppearance {
        FocusGlowAppearance(
            color: ZebraFocus.glowColor,
            lineWidth: FocusGlow.strokeWidth,
            blurRadius: FocusGlow.blurRadius,
            cornerRadius: cornerRadius,
            animation: ZebraMotion.springCard,
            hairlineColor: ZebraFocus.hairlineColor,
            hairlineWidth: ZebraFocus.hairlineWidth,
            hairlineFocusedWidth: ZebraFocus.hairlineFocusedWidth
        )
    }

    /// Whether this appearance draws the resting outline at all.
    public var drawsHairline: Bool { hairlineWidth > 0 || hairlineFocusedWidth > 0 }

    /// The hairline width for a given focus state.
    public func hairlineWidth(focused: Bool) -> CGFloat {
        focused ? hairlineFocusedWidth : hairlineWidth
    }
}

/// React's focus glow, which is one inline style copy-pasted into four feed components:
/// `box-shadow: inset 0 0 20px 2px rgba(255,255,255,0.7)`.
///
/// ⚠️ The React style carries a **second** layer, `inset 0 0 0 0 rgba(255,255,255,0.9)`, in all four
/// copies. It has zero blur *and* zero spread, so it paints nothing — dead code. It is deliberately
/// **not** ported; see `refactor-flow/REACT_DESIGN_DEBT.md` §2. Do not "restore" it.
///
/// ## Technique (T1.5c §3.5 — ported from the shipping tvOS app)
///
/// SwiftUI has no inset shadow. T1.5a approximated one with a 2 pt `strokeBorder` blurred by 20,
/// and it read far too faint. The tvOS app already had a halo that works, in
/// `appleApp-tvOS/Components/ButtonStyles/FocusableCardButtonStyle.swift` (the focused-card
/// overlay), and this is that construction:
///
/// 1. a **centred** `stroke` — not `strokeBorder` — of width `strokeWidth`, so the band straddles
///    the edge with `strokeWidth / 2` inside and `strokeWidth / 2` outside;
/// 2. blurred by `blurRadius`, which smears it in both directions;
/// 3. **clipped back to the same shape**, which throws the whole outward half away.
///
/// Step 3 on step 1 is why it reads as an *inner* halo: clipping a centred blurred stroke leaves a
/// bright edge that decays inwards, with a hard outer boundary exactly on the shape — which is what
/// an inset box-shadow looks like. A `strokeBorder` would already sit entirely inside, so the clip
/// does nothing and the glow just looks like a soft border.
///
/// The alpha is `ZebraFocus.glowOpacity` (0.7), identical to the app's `.opacity(0.7)` on a pure
/// white stroke and to the CSS. The two geometry numbers are **not** the CSS ones:
///
/// | | CSS / `ZebraFocus` | here (shipping tvOS) |
/// |---|---|---|
/// | width | `glowSpread` = 2 | `strokeWidth` = 10 (≈ 5 visible after the clip) |
/// | blur | `glowBlur` = 20 | `blurRadius` = 10.3 |
///
/// The blur is not a contradiction so much as a unit conversion: a CSS box-shadow blur of `20px`
/// is twice the Gaussian sigma, whereas SwiftUI's `.blur(radius:)` is roughly the sigma itself, so
/// 10.3 ≈ 20 / 2. The width genuinely differs: 2 pt is CSS's *spread*, and a 2 pt stroke smeared
/// over 10 pt has almost no energy left. Recorded in the T1.5c §6 deviations log.
///
/// ## T1.5f — the hairline (§4.5)
///
/// The shipped card style draws a **second**, unblurred outline beneath this halo — white @ 0.1,
/// 1 pt at rest and 4 pt focused (`FocusableCardButtonStyle.swift:133-141`). It is what gives a
/// resting poster an edge against `background`, and it is the reason the shipped focus reads as the
/// card *thickening* rather than only lighting up. `FocusGlowAppearance.card(cornerRadius:)` turns it
/// on; `standard(cornerRadius:)` leaves it off, because controls have no such outline.
///
/// This view **never scales or resizes its host**. Focus geometry belongs to the caller —
/// `PosterCard` grows its frame, `FocusableButton` scales.
public struct FocusGlow: View {
    /// Width of the centred stroke, from the shipping tvOS card style. See the type doc.
    public static let strokeWidth: CGFloat = 10

    /// Blur applied to that stroke, from the shipping tvOS card style. See the type doc.
    public static let blurRadius: CGFloat = 10.3

    private let isFocused: Bool
    private let appearance: FocusGlowAppearance

    public init(isFocused: Bool, appearance: FocusGlowAppearance) {
        self.isFocused = isFocused
        self.appearance = appearance
    }

    public init(isFocused: Bool, cornerRadius: CGFloat) {
        self.init(isFocused: isFocused, appearance: .standard(cornerRadius: cornerRadius))
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: appearance.cornerRadius, style: .continuous)
    }

    public var body: some View {
        ZStack {
            // The shipped hairline sits *under* the halo and never disappears — see
            // `FocusGlowAppearance.hairlineColor`.
            if appearance.drawsHairline {
                shape.strokeBorder(
                    appearance.hairlineColor,
                    lineWidth: appearance.hairlineWidth(focused: isFocused)
                )
            }

            halo
        }
        .animation(appearance.animation, value: isFocused)
        // Purely decorative: it must never intercept a remote press.
        .allowsHitTesting(false)
    }

    private var halo: some View {
        shape
            // Centred, *not* `strokeBorder` — the outward half is what the clip removes.
            .stroke(appearance.color, lineWidth: appearance.lineWidth)
            .blur(radius: appearance.blurRadius)
            .clipShape(shape)
            .opacity(isFocused ? 1 : 0)
    }
}

public extension View {
    /// Inset white glow shown while focused. `cornerRadius` must match the host view's own radius.
    ///
    /// The **control** glow: fades over `ZebraFocus.glowFadeDuration` (0.1 s) and draws no hairline.
    /// Feed cards want `FocusGlowAppearance.card(cornerRadius:)` instead, which `PosterCard` applies
    /// for them.
    func zebraFocusGlow(_ isFocused: Bool, cornerRadius: CGFloat) -> some View {
        overlay(FocusGlow(isFocused: isFocused, cornerRadius: cornerRadius))
    }
}
