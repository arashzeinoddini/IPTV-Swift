import SwiftUI
import Kingfisher

// MARK: - State (the testable decision)

/// Which of the three layers `LazyImageView` shows, resolved from the load state.
///
/// Pure value so the decision is unit-testable without a snapshot dependency
/// (T1.5a §2 testability rule, restated in T1.5b §2). The `body` only applies it.
public enum LazyImageContentLayer: Equatable, Sendable {
    /// The caller's `fallback` — `LazyImageFallbackTile`, in practice.
    case fallback
    /// The caller's `placeholder` (a `ShimmerBox` matching the card's shape), image at opacity 0.
    case placeholder
    /// The decoded image.
    case image
}

/// React's `useLazyImage` states, in **React's priority order** (T1.5b §3.1).
///
/// ⚠️ `.notVisible` maps to `.fallback`, **not** `.placeholder`. That is surprising but real: an
/// off-screen poster in the web app shows the grey fallback tile with its title, never the shimmer.
/// The shimmer is reserved for "we are actually fetching this right now". A test pins it.
public enum LazyImageState: Equatable, Sendable, CaseIterable {
    /// No URL or a decode failure. React clears `img.src` and sets `hasError`; the `<img>` is
    /// dropped from the tree entirely.
    case error
    /// Off-screen. The URL is never attached, so nothing is fetched.
    case notVisible
    /// Visible, URL attached, bytes in flight.
    case loading
    /// Decoded and on screen.
    case loaded

    /// The single source of truth for "what do I render".
    public var contentLayer: LazyImageContentLayer {
        switch self {
        case .error, .notVisible: return .fallback
        case .loading: return .placeholder
        case .loaded: return .image
        }
    }

    /// `true` while the URL should be attached — i.e. while a fetch may run.
    /// `.notVisible` and `.error` deliberately do not fetch.
    public var attachesURL: Bool {
        self == .loading || self == .loaded
    }

    /// React's priority ladder, verbatim: error/no-URL wins, then visibility, then load progress.
    public static func resolve(
        hasURL: Bool,
        isVisible: Bool,
        hasFailed: Bool,
        isLoaded: Bool
    ) -> LazyImageState {
        guard hasURL, !hasFailed else { return .error }
        guard isVisible else { return .notVisible }
        return isLoaded ? .loaded : .loading
    }
}

// MARK: - Appearance (the testable styling)

/// Everything `LazyImageView`'s `body` needs that is not a view.
///
/// ## T1.5f — the shipped `CachedImageView` (§4.7, ground rule 4)
///
/// Three React-parity pins were overturned here, all of them by the same file
/// (`Components/Images/CachedImageView.swift`, 16 use sites):
///
/// | | React (T1.5b) | shipped (now) |
/// |---|---|---|
/// | content mode | `.fit` — `object-contain`, letterbox | **`.fill`** — crop to the card |
/// | fade | none — `opacity-0` flipped with no transition | **0.25 s** |
/// | deadline | 5 s, then the error state | **none of ours** — Kingfisher's own |
public struct LazyImageAppearance: Equatable {
    /// **`.fill`** since T1.5f (`CachedImageView.swift:17`).
    ///
    /// ⚠️ T1.5b pinned `.fit` with a warning that `.fill` "would crop every non-3:2 poster, which is
    /// the single most visible way to get the feed wrong". That reasoning was about React's
    /// `object-contain`. The shipping app crops, and it is right to: the artwork it receives is
    /// poster-shaped, and letterboxing leaves grey bars inside every card. Do not re-pin `.fit`.
    public let contentMode: SwiftUI.ContentMode
    /// Cross-fade on decode — `.fade(duration: 0.25)` (`CachedImageView.swift:39`).
    public let fadeDuration: TimeInterval
    /// `false` ⇒ `cacheMemoryOnly(true)`. The shipped view keeps the **disk** cache on
    /// (`:38` passes `false` to `cacheMemoryOnly`), which is what makes a warm feed instant.
    public let usesDiskCache: Bool

    #if canImport(UIKit)
    /// The same fit, in UIKit's vocabulary — `ParallaxPosterImage` draws through a `UIImageView`.
    public var parallaxContentMode: UIView.ContentMode {
        contentMode == .fill ? .scaleAspectFill : .scaleAspectFit
    }
    #endif

    public init(contentMode: SwiftUI.ContentMode, fadeDuration: TimeInterval, usesDiskCache: Bool) {
        self.contentMode = contentMode
        self.fadeDuration = fadeDuration
        self.usesDiskCache = usesDiskCache
    }

    /// The app-wide image treatment.
    public static let standard = LazyImageAppearance(
        contentMode: SwiftUI.ContentMode.fill,
        fadeDuration: 0.25,
        usesDiskCache: true
    )

    /// `true` whenever `fadeDuration` is positive — kept as a name because that is the decision
    /// callers and tests actually ask about.
    public var fadesIn: Bool { fadeDuration > 0 }
}

// MARK: - Failure tile

/// The sanctioned "no image" tile: a `surface @ 0.4` rounded rect with a centred SF Symbol
/// (`CachedImageView.swift:59-72`).
///
/// This is `LazyImageView`'s default `fallback`. It is a separate public view because screens outside
/// the feed need the same tile (search results without a poster, an empty avatar) without going
/// through `LazyImageView`.
public struct LazyImageFallbackTile: View {
    /// `CachedImageView.swift:66-69` — the glyph box, not the tile.
    public static let symbolSize: CGFloat = 56
    /// `:60` — the tile radius, the same 20 every card uses.
    public static let cornerRadius: CGFloat = CornerRadius.xxLarge
    /// `:61` — the tile's alpha over `ZebraColors.surface`.
    public static let fillOpacity: Double = 0.4
    /// `:70` — the glyph is dimmer than the text it stands in for.
    public static let symbolOpacity: Double = 0.8
    /// `:16` — the shipped default failure image.
    public static let defaultSymbol = "photo"

    private let systemImage: String

    public init(systemImage: String = LazyImageFallbackTile.defaultSymbol) {
        self.systemImage = systemImage
    }

    public var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                .fill(ZebraColors.surface.opacity(Self.fillOpacity))

            Image(systemName: systemImage)
                .resizable()
                .scaledToFit()
                .frame(width: Self.symbolSize, height: Self.symbolSize)
                .foregroundStyle(ZebraColors.textSecondary.opacity(Self.symbolOpacity))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
    }
}

// MARK: - View

/// The app's remote image — the shipped `CachedImageView`, keeping React's `useLazyImage` state
/// ladder on top of it.
///
/// **Not ported** (T1.5b §3.1 / §6): the `IntersectionObserver` with `rootMargin: 300px` and
/// `threshold: 0.01`, its 800 ms safety timer, the 100 ms cached-image probe, the double-`rAF`
/// attach, and the `isIntersectionObserverSupported()` webOS-4 bail-out. All of that emulated
/// "only load what is nearly on screen", which `LazyHStack` does natively. The *visible*
/// consequence is kept: `isVisible` still exists and still selects the `.notVisible` state.
///
/// ## Kingfisher (T1.5f §4.7)
///
/// Backed by `KFImage`, not `AsyncImage`. The dependency is **sanctioned**: the app target already
/// links Kingfisher (`project.pbxproj` pins `upToNextMajorVersion` from 7.10.0, and `Package.swift`
/// takes the same range), 16 shipped views use it, and adopting the shipped view is what ground rule 4
/// asks for. It is declared on **`ZebraDesignSystem` only** — no other target may import it. This
/// supersedes T1.5b's "deliberately no image-caching dependency" note.
///
/// The 5 s deadline T1.5b enforced with a racing `Task.sleep` is **gone**, in favour of Kingfisher's
/// own request timeout and retry defaults. It was never a design value — it was React's, and racing
/// a timer against the loader is precisely the kind of thing a cache library already does properly.
/// Logged in T1.5f §7.
public struct LazyImageView<Placeholder: View, Fallback: View>: View {
    /// Exposed so callers and tests can reach the styling decisions without a snapshot.
    public let appearance: LazyImageAppearance

    private let url: URL?
    private let isVisible: Bool
    private let usesParallax: Bool
    private let placeholder: Placeholder
    private let fallback: Fallback

    /// Whether the focusable this image sits inside holds focus — see `ParallaxPosterImage.isFocused`.
    @Environment(\.isFocused) private var isFocused

    @State private var isLoaded = false
    @State private var hasFailed = false
    /// The decoded artwork, kept only when `usesParallax` — the system parallax is drawn by a
    /// `UIImageView` and there is no way to hand it a SwiftUI `Image`. Otherwise it stays `nil` and
    /// nothing in the ordinary path holds a second reference to the bitmap.
    ///
    /// `KFCrossPlatformImage` rather than `UIImage` so this file still compiles for macOS, where the
    /// package's tests run.
    @State private var loadedImage: KFCrossPlatformImage?

    /// - Parameters:
    ///   - isVisible: `false` renders the `fallback` and never attaches the URL. Defaults to `true`
    ///     so callers that do not do their own windowing behave correctly; `PosterRow`'s
    ///     `LazyHStack` already only materialises near-visible cells.
    /// - Parameters:
    ///   - usesParallax: draw the loaded artwork through `ParallaxPosterImage`, so it gets tvOS's own
    ///     focus tilt and sheen. Off by default: it costs a UIKit view per image and it is only right
    ///     for artwork that sits inside something focusable. The feed cards opt in; a static backdrop
    ///     or a person thumbnail has nothing to tilt about.
    public init(
        url: URL?,
        isVisible: Bool = true,
        usesParallax: Bool = false,
        @ViewBuilder placeholder: () -> Placeholder,
        @ViewBuilder fallback: () -> Fallback
    ) {
        self.url = url
        self.isVisible = isVisible
        self.usesParallax = usesParallax
        self.appearance = .standard
        self.placeholder = placeholder()
        self.fallback = fallback()
    }

    /// The resolved state — public so a host can react to it (and so tests do not have to guess).
    public var state: LazyImageState {
        LazyImageState.resolve(
            hasURL: url != nil,
            isVisible: isVisible,
            hasFailed: hasFailed,
            isLoaded: isLoaded
        )
    }

    public var body: some View {
        let state = self.state
        return ZStack {
            switch state.contentLayer {
            case .fallback:
                fallback
            case .placeholder, .image:
                imageLayer
            }
        }
        // Reset the load decision whenever the URL or visibility changes. No deadline is started —
        // Kingfisher owns the request's lifetime now.
        .onChange(of: LoadKey(url: url, isVisible: isVisible)) { _, _ in
            isLoaded = false
            hasFailed = false
            loadedImage = nil
        }
    }

    /// Either the system-drawn parallax image or the ordinary Kingfisher one.
    @ViewBuilder
    private var imageLayer: some View {
        #if canImport(UIKit)
        if usesParallax, let loadedImage {
            // Kingfisher has already loaded, cached and faded this in; from here the system draws it so
            // it can tilt. `.allowsHitTesting(false)` because a `UIImageView` inside a focusable button
            // must not become a focus item of its own.
            ParallaxPosterImage(
                image: loadedImage,
                contentMode: appearance.parallaxContentMode,
                // Read from the environment rather than passed in, so every existing caller keeps its
                // signature. The card's `ButtonStyle` reads the same key one level up.
                isFocused: isFocused
            )
            .allowsHitTesting(false)
        } else {
            kingfisherImage
        }
        #else
        kingfisherImage
        #endif
    }

    /// The shipped `KFImage` chain, in the shipped order (`CachedImageView.swift:31-42`).
    ///
    /// `placeholder` is handed to Kingfisher rather than stacked in an overlay: KFImage swaps it out
    /// itself, which is what the `.fade` transition animates between. The extra `isLoaded` /
    /// `hasFailed` state exists only to drive `state`, which callers read.
    private var kingfisherImage: some View {
        KFImage(url)
            .placeholder { placeholder }
            .onSuccess { result in
                isLoaded = true
                // Held only for the parallax path — see `loadedImage`.
                if usesParallax { loadedImage = result.image }
            }
            .onFailure { _ in hasFailed = true }
            .cacheMemoryOnly(!appearance.usesDiskCache)
            .fade(duration: appearance.fadeDuration)
            .resizable()
            .aspectRatio(contentMode: appearance.contentMode)
    }

    /// `onChange`'s identity. A struct rather than a tuple so it is `Equatable`.
    private struct LoadKey: Equatable {
        let url: URL?
        let isVisible: Bool
    }
}

public extension LazyImageView where Fallback == LazyImageFallbackTile {
    /// The common case: the shipped failure tile as the fallback.
    init(
        url: URL?,
        isVisible: Bool = true,
        usesParallax: Bool = false,
        fallbackSymbol: String = LazyImageFallbackTile.defaultSymbol,
        @ViewBuilder placeholder: () -> Placeholder
    ) {
        self.init(
            url: url,
            isVisible: isVisible,
            usesParallax: usesParallax,
            placeholder: placeholder
        ) {
            LazyImageFallbackTile(systemImage: fallbackSymbol)
        }
    }
}
