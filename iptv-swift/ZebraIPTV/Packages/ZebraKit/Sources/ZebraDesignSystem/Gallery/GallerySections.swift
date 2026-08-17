import SwiftUI

// MARK: - Sample data

/// One rail entry. Local to the gallery — nothing here touches the network layer (spec §3.2).
public struct GalleryPosterItem: Identifiable, Hashable, Sendable {
    public let id: Int
    public let title: String
    /// `nil` renders `LazyImageView`'s fallback, which is the state the simulator shows offline.
    public let imageURL: URL?

    public init(id: Int, title: String, imageURL: URL? = nil) {
        self.id = id
        self.title = title
        self.imageURL = imageURL
    }
}

/// Fixed sample rails. The counts are asserted by `GalleryTests` so the sections cannot silently
/// stop claiming what they show.
public enum GallerySampleData {

    /// Two real `https://` posters so a genuine load can be observed when the simulator has
    /// network; every other item is `nil` so the fallback path is on screen at the same time.
    public static let remotePosterURLs: [URL] = [
        URL(string: "https://image.tmdb.org/t/p/w500/qJ2tW6WMUDux911r6m7haRef0WH.jpg"),
        URL(string: "https://image.tmdb.org/t/p/w500/9O1Iy9od7uGSc9tXqUwSpTa5Ienp.jpg")
    ].compactMap { $0 }

    /// 12 portrait posters (spec §3.2.7).
    public static let portraitPosters: [GalleryPosterItem] = rail(
        count: 12,
        idOffset: 100,
        titles: [
            "The Shawshank Redemption Extended Director's Cut",
            "Interstellar",
            "A Very Long Title That Will Not Fit In A Poster Card",
            "Dune: Part Two",
            "Arrival",
            "Blade Runner 2049",
            "The Grand Budapest Hotel",
            "Parasite",
            "Everything Everywhere All At Once",
            "Spirited Away",
            "Whiplash",
            "Sicario"
        ],
        remoteCount: 2
    )

    /// 8 landscape / live cards (spec §3.2.7).
    public static let landscapePosters: [GalleryPosterItem] = rail(
        count: 8,
        idOffset: 200,
        titles: [
            "Zebra News HD",
            "Sports One",
            "Cinema Classics",
            "Kids Channel",
            "Documentary Plus",
            "Music Box",
            "Weather 24",
            "Local Channel Twelve"
        ],
        remoteCount: 0
    )

    /// 10 people (spec §3.2.7).
    public static let people: [GalleryPosterItem] = rail(
        count: 10,
        idOffset: 300,
        titles: [
            "Cillian Murphy",
            "Florence Pugh",
            "Denis Villeneuve",
            "Greta Gerwig",
            "Mahershala Ali",
            "Tilda Swinton",
            "Song Kang-ho",
            "Ke Huy Quan",
            "Rebecca Ferguson",
            "Oscar Isaac"
        ],
        remoteCount: 0
    )

    /// The three marquee probes — every title overflows a 240 pt card on purpose (spec §3.2.8).
    public static let marqueeItems: [GalleryPosterItem] = rail(
        count: 3,
        idOffset: 400,
        titles: [
            "A Title Long Enough To Overflow The Poster Card Width",
            "Another Extremely Long Programme Name For Scrolling",
            "Short"
        ],
        remoteCount: 0
    )

    /// Focus lab, question 4 — a short rail whose items carry a *second* focus binding.
    public static let stackedBindingRail: [GalleryPosterItem] = rail(
        count: 6,
        idOffset: 500,
        titles: ["Stack 1", "Stack 2", "Stack 3", "Stack 4", "Stack 5", "Stack 6"],
        remoteCount: 0
    )

    /// Focus lab, question 5 — long enough that the rail must scroll several screens.
    public static let longRail: [GalleryPosterItem] = rail(
        count: 20,
        idOffset: 600,
        titles: (1...20).map { "Scroll \($0)" },
        remoteCount: 0
    )

    /// Focus lab, question 6 — the horizontal-clipping probe. Eight cards is more than one screen
    /// but few enough that the owner can reach both ends quickly; the first and the last are named
    /// so a screenshot says which edge is being judged.
    public static let edgeClippingRail: [GalleryPosterItem] = rail(
        count: 8,
        idOffset: 900,
        titles: [
            "FIRST — left edge",
            "2", "3", "4", "5", "6", "7",
            "LAST — right edge"
        ],
        remoteCount: 0
    )

    private static func rail(
        count: Int,
        idOffset: Int,
        titles: [String],
        remoteCount: Int
    ) -> [GalleryPosterItem] {
        (0..<count).map { index in
            let url = index < remoteCount && index < remotePosterURLs.count
                ? remotePosterURLs[index]
                : nil
            return GalleryPosterItem(
                id: idOffset + index,
                title: index < titles.count ? titles[index] : "Item \(index + 1)",
                imageURL: url
            )
        }
    }
}

// MARK: - Shared chrome

/// A labelled block of specimens. Keeps every screenshot self-describing (spec §3.2.1).
struct GalleryGroup<Content: View>: View {
    let title: String
    var note: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            Text(title)
                .zebraTextStyle(ZebraTypography.bodyLarge)
                .foregroundStyle(ZebraColors.textPrimary)
            if let note {
                Text(note)
                    .zebraTextStyle(ZebraTypography.footnote)
                    .foregroundStyle(ZebraColors.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A small caption under a specimen.
struct GalleryCaption: View {
    let text: String

    var body: some View {
        Text(text)
            .zebraTextStyle(ZebraTypography.caption)
            .foregroundStyle(ZebraColors.textSecondary)
    }
}

// MARK: - Poster specimen

/// `LazyImageView`'s fallback, spelled once: grey tile + centred title, matching what the feed
/// shows for an off-screen or failed poster.
struct GalleryPosterFallback: View {
    let title: String

    var body: some View {
        ZStack {
            ZebraColors.gray800
            Text(title)
                .zebraTextStyle(ZebraTypography.footnote)
                .foregroundStyle(ZebraColors.textTertiary)
                .multilineTextAlignment(.center)
                .padding(Spacing.xSmall)
        }
    }
}

/// Renders a `PosterCard` (plus an optional `Marquee`) as a real `Button`'s body.
///
/// This is the composition Phase 2 screens are expected to use: the card owns no focus, the button
/// does, and `@Environment(\.isFocused)` inside the style is what carries the flag down — exactly
/// how `ZebraButtonStyle` works.
struct GalleryPosterCardStyle: ButtonStyle {
    let shape: PosterShape
    let title: String
    var showsMarquee: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        StyleBody(
            configuration: configuration,
            shape: shape,
            title: title,
            showsMarquee: showsMarquee
        )
    }

    private struct StyleBody: View {
        let configuration: Configuration
        let shape: PosterShape
        let title: String
        let showsMarquee: Bool

        @Environment(\.isFocused) private var isFocused

        var body: some View {
            VStack(alignment: .leading, spacing: Spacing.xSmall) {
                PosterCard(shape: shape, isFocused: isFocused) {
                    configuration.label
                }
                if showsMarquee {
                    Marquee(title, isActive: isFocused, textStyle: ZebraTypography.control)
                        .foregroundStyle(ZebraColors.textPrimary)
                        .frame(width: shape.metrics.restingSize.width)
                }
            }
        }
    }
}

/// One focusable poster in the gallery.
struct GalleryPosterButton: View {
    let shape: PosterShape
    let item: GalleryPosterItem
    var showsMarquee: Bool = false

    var body: some View {
        Button {
            // The gallery has no navigation; a press is a no-op on purpose.
        } label: {
            // Same treatment as the feed's own card, parallax included — the gallery is meant to show
            // what the component really does, and a card here that tilts differently from the one on
            // Home would be worse than no gallery entry at all.
            LazyImageView(url: item.imageURL, usesParallax: true) {
                ShimmerBox(
                    width: shape.metrics.restingSize.width,
                    height: shape.metrics.restingSize.height,
                    cornerRadius: shape.metrics.cornerRadius
                )
            } fallback: {
                GalleryPosterFallback(title: item.title)
            }
        }
        .buttonStyle(
            GalleryPosterCardStyle(shape: shape, title: item.title, showsMarquee: showsMarquee)
        )
    }
}

// MARK: - 1. Buttons

/// Spec §3.2.1 — five variants × four sizes, plus a disabled row.
struct ButtonsSection: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            GalleryGroup(
                title: "Variants × sizes",
                // T1.5f §4.1 — T1.5a's "does NOT grow" React-parity pin was overturned.
                note: "A focused button inverts to white on black, goes bold, grows to "
                    + "\(ZebraFocus.scaleButton)× and casts black @ 0.3 r15 y5, eased over "
                    + "\(ZebraMotion.controlDuration) s — the shipped CustomButton. Every size is "
                    + "28 pt now; the web's inert `scale-smooth` is REACT_DESIGN_DEBT §4. "
                    + "small/medium/large are all \(Int(ZebraLayout.controlHeight)) pt tall — the "
                    + "same height as a text field (owner, 2026-08-05) — and differ only in "
                    + "horizontal padding; icon is the one unpinned size."
            ) {
                VStack(alignment: .leading, spacing: Spacing.large) {
                    ForEach(ButtonStyleVariant.allCases, id: \.self) { variant in
                        HStack(alignment: .bottom, spacing: Spacing.medium) {
                            Text(variant.rawValue)
                                .zebraTextStyle(ZebraTypography.footnote)
                                .foregroundStyle(ZebraColors.textTertiary)
                                .frame(width: 120, alignment: .leading)
                            ForEach(ButtonSizeVariant.allCases, id: \.self) { size in
                                VStack(spacing: Spacing.xxSmall) {
                                    specimen(variant: variant, size: size, isEnabled: true)
                                    GalleryCaption(text: size.rawValue)
                                }
                            }
                        }
                    }
                }
            }

            GalleryGroup(
                title: "Disabled",
                note: "Medium size. A disabled button is not focusable at all on tvOS."
            ) {
                HStack(alignment: .bottom, spacing: Spacing.medium) {
                    ForEach(ButtonStyleVariant.allCases, id: \.self) { variant in
                        VStack(spacing: Spacing.xxSmall) {
                            specimen(variant: variant, size: .medium, isEnabled: false)
                            GalleryCaption(text: variant.rawValue)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func specimen(
        variant: ButtonStyleVariant,
        size: ButtonSizeVariant,
        isEnabled: Bool
    ) -> some View {
        if size == .icon {
            FocusableButton(variant: variant, size: size, isEnabled: isEnabled, action: {}) {
                Image(systemName: "play.fill")
            }
        } else {
            FocusableButton(
                variant.rawValue,
                variant: variant,
                size: size,
                isEnabled: isEnabled,
                action: {}
            )
        }
    }
}

// MARK: - 2. Text fields

/// Spec §3.2.2 — both variants in all three sizes, plus pre-filled and secure.
///
/// T1.5c §3.4: every specimen's caption carries its size, the minimum height its metrics promise
/// and the height it **actually** renders at, so the double-container regression is readable off
/// the screen rather than inferred.
struct TextFieldsSection: View {
    @State private var defaultSmall = ""
    @State private var defaultMedium = ""
    @State private var defaultLarge = ""
    @State private var outlineSmall = ""
    @State private var outlineMedium = ""
    @State private var outlineLarge = ""
    @State private var prefilled = "Pre-filled value"
    @State private var secret = "correct horse battery"

    private let fieldWidth: CGFloat = 460

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            GalleryGroup(
                title: "default",
                note: "Focus inverts the fill and eases over ZebraMotion.durationNormal (0.2 s). "
                    + "One shape only: the whole field is a single rounded rect at radius "
                    + "\(Int(ZebraTextField.cornerRadius)), and focus changes nothing outside it — "
                    + "no system plate, no lift, no growth. On tvOS, Select opens the system "
                    + "keyboard on its own full-screen surface — that is the platform, not a bug."
            ) {
                HStack(alignment: .bottom, spacing: Spacing.large) {
                    specimen("small", size: .small) {
                        ZebraTextField("small", text: $defaultSmall, variant: .default, size: .small)
                    }
                    specimen("medium", size: .medium) {
                        ZebraTextField("medium", text: $defaultMedium, variant: .default, size: .medium)
                    }
                }
                specimen("large", size: .large) {
                    ZebraTextField("large", text: $defaultLarge, variant: .default, size: .large)
                }
            }

            GalleryGroup(
                title: "outline",
                note: "Adds a ring outside the border while focused — white @ 0.2, not the 0.4 "
                    + "plan-card ring."
            ) {
                HStack(alignment: .bottom, spacing: Spacing.large) {
                    specimen("small", size: .small) {
                        ZebraTextField("small", text: $outlineSmall, variant: .outline, size: .small)
                    }
                    specimen("medium", size: .medium) {
                        ZebraTextField("medium", text: $outlineMedium, variant: .outline, size: .medium)
                    }
                }
                specimen("large", size: .large) {
                    ZebraTextField("large", text: $outlineLarge, variant: .outline, size: .large)
                }
            }

            GalleryGroup(title: "Pre-filled and secure") {
                HStack(alignment: .bottom, spacing: Spacing.large) {
                    specimen("pre-filled", size: .medium) {
                        ZebraTextField("placeholder", text: $prefilled)
                    }
                    specimen("secure", size: .medium) {
                        ZebraTextField("password", text: $secret, isSecure: true)
                    }
                }
            }
        }
    }

    private func specimen<Content: View>(
        _ caption: String,
        size: TextFieldSizeVariant,
        @ViewBuilder content: () -> Content
    ) -> some View {
        MeasuredFieldSpecimen(
            caption: caption,
            minHeight: size.metrics.height,
            width: fieldWidth,
            content: content()
        )
    }
}

/// Carries a specimen's rendered height up to its caption.
private struct MeasuredHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// One text-field specimen plus a caption reporting the height it actually rendered at.
///
/// `GeometryReader`-in-a-background rather than `onGeometryChange`, which needs macOS 15 while the
/// package still builds for macOS 14 to run `swift test` on the host.
private struct MeasuredFieldSpecimen<Content: View>: View {
    let caption: String
    let minHeight: CGFloat
    let width: CGFloat
    let content: Content

    @State private var measuredHeight: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxSmall) {
            content
                .frame(width: width)
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(key: MeasuredHeightKey.self, value: proxy.size.height)
                    }
                )
                .onPreferenceChange(MeasuredHeightKey.self) { height in
                    Task { @MainActor in measuredHeight = height }
                }
            GalleryCaption(text: captionText)
        }
    }

    private var captionText: String {
        let actual = measuredHeight > 0 ? "\(Int(measuredHeight.rounded()))" : "—"
        return "\(caption) · min \(Int(minHeight)) pt · actual \(actual) pt "
            + "· radius \(Int(ZebraTextField.cornerRadius))"
    }
}

// MARK: - 3. Card & toast

/// Spec §3.2.3.
struct CardAndToastSection: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            // T1.5d §4: the note reports which surface is actually rendering, so the owner can tell
            // native glass from the tvOS 18–25 material fallback without guessing from the pixels.
            // This is the surface every modal sits on, so it is the modal's glassiness too.
            GalleryGroup(
                title: "ZebraCard — \(Int(ZebraModalStyle.Width.medium.points)) pt",
                // T1.5f §4.3: r24, 2 pt white @ 0.3, black @ 0.5 r30 y15 — and the white @ 0.1 tint
                // is gone, because the shipped card is a plain material.
                note: "The surface every modal renders on — radius "
                    + "\(Int(ZebraCardAppearance.standard().cornerRadius)), a "
                    + "\(ZebraCardAppearance.standard().borderWidth) pt white @ "
                    + "\(ZebraCardAppearance.borderOpacity) edge on the fallback path. Fill: "
                    + (ZebraCardAppearance.usesNativeGlass
                        ? "native Liquid Glass (.glassEffect, tvOS 26+)."
                        : "plain `.ultraThinMaterial`, no tint, on tvOS 18–25.")
            ) {
                ZebraCard(maxWidth: ZebraModalStyle.Width.medium.points) {
                    cardContent
                }
            }

            GalleryGroup(title: "ZebraCard — \(Int(ZebraModalStyle.Width.large.points)) pt") {
                ZebraCard(maxWidth: ZebraModalStyle.Width.large.points) {
                    cardContent
                }
            }

            GalleryGroup(
                title: "ZebraToast",
                note: "Not focusable — an announcement, never a target. Surface: "
                    + (ZebraToastAppearance.usesNativeGlass
                        ? "native glass (.glassEffect, tvOS 26+)."
                        : "ultraThinMaterial + white @ 0.1 fallback (tvOS 18–25).")
            ) {
                VStack(alignment: .leading, spacing: Spacing.large) {
                    ZebraToast(message: "Saved")
                    ZebraToast(
                        message: "Your playlist is ready. Start watching movies, series and live TV."
                    )
                }
            }
        }
    }

    private var cardContent: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            ZebraCardTitle("Card title")
            ZebraCardDescription("Card description — text-sm in gray-400, the React CardDescription.")
            FocusableButton("Card action", variant: .primary, size: .medium) {}
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - 4. Shimmer

/// Spec §3.2.4.
struct ShimmerSection: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            GalleryGroup(
                title: "Shapes",
                // T1.5f §4.4 — a white shine over a surface @ 0.3 tile, 1 s easeInOut, radius 20.
                note: "A white shine (0.82/0.9/0.82) sweeping diagonally over a `surface` @ "
                    + "\(ShimmerStyle.baseOpacity) tile every \(ZebraMotion.shimmerDuration) s — the "
                    + "shipped ShimmerEffect, not React's dark 4 s gradient. Poster (240×360), title "
                    + "bar (160×40) and a circle via `.zebraShimmer()`."
            ) {
                HStack(alignment: .top, spacing: Spacing.xxLarge) {
                    VStack(spacing: Spacing.xSmall) {
                        ShimmerBox(
                            width: ZebraLayout.posterCardWidth,
                            height: ZebraLayout.posterCardHeight
                        )
                        GalleryCaption(text: "poster")
                    }
                    VStack(spacing: Spacing.xSmall) {
                        ShimmerBox(
                            width: PosterRowMetrics.titlePlaceholderWidth,
                            height: PosterRowMetrics.titlePlaceholderHeight
                        )
                        GalleryCaption(text: "title bar")
                    }
                    VStack(spacing: Spacing.xSmall) {
                        Circle()
                            .fill(ZebraColors.shimmerMid.opacity(ShimmerStyle.baseOpacity))
                            .frame(
                                width: ZebraLayout.personCardWidth,
                                height: ZebraLayout.personCardHeight
                            )
                            .zebraShimmer()
                            .clipShape(Circle())
                        GalleryCaption(text: "circle")
                    }
                }
            }

            GalleryGroup(
                title: "animated vs. static",
                note: "`animated` defaults to true even where React sets `no-animate` — that class "
                    + "is a webOS compositing workaround, not design intent."
            ) {
                HStack(alignment: .top, spacing: Spacing.xxLarge) {
                    VStack(spacing: Spacing.xSmall) {
                        ShimmerBox(
                            width: ZebraLayout.posterCardWidth,
                            height: ZebraLayout.posterCardHeight,
                            cornerRadius: CornerRadius.xxxLarge,
                            animated: true
                        )
                        GalleryCaption(text: "animated: true")
                    }
                    VStack(spacing: Spacing.xSmall) {
                        ShimmerBox(
                            width: ZebraLayout.posterCardWidth,
                            height: ZebraLayout.posterCardHeight,
                            cornerRadius: CornerRadius.xxxLarge,
                            animated: false
                        )
                        GalleryCaption(text: "animated: false")
                    }
                }
            }
        }
    }
}

// MARK: - 5. Modal

/// Spec §3.2.5 — the openers only; the modals themselves are hosted by `ComponentGalleryScreen`
/// so their scrim covers the whole screen.
struct ModalSection: View {
    let onPresentPlain: () -> Void
    let onPresentTextField: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xLarge) {
            GalleryGroup(
                title: "Presentation",
                // T1.5f §4.3 — the shipped entrance replaced T1.5a's fade + 2 % scale.
                note: "Enter: the card rises from the bottom on `springModal` "
                    + "(interpolatingSpring 170/15); the backdrop is plain `.ultraThinMaterial` at "
                    + "\(ZebraModalStyle.defaultScrimOpacity), not a black scrim. Exit: opacity only "
                    + "over \(ZebraModalStyle.exitDuration) s. Cancel autofocuses. Width is a screen "
                    + "fraction now — medium \(ZebraModalStyle.Width.medium.fraction), "
                    + "large \(ZebraModalStyle.Width.large.fraction)."
            ) {
                HStack(spacing: Spacing.medium) {
                    FocusableButton("Open modal", variant: .primary, action: onPresentPlain)
                    FocusableButton("Open modal with text field", action: onPresentTextField)
                }
            }
        }
    }
}

// MARK: - 6. Poster cards

/// Spec §3.2.6 — every shape side by side.
struct PosterCardsSection: View {
    var body: some View {
        GalleryGroup(
            title: "PosterShape",
            // T1.5f §4.5 — frame growth replaced the scales, and the two React quirks the old
            // caption advertised (the live card's snap, the person card's unfading glow) are gone.
            note: "Focus GROWS THE FRAME on `springCard` (0.3/0.7) — no card scales any more. "
                + "Radius 20, a permanent white @ 0.1 hairline that thickens 1→4 pt, no resting "
                + "scrim. Uniform across shapes; React's per-shape inconsistencies are now "
                + "REACT_DESIGN_DEBT §3."
        ) {
            HStack(alignment: .bottom, spacing: Spacing.xxLarge) {
                ForEach(Array(PosterShape.allCases.enumerated()), id: \.offset) { index, shape in
                    VStack(spacing: Spacing.xSmall) {
                        GalleryPosterButton(
                            shape: shape,
                            item: GalleryPosterItem(
                                id: 700 + index,
                                title: String(describing: shape),
                                imageURL: index == 0 ? GallerySampleData.remotePosterURLs.first : nil
                            )
                        )
                        GalleryCaption(text: String(describing: shape))
                    }
                }
            }
            .padding(.vertical, Spacing.xxLarge)
        }
    }
}

// MARK: - 7. Poster rows

/// Spec §3.2.7.
struct PosterRowsSection: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.large) {
            PosterRow(
                title: "Portrait — 12 items",
                items: GallerySampleData.portraitPosters,
                focusStop: PosterRowFocusStop(shape: .portrait)
            ) { item in
                GalleryPosterButton(shape: .portrait, item: item)
            }
            PosterRow(
                title: "Landscape — 8 items",
                items: GallerySampleData.landscapePosters,
                focusStop: PosterRowFocusStop(shape: .landscape)
            ) { item in
                GalleryPosterButton(shape: .landscape, item: item)
            }
            PosterRow(
                title: "People — 10 items",
                items: GallerySampleData.people,
                focusStop: PosterRowFocusStop(shape: .person)
            ) { item in
                GalleryPosterButton(shape: .person, item: item)
            }

            GalleryGroup(title: "RowShimmer — the loading rail") {
                RowShimmer()
            }

            GalleryGroup(title: "showsTitlePlaceholder: true, real cards") {
                PosterRow(
                    title: "ignored while the placeholder shows",
                    items: Array(GallerySampleData.portraitPosters.prefix(6)),
                    showsTitlePlaceholder: true,
                    focusStop: PosterRowFocusStop(shape: .portrait)
                ) { item in
                    GalleryPosterButton(shape: .portrait, item: item)
                }
            }
        }
    }
}

// MARK: - 8. Marquee

/// Spec §3.2.8 — only the focused item's title scrolls.
struct MarqueeSection: View {
    var body: some View {
        GalleryGroup(
            title: "Focus-gated scrolling",
            note: "Owner-confirmed design, not a workaround: an unfocused marquee does not even "
                + "measure. Move focus across the three and watch only one move."
        ) {
            HStack(alignment: .top, spacing: Spacing.xxLarge) {
                ForEach(GallerySampleData.marqueeItems) { item in
                    GalleryPosterButton(shape: .portrait, item: item, showsMarquee: true)
                }
            }
            .padding(.vertical, Spacing.xxLarge)
        }
    }
}
