import SwiftUI
import ZebraDesignSystem

/// The active genre, filled amber, at the head of the hero's genres line.
///
/// ## Where every value comes from
///
/// Behaviour is React's (`HeroCommonUi.tsx:112-126`, `:276-284`); the *look* is the shipped tvOS hero's
/// (`FocusedItemDetailsView.swift:174-181`), per ground rule 4. They agree on the shape — a filled
/// rectangle with dark text, first on the line — and differ only in the fill, where React uses Tailwind
/// `yellow-500` `#eab308` and tvOS uses the warmer `#E6AF39` the rest of the app already spends on the
/// rating star. `ZebraColors.ratingStar` is that colour, and its own doc already names this badge as its
/// second use, so no new token is introduced.
///
/// **Square corners are not an oversight.** Neither reference rounds it: React's class list is
/// `px-3 py-1 bg-yellow-500 text-gray-900 font-bold mx-0.5 text-2xl shrink-0` with no `rounded-*`, and
/// the shipped view applies a plain `.background(Color(…))`.
///
/// **It never truncates.** React marks it `shrink-0` and lets the plain genre list beside it `truncate`;
/// `fixedSize` is the same instruction. A long genre name therefore takes the room it needs and the
/// remaining genres give way — which is the right priority, since the badge is the one word the screen is
/// about.
struct HeroGenreBadge: View {
    let name: String

    var body: some View {
        Text(name)
            .zebraTextStyle(ZebraTypography.heroMeta)
            .foregroundStyle(ZebraColors.textOnInverted)
            .lineLimit(1)
            // Never shrink, never truncate — React's `shrink-0`.
            .fixedSize(horizontal: true, vertical: false)
            .padding(.vertical, Self.paddingVertical)
            .padding(.horizontal, Self.paddingHorizontal)
            .background(ZebraColors.ratingStar)
            // The text rolls in place when focus moves to another title tagged with the same genre under
            // a different spelling, instead of the badge being replaced.
            .contentTransition(.opacity)
    }

    /// `.padding(.vertical, 4)` / `.padding(.horizontal, 8)` — `FocusedItemDetailsView.swift:178-179`.
    /// React's `py-1 px-3` lands in the same place once its rem scale is applied.
    static let paddingVertical: CGFloat = 4
    static let paddingHorizontal: CGFloat = 8
}
