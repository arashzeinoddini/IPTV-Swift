import SwiftUI
import ZebraCore
import ZebraDesignSystem
import ZebraHero

/// One credit list as a poster lane.
///
/// `PosterRow` is the package's feed lane and it owns its own horizontal offset — the screen reports
/// where focus is and the lane slides itself. So this view holds no `@FocusState` of its own
/// (focus-playbook rule 1); it takes the screen's binding and tags each card.
struct PersonCollectionRow: View {
    let row: PersonViewModel.Collection
    let rowIndex: Int
    @FocusState.Binding var focus: PersonFocus?
    let onSelect: (FeedItem) -> Void
    let onNearEnd: () async -> Void

    var body: some View {
        if row.items.isEmpty, row.isLoading {
            // The real title is kept: it came from `collectionKeys`, so there is nothing to guess.
            PosterRow(
                title: row.title,
                items: placeholderSlots,
                focusStop: PosterRowFocusStop(shape: .portrait)
            ) { _ in
                ShimmerBox(
                    width: ZebraLayout.posterCardWidth,
                    height: ZebraLayout.posterCardHeight
                )
            }
        } else if !row.items.isEmpty {
            PosterRow(
                title: row.title,
                items: row.items,
                focusedItemID: focusedItemID,
                focusStop: PosterRowFocusStop(shape: .portrait)
            ) { item in
                card(item)
            }
        }
        // An empty, finished row draws nothing — and cannot be reached anyway, because
        // `visibleCollections` has already dropped it so vertical focus never lands on a 0-height row.
    }

    private var focusedItemID: FeedItem.ID? {
        guard case let .card(row: focusedRow, item: itemIndex) = focus,
              focusedRow == rowIndex,
              itemIndex < row.items.count else { return nil }
        return row.items[itemIndex].id
    }

    @ViewBuilder
    private func card(_ item: FeedItem) -> some View {
        let itemIndex = row.items.firstIndex(where: { $0.id == item.id }) ?? 0

        Button { onSelect(item) } label: {
            LazyImageView(url: FeedImageURL.make(from: item.poster ?? item.backdrop)) {
                ShimmerBox(
                    width: ZebraLayout.posterCardWidth,
                    height: ZebraLayout.posterCardHeight
                )
            }
        }
        .buttonStyle(PersonCardButtonStyle())
        .focused($focus, equals: .card(row: rowIndex, item: itemIndex))
        // React's infinite query pulls the next page as the last cards render; the lane's equivalent is
        // the card itself saying it exists. Guarded in the view model, which is where "already loading"
        // and "nothing left" live.
        .task(id: itemIndex) {
            guard itemIndex >= row.items.count - PersonMetrics.prefetchLeadIn else { return }
            await onNearEnd()
        }
    }

    private var placeholderSlots: [PlaceholderSlot] {
        (0..<PersonMetrics.rowPlaceholderCount).map(PlaceholderSlot.init(id:))
    }

    struct PlaceholderSlot: Identifiable {
        let id: Int
    }
}

/// The poster card's own focus treatment, and nothing from the system.
///
/// `.plain` is not the absence of a style on tvOS — it draws a white plate behind the label, which is
/// the wash `FeatureDetails` and `FeatureHome` both had to remove. The card grows into a reserved
/// footprint and wears a halo; it is never filled.
struct PersonCardButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        let size = PosterShape.portrait.metrics.size(focused: isFocused)
        return configuration.label
            .frame(width: size.width, height: size.height)
            .clipShape(
                RoundedRectangle(
                    cornerRadius: PosterShape.portrait.metrics.cornerRadius, style: .continuous
                )
            )
            .overlay {
                FocusGlow(
                    isFocused: isFocused,
                    appearance: PosterShape.portrait.metrics.glowAppearance
                )
            }
            .animation(PosterShape.portrait.metrics.animation, value: isFocused)
            // The reservation: growth happens inside a slot the size of a focused card, so neighbours
            // never shuffle.
            .frame(
                width: PosterShape.portrait.metrics.focusedSize.width,
                height: PosterShape.portrait.metrics.focusedSize.height
            )
    }
}
