import SwiftUI

/// The single source of truth for every color literal in the app.
///
/// **Colors are the one token area Figma may still refine** (owner ruling: Figma is advisory,
/// the shipped web UI is normative). Keeping every literal in this one file is exactly what makes
/// such a correction a one-file change — never re-introduce a hex literal at a call site.
/// The Figma pass is **deferred, not cancelled**: the Figma MCP integration turned out to need a
/// Pro seat, so the values below stand until someone can actually read the file.
///
/// ## This file no longer matches React byte-for-byte — on purpose (T1.4b)
///
/// T1.4 copied React's literals verbatim, which reproduced ten near-duplicate neutrals that are
/// visually indistinguishable from a value already in the gray scale. **Owner decision,
/// 2026-08-04:** merge them, keep the design system coherent, and leave a note for the web side.
/// That note is `refactor-flow/REACT_DESIGN_DEBT.md` §1; this is the Swift half of it.
///
/// Every merge, old React literal → member it now resolves to, with the per-channel shift:
///
/// | React literal | Now resolves to | Δ per channel |
/// |---|---|---|
/// | `#808080` (16 sites) | ~~`textSecondary` → `gray500`~~ **superseded by T1.5f** — see `textSecondary` | — |
/// | `#4d4d4d` | `controlFill` → `gray700` `#4f4f4f` | 2 |
/// | `#3A3A3C` | `controlFillDisabled` → `gray800` `#343434` | 6 / 8 |
/// | `#2a2a2e` | ~~`shimmerMid` → `surface` `#2A2A2C`~~ **superseded by T1.5f** — see `surface` | — |
/// | `#1a1a1e` | `shimmerStart` / `shimmerEnd` → `gray900` `#1f1f1f` | 5 / 1 |
/// | `#1a1a1a` | `gray900` `#1f1f1f` | 5 |
/// | `#5a5a5a` | `borderSubtle` → `gray600` `#6b6b6b` | **17 — the maximum** |
/// | `#606060` | `borderSubtle` → `gray600` `#6b6b6b` | 11 |
/// | `#b0b0b0` | `textQuaternary` → `gray400` `#a6a6a6` | 10 |
/// | `#333` | `surfaceRaised` → `gray800` `#343434` | 1 |
///
/// The **maximum shift is 17/255, on `#5a5a5a` → `gray600`**; every other merge is ≤ 10/255.
/// That is invisible on a TV panel at viewing distance, and no merge is semantic: a control that
/// was dark stays dark, text that was mid-gray stays mid-gray.
///
/// Two neutrals are deliberately **not** merged and keep their own literals — they are the only
/// hex literals left below the scale:
///
/// - `background` `#121212` — the app shell background, the one neutral that must not drift.
/// - `surface` `#1E1E1E` — the card surface (T1.5f: the shipped tvOS value), also the shimmer base.
///
/// **Do not "restore" the old literals.** Reverting any row above re-creates the maintenance
/// problem T1.4b was raised to remove. If a value genuinely needs to change, change the scale
/// member and let every semantic name follow.
///
/// Two things this palette deliberately does **not** contain:
///
/// - **No accent color.** The shipped React app has none. Every focus/selected state is a
///   white-on-black inversion (`invertedFill` + `textOnInverted`) over the warm-gray scale below.
/// - **No KMP Material palette.** `primary #D32B4E`, the teal secondary and all the `*Container`
///   roles exist only in the Kotlin theme; they appear nowhere in the shipped web UI. Do not
///   "restore" them.
///
/// There is also no light mode — there is none on TV.
public enum ZebraColors {

    // MARK: - Warm gray scale
    //
    // Tailwind's stock `gray` was overridden with this custom warm scale, so these — not
    // Tailwind's defaults — are the app's real neutrals. This scale is the source of truth:
    // T1.4b changed no value here, it only pointed the semantic names at it.

    public static let gray50 = Color(hex: "#f7f7f7")
    public static let gray100 = Color(hex: "#ededed")
    public static let gray200 = Color(hex: "#dcdcdc")
    public static let gray300 = Color(hex: "#c4c4c4")
    public static let gray400 = Color(hex: "#a6a6a6")
    public static let gray500 = Color(hex: "#8a8a8a")
    public static let gray600 = Color(hex: "#6b6b6b")
    public static let gray700 = Color(hex: gray700Hex)
    public static let gray800 = Color(hex: "#343434")
    public static let gray900 = Color(hex: "#1f1f1f")

    /// `gray700`'s literal, kept as a string because it is needed twice: for the scale member
    /// itself and for `hoverScrim`, which must be built through `Color(hex:opacity:)`.
    /// `gray700.opacity(0.3)` is a *different* `Color` value under `==` (SwiftUI wraps it in an
    /// opacity modifier rather than folding it into the components), so it cannot be used here.
    private static let gray700Hex = "#4f4f4f"

    // MARK: - Semantic roles
    //
    // Naming these is precisely what the React app failed to do (e.g. 16 separate
    // `text-[#808080]` sites). Post-T1.4b every one of them resolves to a scale member —
    // only `background` and `surface` carry a literal.

    /// App shell background (`.bg-default`). Deliberately unmerged — see the table above.
    public static let background = Color(hex: "#121212")
    /// Card surface — **`#1E1E1E`, the shipped tvOS value** (T1.5f, ground rule 4: the KMP
    /// `ColorPalette.kt` `surface` the shipping app renders, not React's `#2A2A2C`).
    /// Deliberately unmerged; also the shimmer base (`shimmerMid`) — the coupling survives the
    /// value change on purpose.
    public static let surface = Color(hex: "#1E1E1E")
    /// Raised surface over `surface` — React's one-off `#333`.
    public static let surfaceRaised = gray800
    /// Default button fill. React's `#4d4d4d`; coincides with the KMP `buttonPrimary` value.
    public static let controlFill = gray700
    /// Disabled button fill. React's `#3A3A3C`.
    public static let controlFillDisabled = gray800
    /// Low-emphasis divider / hairline border — React's `#5a5a5a` and `#606060` one-offs.
    public static let borderSubtle = gray600

    public static let textPrimary = Color.white
    /// Secondary text — **`#E0E0E0`, the shipped tvOS value** (T1.5f, ground rule 4).
    ///
    /// The shipping app renders `ZebraIPTVTheme.Colors.textSecondary` = the KMP palette's
    /// `onSurfaceVariant` (`ColorPalette.kt:161`), which is `#E0E0E0` — far lighter than React's
    /// 16-site `text-[#808080]`. The web's `#808080` is now recorded as *web* debt in
    /// `REACT_DESIGN_DEBT.md` §1, not our value. Not a scale member: the nearest, `gray200`
    /// `#dcdcdc`, is a semantic step this token must not silently inherit.
    public static let textSecondary = Color(hex: "#E0E0E0")
    /// Most-used text color in the app (38 uses).
    public static let textTertiary = gray400
    /// Lowest-emphasis text — React's `#b0b0b0` one-off. Same value as `textTertiary`;
    /// kept as its own name because the two roles may diverge if Figma ever lands.
    public static let textQuaternary = gray400
    /// Text on a focused (white) control.
    public static let textOnInverted = Color.black
    /// Focused control background.
    public static let invertedFill = Color.white

    /// White @ 60 % — the shipped `ZebraIPTVTheme.Colors.white60` (T1.5f, ground rule 4).
    ///
    /// This is the colour the **feed row title** actually renders in
    /// (`FeedSectionRowView.swift:190`, `:780`), which the T1.5f research digest recorded as plain
    /// white by mistake — the pure white 31 bold it measured is the *genre tile's* overlay label
    /// (`:409-410`), a different site. Kept as its own semantic name rather than folded into
    /// `textSecondary`, because it is an alpha over whatever the row sits on, not an opaque grey.
    public static let textMuted = Color.white.opacity(0.6)

    /// Destructive fill base — `#FF453A`, the shipped `ZebraIPTVTheme.Colors.error90`'s hue
    /// (`ZebraIPTVExtensions.swift:164`). Apple's systemRed, not React's Tailwind `red-500`.
    ///
    /// The shipped destructive button paints `error90` (this @ 0.9) at a further 0.2 opacity — see
    /// `ButtonStyleVariant.appearance(focused:disabled:)`. Kept as the base so both alphas are
    /// visible at the call site rather than pre-multiplied here.
    public static let destructiveFill = Color(hex: "#FF453A")

    // MARK: Brought over from the app target's own palette
    //
    // These four had no name here because the React app has none for them — they belong to the shipped
    // tvOS components (`ZebraIPTVTheme.Colors`), which now reads this type rather than holding its own
    // literals. One palette, or the two drift; the four above it were already byte-identical in both,
    // which is how long that drift had gone unnoticed.

    /// The brand accent — `ColorPalette.defaultDark().primary`. **Not used by anything React ports**;
    /// it is the shipped app's own, and the reason this palette's doc says there is no accent colour is
    /// that React's has none.
    public static let brandAccent = Color(hex: "#D32B4E")

    /// A mid neutral the shipped components use for dividers and inactive plates.
    public static let neutralPlate = Color(hex: "#4d4d4d")

    /// The star tint on a rating. The amber beside it, `warning`, was **already here** with the same
    /// literal — which is the point of this exercise: two palettes agreeing by luck is not one palette.
    public static let ratingTint = Color(hex: "#E6AF39")

    /// Card hover scrim — `gray700` at 30%. Suppressed while the card is focused.
    public static let hoverScrim = Color(hex: gray700Hex, opacity: 0.3)

    // Skeleton shimmer.
    //
    // T1.5f (ground rule 4): the tvOS shimmer is the shipping `ShimmerEffect` — a white shine
    // (see `ShimmerStyle`) travelling over a `shimmerMid` @ 0.3 base — not React's dark
    // start/mid/end gradient. `shimmerMid == surface` remains the load-bearing coupling: it is
    // the base tile every skeleton sits on. `shimmerStart`/`shimmerEnd` are kept only as the
    // record of the web's gradient (noted in `REACT_DESIGN_DEBT.md`); no component reads them.
    public static let shimmerStart = gray900
    public static let shimmerMid = surface
    public static let shimmerEnd = gray900

    /// Modal backdrop / blur fallback — black at 80%.
    public static let overlayScrim = Color.black.opacity(0.8)

    // MARK: - Status colors
    //
    // Tailwind defaults, restricted to the shades the app actually references. Not merged into
    // the gray scale and not touched by T1.4b — these are semantically meaningful.

    /// Rating star, and the highlighted-genre badge — **`#E6AF39`** (S2, ground rule 4:
    /// `ZebraIPTVTheme.Colors.rate`, `ZebraIPTVExtensions.swift`). Deliberately not merged into the
    /// gray scale or aliased to `yellow500` `#eab308`: it is a warmer amber and it is the only
    /// non-neutral accent the feed has.
    public static let ratingStar = Color(hex: "#E6AF39")

    /// "Not available in your current playlist" and its kin — **`#FF9F0A`**
    /// (`ZebraIPTVTheme.Colors.warning`). Apple's systemOrange, not Tailwind's.
    public static let warning = Color(hex: "#FF9F0A")

    public static let red500 = Color(hex: "#ef4444")
    public static let red600 = Color(hex: "#dc2626")
    public static let red900 = Color(hex: "#7f1d1d")
    public static let green500 = Color(hex: "#22c55e")
    public static let green600 = Color(hex: "#16a34a")
    public static let yellow500 = Color(hex: "#eab308")
    public static let yellow600 = Color(hex: "#ca8a04")
    public static let blue500 = Color(hex: "#3b82f6")
    public static let blue600 = Color(hex: "#2563eb")
}
