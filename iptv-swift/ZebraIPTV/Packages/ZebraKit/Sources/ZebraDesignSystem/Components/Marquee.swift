import SwiftUI

// MARK: - Geometry (the testable arithmetic)

/// The marquee's motion, as pure arithmetic (T1.5b §3.2).
public enum MarqueeGeometry {
    /// React's prop default is 40 px/s, but **all three call sites pass 50**, so 50 is the real
    /// default and the 40 never ships. Do not "restore" 40.
    public static let defaultSpeed: CGFloat = 50

    /// The gap between the two copies of the text — React puts `px-4` on each copy.
    public static let gap: CGFloat = Spacing.medium

    /// One full pass takes `textWidth / speed` seconds.
    ///
    /// A non-positive `speed` would divide by zero (or run backwards), so it returns **0**, which
    /// every caller reads as "do not scroll" — the safe, non-crashing degenerate value. Same for a
    /// non-positive width.
    public static func duration(textWidth: CGFloat, speed: CGFloat) -> TimeInterval {
        guard speed > 0, textWidth > 0 else { return 0 }
        return TimeInterval(textWidth / speed)
    }

    /// Scroll only when the text genuinely overflows. Equal widths do **not** scroll.
    public static func shouldScroll(textWidth: CGFloat, containerWidth: CGFloat) -> Bool {
        textWidth > containerWidth
    }

    /// How far the pair of copies travels: the width of one copy plus the gap, leftwards.
    /// Landing exactly there puts copy 2 where copy 1 started, which is what makes the loop seamless.
    public static func travel(textWidth: CGFloat, gap: CGFloat = gap) -> CGFloat {
        -(textWidth + gap)
    }
}

/// A resolved scroll animation: what the `body` hands to `withAnimation`.
public struct MarqueeMeasurement: Equatable, Sendable {
    public let duration: TimeInterval
    public let travel: CGFloat

    public init(duration: TimeInterval, travel: CGFloat) {
        self.duration = duration
        self.travel = travel
    }
}

/// What the marquee is doing right now.
///
/// ⚠️ `.inactive` **carries no measurement, and `resolve` returns it before reading any width.**
/// That is the whole point of the design (below), not an optimization someone may fold away: an
/// unfocused marquee does not measure, does not lay out a second copy, and does not animate.
public enum MarqueeState: Equatable, Sendable {
    /// Not focused. A plain, non-scrolling, non-truncating line. No measurement taken.
    case inactive
    /// Focused, widths not known yet (one frame).
    case measuring
    /// Focused but the text fits — nothing to reveal, so it sits still.
    case still
    /// Focused and overflowing.
    case scrolling(MarqueeMeasurement)

    /// `nil` for every state that has not measured or does not move.
    public var measurement: MarqueeMeasurement? {
        if case .scrolling(let measurement) = self { return measurement }
        return nil
    }

    /// The single decision point.
    ///
    /// `textWidth` / `containerWidth` are optional to model "not measured yet"; when `isActive` is
    /// `false` they are never read, so callers pass `nil` and skip measurement entirely.
    public static func resolve(
        isActive: Bool,
        textWidth: CGFloat?,
        containerWidth: CGFloat?,
        speed: CGFloat = MarqueeGeometry.defaultSpeed,
        gap: CGFloat = MarqueeGeometry.gap
    ) -> MarqueeState {
        guard isActive else { return .inactive }
        guard let textWidth, let containerWidth else { return .measuring }
        guard MarqueeGeometry.shouldScroll(textWidth: textWidth, containerWidth: containerWidth) else {
            return .still
        }
        let duration = MarqueeGeometry.duration(textWidth: textWidth, speed: speed)
        guard duration > 0 else { return .still }
        return .scrolling(
            MarqueeMeasurement(
                duration: duration,
                travel: MarqueeGeometry.travel(textWidth: textWidth, gap: gap)
            )
        )
    }
}

// MARK: - View

/// Text that scrolls **only while its item is focused**.
///
/// ⚠️ **This focus gate is deliberate design, owner-confirmed** (`skills/react-quirk-triage.md`),
/// not a webOS performance workaround: everything scrolling at once looks cluttered, and focus is
/// the signal that the user's attention is on that item — the one moment revealing a clipped title
/// is useful. Do not "improve" it into always-on or hover-driven, and do not restore measurement
/// while inactive.
///
/// The card owns no focus of its own, so `isActive` is passed in by whoever knows (focus-playbook
/// rule 1).
public struct Marquee: View {
    /// 50 px/s. See `MarqueeGeometry.defaultSpeed` for why it is not React's declared 40.
    public static let defaultSpeed = MarqueeGeometry.defaultSpeed
    /// 16 pt between the two copies — React's `px-4`.
    public static let gap = MarqueeGeometry.gap

    private let text: String
    private let isActive: Bool
    private let speed: CGFloat
    private let textStyle: ZebraTextStyle

    @State private var textWidth: CGFloat?
    @State private var containerWidth: CGFloat?
    @State private var offset: CGFloat = 0

    public init(
        _ text: String,
        isActive: Bool,
        speed: CGFloat = MarqueeGeometry.defaultSpeed,
        textStyle: ZebraTextStyle = ZebraTypography.bodyLarge
    ) {
        self.text = text
        self.isActive = isActive
        self.speed = speed
        self.textStyle = textStyle
    }

    /// The resolved state. While inactive the widths are not even consulted.
    public var state: MarqueeState {
        MarqueeState.resolve(
            isActive: isActive,
            textWidth: isActive ? textWidth : nil,
            containerWidth: isActive ? containerWidth : nil,
            speed: speed,
            gap: Self.gap
        )
    }

    public var body: some View {
        Group {
            if isActive {
                activeBody
            } else {
                // No GeometryReader, no preference key, no second copy: measurement is skipped
                // entirely, which is the design (see the type doc).
                line
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
    }

    /// One copy of the text: single line, natural width, never ellipsised — the container clips it
    /// (CSS `overflow: hidden`), it does not truncate with a "…".
    private var line: some View {
        Text(text)
            .zebraTextStyle(textStyle)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
    }

    private var activeBody: some View {
        let state = self.state
        return HStack(spacing: Self.gap) {
            line.background {
                GeometryReader { proxy in
                    Color.clear.preference(key: MarqueeTextWidthKey.self, value: proxy.size.width)
                }
            }
            // The second copy exists only while it is actually needed for the seamless loop.
            if state.measurement != nil {
                line
            }
        }
        .offset(x: offset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            GeometryReader { proxy in
                Color.clear.preference(key: MarqueeContainerWidthKey.self, value: proxy.size.width)
            }
        }
        .onPreferenceChange(MarqueeTextWidthKey.self) { width in
            if width > 0 { textWidth = width }
        }
        .onPreferenceChange(MarqueeContainerWidthKey.self) { width in
            if width > 0 { containerWidth = width }
        }
        // `initial: true` covers the frame in which the widths land. No other start delay.
        .onChange(of: state, initial: true) { _, newValue in
            restartAnimation(for: newValue)
        }
    }

    private func restartAnimation(for state: MarqueeState) {
        guard let measurement = state.measurement else {
            offset = 0
            return
        }
        offset = 0
        withAnimation(.linear(duration: measurement.duration).repeatForever(autoreverses: false)) {
            offset = measurement.travel
        }
    }
}

// MARK: - Measurement plumbing

private struct MarqueeTextWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct MarqueeContainerWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
