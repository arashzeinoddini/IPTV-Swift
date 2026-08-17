import SwiftUI
import ZebraDesignSystem

// MARK: - The cover, which never blanks

/// One cover image that keeps the previous one on screen until the next has decoded.
///
/// S2 §4.4 asks for the shipped treatment; the owner's harder requirement is §4.3.2 — **the hero must
/// never blank once it has content.** `HomeViewModel` guarantees that for the *text*; this guarantees it
/// for the artwork, which is the other half a viewer would notice.
///
/// The mechanism is the previous URL as the *placeholder*: `LazyImageView` hands its placeholder to
/// Kingfisher, which shows it until the new image is ready, and the previous cover is already in
/// Kingfisher's **disk** cache (`LazyImageAppearance.standard.usesDiskCache`), so it renders instantly.
/// The result is a straight cross-fade with no hole in between, and no timers racing the loader.
///
/// The shipped `BackgroundImageView` instead uses `.id(url)` + `.transition(.opacity)` +
/// `.animation(value: url)` (`BackgroundImageView.swift:56-58, 98-102, 136`), which cross-fades for a
/// fixed 0.4 s whether or not the new image has arrived. This is the same idea without the deadline.
/// Note the `.id` there is on an **image layer**, not on the hero's text — that distinction is the whole
/// of §4.3.3.
/// The hero's skeleton, as a view rather than an inline pair.
///
/// **Not `ShimmerBox`.** That hard-sets its own size with `.frame(width:height:)`, and this is the one
/// skeleton in the app with no size to give it — it fills whatever the backdrop is. It was once written
/// as `ShimmerBox(height: 0)` inside a `maxHeight: .infinity` frame, which only enlarges the container:
/// the box stayed 0 pt tall and the cover shimmer was never once visible.
///
/// Extracted because two places need it now — the explicit `.loading` source, and the gap
/// `HeroCoverImage` used to leave.
public struct HeroShimmerFill: View {
    public init() {}

    public var body: some View {
        Rectangle()
            .fill(HeroBackdropView.loadingStyle.baseColor)
            .overlay { ShimmerGradient(style: HeroBackdropView.loadingStyle) }
    }
}

public struct HeroCoverImage: View {
    public let url: URL?

    @State private var previousURL: URL?

    public init(url: URL?) {
        self.url = url
    }

    public var body: some View {
        LazyImageView(url: url) {
            // **The placeholder is the shimmer, unless there is a previous cover to hold.**
            //
            // It was `Color.clear` in both branches, so the hero on a *first* load — nothing behind it
            // yet — went shimmer, then **blank**, then picture: the shimmer stopped the moment the URL
            // was known, which is well before the artwork arrives. That is the gap the owner asked
            // about, and it is here rather than on any one screen because Home, Details and Person all
            // draw their backdrop through this view.
            //
            // Holding the previous cover still wins where there is one: swapping straight from one
            // picture to a shimmer is a flash, and the old picture is a better guess at what is coming
            // than a grey rectangle.
            if let previousURL, previousURL != url {
                LazyImageView(url: previousURL) {
                    HeroShimmerFill()
                } fallback: {
                    HeroShimmerFill()
                }
            } else {
                HeroShimmerFill()
            }
        } fallback: {
            // Never the grey "no image" tile here — an empty hero backdrop is the app's background,
            // not a broken thumbnail.
            Color.clear
        }
        .onChange(of: url) { oldValue, _ in
            previousURL = oldValue
        }
    }
}

// MARK: - What the backdrop is a picture of

/// The hero backdrop's subject, derived from `HeroMode` and nothing else.
///
/// The two cases are the two halves of `HeroMode`, which is what makes "a header card always has a
/// backdrop" true *by construction*: there is no third state in which the hero can be showing a card
/// and asking for artwork that does not exist.
public enum HeroBackdropSource: Equatable, Sendable {
    /// Every header-card state. React does the same — `PublicHero` is the only hero that renders a
    /// card, and it paints `./public-backdrop.png` unconditionally (`PublicHero.tsx:124-139`).
    case defaultBackdrop
    /// The subject's cover; `nil` while there is no subject yet (loading, or focus has not landed).
    case cover(URL?)
    /// **Nothing to show yet, and something is on its way** — the artwork's own skeleton. Pairs with the
    /// text column's shimmer so the whole hero loads as one thing: the owner asked for the hero to keep
    /// shimmering until its data lands, *"and the cover image in the hero needs a shimmer too."*
    case loading
}

// MARK: - The backdrop

/// The hero's artwork: a blurred, left-masked copy of the cover filling the screen, with the sharp cover
/// laid over the top-right corner behind faded edges.
///
/// Four layers, bottom to top, matching the shipped `BackgroundImageView`'s composition
/// (`BackgroundImageView.swift:14-31`):
///
/// 1. the cover, full-bleed and blurred — the "same cover rendered blurred in the background" of §4.4;
/// 2. a dark scrim over it (see `ZebraLayout.heroBackdropScrimOpacity` for why it is not a
///    `UIVisualEffectView`);
/// 3. the **black mask on the left**, so the text column stays legible over any artwork;
/// 4. the sharp cover tile, top-right, with **faded edges** on its leading and bottom sides.
///
/// A header card gets the same four layers over `defaultImage` instead of a remote cover, so the card
/// never sits on bare background. React paints the same file in the same slot but without the blurred
/// copy — `PublicHero` renders no `BackgroundFader`, only the masked cover (`PublicHero.tsx:124-139`).
/// Reusing the full treatment here is deliberate: on tvOS the card is the *hero*, not a page header, and
/// splitting the composition by state would be the only place in the app where it differs.
public struct HeroBackdropView: View {
    public let source: HeroBackdropSource
    /// The bundled default backdrop, supplied by the host (the package cannot reach the app's asset
    /// catalog — see `HomeScreen`'s seams). `nil` degrades to the plain background, exactly as a
    /// missing cover does.
    public let defaultImage: Image?

    public init(source: HeroBackdropSource, defaultImage: Image? = nil) {
        self.source = source
        self.defaultImage = defaultImage
    }

    public var body: some View {
        GeometryReader { geometry in
            let artworkWidth = geometry.size.width * ZebraLayout.heroArtworkWidthFraction
            let artworkHeight = artworkWidth / ZebraLayout.heroArtworkAspectRatio

            ZStack(alignment: .topTrailing) {
                blurredFill(in: geometry.size)
                leftMask
                artwork(width: artworkWidth, height: artworkHeight)
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topTrailing)
        }
        .background(ZebraColors.background)
        .ignoresSafeArea()
        // Purely decorative: it must never take focus or a press away from a card.
        .allowsHitTesting(false)
    }

    /// The skeleton's style, shared by both layers so they cannot drift.
    /// Shared with `HeroShimmerFill`.
    public static let loadingStyle = ShimmerStyle.standard(animated: true)

    /// One picture, used by both the blurred fill and the sharp tile — the whole point of the
    /// composition is that they are the same image.
    @ViewBuilder
    private var picture: some View {
        switch source {
        case .defaultBackdrop:
            if let defaultImage {
                defaultImage
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Color.clear
            }
        case let .cover(url):
            HeroCoverImage(url: url)
        case .loading:
            // The artwork's skeleton. `animated: false` for the blurred fill would be wrong — both
            // layers are the same picture, so both shimmer, and at the blur radius the fill's own
            // movement is invisible anyway.
            //
            // **Not `ShimmerBox`, and that is not a style choice.** `ShimmerBox` hard-sets its own size
            // with `.frame(width:height:)`, and this is the one skeleton in the app with no height to give
            // it — it fills whatever the backdrop is. It was built as `ShimmerBox(height: 0)` wrapped in a
            // `maxHeight: .infinity` frame, which only enlarges the *container*: the box itself stayed 0 pt
            // tall, so the cover shimmer has never once been visible, on this screen or on Home. The owner,
            // after it was wired to the right condition and still did not appear: *"the cover shimmer
            // doesn't seem to have been added to the hero."*
            //
            // Same two layers as `ShimmerBox` — the base tile with the shine over it — at the same style,
            // sized by the parent instead of by itself.
            HeroShimmerFill()
        }
    }

    // MARK: Layer 1 + 2

    private func blurredFill(in size: CGSize) -> some View {
        picture
            .frame(width: size.width, height: size.height)
            .blur(radius: ZebraLayout.heroBackdropBlurRadius)
            .clipped()
            .overlay(Color.black.opacity(ZebraLayout.heroBackdropScrimOpacity))
    }

    // MARK: Layer 3

    /// The falloff from `BackgroundImageView.swift:148-152`, at the amplitude
    /// `ZebraLayout.heroLeftMaskEdgeOpacity` derives. An **overlay**, not a `.mask` — it paints black
    /// over the blurred copy rather than cutting it out, which is what lets the artwork on top still
    /// read at the right-hand edge.
    ///
    /// The leading stop used to be opaque `.black`, which composited with the scrim to a near-total
    /// black exactly where the sidebar's glass sits. Read `ZebraLayout.heroBackdropArtworkFloor` before
    /// changing any of these three numbers — they are tuned for that glass, not for their own sake.
    private var leftMask: some View {
        LinearGradient(
            stops: [
                .init(color: .black.opacity(ZebraLayout.heroLeftMaskEdgeOpacity), location: 0),
                .init(
                    color: .black.opacity(ZebraLayout.heroLeftMaskMidOpacity),
                    location: ZebraLayout.heroLeftMaskMidStop
                ),
                .init(color: .clear, location: 1)
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    // MARK: Layer 4

    /// The sharp tile, flush to the top-right corner, dissolving into the backdrop on its leading and
    /// bottom edges — the "cover with faded edges" of §4.4. Two chained masks with identical stops, as
    /// the shipped view does (`BackgroundImageView.swift:86-97` and `:113-129`).
    private func artwork(width: CGFloat, height: CGFloat) -> some View {
        picture
            .frame(width: width, height: height)
            .clipped()
            .mask(edgeFade(startPoint: .leading, endPoint: .trailing))
            .mask(edgeFade(startPoint: .bottom, endPoint: .top))
    }

    private func edgeFade(startPoint: UnitPoint, endPoint: UnitPoint) -> some View {
        LinearGradient(
            stops: [
                .init(color: .clear, location: 0),
                .init(color: .black, location: ZebraLayout.heroArtworkFadeStop),
                .init(color: .black, location: 1)
            ],
            startPoint: startPoint,
            endPoint: endPoint
        )
    }
}
