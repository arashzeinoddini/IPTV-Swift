import SwiftUI
import ZebraCore
import ZebraDesignSystem

/// The hero for a focused **genre** tile: a name and a description, and nothing else.
///
/// `GenereHero.tsx` in full is a title, an optional description and the backdrop — no meta row, no
/// genres line, no rating, no progress bar and no buttons. That is not an omission to be filled in
/// later: a genre has no `/minify` endpoint and none of those values exist for it. `MainHero` picks
/// this component over `ActiveHero` by branching on `type === 'genre'` (`hero/index.tsx:35-39`), and
/// `HomeHeroView` branches the same way.
///
/// ## Why it is not `HeroTextColumn` with empty fields
///
/// `HeroTextColumn` keeps one view alive and swaps only its `presentation`, so the content hero can
/// cross-fade between films without re-rendering (S2 §4.3.3). Feeding it a subject whose meta row,
/// genres line and progress are all absent would make those rows collapse and re-expand every time
/// focus crossed between a genre tile and a film — the layout change that rule exists to prevent.
/// Two components, swapped once at the boundary, is the cheaper motion.
public struct GenreHeroColumn: View {
    private let name: String
    private let description: String?

    private let metrics = HeroMetrics.standard

    public init(name: String, description: String?) {
        self.name = name
        self.description = description?.isEmpty == true ? nil : description
    }

    /// Convenience for the feed item a focused tile carries.
    public init(item: FeedItem) {
        self.init(name: item.name ?? "", description: item.description)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: HeroMetrics.genreColumnSpacing) {
            Text(name)
                .zebraTextStyle(ZebraTypography.heroTitle)
                .foregroundStyle(ZebraColors.textPrimary)
                .lineLimit(HeroPresentation.titleLineLimit)
                .truncationMode(.tail)
                .contentTransition(.opacity)

            if let description {
                Text(description)
                    .zebraTextStyle(ZebraTypography.heroMeta)
                    .foregroundStyle(ZebraColors.textPrimary)
                    // `line-clamp-5` (`GenereHero.tsx:32`) — five, not the content hero's three. A
                    // genre description is the only text on this hero, so it gets the room.
                    .lineLimit(GenreHeroColumn.descriptionLineLimit)
                    .truncationMode(.tail)
                    .contentTransition(.opacity)
            }
        }
        .frame(maxWidth: metrics.maxWidth, alignment: .leading)
        // One driver for the whole column, exactly as `HeroTextColumn` does it — moving this onto the
        // individual fields is what makes a hero flicker.
        .animation(metrics.valueTransition, value: name)
    }

    /// `line-clamp-5`.
    public static let descriptionLineLimit = 5
}
