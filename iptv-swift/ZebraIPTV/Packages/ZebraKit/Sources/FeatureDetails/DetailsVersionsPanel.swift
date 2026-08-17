import SwiftUI
import ZebraCore
import ZebraDesignSystem
import ZebraHero

/// The versions panel: **a fixed head and a scrolling tail**, like the left column.
///
/// ## `Current Version` is not focusable, and it is not in the scroller
///
/// Both facts are React's, and both are one line each:
///
/// * `MediaOptionCard` is created with `useFocusable({ focusKey, focusable: !isActive, … })`
///   (`VersionCardItem.tsx:69`), and the current version's card is the only one rendered with
///   `isActive: true` (`Versions.tsx:174`). So it takes no focus. Its `onEnterPress` and its click
///   handler are guarded on `!isActive` as well (`VersionCardItem.tsx:85-95`) — belt and braces for a
///   card that cannot be reached anyway.
/// * It is rendered **above** the scroll container: `Versions.tsx:167-181` sits outside
///   `<div ref={scrollRef} … overflow-y-auto>` (`:194`), which holds only `otherVersions`. The card's
///   own `onFocus` comment says so in as many words — *"Active card is outside scrollable area, no
///   scroll needed"* (`:178-180`).
///
/// So moving between versions moves between the **other** cards, and that is what scrolls the panel.
struct DetailsVersionsPanel: View {
    let versions: [ContentVersion]
    let selected: ContentVersion.Handle?
    let isLoading: Bool
    let onSelect: (ContentVersion) -> Void
    @FocusState.Binding var focus: DetailsFocus?

    private var split: VersionsPanelSplit { VersionsPanelSplit(versions: versions, selected: selected) }

    var body: some View {
        if isLoading, versions.isEmpty {
            loadingState
        } else if split.isEmpty {
            // React renders `null` (`Versions.tsx:154-158`). Nothing, not an empty state.
            Color.clear
        } else {
            VStack(alignment: .leading, spacing: Spacing.medium) {
                PanelHeading(DetailsStrings.currentVersion)

                if let current = split.current {
                    // No `Button`, no `.focused` — the card is a *display* of what is selected.
                    VersionCardLabel(version: current, state: .current)
                }

                if !split.others.isEmpty {
                    // React's `h-1 w-full bg-white/20 rounded-full` (`Versions.tsx:184`) — a rule, not a
                    // hairline: 4 px and fully rounded.
                    Capsule(style: .continuous)
                        .fill(ZebraColors.textPrimary.opacity(Self.ruleOpacity))
                        .frame(height: Self.ruleHeight)

                    PanelHeading(DetailsStrings.otherVersions(split.otherCount))

                    // The same rule as the media panels — an edge that cuts nothing off is not faded.
                    // This list keeps its own two heights, which are the card's rather than React's
                    // uniform 48 (see `scrollerTopFade`).
                    let fade = PanelListFade(focusedIndex: focus?.rowIndex, count: split.others.count)
                    FadingScrollList(
                        itemCount: split.others.count,
                        focusedIndex: focus?.rowIndex,
                        spacing: DetailsPanelMetrics.versionCardSpacing,
                        topFadeHeight: Self.scrollerTopFade,
                        bottomFadeHeight: Self.scrollerBottomFade,
                        drawsTopFade: fade.top,
                        drawsBottomFade: fade.bottom
                    ) { index in
                        let version = split.others[index]
                        Button { onSelect(version) } label: {
                            VersionCardLabel(
                                version: version,
                                state: focus == .version(index) ? .focused : .other
                            )
                        }
                            // **The fill stays inside the card.** `.plain` draws a soft white plate
                            // slightly *larger* than the label, which is the background the owner saw
                            // spilling past the card's frame; `.focusEffectDisabled()` did not remove it,
                            // and a style that adds nothing does (`MediaRowButtonStyle`). The card paints
                            // its own white.
                            //
                            // Note this is the opposite of `AnchoredMenu`, whose capsule overhangs its
                            // panel by 15 pt on purpose. That is that component's design, not a rule.
                        .buttonStyle(MediaRowButtonStyle())
                        .focused($focus, equals: .version(index))
                    }
                }
            }
        }
    }

    /// **KI-50.3 — restored, not reproduced.** React's placeholders are a flat `bg-gray-500`; per ground
    /// rule 3 an inert skeleton is a webOS compositing workaround, so on tvOS it animates. The heights
    /// and the headings are the loaded panel's, so nothing jumps when the list lands.
    private var loadingState: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            PanelHeading(DetailsStrings.currentVersion)
            card
            Capsule(style: .continuous)
                .fill(ZebraColors.textPrimary.opacity(Self.ruleOpacity))
                .frame(height: Self.ruleHeight)
            PanelHeading(DetailsStrings.otherVersions(0))
            ForEach(0..<DetailsPanelMetrics.versionPlaceholderCount, id: \.self) { _ in card }
        }
    }

    private var card: some View {
        ShimmerBox(
            width: nil,
            height: DetailsPanelMetrics.versionCardHeight,
            cornerRadius: DetailsPanelMetrics.versionCardCornerRadius
        )
        .frame(maxWidth: .infinity)
    }

    static let ruleHeight: CGFloat = 4
    static let ruleOpacity: Double = 0.2
    /// The scroller starts under the `Other Versions` heading, so its top fade only has to soften a card
    /// leaving — half a card is enough. The bottom is deeper, where cards arrive.
    static var scrollerTopFade: CGFloat { DetailsPanelMetrics.versionCardHeight / 2 }
    static var scrollerBottomFade: CGFloat { DetailsPanelMetrics.versionCardHeight }
}

/// One version card, in one of its three states.
///
/// React styles them at `VersionCardItem.tsx:100-110`:
///
/// | state | React |
/// |---|---|
/// | `current` (`isActive`) | `bg-white/20 border-white/20` — a translucent plate, **not** the focused white |
/// | `focused` | `border-white !bg-white !text-black` |
/// | `other` | `border-white/20` |
///
/// All three carry `backdrop-filter: blur(1rem) saturate(200%)`, which on tvOS is Liquid Glass (ground
/// rule 5 — a card is chrome, not media). React's rotated gradient "shine" over the top has no
/// `.glassEffect` equivalent and is not reproduced.
struct VersionCardLabel: View {
    enum State: Equatable {
        /// The selected version, shown above the scroller and unreachable by focus.
        case current
        case other
        case focused
    }

    let version: ContentVersion
    let state: State

    private var isFocused: Bool { state == .focused }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: DetailsPanelMetrics.versionCardCornerRadius, style: .continuous)
    }

    private var textColor: Color { isFocused ? ZebraColors.textOnInverted : ZebraColors.textPrimary }
    private var mutedColor: Color {
        isFocused ? ZebraColors.textOnInverted.opacity(0.6) : ZebraColors.textTertiary
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            titleRow
            chipRow
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(minHeight: DetailsPanelMetrics.versionCardHeight)
        .padding(.horizontal, Spacing.large)
        .padding(.vertical, Spacing.small)
        .background { surface }
        .overlay { shape.strokeBorder(borderColor, lineWidth: DetailsPanelMetrics.versionCardStrokeWidth) }
        .clipShape(shape)
        .animation(ZebraMotion.control, value: state)
    }

    @ViewBuilder
    private var surface: some View {
        if isFocused {
            shape.fill(ZebraColors.invertedFill)
        } else if #available(tvOS 26.0, macOS 26.0, *) {
            shape.fill(restingTint).glassEffect(.regular, in: shape)
        } else {
            shape.fill(.ultraThinMaterial).overlay { shape.fill(restingTint) }
        }
    }

    /// `bg-white/20` on the current card; nothing but the glass on the others.
    private var restingTint: Color {
        state == .current
            ? ZebraColors.textPrimary.opacity(Self.currentTintOpacity)
            : ZebraColors.surface.opacity(DetailsPanelMetrics.versionCardIdleOpacity)
    }

    private var borderColor: Color {
        isFocused ? ZebraColors.invertedFill : ZebraColors.textPrimary.opacity(Self.borderOpacity)
    }

    private var titleRow: some View {
        HStack(spacing: Spacing.small) {
            // React's ring-and-dot: a 4 px ring, white when active and grey when not, with the dot
            // filled only when active (`VersionCardItem.tsx:348-356`).
            radio

            Text(version.title)
                .zebraTextStyle(ZebraTypography.heroMeta)
                .foregroundStyle(textColor)
                .lineLimit(1)

            Spacer(minLength: Spacing.small)

            // No `Stream Quality` label: React draws the badge alone (`:359-374`). That text was read
            // off the board, and the board is not the authority on what is on the screen.
            if let healthy = version.report?.healthy {
                healthPill(healthy)
            }
        }
    }

    private var radio: some View {
        Circle()
            .strokeBorder(
                state == .current
                    ? (isFocused ? ZebraColors.textOnInverted : ZebraColors.textPrimary)
                    : mutedColor,
                lineWidth: Self.radioRingWidth
            )
            .frame(width: Self.radioDiameter, height: Self.radioDiameter)
            .overlay {
                Circle()
                    .fill(isFocused ? ZebraColors.textOnInverted : ZebraColors.textPrimary)
                    .frame(width: Self.radioDotDiameter, height: Self.radioDotDiameter)
                    .opacity(state == .current ? 1 : 0)
            }
    }

    /// A dot and a percentage in a rounded pill. Hidden entirely when the server does not know — React
    /// gates on `healthy !== null && !== undefined`, and a 0 % badge would be a claim we cannot make.
    private func healthPill(_ percentage: Int) -> some View {
        HStack(spacing: Spacing.xSmall) {
            Circle()
                .fill(Self.healthColor(percentage))
                .frame(width: DetailsPanelMetrics.healthDotSize, height: DetailsPanelMetrics.healthDotSize)
            Text("\(percentage) %")
                .zebraTextStyle(ZebraTypography.body)
                .foregroundStyle(textColor)
        }
        .padding(.horizontal, Spacing.small)
        .padding(.vertical, Spacing.xSmall)
        .background { Capsule(style: .continuous).fill(chipFill) }
    }

    /// `< 33` red, `< 66` orange, green above (`VersionCardItem.tsx:364-368`).
    static func healthColor(_ percentage: Int) -> Color {
        if percentage < 33 { return ZebraColors.red500 }
        if percentage < 66 { return ZebraColors.warning }
        return ZebraColors.green500
    }

    /// The three groups, each led by its glyph.
    ///
    /// **A group with nothing in it is not drawn at all** — React gates each on `length > 0`
    /// (`VersionCardItem.tsx:381,391,404`). The shipped tvOS card prints a `Default` chip instead; React
    /// is the source of truth for what is on the screen, so the group simply disappears. No separators
    /// either: React spaces the groups with `space-x-4` and draws no rule between them.
    private var chipRow: some View {
        HStack(spacing: Spacing.medium) {
            chipGroup("slider.horizontal.3", version.report?.videoQualities ?? [])
            chipGroup("headphones", version.report?.audios ?? [])
            chipGroup("captions.bubble", version.report?.subtitles ?? [])
            if let format = Self.format(of: version) {
                chipGroup("ticket", [format])
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func chipGroup(_ symbol: String, _ items: [String]) -> some View {
        if !items.isEmpty {
            HStack(spacing: Spacing.xSmall) {
                Image(systemName: symbol)
                    .font(.system(size: Self.chipIconSize))
                    .foregroundStyle(mutedColor)

                ForEach(items.prefix(DetailsPanelMetrics.chipLimit), id: \.self) { chip($0) }
                if items.count > DetailsPanelMetrics.chipLimit {
                    // React's overflow badge is `!bg-transparent !border-none !px-0`
                    // (`VersionCardItem.tsx:47-50`) — bare text, not a chip. The board draws it boxed;
                    // React wins on what is there.
                    Text("+\(items.count - DetailsPanelMetrics.chipLimit)")
                        .zebraTextStyle(ZebraTypography.body)
                        .foregroundStyle(textColor)
                }
            }
        }
    }

    private func chip(_ text: String) -> some View {
        Text(text.uppercased())
            .zebraTextStyle(ZebraTypography.body)
            .foregroundStyle(textColor)
            .lineLimit(1)
            .padding(.vertical, Spacing.xxSmall)
            .padding(.horizontal, Spacing.xSmall)
            .background(
                RoundedRectangle(cornerRadius: CornerRadius.medium, style: .continuous).fill(chipFill)
            )
    }

    /// A translucent plate that works on both surfaces: black over the focused white card, white over
    /// the resting glass one.
    private var chipFill: Color {
        (isFocused ? Color.black : Color.white).opacity(Self.chipFillOpacity)
    }

    /// Movies only, and it is exactly React's derivation — the extension off the playback URL
    /// (`Versions.tsx:239`). A URL with a query string or no extension yields nonsense there; here it
    /// yields `nil`, because a `pathExtension` of `""` is not a format.
    static func format(of version: ContentVersion) -> String? {
        guard let url = version.playbackUrl, let parsed = URL(string: url) else { return nil }
        let ext = parsed.pathExtension
        return ext.isEmpty ? nil : ext.uppercased()
    }

    static let radioDiameter: CGFloat = 26
    static let radioRingWidth: CGFloat = 4
    static let radioDotDiameter: CGFloat = 8
    static let chipIconSize: CGFloat = 24
    static let chipFillOpacity: Double = 0.1
    static let currentTintOpacity: Double = 0.2
    static let borderOpacity: Double = 0.2
}
