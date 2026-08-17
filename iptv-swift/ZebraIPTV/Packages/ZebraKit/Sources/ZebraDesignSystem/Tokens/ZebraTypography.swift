import SwiftUI

/// A font paired with the line height the web design was authored against.
///
/// CSS expresses a `line-height`; SwiftUI only offers `.lineSpacing`, which is the *extra* leading
/// between lines. `lineSpacing` does that conversion once, here, so no component ever does the
/// arithmetic by hand.
public struct ZebraTextStyle: Sendable, Equatable {
    public let font: Font
    /// CSS `line-height`, in points.
    public let lineHeight: CGFloat
    /// CSS `font-size`, in points.
    public let size: CGFloat

    /// What SwiftUI's `.lineSpacing(_:)` wants: line height minus font size, never negative.
    public var lineSpacing: CGFloat { max(0, lineHeight - size) }

    public init(font: Font, lineHeight: CGFloat, size: CGFloat) {
        self.font = font
        self.lineHeight = lineHeight
        self.size = size
    }
}

/// The app's text ramp.
///
/// **System font (SF), not Inter** — owner ruling: the web bundled Inter only because a browser has
/// no access to Apple's system font. Sizes and line heights are Tailwind's defaults at
/// `1rem = 16px`, restricted to the steps the app actually uses.
///
/// 1 token unit = 1 point = 1 CSS px: the React app is authored 1:1 at 1920×1080 with no TV scaling
/// layer, and tvOS is 1920×1080 points. Nothing here is "adapted".
///
/// Deliberately **not** ported: the KMP typography ramp (it tops out at 16 pt, whereas the web's
/// dominant body size is 24 px) and its runtime `fontScale` accessibility multiplier.
public enum ZebraTypography {

    /// The weights the app uses. Exposed so components never spell out raw `Font.Weight`.
    public enum Weight {
        /// CSS 300. **Glyphs only, not text** — added for the card menu's trailing icons, which the
        /// Figma board draws as thin outlined marks (ⓘ, ⊖, ☆) rather than the filled or semibold ones
        /// SF Symbols defaults to at a heavier weight. No type style uses it.
        public static let light: Font.Weight = .light
        /// CSS 500.
        public static let medium: Font.Weight = .medium
        /// CSS 600.
        public static let semibold: Font.Weight = .semibold
        /// CSS 700.
        public static let bold: Font.Weight = .bold
        /// CSS 800.
        public static let extrabold: Font.Weight = .heavy
    }

    /// Tailwind's body line-height ratio (`leading-normal`), for styles not listed below.
    public static let bodyLineHeightRatio: CGFloat = 1.5

    /// `text-xs`.
    public static let caption = style(size: 12, lineHeight: 16, weight: Weight.semibold)
    /// `text-sm`.
    public static let footnote = style(size: 14, lineHeight: 20, weight: Weight.medium)
    /// `text-base` — rare on TV.
    public static let body = style(size: 16, lineHeight: 24, weight: .regular)
    /// `text-lg`. **No longer the button ramp** — see `buttonLabel`. Retained at 18 because
    /// `FeatureAuth`, the toast and the gallery read it (T1.5f §3 explicitly keeps the 18/20 tier
    /// "if other components use them"; they do).
    public static let control = style(size: 18, lineHeight: 28, weight: Weight.semibold)
    /// `text-xl`. Same story as `control` — kept for its existing readers, not for buttons.
    public static let controlLarge = style(size: 20, lineHeight: 28, weight: Weight.semibold)

    /// **Button text — 28 semibold** (T1.5f §4.1, ground rule 4).
    ///
    /// The shipping app has exactly one button size and it is 28 pt
    /// (`CustomButton.swift:345-351`), semibold at rest and **bold when focused** — the weight swap
    /// is `ButtonAppearance.fontWeight`'s job, not a second token. Every `ButtonSizeVariant` reads
    /// this; React's 18/20 two-tier ramp is now web-only debt.
    ///
    /// Line height is 34 (≈ 1.2 × size): the shipped button sets none, and button labels are
    /// single-line (`lineLimit(1)`), so the value only has to be non-clipping.
    public static let buttonLabel = style(size: 28, lineHeight: 34, weight: Weight.semibold)

    /// **Text-field text — 25 medium** (T1.5f §4.2, `CustomTextField.swift:135`).
    ///
    /// One size for every `TextFieldSizeVariant`, because the shipping app has one field.
    public static let field = style(size: 25, lineHeight: 30, weight: Weight.medium)

    /// `text-2xl` — the dominant body size in the app (65 uses).
    public static let bodyLarge = style(size: 24, lineHeight: 32, weight: Weight.semibold)

    /// **Feed row title — 31 bold** (T1.5f §3, `FeedSectionRowView.swift:189`), was React's
    /// `text-3xl` 30. The *colour* is not part of the token: `PosterRowMetrics.titleColor` applies
    /// it. Line height stays 36 — the shipped title is single-line, so it is only a non-clip floor.
    public static let rowTitle = style(size: 31, lineHeight: 36, weight: Weight.bold)
    /// The "IPTV zebra" wordmark beside the brand logo — 32 bold
    /// (`AnimatedModalView.swift:57-59`). T1.5f §4.3's modal header slot.
    public static let brandWordmark = style(size: 32, lineHeight: 38, weight: Weight.bold)

    /// **Hero meta / overview / genres / rating — 23 bold** (S2, ground rule 4).
    ///
    /// The one size the shipped hero panel uses for everything below the title:
    /// `FocusedItemDetailsView.swift:220-290` (meta rows), `:434-441` (overview),
    /// `CurrentlyPlayingFocusedItemView.swift:303-347` (meta + remaining time). Not a Tailwind step —
    /// React's hero uses `text-2xl` (24) — so it is its own token rather than an alias of `bodyLarge`.
    /// Line height 28 (≈1.2×) is a non-clip floor; the overview's own slot height governs its layout.
    public static let heroMeta = style(size: 23, lineHeight: 28, weight: Weight.bold)

    /// The `•` between hero meta cells — **13 bold** (`FocusedItemDetailsView.swift:227`).
    ///
    /// Deliberately much smaller than the text it separates: at 23 pt a bullet reads as a word.
    public static let heroSeparator = style(size: 13, lineHeight: 16, weight: Weight.bold)

    /// `text-4xl`.
    /// `text-3xl font-semibold` — the wordmark inside the settings pages' branded square
    /// (`AccountSettingLayout.tsx:21`).
    ///
    /// Distinct from `brandWordmark`, which is the **modal header's** 32 bold, and from `title`, which is
    /// what the square was borrowing: 36 bold, so it read visibly heavier than the design. The owner, on
    /// the profile page: *"the box isn't right."* React's `text-3xl` is 30, and semibold is not bold.
    public static let settingsBrandWordmark = style(size: 30, lineHeight: 36, weight: Weight.semibold)
    /// `!text-2xl`, no weight class — the caption under the branded square. `bodyLarge` is the same size
    /// at semibold, which is a heading; this is a sentence.
    public static let brandCaption = style(size: 24, lineHeight: 32, weight: .regular)
    public static let title = style(size: 36, lineHeight: 40, weight: Weight.bold)
    /// `text-5xl`.
    public static let titleLarge = style(size: 48, lineHeight: 48, weight: Weight.bold)
    /// `text-[2.375rem]` — genre / hero subtitle.
    public static let heroSubtitle = style(size: 38, lineHeight: 48, weight: Weight.bold)
    /// `text-[3.5rem]` + `leading-[4.125rem]`.
    public static let heroTitle = style(size: 56, lineHeight: 66, weight: Weight.extrabold)
    /// `text-[4.75rem]` + `leading-[6rem]`.
    public static let heroTitleLarge = style(size: 76, lineHeight: 96, weight: Weight.extrabold)

    private static func style(size: CGFloat, lineHeight: CGFloat, weight: Font.Weight) -> ZebraTextStyle {
        ZebraTextStyle(
            font: .system(size: size, weight: weight),
            lineHeight: lineHeight,
            size: size
        )
    }
}

public extension View {
    /// Applies a `ZebraTextStyle`'s font and its CSS-equivalent leading.
    ///
    /// This is the only view modifier the token layer ships; every other modifier belongs to the
    /// component layer.
    func zebraTextStyle(_ style: ZebraTextStyle) -> some View {
        self
            .font(style.font)
            .lineSpacing(style.lineSpacing)
    }
}
