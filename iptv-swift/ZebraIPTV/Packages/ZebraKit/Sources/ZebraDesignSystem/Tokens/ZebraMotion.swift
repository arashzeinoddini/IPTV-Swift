import SwiftUI

/// Durations and timing curves.
///
/// Every duration is exposed as a raw `TimeInterval` as well as (where useful) a ready-made
/// `Animation`, because some call sites need the number (a `Task.sleep`, a debounce, a manual
/// interpolation) rather than an animation.
///
/// Deliberately **not** ported: Tailwind's declared-but-unused `animation.shimmer` 2 s value, the
/// duplicate `backgroundImage.shimmer`, and the `slide-in-right` / `slide-out-right` keyframes
/// (declared in the config, never referenced by a component).
public enum ZebraMotion {

    // MARK: - Durations

    /// Focus scale + glow fade — `duration-100`.
    public static let durationQuick: TimeInterval = 0.1
    /// `transitionDuration.fast`.
    public static let durationFast: TimeInterval = 0.15
    /// `transitionDuration.normal`.
    public static let durationNormal: TimeInterval = 0.2
    /// `transitionDuration.slow`.
    public static let durationSlow: TimeInterval = 0.3

    /// The standard control transition — `.easeInOut(duration: 0.2)`, on every shipped button and
    /// text field (`CustomButton.swift:311`, `CustomTextField.swift:147`). Numerically identical to
    /// `durationNormal`; kept as its own name because it is a *cross-cutting shipped convention*
    /// (T1.5f §3) rather than React's `transitionDuration.normal`, and the two may diverge.
    public static let controlDuration: TimeInterval = 0.2

    /// The glassy-style transition — 0.15 s, the shipped `CircularGlassyButtonStyle` family.
    /// Same relationship to `durationFast` as `controlDuration` has to `durationNormal`.
    public static let glassyDuration: TimeInterval = 0.15

    /// **1.0 s** — the shipped `ShimmerEffect` default (`ShimmerEffect.swift:16`), eased in-out and
    /// repeating forever.
    ///
    /// ⚠️ Was 4 s until T1.5f. That 4 s was React's: its shipped CSS class shadows the Tailwind
    /// config's 2 s, and 4 s is what the *web* animates. Under ground rule 4 the tvOS value wins;
    /// the web's is recorded in `REACT_DESIGN_DEBT.md`. Do not "restore" 4 s, and do not "correct"
    /// this to the config's 2 s either — neither number is ours.
    public static let shimmerDuration: TimeInterval = 1.0

    /// The shimmer's curve. Not linear: the shipped effect eases (`ShimmerEffect.swift:96`).
    public static var shimmer: Animation {
        .easeInOut(duration: shimmerDuration).repeatForever(autoreverses: false)
    }

    /// Programmatic feed scrolling. The web eases this with `easeOutCubic`; `smoothOut` is the
    /// closest cubic-bezier equivalent.
    public static let smoothScrollDuration: TimeInterval = 0.15

    /// Hero-details debounce on card focus — `HERO_DEBOUNCE_MS = 120`.
    public static let heroDebounce: TimeInterval = 0.12

    // MARK: - Curves
    //
    // Tailwind's `transitionTimingFunction` entries are curves only — the duration is chosen by the
    // call site. Each `Animation` below is pre-bound to `durationNormal`; use
    // `.speed(_:)` or rebuild with `curveSmooth(duration:)` when a different duration is needed.

    /// `transitionTimingFunction.smooth` — `cubic-bezier(0.4, 0, 0.2, 1)`.
    public static let smooth = curveSmooth(duration: durationNormal)
    /// `smooth-in` — `cubic-bezier(0.4, 0, 1, 1)`.
    public static let smoothIn = curveSmoothIn(duration: durationNormal)
    /// `smooth-out` — `cubic-bezier(0, 0, 0.2, 1)`.
    public static let smoothOut = curveSmoothOut(duration: durationNormal)

    /// The shipped focus transition — `transform 0.1s ease-in-out`.
    public static let focusScale = Animation.easeInOut(duration: durationQuick)

    /// The shipped control transition, pre-bound to `controlDuration`. Buttons and text fields.
    public static let control = Animation.easeInOut(duration: controlDuration)

    // MARK: - Springs
    //
    // ⚠️ **The first spring tokens in the system** (T1.5f §3). They have no React counterpart at
    // all: the web animates these with cubic-beziers, and the shipped tvOS app uses SwiftUI springs.
    // Ground rule 4 makes the springs normative. `springModal` is an `interpolatingSpring`, the
    // others are `spring(response:dampingFraction:)` — the shipped code's own choices, not
    // interchangeable.

    /// Poster / live / genre / person card focus growth —
    /// `FocusableCardButtonStyle.swift:124` and its siblings.
    ///
    /// Briefly replaced by a timing curve while the rows column drove its own vertical offset, because the
    /// spring's overshoot fought a slide that was happening at the same time. The column gave the
    /// scrolling back to tvOS (the owner: *"can't you just do this properly, like tvOS's own native
    /// behaviour?"*), and with the system moving the rows there is nothing for the spring to fight — so
    /// this is the shipped spring again, as ground rule 4 has it.
    public static let springCard = Animation.spring(response: 0.3, dampingFraction: 0.7)

    public static let springSidebar = Animation.spring(response: 0.55, dampingFraction: 0.75)

    /// Modal entrance — `AnimatedModalView.swift:59`. Stiffness/damping, not response/damping:
    /// `interpolatingSpring` is a physical spring that can overshoot, which is the "rises from the
    /// bottom and settles" feel the shipped modals have.
    public static let springModal = Animation.interpolatingSpring(stiffness: 170, damping: 15)

    public static func curveSmooth(duration: TimeInterval) -> Animation {
        .timingCurve(0.4, 0, 0.2, 1, duration: duration)
    }

    public static func curveSmoothIn(duration: TimeInterval) -> Animation {
        .timingCurve(0.4, 0, 1, 1, duration: duration)
    }

    public static func curveSmoothOut(duration: TimeInterval) -> Animation {
        .timingCurve(0, 0, 0.2, 1, duration: duration)
    }
}
