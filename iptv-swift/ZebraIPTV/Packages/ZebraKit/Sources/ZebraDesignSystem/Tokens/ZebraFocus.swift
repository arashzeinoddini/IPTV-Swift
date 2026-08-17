import SwiftUI

/// The focus treatment, verbatim from the shipped React components.
///
/// Read these notes before changing anything here — every one of them is easy to "improve" by
/// accident:
///
/// - **The glow is an inset white glow**, `inset 0 0 20px 2px rgba(255,255,255,0.7)`. It is not an
///   outer ring. There is **no** outline ring, **no** ring offset and **no** brightness filter
///   anywhere in the app.
/// - **Focused controls invert.** Buttons, inputs, sidebar items and dropdown rows switch to
///   `ZebraColors.invertedFill` background + `ZebraColors.textOnInverted` text + `ZebraShadow.large`.
///   There is no accent color to tint them with.
/// - ~~**Buttons do not scale.**~~ **Overturned by T1.5f** (ground rule 4). The shipped button
///   scales to `scaleButton` (1.05) and casts `ZebraShadow.focusedControl`
///   (`CustomButton.swift:304-311`). The web's inert `scale-smooth` is now *web* debt, not our
///   behavior — see `REACT_DESIGN_DEBT.md` §4. Do not re-pin the scale to 1.
/// - ~~**The live card's scale has no transition in React.**~~ **Overturned by T1.5f.** No feed card
///   scales at all any more: the shipped cards *grow their frame* uniformly with
///   `ZebraMotion.springCard`. `scalePortrait` / `scaleLandscape` survive only as the record of the
///   web's transforms — `PosterCard` reads neither. See `PosterCardMetrics`.
///
/// ⚠️ SwiftUI cannot express an inset box-shadow. T1.4 ships only the **values**; the overlay
/// modifier (a rounded-rect stroke of width `glowSpread` blurred by `glowBlur`, clipped to the
/// shape, or an equivalent) is T1.5's job.
public enum ZebraFocus {

    // MARK: - Scale

    /// Focused button — **1.05**, the shipped value (`CustomButton.swift:304`).
    /// How long a screen waits before writing its entry focus. `DetailsScreen` and `HomeScreen`
    /// arrived at 50 and 100 ms independently; 50 is the shorter that still works, and one value beats
    /// two. See `View.entryFocus(_:_:after:)`.
    public static let entryDelay: Duration = .milliseconds(50)

    public static let scaleButton: CGFloat = 1.05
    /// ⚠️ **Web record only.** Portrait poster + person card — `!scale-[1.16]`. The shipped cards
    /// grow their frame instead; `PosterCard` does not read this.
    public static let scalePortrait: CGFloat = 1.16
    /// ⚠️ **Web record only.** Live card, genre card — `scale(1.1)`. See `scalePortrait`.
    public static let scaleLandscape: CGFloat = 1.10
    /// Sidebar item — `scale-110`.
    public static let scaleControl: CGFloat = 1.10
    /// Plan card — `scale-[1.02]`.
    public static let scalePlanCard: CGFloat = 1.02

    // MARK: - Timing

    /// `transition: transform 0.1s ease-in-out`.
    public static let scaleDuration: TimeInterval = 0.1
    /// `transition-opacity duration-100`.
    public static let glowFadeDuration: TimeInterval = 0.1

    // MARK: - Inset glow

    /// `rgba(255,255,255,0.7)`.
    public static let glowColor = Color.white.opacity(glowOpacity)
    /// The alpha of `glowColor`, exposed separately so it can be animated.
    public static let glowOpacity: Double = 0.7
    /// The `1.25rem` blur radius of the inset glow.
    public static let glowBlur: CGFloat = 20
    /// The `0.125rem` spread of the inset glow.
    public static let glowSpread: CGFloat = 2

    // MARK: - Card hairline (T1.5f §4.5)
    //
    // The shipped card carries a permanent white @ 0.1 outline *under* the glow, thickening on
    // focus (`FocusableCardButtonStyle.swift:133-141`). It is what gives a resting poster its edge
    // against the `background`; the web has no equivalent.

    /// `Color.white.opacity(0.1)` — present focused **and** resting.
    public static let hairlineColor = Color.white.opacity(hairlineOpacity)
    /// The alpha of `hairlineColor`. Identical in both states — only the width changes.
    public static let hairlineOpacity: Double = 0.1
    /// Resting hairline width.
    public static let hairlineWidth: CGFloat = 1
    /// Focused hairline width.
    public static let hairlineFocusedWidth: CGFloat = 4

    // MARK: - Borders and rings

    /// Focused input border.
    public static let controlBorderWidth: CGFloat = 2
    /// Focused sidebar item border — `border-4`.
    public static let sidebarBorderWidth: CGFloat = 4
    /// `ring-2` — plan card / outline input.
    public static let ringWidth: CGFloat = 2
    /// `ring-white/40`.
    public static let ringOpacity: Double = 0.4
}
