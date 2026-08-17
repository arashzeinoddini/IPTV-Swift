import SwiftUI
import ZebraCore
import ZebraDesignSystem

// MARK: - The shared frame

/// The container both the real column and its shimmer are built in.
///
/// It exists so the two cannot disagree about the outer geometry (S2 §4.6). Nothing here is
/// conditional: same `VStack`, same spacing, same width, same fixed height, same trailing `Spacer`.
private struct HeroColumnFrame<Content: View>: View {
    let metrics: HeroMetrics
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.blockSpacing) {
            content
            // Absorbs the slack. The column's height is fixed, so this is what keeps every slot pinned
            // to the top instead of distributing the leftover space between them.
            Spacer(minLength: 0)
        }
        .frame(maxWidth: metrics.maxWidth, alignment: .leading)
        // **`minHeight`, not `height`** (S7, 2026-08-06). At Home's metrics the two are identical: the
        // slots plus their gaps come to 260 against a 360 reservation, and even a two-line title only
        // reaches 356 — so the reservation that stops a focus move reflowing the rows beneath is
        // unchanged. What it buys is Details, whose column *hugs* its content and therefore has no
        // slack for a title that wraps; a fixed height would have overlapped it onto the version line.
        .frame(minHeight: metrics.columnHeight, alignment: .topLeading)
    }
}

// MARK: - The real column

/// The hero's text column.
///
/// ## The value-in-place animation (S2 §4.3.3) — read this before changing anything here
///
/// The owner's words: *"the value changes but it stays there, as if it isn't re-rendered."* Four
/// properties produce that, and each one is load-bearing:
///
/// 1. **Stable view identity.** There is no `.id(…)` anywhere in this file, no `if let subject`, and no
///    `.transition(…)`. `HomeHeroView` builds this view once and only its `presentation` property
///    changes. If you add `.id(item.id)` to the hero you have re-introduced exactly the bug being fixed:
///    a new id makes SwiftUI destroy and recreate the subtree, and destruction/recreation is what
///    "re-rendered" looks like.
/// 2. **One animation driver.** `.animation(metrics.valueTransition, value: presentation)` on the
///    frame, keyed on the whole `Equatable` `HeroPresentation`. It fires exactly when something visible
///    changes (a test pins that equality) and it animates every descendant together, so the fields do
///    not stagger. The shipped app does the same thing keyed on one derived string
///    (`FocusedItemDetailsView.swift:41` uses the resolved summary); keying on the presentation is the
///    same technique with nothing left out.
/// 3. **`contentTransition`, not view replacement.** A `Text` whose string changes normally snaps.
///    `.contentTransition(.numericText())` rolls the digits of the numeric cells (rating, year, runtime,
///    season/episode counts) and `.contentTransition(.opacity)` cross-fades the prose in place. Both
///    keep the same `Text` view; neither inserts or removes one.
/// 4. **Fixed slots and opacity instead of `if`.** Every field lives in a slot whose height comes from
///    `HeroMetrics`, and a field with nothing to show renders an empty string at `opacity(0)` rather
///    than disappearing from the stack. So a movie with no rating and a series with one put their
///    overview at the same y, and the progress block fades in without moving its neighbours.
///
/// The meta row's `ForEach` is keyed by **index**, deliberately (see `metaRow`).
public struct HeroTextColumn: View {
    public let presentation: HeroPresentation

    /// Almost always `.standard`. Details passes `.standard.hugging(maxWidth:)` because its column is
    /// the *top* of a stack that continues below it — the version line, the Play capsule, the action
    /// rows — so the 360 pt reservation that keeps Home's feed rows from reflowing would be 100 pt of
    /// dead air there instead. Everything else about the two is the same value, which is the point:
    /// the slot heights, the shimmer's bars and the animation curve cannot drift between the screens.
    private let metrics: HeroMetrics

    public init(presentation: HeroPresentation, metrics: HeroMetrics = .standard) {
        self.presentation = presentation
        self.metrics = metrics
    }

    public var body: some View {
        HeroColumnFrame(metrics: metrics) {
            title
            metaRow
            genresAndRating
            overview
        }
        // (2) The one driver. Do not move this onto individual fields.
        .animation(metrics.valueTransition, value: presentation)
    }

    // MARK: Title

    /// **A title that would wrap shrinks instead**, and only then wraps.
    ///
    /// `HeroPresentation.titleStyle(for:)` picks 76 pt or 56 pt by character count — React's rule
    /// (`HeroCommonUi.tsx:152-161`, `title.length > 25`), ported faithfully. Faithful is not the same as
    /// right: a count is a proxy for width, and the two disagree wherever the glyphs do. *Wicked Little
    /// Letters* is 22 characters and wraps at 76 pt; *The Assassination of Jesse James* is 33 and gets
    /// the small size it needs. The owner, looking at the first kind: *"if it is going to break onto the
    /// next line it should get smaller so it does not break — and if a line has broken, it should have
    /// shrunk."*
    ///
    /// `ViewThatFits` asks the question the count was approximating. It measures each candidate and takes
    /// the first that fits, so the ladder reads exactly as the rule does:
    ///
    /// 1. the presentation's own size, on **one** line;
    /// 2. the compact size, on one line;
    /// 3. the compact size on two, clamped and truncated — the last resort, and the only branch that
    ///    still wraps.
    ///
    /// The two sizes are unchanged and still live in `HeroPresentation`: this changes *when* the small
    /// one is used, never what it is. When the count rule already chose 56 pt, rungs 1 and 2 are the same
    /// view and the ladder costs nothing.
    private var title: some View {
        ViewThatFits(in: .horizontal) {
            titleText(presentation.titleStyle, lines: 1)
            titleText(ZebraTypography.heroTitle, lines: 1)
            titleText(ZebraTypography.heroTitle, lines: HeroPresentation.titleLineLimit)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(minHeight: metrics.titleSlotHeight, alignment: .topLeading)
    }

    private func titleText(_ style: ZebraTextStyle, lines: Int) -> some View {
        Text(presentation.title)
            .zebraTextStyle(style)
            .foregroundStyle(ZebraColors.textPrimary)
            .lineLimit(lines)
            .truncationMode(.tail)
            // Cross-fade rather than snap when the subject — or the type size — changes.
            .contentTransition(.opacity)
    }

    // MARK: Meta row

    /// Year · Movie/TV Series · runtime or seasons/episodes · language.
    ///
    /// ⚠️ **`id: \.offset` is the point, not a shortcut.** Positional identity means "the second cell"
    /// stays the same `Text` view across subject changes, which is the only way
    /// `.contentTransition` can animate its content. Keying by the cell's *text* would make every
    /// change an insert plus a remove — a re-render, with a visible flicker. This is not the
    /// `.id(item.id)` mistake §4.3.3 warns about: that one keys a view by its **content**, this one
    /// keys it by its **position**.
    private var metaRow: some View {
        HStack(spacing: metrics.metaSpacing) {
            ForEach(Array(presentation.metaSegments.enumerated()), id: \.offset) { index, segment in
                if index > 0 {
                    separator
                }
                Text(segment.text)
                    .zebraTextStyle(ZebraTypography.heroMeta)
                    .foregroundStyle(ZebraColors.textPrimary)
                    .lineLimit(1)
                    .contentTransition(segment.isNumeric ? .numericText() : .opacity)
            }

            progressInline

            Spacer(minLength: 0)
        }
        .frame(height: metrics.metaSlotHeight, alignment: .leading)
    }

    private var separator: some View {
        Text(Self.separatorGlyph)
            .zebraTextStyle(ZebraTypography.heroSeparator)
            .foregroundStyle(ZebraColors.textTertiary)
    }

    // MARK: Genres + rating, or the unavailable notice

    /// One slot, two contents. An unplayable item replaces the genres/rating row rather than adding a
    /// line, so the notice costs no vertical space and cross-fades in place.
    ///
    /// Research digest §A: with an expired playlist the shipped hero shows
    /// *"Not available in your current playlist"*. The card-level treatment (blur + lock + ribbon) is
    /// **not** ported in S2 — `PosterCard` has no such affordance yet — so this line is the only signal,
    /// which is why it is here at all. Recorded in S2 §7.
    private var genresAndRating: some View {
        HStack(spacing: metrics.metaSpacing) {
            // ⚠️ **The one `if` in this file, and it is not rule (4)'s kind.** Rule (4) is about *slots* —
            // vertical bands whose height must not change — and this line's height is still fixed by the
            // `.frame(height:)` below. The badge is an inline element inside that band, so reserving room
            // for an absent one would indent the genres of every hero that has no filter: every Details
            // screen, and Home and Movies and Series until a genre is picked. React inserts and removes
            // the same span (`HeroCommonUi.tsx:276`). It still animates, because the column's one driver
            // covers insertions too.
            if let activeGenre = presentation.activeGenre {
                HeroGenreBadge(name: activeGenre)
            }

            Text(presentation.genresText ?? "")
                .zebraTextStyle(ZebraTypography.heroMeta)
                .foregroundStyle(ZebraColors.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)
                .contentTransition(.opacity)
                .opacity(presentation.genresText == nil ? 0 : 1)

            HStack(spacing: metrics.metaSpacing) {
                Image(systemName: Self.ratingSymbol)
                    .font(.system(size: Self.ratingSymbolSize))
                    .foregroundStyle(ZebraColors.ratingStar)

                Text(presentation.ratingText ?? "")
                    .zebraTextStyle(ZebraTypography.heroMeta)
                    .foregroundStyle(ZebraColors.textPrimary)
                    .contentTransition(.numericText())
            }
            .opacity(presentation.ratingText == nil ? 0 : 1)

            Spacer(minLength: 0)
        }
        // The notice takes the slot over, so nothing below it moves.
        .opacity(presentation.isPlayable ? 1 : 0)
        .overlay(alignment: .leading) {
            Text(HeroPresentation.unavailableText)
                .zebraTextStyle(ZebraTypography.heroMeta)
                .foregroundStyle(ZebraColors.warning)
                .lineLimit(1)
                .opacity(presentation.isPlayable ? 0 : 1)
        }
        .frame(height: metrics.metaSlotHeight, alignment: .leading)
    }

    // MARK: Progress

    /// **On the meta line, not under it** — `S02 , E01 ▬▬▬ 21min Left`, and for a movie
    /// `2025 · Movie · 1h 25min ▬▬▬ 1h 17min Left`. That is React's hero, which the owner sent as the
    /// reference for exactly this question: *"I don't think these two gaps are deliberate — do you?"*
    ///
    /// They were not. S2 built the bar as a block of its own between the genres line and the overview,
    /// and rule (4) — fixed slots, `opacity(0)` instead of `if` — then reserved that block's full height
    /// on **every** item, so anything without watch progress carried a ~66 pt hole in the middle of its
    /// hero. The rule was right; the block was in the wrong place.
    ///
    /// Inline, the same rule costs nothing: the reserved space now sits *after* the meta text and before
    /// a `Spacer`, so when it is invisible it is eating room that was already empty. Nothing moves when
    /// the bar appears, no field shifts, and the hole is gone in both states.
    ///
    /// Unlike the shipped bar (`CurrentlyPlayingFocusedItemView.swift:333-341`, which sets the fill
    /// width with no animation at all), the fill here interpolates — it inherits the column's driver.
    /// That is deliberate and is the better behavior: moving between two half-watched titles reads as
    /// the bar sliding rather than teleporting.
    private var progressInline: some View {
        HStack(spacing: metrics.metaSpacing) {
            ZStack(alignment: .leading) {
                barShape
                    .fill(Self.progressTrack)
                    .frame(width: metrics.progressBarWidth, height: metrics.progressBarHeight)

                barShape
                    .fill(ZebraColors.invertedFill)
                    .frame(
                        width: metrics.progressBarWidth * (presentation.progress?.fraction ?? 0),
                        height: metrics.progressBarHeight
                    )
            }
            .frame(width: metrics.progressBarWidth, alignment: .leading)

            Text(presentation.progress?.remainingText ?? "")
                .zebraTextStyle(ZebraTypography.heroMeta)
                .foregroundStyle(ZebraColors.textPrimary)
                .lineLimit(1)
                .contentTransition(.numericText())
        }
        .opacity(presentation.progress == nil ? 0 : 1)
    }

    private var barShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: metrics.progressBarCornerRadius, style: .continuous)
    }

    // MARK: Overview

    private var overview: some View {
        Text(presentation.overview ?? "")
            .zebraTextStyle(ZebraTypography.heroMeta)
            .foregroundStyle(ZebraColors.textSecondary)
            .lineLimit(HeroPresentation.overviewLineLimit)
            .truncationMode(.tail)
            .multilineTextAlignment(.leading)
            .contentTransition(.opacity)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: metrics.overviewSlotHeight, alignment: .topLeading)
    }

    // MARK: Constants

    /// `Text("•")` in the shipped meta row (`FocusedItemDetailsView.swift:227`).
    public static let separatorGlyph = "•"
    /// `Image(systemName: "star.fill")` at 27 pt (`FocusedItemDetailsView.swift:201-203`).
    public static let ratingSymbol = "star.fill"
    public static let ratingSymbolSize: CGFloat = 27
    /// `#B4B4B4 → #414141`, left to right (`CurrentlyPlayingFocusedItemView.swift:323-329`).
    public static let progressTrack = LinearGradient(
        colors: [ZebraColors.gray300, ZebraColors.gray700],
        startPoint: .leading,
        endPoint: .trailing
    )
}

// MARK: - The shimmer twin

/// The hero's loading placeholder.
///
/// **Every height here is a `HeroMetrics` property**, and the container is the same
/// `HeroColumnFrame` the real column uses. That is the whole mechanism behind S2 §4.6: there is no
/// number in this view that the real column does not also read, so when the real content arrives the
/// title band, the meta band, the progress band and the overview band are already exactly where they
/// will be. Widths differ — widths do not move neighbours.
public struct HeroTextColumnShimmer: View {
    private let metrics: HeroMetrics

    /// Takes the **same** metrics its real twin was given, or the two stop being geometrically
    /// identical — which is the whole reason this type reads a metrics value at all (S2 §4.6).
    public init(metrics: HeroMetrics = .standard) {
        self.metrics = metrics
    }

    public var body: some View {
        HeroColumnFrame(metrics: metrics) {
            bar(
                width: metrics.maxWidth * metrics.titlePlaceholderWidthFraction,
                barHeight: metrics.titlePlaceholderBarHeight,
                slotHeight: metrics.titleSlotHeight
            )

            // No progress placeholder: the bar lives *on* the meta line now (`progressInline`), so the
            // meta placeholder already occupies its band. A separate bar here would be a shimmer for a
            // row the real column no longer has — the S2 §4.6 jump this view exists to prevent.
            bars(metrics.metaPlaceholderFractions)
            bars(metrics.genrePlaceholderFractions)

            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(metrics.overviewPlaceholderFractions.enumerated()), id: \.offset) { _, fraction in
                    bar(
                        width: metrics.placeholderWidth(fraction),
                        barHeight: metrics.metaPlaceholderBarHeight,
                        slotHeight: metrics.overviewPlaceholderLineHeight
                    )
                }
            }
            .frame(height: metrics.overviewSlotHeight, alignment: .topLeading)
        }
    }

    /// One placeholder line: a glyph-height bar, top-aligned in a line-height slot.
    private func bar(width: CGFloat, barHeight: CGFloat, slotHeight: CGFloat) -> some View {
        ShimmerBox(
            width: width,
            height: barHeight,
            cornerRadius: metrics.placeholderCornerRadius
        )
        .frame(height: slotHeight, alignment: .top)
    }

    private func bars(_ fractions: [CGFloat]) -> some View {
        HStack(spacing: metrics.metaSpacing) {
            ForEach(Array(fractions.enumerated()), id: \.offset) { _, fraction in
                bar(
                    width: metrics.placeholderWidth(fraction),
                    barHeight: metrics.metaPlaceholderBarHeight,
                    slotHeight: metrics.metaSlotHeight
                )
            }
        }
        .frame(height: metrics.metaSlotHeight, alignment: .leading)
    }
}
