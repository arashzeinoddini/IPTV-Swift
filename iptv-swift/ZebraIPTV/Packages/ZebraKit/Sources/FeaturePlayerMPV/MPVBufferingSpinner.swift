import SwiftUI

/// The player's loading state, as the Flutter player draws it.
///
/// Not a `ProgressView`: the system spinner is the platform's shape, and this one is the product's — a
/// faint full ring with a single white quarter arc riding it, an inner translucent disc, and a label
/// underneath. The Flutter player took it from the web client (`BufferingSpinner.tsx` via
/// `buffering_spinner.dart`), so all three platforms show the same thing while a stream is stalling.
///
/// Every number below is that file's: an 80 pt ring at stroke 4, a 48 pt inner disc at white 10%, a 32 pt
/// gap, and an 18 pt medium label.
public struct MPVBufferingSpinner: View {
    private let isRetrying: Bool
    private let retryCount: Int
    private let maxRetries: Int

    public init(isRetrying: Bool = false, retryCount: Int = 0, maxRetries: Int = 3) {
        self.isRetrying = isRetrying
        self.retryCount = retryCount
        self.maxRetries = maxRetries
    }

    public var body: some View {
        VStack(spacing: Metrics.gap) {
            ZStack {
                Circle()
                    .fill(.white.opacity(Metrics.innerOpacity))
                    .frame(width: Metrics.innerDiameter, height: Metrics.innerDiameter)

                ring
            }
            .frame(width: Metrics.ringDiameter, height: Metrics.ringDiameter)

            Text(label)
                .font(.system(size: Metrics.labelSize, weight: .medium))
                .foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var label: String {
        isRetrying ? "Retrying... (\(retryCount)/\(maxRetries))" : "Loading..."
    }

    /// **`TimelineView`, not a repeating `withAnimation`.**
    ///
    /// A `.repeatForever` rotation is attached to a transaction, so anything that re-renders this view
    /// while a stream stalls — and a stall re-renders constantly — restarts the spin, and it stutters.
    /// `TimelineView(.animation)` has no transaction at all: the angle is computed from the clock, so a
    /// re-render cannot disturb it. Same lesson as `ShimmerView`, and it cost three attempts there.
    private var ring: some View {
        TimelineView(.animation) { context in
            ZStack {
                Circle()
                    .stroke(.white.opacity(Metrics.trackOpacity), lineWidth: Metrics.stroke)

                // A quarter arc centred on 12 o'clock, which is the shape a CSS `border-t-white` makes.
                Circle()
                    .trim(from: 0, to: 0.25)
                    .stroke(.white, style: StrokeStyle(lineWidth: Metrics.stroke, lineCap: .butt))
                    // `trim` starts at 3 o'clock; -135° puts the arc's centre at the top.
                    .rotationEffect(.degrees(-135))
                    .rotationEffect(.degrees(Self.angle(at: context.date)))
            }
            .padding(Metrics.stroke / 2)
        }
    }

    /// One turn per second, linear — CSS `animate-spin`.
    static func angle(at date: Date) -> Double {
        let turns = date.timeIntervalSinceReferenceDate / Metrics.spinSeconds
        return turns.truncatingRemainder(dividingBy: 1) * 360
    }

    enum Metrics {
        /// `w-20` on the web, `80.responsive()` in Flutter.
        static let ringDiameter: CGFloat = 80
        /// `w-12`.
        static let innerDiameter: CGFloat = 48
        /// `border-4`.
        static let stroke: CGFloat = 4
        /// `mt-8`.
        static let gap: CGFloat = 32
        /// `text-lg`.
        static let labelSize: CGFloat = 18
        /// `border-white/20`.
        static let trackOpacity: Double = 0.2
        /// `bg-white/10`.
        static let innerOpacity: Double = 0.1
        /// `animate-spin`: 1s linear infinite.
        static let spinSeconds: TimeInterval = 1
    }
}
