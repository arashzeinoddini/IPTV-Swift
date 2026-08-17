import SwiftUI
import ZebraCore
import ZebraDesignSystem
import ZebraHero

/// `HeroMode` → `HeroBackdropSource`. Pure, so the invariant below is testable without a view.
///
/// The two cases are the two halves of `HeroMode`, which is what makes "a header card always has a
/// backdrop" true *by construction*: there is no third state in which the hero can be showing a card and
/// asking for artwork that does not exist.
///
/// **There is no longer a loading flag**, and that is the point: both halves of the hero now key off
/// the same fact — whether there is a subject — so they cannot disagree. The flag existed to let a
/// third state exist ("loaded, but nothing focused yet"), and that third state was the blank hero the
/// owner reported.
///
/// It stayed in `FeatureHome` when the hero itself moved to `ZebraHero` (S7): `HeroMode` is Home's own
/// state machine — a header card is not a thing Details can show — so this function is the Home-shaped
/// adapter onto a shared component, not part of the component.
func resolveHeroBackdropSource(_ mode: HeroMode) -> HeroBackdropSource {
    switch mode {
    case .headerCard:
        // A card always has its backdrop, even while the feed behind it is still loading: the card is
        // content, not a gap.
        return .defaultBackdrop
    case let .content(subject):
        // **No subject is no content, and it shimmers.** This used to fall through to `.cover(nil)`
        // unless `isAwaiting` was separately true, which drew an empty backdrop in the window between
        // "the rows are here" and "the first one has a subject" — a blank hero that reads as broken
        // rather than as loading.
        guard let subject else { return .loading }
        return .cover(FeedImageURL.make(from: HeroPresentation(subject: subject).coverPath))

    case let .genre(item):
        // `genreData.backdrop || genreData.poster` (`GenereHero.tsx:39`) — the same order as a film's
        // cover, and `FeedItem.coverPath` already spells it.
        return .cover(FeedImageURL.make(from: item.coverPath))
    }
}

/// The hero: the backdrop, and over it either the header card or the content column.
///
/// ## The identity rule (S2 §4.3.3)
///
/// `HeroTextColumn` is built **once** and only its `presentation` changes. That is why the `switch`
/// below returns the column in both the "has a subject" and the "no subject yet" branches — a
/// `HeroPresentation` for a placeholder subject is still a `HeroPresentation`, so SwiftUI sees the same
/// view in the same position and updates it in place. An `if let subject { HeroTextColumn(…) }` would
/// insert and remove the column instead, which is a re-render.
///
/// The only structural swap in this view is **card ↔ content**, and it happens exactly once per session
/// (the transition is one-way — `HomeViewModel.switchHeroToContentIfNeeded`).
struct HomeHeroView: View {
    let mode: HeroMode
    let onHeaderCardAction: (HomeHeaderCard) -> Void
    /// The bundled default backdrop, from the host's asset catalog. Used for — and only for — the
    /// header-card states.
    let defaultBackdrop: Image?
    /// The genre this screen is filtered to, or `nil`. The hero badges it on the focused title's genres
    /// line — see `HeroPresentation.genreLine`. It is screen state, not subject state, which is why it
    /// arrives here rather than inside `HeroSubject`.
    var activeGenreName: String?
    @FocusState.Binding var focus: HomeFocus?

    private let metrics = HeroMetrics.standard

    var body: some View {
        ZStack(alignment: .topLeading) {
            HeroBackdropView(
                source: resolveHeroBackdropSource(mode),
                defaultImage: defaultBackdrop
            )

            content
                .padding(.leading, ZebraLayout.heroPanelLeadingInset)
                .padding(.top, ZebraLayout.heroPanelTopInset)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch mode {
        case let .headerCard(card):
            HomeHeaderCardView(card: card, onAction: onHeaderCardAction, focus: $focus)

        case let .genre(item):
            // A different component, not `HeroTextColumn` with blank rows — see `GenreHeroColumn` for
            // why. This is the one structural swap the hero has besides card ↔ content, and it happens
            // only when focus crosses between a genre tile and a film.
            GenreHeroColumn(item: item)

        case let .content(subject):
            if let subject {
                // One view, one `presentation` property. No `.id`, no `if` around the column itself.
                HeroTextColumn(
                    presentation: HeroPresentation(subject: subject, activeGenreName: activeGenreName)
                )
            } else {
                // **No subject is a shimmer, and there is no third state.**
                //
                // There used to be one: `isLoading ? shimmer : HeroColumnPlaceholder()`, an empty
                // column of the right height for "loaded, but focus has not reached a card yet". The
                // owner watched what that produces on Home — *"the shimmers go, the items load, the
                // hero has not reached its data yet but has no shimmer either, and a second or two
                // later it gets data"*. The empty column **is** that gap.
                //
                // React has no such branch. `ActiveHero.tsx:98` is one line — `isLoading ||
                // !contentData` → shimmer — and `contentData` is null for the whole window, including
                // the 500 ms its own debounce spends before the request is even made (`:41-50`).
                // Nothing to display means shimmer, whatever the flags say.
                //
                // **And a four-clause rule used to decide it.** `HeroLoadingState.isAwaitingFirstSubject`
                // weighed a subject against `isLoadingCollections`, an `isLoadingFirstHeroDetails` flag,
                // and "rows exist but none has an item and one is still working" — each clause added for a
                // state the owner had reported, and each with its own tests. Every one of those states has
                // no subject, so this line subsumes all four, and it also covers the case they argued over:
                // a feed that came back **empty** has nothing coming, and the old rule sent that to the
                // empty column, which is the gap the owner reported. The rule, its flag and its tests were
                // left behind when this landed — dead code a test suite was still certifying — and are
                // gone now. This comment is the record.
                HeroTextColumnShimmer()
            }
        }
    }

}

/// An empty column at the column's exact height.
///
