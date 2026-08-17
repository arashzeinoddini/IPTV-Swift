import SwiftUI
import ZebraDesignSystem

/// Every number the right-hand panel draws with, in one value.
///
/// They come from the shipped screen (ground rule 4), not from React's CSS: `DetailInfoGlassyView.swift`,
/// `DetailEpisodeItemView.swift:15-19,59-74`, `DetailSimilarItemView.swift:13-17`,
/// `DetailTrailerItemView.swift:14-18`, `CastCrewItemView.swift:14-21`,
/// `DetailServerSelectionView.swift:68,78-79`. Collected here for the same reason `HeroMetrics` exists:
/// a shimmer and the row it stands in for must read the same numbers or they drift.
enum DetailsPanelMetrics {

    // MARK: The three media rows — episode, similar, trailer — share one geometry

    /// 380 × 214, growing to 444 × 254. **Confirmed against Figma by the owner** — these came from the
    /// shipped screen under ground rule 4 and turn out to be the board's numbers exactly, which is why
    /// nothing here changed when the cast avatar's did.
    static let stillWidth: CGFloat = 380
    static let stillHeight: CGFloat = 214
    static let stillFocusedWidth: CGFloat = 444
    static let stillFocusedHeight: CGFloat = 254
    static let stillCornerRadius: CGFloat = 20

    /// The inset glow: a **centred** stroke, blurred, clipped back to the shape — the shipped
    /// construction and the one `FocusGlow` already encodes.
    static let glowLineWidth: CGFloat = 10
    static let glowBlur: CGFloat = 8
    static let glowOpacity: Double = 0.65

    /// The gap between a row's still and its text — React's `space-x-4` (`EpisodesList.tsx:108`), where
    /// this was 50.
    ///
    /// **Read it at the focused size, not at rest.** The still's slot is reserved at the *focused* width
    /// so the text cannot move when the image grows (`MediaRowFocusStyle`), which means a resting image
    /// sits centred in a slot 64 pt wider than it is and the gap looks like 32 + this. The owner asked for
    /// the number that matters: *"when it's focused, after the box grows, only a very fine gap should be
    /// left between the picture and the text."* Focused, the image fills its slot and the gap **is** this.
    ///
    /// React has no such slack — it scales the image with a transform, so its neighbours never move and
    /// its own focused still simply overlaps the 16 px gap. Reserving is the tvOS way to buy the same
    /// promise, and the resting gap is what it costs.
    static var rowSpacing: CGFloat { Spacing.medium }

    /// **37 — the owner's Figma number, as the finished gap.**
    ///
    /// It went 24 → 37 → 18.5 → 37, and the round trip is worth one sentence so nobody repeats it:
    /// halving looked right while the gap was *also* being padded from two other places, and once
    /// those were removed the halved value left the rows touching. The number was never wrong; the
    /// two hidden contributions were.
    ///
    /// **This is now the whole gap.** The rows carry no vertical padding and the focus reservation is
    /// width-only, so what this says is what appears between two items.
    static let listSpacing: CGFloat = 37

    /// Half the growth — see `castFocusOverflow`.
    static var mediaFocusOverflow: CGFloat { (stillFocusedHeight - stillHeight) / 2 }

    // MARK: The episode's watch-progress bar

    /// `h-2` — the track's height, and the fill's (`EpisodesList.tsx`, `8dee2cc`).
    static let episodeProgressHeight: CGFloat = 8
    /// `bottom-1.5`, which is 6 px in Tailwind's scale.
    static let episodeProgressBottomInset: CGFloat = 6

    /// `w-11/12`, expressed as the margin it leaves rather than as a fraction.
    ///
    /// React's still is 384 wide, so eleven twelfths of it leaves 16 px on each side — `Spacing.medium`,
    /// and the same 16 the badge above it is inset by. A margin rather than a fraction because the still
    /// here **grows its frame** on focus (380 → 444) where React scales the whole thumbnail: a fraction
    /// would widen the bar with the picture, a margin keeps it looking pinned to the same edges. That is
    /// the same trade `EpisodeBadge` already makes.
    static var episodeProgressHorizontalInset: CGFloat { Spacing.medium }

    // MARK: Version card

    static let versionCardHeight: CGFloat = 132
    static let versionCardCornerRadius: CGFloat = 20
    static let versionCardStrokeWidth: CGFloat = 3
    /// `ZebraColors.surface` at 0.45 idle, white when focused (`DetailInfoGlassyView.swift:177-180`).
    static let versionCardIdleOpacity: Double = 0.45
    static let versionCardSpacing: CGFloat = 24
    static let healthDotSize: CGFloat = 12
    /// `prefix(3)`, then a `+N` chip — the same rule as React's `BadgeList`.
    static let chipLimit = 3

    // MARK: Cast

    /// **214 at rest, 244 focused — the owner's numbers, off Figma.**
    ///
    /// This pair has now been three things, and the history is worth keeping because each source said
    /// something different: 184 → 214 from the shipped `CastCrewItemView.swift:14-21` (ground rule 4),
    /// then 176 → 220 from React's inline size and its `scale-125` (`CastCrew.tsx:205-206`), and now
    /// Figma's, which the owner measured and gave directly. Figma governs how it looks, so Figma wins.
    static let avatarSize: CGFloat = 214
    static let avatarFocusedSize: CGFloat = 244

    /// The initial that stands in for a missing portrait — `text-6xl font-bold` (`CastCrew.tsx:215`).
    static let avatarInitialSize: CGFloat = 60
    /// The disc behind it — `bg-white/20` (`:213`).
    static let avatarFallbackOpacity: Double = 0.2

    /// **30 — the owner's Figma number, as the finished gap.** See `listSpacing`.
    ///
    /// Still its own value rather than a token, and still deliberately unlike the media rows': a
    /// 214 pt disc and a 380 × 214 still do not read the same at the same gap.
    static let castListSpacing: CGFloat = 30

    /// Half the growth, which is how far a focused row reaches past its own top or bottom edge.
    static var castFocusOverflow: CGFloat { (avatarFocusedSize - avatarSize) / 2 }

    /// The gap between avatar and text needs no adjustment for this panel, and the arithmetic is worth
    /// keeping because it looks like it should.
    ///
    /// React holds a flat `space-x-10` — 40 — and scales the avatar with a transform, so the neighbour
    /// never moves and the focused avatar simply eats half the growth. Here the slot is reserved at the
    /// focused size instead (`AvatarFocusStyle`), so a resting 214 pt avatar sits centred in a 244 pt
    /// slot with 15 pt of slack on each side, and `rowSpacing` is measured from the slot: **31 at rest,
    /// 16 focused.** The two constructions have to differ — a `scaleEffect` would resample the
    /// portrait — and reserving is what buys the promise that focusing a row cannot shove its text.

    // MARK: Motion

    /// Row focus (`DetailEpisodeItemView.swift:83`).
    static let rowFocus = Animation.spring(response: 0.3, dampingFraction: 0.7)
    /// Panel switch (`DetailContentViewRefactored.swift:1635`).
    static let panelSwitch = Animation.spring(response: 0.4, dampingFraction: 0.8)

    // MARK: Shimmer counts (S7 §4.5)

    static let versionPlaceholderCount = 3
    /// **Ten, not five.** React runs its shimmer branch inside *both* blocks — five where the cast
    /// will be and five where the crew will be (`CastCrew.tsx:52-53, 78-79`) — so the loading list is
    /// twice as long as it reads at a glance.
    static let castPlaceholderCount = 10
    static let similarPlaceholderCount = 10
}

/// The focus treatment the three media rows share: **a white halo and a little growth, never a fill.**
///
/// The owner's correction, 2026-08-06: *"the current code turns everything white."* React does not fill
/// anything here. An episode's still gets `transform: scale(1.15)` over `0.2s` plus an **inset white
/// box-shadow**, `inset 0 0 1.25rem 0.125rem rgba(255,255,255,0.7)` (`EpisodesList.tsx:121-133`); a cast
/// avatar gets `scale-125` and `shadow-inner` (`CastCrew.tsx:205-206`). Both are a rim of light on the
/// inside of the image's own edge — which is exactly what `FocusGlow` is: a **centred** stroke, blurred,
/// clipped back to the shape, so the outward half is discarded and what is left decays inward from a
/// hard boundary. Its doc comment explains why that construction and not a `strokeBorder`.
///
/// So this modifier is `PosterCard`'s idiom applied to a list row, and deliberately nothing else:
///
/// * **the footprint is reserved at the focused size**, so growth is symmetric and the rows above and
///   below do not shuffle — `PosterCard` learned that one the hard way (`PosterCardLayout`);
/// * **the frame grows, there is no `scaleEffect`** — a scaled image resamples and the badge over it
///   would scale too. 380×214 → 444×254 is 1.168, within a hair of React's 1.15;
/// * **`FocusGlow`, not a hand-rolled ring.** One halo idiom in the package.
///
/// The white *fill* stays where the board and React agree it belongs: the left column's action rows and
/// the version cards.
struct MediaRowFocusStyle<Badge: View>: ViewModifier {
    let isFocused: Bool
    /// `0…1` for the one episode the title's watch progress belongs to, `nil` everywhere else — see
    /// `EpisodeWatchProgress`. A value and not a view, so the bar's geometry stays here with the still's.
    var progress: Double?
    /// Drawn **inside** the still, at its bottom-trailing corner. It has to be inside because the
    /// reservation below is 64 × 40 larger than a resting image: an overlay applied outside this modifier
    /// lands on the *slot*, which is why the episode badge sat off the picture's corner in mid air until
    /// the row was focused and the image grew out to meet it.
    @ViewBuilder var badge: Badge

    func body(content: Content) -> some View {
        content
            .frame(
                width: isFocused ? DetailsPanelMetrics.stillFocusedWidth : DetailsPanelMetrics.stillWidth,
                height: isFocused ? DetailsPanelMetrics.stillFocusedHeight : DetailsPanelMetrics.stillHeight
            )
            .clipShape(
                RoundedRectangle(cornerRadius: DetailsPanelMetrics.stillCornerRadius, style: .continuous)
            )
            // Inside for the same reason the badge is: the slot is 64 pt wider than a resting picture, so
            // a bar hung on the slot would float past both of its edges until the row was focused.
            .overlay(alignment: .bottom) { progressBar }
            .overlay(alignment: .bottomTrailing) { badge }
            .overlay {
                FocusGlow(
                    isFocused: isFocused,
                    appearance: .card(cornerRadius: DetailsPanelMetrics.stillCornerRadius)
                )
            }
            .animation(DetailsPanelMetrics.rowFocus, value: isFocused)
            // **Width reserved at the focused size, height at the resting one.**
            //
            // Reserving both was what made the list look loose: every row carried 40 pt of permanent
            // empty space above and below its still, so the visible gap was the container's spacing
            // plus that — the owner halved the spacing and saw almost nothing move, because the
            // spacing was a sixth of the real gap.
            //
            // Width still reserves, because horizontal growth would otherwise shove the text sideways
            // and that is the promise this modifier exists for. Height does not, so a focused still
            // simply **overflows** into the gap and its neighbours stay put — which is exactly what
            // React's `transform: scale()` does, and why its rows sit at the board's spacing.
            .frame(
                width: DetailsPanelMetrics.stillFocusedWidth,
                height: DetailsPanelMetrics.stillHeight
            )
    }

    /// The watch-progress bar across the still's bottom edge — a black track with a white fill.
    ///
    /// `GeometryReader` because the fill is a fraction of a width this modifier does not own: the still is
    /// 380 or 444 depending on focus and the bar is inset from both edges, so the only honest source for
    /// "how wide is the track" is the track itself. It reads, it does not propose, so it cannot affect the
    /// still's layout — and it draws nothing at all on the rows that have no progress, which is every row
    /// but one.
    @ViewBuilder
    private var progressBar: some View {
        if let progress {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(Color.black.opacity(EpisodeBadge.plateOpacity))

                    Capsule(style: .continuous)
                        .fill(ZebraColors.invertedFill)
                        .frame(width: proxy.size.width * progress)
                }
            }
            .frame(height: DetailsPanelMetrics.episodeProgressHeight)
            .padding(.horizontal, DetailsPanelMetrics.episodeProgressHorizontalInset)
            .padding(.bottom, DetailsPanelMetrics.episodeProgressBottomInset)
            // The still already animates its own growth on this curve; without it the bar would jump to
            // the new width a frame ahead of the picture it is drawn on.
            .animation(DetailsPanelMetrics.rowFocus, value: isFocused)
        }
    }
}

/// The same treatment for a circular avatar.
///
/// `FocusGlow` draws a `RoundedRectangle`, so a radius of half the side is a circle — which keeps one
/// halo implementation rather than forking it for one shape.
struct AvatarFocusStyle: ViewModifier {
    let isFocused: Bool

    func body(content: Content) -> some View {
        let side = isFocused ? DetailsPanelMetrics.avatarFocusedSize : DetailsPanelMetrics.avatarSize
        return content
            .frame(width: side, height: side)
            .clipShape(Circle())
            .overlay { FocusGlow(isFocused: isFocused, appearance: .card(cornerRadius: side / 2)) }
            .animation(DetailsPanelMetrics.rowFocus, value: isFocused)
            // Width reserved, height not — see `MediaRowFocusStyle` for why.
            .frame(
                width: DetailsPanelMetrics.avatarFocusedSize,
                height: DetailsPanelMetrics.avatarSize
            )
    }
}

/// **The row paints its own focus, and the system paints nothing.**
///
/// `.buttonStyle(.plain)` is not the absence of a style on tvOS: it draws a soft white plate behind the
/// label when focused, sized to the whole label — which on these rows is the still *and* the text beside
/// it. That is the wash over the entire row the owner kept seeing, and `.focusEffectDisabled()` does not
/// remove it; it was on every one of these buttons while the plate was there.
///
/// The package already learned this once and wrote it down: every custom-styled control here
/// (`FocusableButton` → `ZebraButtonStyle`, the gallery poster → `GalleryPosterCardStyle`) has no plate,
/// and `ZebraTextField` — the one control left on `.plain` — was the one control that grew one, fixed with
/// exactly this style. The media rows were the second.
///
/// Nothing is added in its place: `MediaRowFocusStyle` is the whole treatment — a halo on the still and a
/// little growth inside a reserved slot, so the text beside it does not move. The owner: *"the halo goes on
/// the cover and the cover gets bigger, but it must not shove the text to the right."*
struct MediaRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}

extension View {
    func mediaRowFocusStyle(isFocused: Bool) -> some View {
        modifier(MediaRowFocusStyle(isFocused: isFocused, progress: nil) { EmptyView() })
    }

    /// The same, with something drawn in the still's bottom-trailing corner — the episode badge — and,
    /// for the one episode the title's watch progress belongs to, a bar across the bottom edge.
    func mediaRowFocusStyle<Badge: View>(
        isFocused: Bool,
        progress: Double? = nil,
        @ViewBuilder badge: () -> Badge
    ) -> some View {
        modifier(MediaRowFocusStyle(isFocused: isFocused, progress: progress, badge: badge))
    }

    func avatarFocusStyle(isFocused: Bool) -> some View {
        modifier(AvatarFocusStyle(isFocused: isFocused))
    }
}
