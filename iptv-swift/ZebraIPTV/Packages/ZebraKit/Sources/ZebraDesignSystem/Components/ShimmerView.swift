import SwiftUI

// MARK: - Phase (the testable motion)

/// The shimmer's motion, extracted as pure arithmetic so it can be unit-tested (T1.5a §2).
///
/// ## T1.5f — retuned to the shipped shine (ground rule 4)
///
/// React slides a `background-position` from `200% 0` to `-200% 0` over a `200% 100%` background:
/// a **horizontal** translation of an oversized gradient. The shipped `ShimmerEffect`
/// (`ShimmerEffect.swift:6-7,94-101`) instead animates the gradient's own `startPoint` and
/// `endPoint` **diagonally**, from up-and-left of the tile to down-and-right of it, leaving the
/// gradient itself the size of the tile. That is why the shipped shine sweeps at an angle.
///
/// So `offset(at:width:)` and `travel(width:)` are gone: there is no offset any more, only two
/// interpolated `UnitPoint`s. The testable core survives in the same shape — pure functions of
/// `progress`.
public enum ShimmerPhase {

    /// `progress` 0 — `ShimmerEffect.swift:6`.
    public static let startPointBegin = UnitPoint(x: -1.8, y: -1.2)
    /// `progress` 1 — `ShimmerEffect.swift:99`.
    public static let startPointEnd = UnitPoint(x: 1, y: 1)
    /// `progress` 0 — `ShimmerEffect.swift:7`.
    public static let endPointBegin = UnitPoint(x: 0, y: -0.2)
    /// `progress` 1 — `ShimmerEffect.swift:100`.
    public static let endPointEnd = UnitPoint(x: 2.2, y: 2.2)

    /// The gradient's start point at a given animation `progress` (0…1).
    public static func startPoint(at progress: Double) -> UnitPoint {
        interpolate(from: startPointBegin, to: startPointEnd, progress: progress)
    }

    /// The gradient's end point at a given animation `progress` (0…1).
    public static func endPoint(at progress: Double) -> UnitPoint {
        interpolate(from: endPointBegin, to: endPointEnd, progress: progress)
    }

    /// Straight linear interpolation, clamped to 0…1 — SwiftUI never drives `progress` outside that
    /// range, and a caller doing arithmetic should not be able to send the shine off into space.
    ///
    /// The endpoints are returned **exactly**, not computed: `from + (to - from) * 1` is off by an
    /// ULP for these constants (`-1.8 + 2.8` is not `1.0`), and a shimmer whose resting endpoint is
    /// `0.9999999999999998` is indistinguishable on screen but impossible to assert against.
    public static func interpolate(from: UnitPoint, to: UnitPoint, progress: Double) -> UnitPoint {
        guard progress > 0 else { return from }
        guard progress < 1 else { return to }
        return UnitPoint(
            x: from.x + (to.x - from.x) * progress,
            y: from.y + (to.y - from.y) * progress
        )
    }
}

// MARK: - Style (the testable value)

/// Everything the shimmer's `body` needs. Pure, per T1.5a §2.
///
/// ⚠️ **T1.5f inverted the whole model.** The three gradient stops used to be *dark* — the tile was
/// the gradient. They are now **white**, and the gradient is a shine that is `mask`ed by the content
/// and drawn *over* a `baseColor` tile. See `standard(animated:)`.
public struct ShimmerStyle: Equatable, Sendable {
    /// The tile the shine travels over — `ZebraColors.shimmerMid` at `baseOpacity`.
    public let baseColor: Color
    /// White @ 0.82 (`ShimmerEffect.swift:18`).
    public let startColor: Color
    /// White @ 0.9 — the crest of the shine (`:19`).
    public let midColor: Color
    /// White @ 0.82 (`:20`).
    public let endColor: Color
    /// `ZebraMotion.shimmerDuration` — **1 s** linear, against React's 4 s linear. See `ShimmerGradient`.
    public let duration: TimeInterval
    /// `false` produces a static block: the gradient is drawn once and never animated.
    public let isAnimating: Bool

    public init(
        baseColor: Color,
        startColor: Color,
        midColor: Color,
        endColor: Color,
        duration: TimeInterval,
        isAnimating: Bool
    ) {
        self.baseColor = baseColor
        self.startColor = startColor
        self.midColor = midColor
        self.endColor = endColor
        self.duration = duration
        self.isAnimating = isAnimating
    }

    /// The shipped skeleton: a white shine over a `surface @ 0.3` tile
    /// (`ShimmerEffect.swift:17-21` + `ShimmerContentCard.swift:8-9`).
    public static func standard(animated: Bool) -> ShimmerStyle {
        ShimmerStyle(
            baseColor: ZebraColors.shimmerMid.opacity(baseOpacity),
            // The audited stop *colours*, multiplied by the mask alpha the shipped effect applies —
            // `Color(white: 0.82)` masked at 0.3 is white at 0.246, not white at 0.82.
            startColor: .white.opacity(edgeOpacity * baseOpacity),
            midColor: .white.opacity(crestOpacity * baseOpacity),
            endColor: .white.opacity(edgeOpacity * baseOpacity),
            duration: ZebraMotion.shimmerDuration,
            isAnimating: animated
        )
    }

    /// `ShimmerContentCard.swift:9` — the base tile's alpha.
    ///
    /// **It is also the shine's alpha, and missing that is what made the skeletons almost white**
    /// (owner, 2026-08-05: *"why are the shimmers so white?"*). The shipped effect is
    /// `LinearGradient(…).mask(content)` where `content` is the tile — and the tile is filled at `0.3`,
    /// so the mask's own alpha scales the whole gradient down with it. Ported without the mask, the
    /// audited stop colours became opacities and painted the tile white at 82–90 %.
    public static let baseOpacity: Double = 0.3
    /// `Color(white: 0.82)` — the shipped gradient's edge **colour**, before the mask (see `baseOpacity`).
    public static let edgeOpacity: Double = 0.82
    /// `Color(white: 0.9)` — the crest, same caveat.
    public static let crestOpacity: Double = 0.9

    /// What the shine actually paints, once the shipped mask has been applied: white at ~25 %.
    public static var effectiveEdgeOpacity: Double { edgeOpacity * baseOpacity }
    public static var effectiveCrestOpacity: Double { crestOpacity * baseOpacity }
}

// MARK: - Gradient

/// The travelling shine itself. Fills whatever it is placed in.
///
/// The shipped effect `mask`s the gradient with the content it decorates, which is what makes the
/// shine take the tile's silhouette. Here the receiver *is* the silhouette (`ShimmerBox` clips, and
/// `zebraShimmer()` overlays onto an already-shaped view), so the mask is the caller's clip.
public struct ShimmerGradient: View {
    public let style: ShimmerStyle

    public init(style: ShimmerStyle) {
        self.style = style
    }

    /// **No animation transaction exists here at all**, and that is the whole design.
    ///
    /// Two earlier versions drove a `@State progress` and animated it. Both leaked into layout, because
    /// an animation in SwiftUI attaches to a *change*, not to a property:
    ///
    /// 1. `withAnimation(…repeatForever) { progress = 1 }` in `onAppear` set the curve on the whole
    ///    transaction, so every layout change committed in that same pass inherited it — forever. On the
    ///    Person skeleton the two overview boxes slid in from the screen's edges and restarted every
    ///    cycle; on the Subscription page the title and the branded square rode it downward.
    /// 2. `.animation(_:value: progress)` fixed those, but it still animates *this view's* own geometry
    ///    whenever `progress` changes — and `progress` flips in the very frame the gradient is first
    ///    given a size, so each poster placeholder grew its width in from the left, on a loop. The
    ///    owner: *"the film shimmers take their width from the left, animated — I don't understand why
    ///    they should be animated at all."* They should not be. Nothing here should animate but the
    ///    paint.
    ///
    /// `TimelineView(.animation)` re-renders on the display link and hands us the time. The phase is
    /// arithmetic on that time, so there is no state, no transaction, and nothing for a layout change to
    /// be swept up into. A shimmer cannot move its own box because no animation is ever in flight.
    ///
    /// Linear by construction, which is also what a non-reversing loop needs: `truncatingRemainder`
    /// wraps 1 → 0 with constant velocity, where `easeInOut` decelerated to a stop and teleported back.
    /// React's is `shimmer 4s linear infinite` for the same reason; the duration stays ours.
    public var body: some View {
        Group {
            if style.isAnimating {
                TimelineView(.animation(paused: false)) { context in
                    gradient(at: Self.phase(at: context.date, duration: style.duration))
                }
            } else {
                gradient(at: 0)
            }
        }
        // Focus-playbook rule 4: skeletons are never focusable and never take a press.
        // React marks them `focusable: false`; on tvOS a plain view is already non-focusable,
        // so this only guards against a caller wrapping one in something interactive.
        .allowsHitTesting(false)
    }

    private func gradient(at progress: Double) -> some View {
        LinearGradient(
            colors: [style.startColor, style.midColor, style.endColor],
            startPoint: ShimmerPhase.startPoint(at: progress),
            endPoint: ShimmerPhase.endPoint(at: progress)
        )
    }

    /// Where the shine is at a given instant: the clock, wrapped to one cycle. Pure, so the loop is
    /// testable without a view and without waiting a second for it.
    ///
    /// Every shimmer on screen reads the same clock, so they sweep in step rather than each starting
    /// from wherever it happened to be mounted — which is what the shipped rows do and what a row of ten
    /// placeholders needs to look like one surface.
    public static func phase(at date: Date, duration: TimeInterval) -> Double {
        guard duration > 0 else { return 0 }
        let cycles = date.timeIntervalSinceReferenceDate / duration
        return cycles.truncatingRemainder(dividingBy: 1)
    }
}

// MARK: - Box

/// A rectangular placeholder — the shipped `ShimmerContentCard`: a `surface @ 0.3` tile with a white
/// shine sweeping diagonally across it once a second (T1.5f §4.4).
///
/// React has **no `Skeleton` component** — every placeholder there is a bare div carrying the
/// `.bg-shimmer` utility, so this is also the Swift consolidation of ~30 such divs.
///
/// ⚠️ **`animated` defaults to `true` everywhere, including poster-card and hero placeholders,
/// where React sets `no-animate`.** That class is a **webOS compositing workaround, not design
/// intent** (owner-confirmed 2026-08-04, MASTER_PLAN ground rule 3): ten animated gradients in one
/// feed row cost frames on weak TV hardware. Apple TV can afford them, so tvOS animates. The flag
/// stays for callers that genuinely want a static block. Do not "restore React parity" here.
public struct ShimmerBox: View {
    /// Exposed so tests can assert the animation decision without inspecting the view tree
    /// (T1.5a §5.14).
    public let style: ShimmerStyle

    private let width: CGFloat?
    private let height: CGFloat
    private let cornerRadius: CGFloat

    /// - Parameter cornerRadius: defaults to `CornerRadius.xxLarge` (**20**) since T1.5f §4.4 —
    ///   `ShimmerContentCard.swift:8` and every shipped card corner. Was 24.
    public init(
        width: CGFloat? = nil,
        height: CGFloat,
        cornerRadius: CGFloat = CornerRadius.xxLarge,
        animated: Bool = true
    ) {
        self.width = width
        self.height = height
        self.cornerRadius = cornerRadius
        self.style = .standard(animated: animated)
    }

    public var body: some View {
        // The `baseColor` tile is the skeleton; the white shine rides on top of it. (Pre-T1.5f the
        // fill was `startColor`, because the gradient itself was the dark tile.)
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(style.baseColor)
            .overlay { ShimmerGradient(style: style) }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .allowsHitTesting(false)
    }
}

public extension View {
    /// Paints the shimmer gradient over an arbitrary shape — use when `ShimmerBox`'s rounded
    /// rectangle is the wrong silhouette (a circle, a pill, a custom path).
    ///
    /// The gradient covers the receiver, so the receiver only has to define the shape; clip it
    /// yourself if it is not already clipped. See `ShimmerBox` for why `animated` defaults to
    /// `true` when React says otherwise.
    func zebraShimmer(animated: Bool = true) -> some View {
        overlay { ShimmerGradient(style: .standard(animated: animated)) }
            .allowsHitTesting(false)
    }
}
