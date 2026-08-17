import SwiftUI
import ZebraDesignSystem

/// The loading state, at the real screen's geometry.
///
/// React's is `PersonHeroShimmer` — three stacked bars over the text column and one block where the
/// artwork goes (`PersonHero.tsx:157-181`) — and the screen shows it while the detail call is in
/// flight (`Person.screen.tsx:57-59`). The widths there are fractions of the column (`w-4/5`, `w-3/5`,
/// `w-2/5`); here they are the fractions applied to the same column, so the two read the same.
///
/// The overview and the credit rows get placeholders too, which React does not draw. It has no need
/// to: on the web the page is already scrolled to the top with the hero filling the fold. On a TV the
/// whole screen is the fold, and a hero floating over emptiness reads as a broken page.
struct PersonSkeleton: View {
    @FocusState.Binding var focus: PersonFocus?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            hero
            overview
            rows
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // **The one focusable thing on a loading screen**, and it answers to nothing. Focus-playbook
        // rule 4 forbids a focusable shimmer the user can walk *into* and get stuck on; this is the
        // opposite case — it exists so focus has somewhere to be for the second or two before the card
        // does, and it is replaced the moment the card arrives. See `PersonFocus.skeleton`.
        .overlay(alignment: .topLeading) {
            Color.clear
                .frame(width: Self.anchorSide, height: Self.anchorSide)
                .focusable()
                .focused($focus, equals: .skeleton)
        }
    }

    /// Big enough for the engine to treat as a target, small enough to be nowhere.
    private static let anchorSide: CGFloat = 20

    /// The hero's text column: the stage less the artwork half and the column's own padding. A
    /// constant because the skeleton must not measure — see `bar(width:height:)`.
    private static let textColumnWidth: CGFloat =
        PersonMetrics.heroArtworkWidth - PersonMetrics.heroHorizontalPadding * 2

    private var hero: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: PersonMetrics.heroLineSpacing) {
                // React's `w-4/5`, `w-3/5`, `w-2/5` of the text column (`PersonHero.tsx:165-171`),
                // resolved once against the column's known width rather than measured every layout.
                bar(width: Self.textColumnWidth * 0.8, height: ZebraTypography.title.size)
                bar(width: Self.textColumnWidth * 0.6, height: ZebraTypography.bodyLarge.size)
                bar(width: Self.textColumnWidth * 0.4, height: ZebraTypography.bodyLarge.size)
            }
            .padding(.top, PersonMetrics.heroTopPadding)
            .padding(.horizontal, PersonMetrics.heroHorizontalPadding)
            .frame(maxWidth: .infinity, alignment: .leading)

            ShimmerBox(
                width: PersonMetrics.heroArtworkWidth,
                height: PersonMetrics.heroHeight,
                cornerRadius: PersonMetrics.portraitCornerRadius
            )
        }
        .frame(height: PersonMetrics.heroHeight)
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: PersonMetrics.overviewHeadingSpacing) {
            ShimmerBox(
                width: Self.headingWidth,
                height: ZebraTypography.title.size,
                cornerRadius: CornerRadius.medium
            )

            HStack(alignment: .top, spacing: PersonMetrics.overviewColumnSpacing) {
                ShimmerBox(
                    width: PersonMetrics.portraitWidth,
                    height: PersonMetrics.portraitHeight,
                    cornerRadius: PersonMetrics.portraitCornerRadius
                )
                ShimmerBox(
                    height: PersonMetrics.biographyMaxHeight,
                    cornerRadius: PersonMetrics.biographyCornerRadius
                )
            }
        }
        .padding(.horizontal, PersonMetrics.overviewHorizontalPadding)
        .padding(.top, PersonMetrics.overviewTopPadding)
    }

    private var rows: some View {
        // One lane. A second would be below the fold on entry and only costs frames to animate.
        PosterRow(
            title: nil,
            items: (0..<PersonMetrics.rowPlaceholderCount).map(Slot.init(id:)),
            showsTitlePlaceholder: true,
            focusStop: PosterRowFocusStop(shape: .portrait)
        ) { _ in
            ShimmerBox(width: ZebraLayout.posterCardWidth, height: ZebraLayout.posterCardHeight)
        }
        .padding(.top, PersonMetrics.collectionsTopPadding)
    }

    /// **A fixed width, and deliberately not a fraction of a `GeometryReader`.**
    ///
    /// It was `geometry.size.width * fraction`, and a `GeometryReader` reports **zero** on its first
    /// layout pass — so every bar was built 0 pt wide and then jumped to its real width once the
    /// geometry settled, twice where it settled in two steps. That is what the owner saw: bars sliding
    /// out and restarting before the content arrived.
    ///
    /// A skeleton must not move. Its whole job is to hold still in the shape of what is coming, and the
    /// only thing on it that should animate is the shine — which `ShimmerBox` does on its own.
    private func bar(width: CGFloat, height: CGFloat) -> some View {
        ShimmerBox(width: width, height: height, cornerRadius: CornerRadius.medium)
    }

    private struct Slot: Identifiable {
        let id: Int
    }

    /// Wide enough for "Overview".
    private static let headingWidth: CGFloat = 220
}
