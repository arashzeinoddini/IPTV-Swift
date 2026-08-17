import SwiftUI
import ZebraCore
import ZebraDesignSystem
import ZebraHero

// MARK: - Which of a panel list's gradients are drawn

/// **A fade belongs on an edge where content is actually cut off, and nowhere else.**
///
/// The owner's rule, already stated twice in this codebase — `PosterRowFade` for the feed rows,
/// `ColumnFade` for the left column's tail — and stated a third time by React, which switches its list
/// mask between four states through `at-top` / `at-bottom` classes (`index.css:266-311`). The panels were
/// the one list still fading both ends unconditionally, so the first episode was permanently half
/// dissolved under a 200 pt gradient. The owner, beside the Figma board: *"first make that fade thinner,
/// pull it up."*
///
/// **Where focus is, is where the list is.** React derives its two flags from a live `scrollTop` and its
/// hook is explicit that focus position must not stand in for it — on the web a mouse wheel scrolls the
/// list with no focus event at all. tvOS has no wheel: `FadingScrollList` has no scroll gesture, so a
/// focus move is the only thing that ever scrolls it, and the focused row's index *is* the scroll
/// position. That is what lets these lists drop the fade at rest without observing a scroll, which is the
/// construction KI-40 forbids.
///
/// One inexactness, deliberately left: while focus is away from the panel there is no index to read, so a
/// list the user had scrolled reads as being at its start again. It is unfocused at that moment, and the
/// remembered row restores both the scroll and the flags the instant focus returns.
struct PanelListFade {
    let top: Bool
    let bottom: Bool

    init(focusedIndex: Int?, count: Int) {
        let index = focusedIndex ?? 0
        top = index > 0
        bottom = index < count - 1
    }
}

// MARK: - Episodes

struct DetailsEpisodesPanel: View {
    let season: ContentSeason?
    let seasonNumber: Int
    let isLoading: Bool
    /// The **title's** progress — one value for the whole series, naming the season and episode it
    /// belongs to. At most one row in this list draws a bar from it (`EpisodeWatchProgress`).
    let watchProgress: WatchProgress?
    let onSelect: (SeasonEpisode) -> Void
    @FocusState.Binding var focus: DetailsFocus?

    var body: some View {
        if isLoading {
            MediaRowShimmerList(count: DetailsPanelMetrics.versionPlaceholderCount)
        } else if let season, !season.episodes.isEmpty {
            let fade = PanelListFade(focusedIndex: focus?.rowIndex, count: season.episodes.count)
            FadingScrollList(
                itemCount: season.episodes.count,
                focusedIndex: focus?.rowIndex,
                spacing: DetailsPanelMetrics.listSpacing,
            focusOverflow: DetailsPanelMetrics.mediaFocusOverflow,
                drawsTopFade: fade.top,
                drawsBottomFade: fade.bottom
            ) { index in
                let episode = season.episodes[index]
                Button { onSelect(episode) } label: {
                    EpisodeRowLabel(
                        episode: episode,
                        isFocused: focus == .episode(index),
                        progress: EpisodeWatchProgress.fraction(for: episode, progress: watchProgress)
                    )
                }
                .buttonStyle(MediaRowButtonStyle())
                .focused($focus, equals: .episode(index))
            }
        } else {
            // ⚠️ **No error state, on purpose (KI-47).** A provider outage, three exhausted retries and
            // "this provider does not carry the series" all arrive here identically, and React shows the
            // same nothing. Note this copy is *almost* unreachable through the tab list, because a season
            // with no episodes is never emitted by the merge — it shows when a version switch empties the
            // list under a season that was already selected.
            PanelEmptyState(DetailsStrings.noEpisodesForSeason(seasonNumber))
        }
    }
}

/// The season/episode number over the still's bottom-right corner.
///
/// React, verbatim (`EpisodesList.tsx:137`):
/// `text-white bg-black/80 px-4 py-2 rounded-lg text-xl font-bold absolute bottom-4 right-2`.
///
/// Every value here is one of those classes: `bg-black/80` is the plate the owner asked for — *"there's a
/// season and episode number in the corner of each episode's picture, it's in React too, it should have a
/// black background"* — `rounded-lg` is `CornerRadius.medium` by this codebase's own mapping, `px-4`/`py-2`
/// are 16 and 8, `bottom-4`/`right-2` are 16 and 8, and `text-xl` is `ZebraTypography.controlLarge`. Only
/// the weight is added on top of the token, because that token is `semibold` and React says `font-bold`.
struct EpisodeBadge: View {
    let text: String

    var body: some View {
        Text(text)
            .zebraTextStyle(ZebraTypography.controlLarge)
            .fontWeight(.bold)
            .foregroundStyle(ZebraColors.textPrimary)
            .padding(.horizontal, Spacing.medium)
            .padding(.vertical, Spacing.xSmall)
            .background(
                RoundedRectangle(cornerRadius: CornerRadius.medium, style: .continuous)
                    .fill(Color.black.opacity(Self.plateOpacity))
            )
            .padding(.bottom, Spacing.medium)
            .padding(.trailing, Spacing.xSmall)
    }

    /// `bg-black/80`.
    static let plateOpacity: Double = 0.8
}

struct EpisodeRowLabel: View {
    let episode: SeasonEpisode
    let isFocused: Bool
    /// `0…1` if this is the episode the user is part-way through, `nil` otherwise.
    let progress: Double?

    var body: some View {
        HStack(alignment: .top, spacing: DetailsPanelMetrics.rowSpacing) {
            LazyImageView(url: FeedImageURL.make(from: episode.backdropPath)) { Color.clear }
                .mediaRowFocusStyle(isFocused: isFocused, progress: progress) {
                    // KI-45: `> 10`, so season 10 renders `S010:E01` here while the Play button says `S10`.
                    EpisodeBadge(
                        text: SeasonEpisodeLabel.episodeBadge(
                            season: episode.seasonNumber, episode: episode.episodeNumber
                        )
                    )
                }

            VStack(alignment: .leading, spacing: Spacing.xSmall) {
                Text(episode.title.nilIfBlank ?? DetailsStrings.episodeFallbackTitle(
                    season: episode.seasonNumber, episode: episode.episodeNumber
                ))
                .zebraTextStyle(ZebraTypography.rowTitle)
                .foregroundStyle(ZebraColors.textPrimary)
                .lineLimit(1)

                if let summary = (episode.brief?.nilIfBlank ?? episode.plot?.nilIfBlank) {
                    Text(summary)
                        .zebraTextStyle(ZebraTypography.field)
                        .foregroundStyle(ZebraColors.textSecondary)
                        .lineLimit(3)
                }

                HStack(spacing: Spacing.medium) {
                    if let airDate = episode.airDate?.nilIfBlank {
                        Text(airDate)
                            .zebraTextStyle(ZebraTypography.field)
                            .foregroundStyle(ZebraColors.textTertiary)
                    }
                    if let vote = episode.averageVote, vote > 0 {
                        HStack(spacing: Spacing.xxSmall) {
                            Image(systemName: "star.fill").foregroundStyle(ZebraColors.ratingStar)
                            Text(String(format: "%.1f", vote))
                                .foregroundStyle(ZebraColors.textTertiary)
                        }
                        .zebraTextStyle(ZebraTypography.field)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Cast & crew

struct DetailsCastCrewPanel: View {
    let castCrew: CastCrew?
    let isLoading: Bool
    let onSelect: (Int) -> Void
    @FocusState.Binding var focus: DetailsFocus?

    private var people: [PersonRow] {
        guard let castCrew else { return [] }
        return castCrew.cast.map {
            PersonRow(tmdbId: $0.tmdbId, name: $0.name, role: $0.character ?? "", image: $0.profilePath)
        } + castCrew.crew.map {
            PersonRow(tmdbId: $0.tmdbId, name: $0.name, role: $0.roleLabel, image: $0.profilePath)
        }
    }

    var body: some View {
        if isLoading {
            // **Its own skeleton, not the media rows'.** `MediaRowShimmerList` stands in for a 380 × 214
            // still; these rows are 176 pt discs, so it was drawing the wrong screen.
            CastRowShimmerList(count: DetailsPanelMetrics.castPlaceholderCount)
        } else if !people.isEmpty {
            let fade = PanelListFade(focusedIndex: focus?.rowIndex, count: people.count)
            FadingScrollList(
                itemCount: people.count,
                focusedIndex: focus?.rowIndex,
                spacing: DetailsPanelMetrics.castListSpacing,
            focusOverflow: DetailsPanelMetrics.castFocusOverflow,
                drawsTopFade: fade.top,
                drawsBottomFade: fade.bottom
            ) { index in
                let person = people[index]
                Button { onSelect(person.tmdbId) } label: {
                    PersonRowLabel(person: person, isFocused: focus == .person(index))
                }
                .buttonStyle(MediaRowButtonStyle())
                .focused($focus, equals: .person(index))
            }
        } else if castCrew == nil {
            // **KI-50.2.** React's condition includes `!castCrewData`, so a *successful* empty response
            // renders nothing at all and only a missing payload shows the copy. Reproduced: the copy is
            // in this branch, and the successful-but-empty case falls to the `else` below.
            PanelEmptyState(DetailsStrings.noCastCrew)
        } else {
            Color.clear
        }
    }

    struct PersonRow {
        let tmdbId: Int
        let name: String
        let role: String
        let image: String?
    }
}

/// The portrait, in all three of the states React draws it in.
///
/// The Swift row had one: a decoded image, and an empty hole either side of it. React's disc is
/// `bg-shimmer` from the moment it mounts (`CastCrew.tsx:206`) and swaps to a lettered plate when there
/// is no `profilePath` **or** the load failed (`:208`, and `useLazyImage`'s `hasError`) — so a cast list
/// for a title TMDB has no portraits for was rendering as a column of nothing.
///
/// The shipped tvOS screen filled the same gap with an SF `person.fill` glyph
/// (`CastCrewItemView.swift:167-177`). React's initial is what the owner asked for.
struct PersonAvatar: View {
    let imagePath: String?
    let name: String
    let isFocused: Bool

    var body: some View {
        LazyImageView(url: FeedImageURL.make(from: imagePath)) {
            ShimmerDisc()
        } fallback: {
            PersonInitialAvatar(name: name)
        }
        .avatarFocusStyle(isFocused: isFocused)
    }
}

/// `bg-white/20` with the name's first letter, uppercased, at `text-6xl font-bold`
/// (`CastCrew.tsx:211-216`).
///
/// A blank name yields no letter, which is React's behaviour too — `"".charAt(0)` is `""`, not a crash
/// and not a placeholder glyph.
struct PersonInitialAvatar: View {
    let name: String

    var body: some View {
        Circle()
            .fill(ZebraColors.textPrimary.opacity(DetailsPanelMetrics.avatarFallbackOpacity))
            .overlay {
                Text(name.first.map { String($0).uppercased() } ?? "")
                    .font(.system(size: DetailsPanelMetrics.avatarInitialSize, weight: .bold))
                    .foregroundStyle(ZebraColors.textPrimary)
            }
    }
}

/// `ShimmerBox`'s circular sibling. It cannot be `ShimmerBox(cornerRadius: side / 2)`, because that
/// takes its size from its own `frame` and these two callers are sized from the outside — by
/// `AvatarFocusStyle` in one and by the skeleton row in the other. Same construction as
/// `HeroBackdropView`'s loading case: the base tile, the travelling shine over it, clipped to shape.
struct ShimmerDisc: View {
    private let style = ShimmerStyle.standard(animated: true)

    var body: some View {
        Circle()
            .fill(style.baseColor)
            .overlay { ShimmerGradient(style: style) }
            .clipShape(Circle())
    }
}

/// The cast skeleton: a disc and two pills, at the row's real geometry.
///
/// React's own shimmer is 192 pt (`w-48`) against a 176 pt card and spaces itself `space-x-4` against
/// the card's `space-x-10` (`CastCrew.tsx:239-241`) — a drift of the exact kind
/// `DetailsPanelMetrics`'s header warns about, so this reads the card's numbers instead. The pill
/// widths are React's: `max-w-40` and `max-w-20`.
struct CastRowShimmerList: View {
    let count: Int

    var body: some View {
        FadingScrollList(
            itemCount: count,
            focusedIndex: nil,
            spacing: DetailsPanelMetrics.castListSpacing,
            focusOverflow: DetailsPanelMetrics.castFocusOverflow,
            drawsTopFade: false,
            drawsBottomFade: false
        ) { _ in
            HStack(spacing: DetailsPanelMetrics.rowSpacing) {
                ShimmerDisc()
                    .frame(width: DetailsPanelMetrics.avatarSize, height: DetailsPanelMetrics.avatarSize)
                    // The same reservation the real row makes, so nothing shifts when the data lands.
                    .frame(
                        width: DetailsPanelMetrics.avatarFocusedSize,
                        height: DetailsPanelMetrics.avatarFocusedSize
                    )

                VStack(alignment: .leading, spacing: Spacing.xSmall) {
                    ShimmerBox(
                        width: Self.namePlaceholderWidth,
                        height: ZebraTypography.rowTitle.size,
                        cornerRadius: CornerRadius.medium
                    )
                    ShimmerBox(
                        width: Self.rolePlaceholderWidth,
                        height: ZebraTypography.field.size,
                        cornerRadius: CornerRadius.medium
                    )
                }
                Spacer(minLength: 0)
            }
        }
    }

    /// `max-w-40` and `max-w-20`.
    static let namePlaceholderWidth: CGFloat = 160
    static let rolePlaceholderWidth: CGFloat = 80
}

struct PersonRowLabel: View {
    let person: DetailsCastCrewPanel.PersonRow
    let isFocused: Bool

    var body: some View {
        // `items-center` (`CastCrew.tsx:201`) — the portrait is centred against the two lines beside it,
        // which is `HStack`'s default and the one place these rows differ from the episode row's `.top`.
        HStack(spacing: DetailsPanelMetrics.rowSpacing) {
            PersonAvatar(imagePath: person.image, name: person.name, isFocused: isFocused)

            VStack(alignment: .leading, spacing: Spacing.xSmall) {
                Text(person.name)
                    .zebraTextStyle(ZebraTypography.rowTitle)
                    .foregroundStyle(ZebraColors.textPrimary)
                    .lineLimit(1)
                if !person.role.isEmpty {
                    Text(person.role)
                        .zebraTextStyle(ZebraTypography.field)
                        .foregroundStyle(ZebraColors.textSecondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - More like this

struct DetailsSimilarPanel: View {
    let similar: [SimilarContent]?
    let isLoading: Bool
    let onSelect: (SimilarContent) -> Void
    @FocusState.Binding var focus: DetailsFocus?

    var body: some View {
        if isLoading {
            MediaRowShimmerList(count: DetailsPanelMetrics.similarPlaceholderCount)
        } else if let similar, !similar.isEmpty {
            let fade = PanelListFade(focusedIndex: focus?.rowIndex, count: similar.count)
            FadingScrollList(
                itemCount: similar.count,
                focusedIndex: focus?.rowIndex,
                spacing: DetailsPanelMetrics.listSpacing,
            focusOverflow: DetailsPanelMetrics.mediaFocusOverflow,
                drawsTopFade: fade.top,
                drawsBottomFade: fade.bottom
            ) { index in
                let item = similar[index]
                Button { onSelect(item) } label: {
                    SimilarRowLabel(item: item, isFocused: focus == .similar(index))
                }
                .buttonStyle(MediaRowButtonStyle())
                .focused($focus, equals: .similar(index))
            }
        } else {
            PanelEmptyState(DetailsStrings.noSimilar)
        }
    }
}

struct SimilarRowLabel: View {
    let item: SimilarContent
    let isFocused: Bool

    var body: some View {
        HStack(alignment: .top, spacing: DetailsPanelMetrics.rowSpacing) {
            LazyImageView(url: FeedImageURL.make(from: item.backdropPath ?? item.posterPath)) {
                Color.clear
            }
            .mediaRowFocusStyle(isFocused: isFocused)

            VStack(alignment: .leading, spacing: Spacing.xSmall) {
                Text(item.title)
                    .zebraTextStyle(ZebraTypography.rowTitle)
                    .foregroundStyle(ZebraColors.textPrimary)
                    .lineLimit(2)
                if let brief = item.brief?.nilIfBlank {
                    Text(brief)
                        .zebraTextStyle(ZebraTypography.field)
                        .foregroundStyle(ZebraColors.textSecondary)
                        .lineLimit(3)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Trailers

struct DetailsTrailersPanel: View {
    let urls: [String]
    let visibleURLs: [String]
    let metadata: [String: YouTubeMetadata]
    let onSelect: (String) -> Void
    let onRowAppear: (Int) -> Void
    @FocusState.Binding var focus: DetailsFocus?

    var body: some View {
        if urls.isEmpty {
            PanelEmptyState(DetailsStrings.noTrailers)
        } else {
            let fade = PanelListFade(focusedIndex: focus?.rowIndex, count: visibleURLs.count)
            FadingScrollList(
                itemCount: visibleURLs.count,
                focusedIndex: focus?.rowIndex,
                spacing: DetailsPanelMetrics.listSpacing,
            focusOverflow: DetailsPanelMetrics.mediaFocusOverflow,
                drawsTopFade: fade.top,
                drawsBottomFade: fade.bottom
            ) { index in
                let url = visibleURLs[index]
                Button { onSelect(url) } label: {
                    TrailerRowLabel(
                        url: url,
                        metadata: metadata[url],
                        isFocused: focus == .trailer(index)
                    )
                }
                .buttonStyle(MediaRowButtonStyle())
                .focused($focus, equals: .trailer(index))
                // React's `IntersectionObserver` in the form tvOS already gives us: the row telling
                // the model it exists. Three at a time, +3 as the list nears its end.
                .onAppear { onRowAppear(index) }
            }
        }
    }
}

struct TrailerRowLabel: View {
    let url: String
    let metadata: YouTubeMetadata?
    let isFocused: Bool

    /// The poster needs no request: it is derived from the video id. oEmbed only supplies the *text*, so
    /// the row is never a grey rectangle waiting on a third party.
    private var thumbnail: URL? {
        FeedImageURL.make(from: metadata?.thumbnailUrl ?? YouTubeVideoID.thumbnailURL(for: url))
    }

    var body: some View {
        HStack(alignment: .top, spacing: DetailsPanelMetrics.rowSpacing) {
            LazyImageView(url: thumbnail) { Color.clear }
                .mediaRowFocusStyle(isFocused: isFocused)
                .overlay {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: Self.playGlyphSize))
                        .foregroundStyle(ZebraColors.textPrimary.opacity(0.85))
                }

            VStack(alignment: .leading, spacing: Spacing.xSmall) {
                if let metadata {
                    Text(metadata.title ?? DetailsStrings.trailers)
                        .zebraTextStyle(ZebraTypography.rowTitle)
                        .foregroundStyle(ZebraColors.textPrimary)
                        .lineLimit(2)
                    if let author = metadata.authorName?.nilIfBlank {
                        Text(author)
                            .zebraTextStyle(ZebraTypography.field)
                            .foregroundStyle(ZebraColors.textSecondary)
                            .lineLimit(1)
                    }
                } else {
                    // Per-row shimmer while its oEmbed lands, at the heights of the two lines it stands
                    // in for — not a block of its own.
                    ShimmerBox(
                        width: Self.titlePlaceholderWidth,
                        height: ZebraTypography.rowTitle.size,
                        cornerRadius: CornerRadius.medium
                    )
                    ShimmerBox(
                        width: Self.authorPlaceholderWidth,
                        height: ZebraTypography.field.size,
                        cornerRadius: CornerRadius.medium
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    static let playGlyphSize: CGFloat = 64
    static let titlePlaceholderWidth: CGFloat = 420
    static let authorPlaceholderWidth: CGFloat = 220
}

// MARK: - Shared pieces

/// The per-panel skeleton: the media row's real geometry, animated.
struct MediaRowShimmerList: View {
    let count: Int

    var body: some View {
        // A skeleton is never scrolled, so neither end has cut anything off yet, and nothing in it can
        // hold focus for the centring to follow.
        FadingScrollList(
            itemCount: count,
            focusedIndex: nil,
            spacing: DetailsPanelMetrics.listSpacing,
            focusOverflow: DetailsPanelMetrics.mediaFocusOverflow,
            drawsTopFade: false,
            drawsBottomFade: false
        ) { _ in
                HStack(alignment: .top, spacing: DetailsPanelMetrics.rowSpacing) {
                    ShimmerBox(
                        width: DetailsPanelMetrics.stillWidth,
                        height: DetailsPanelMetrics.stillHeight,
                        cornerRadius: DetailsPanelMetrics.stillCornerRadius
                    )
                    VStack(alignment: .leading, spacing: Spacing.xSmall) {
                        ShimmerBox(width: 420, height: ZebraTypography.rowTitle.size, cornerRadius: CornerRadius.medium)
                        ShimmerBox(width: 520, height: ZebraTypography.field.size, cornerRadius: CornerRadius.medium)
                        ShimmerBox(width: 300, height: ZebraTypography.field.size, cornerRadius: CornerRadius.medium)
                    }
                    Spacer(minLength: 0)
                }
            }
    }
}

struct PanelEmptyState: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        VStack {
            Spacer()
            Text(text)
                .zebraTextStyle(ZebraTypography.rowTitle)
                .foregroundStyle(ZebraColors.textSecondary)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}
