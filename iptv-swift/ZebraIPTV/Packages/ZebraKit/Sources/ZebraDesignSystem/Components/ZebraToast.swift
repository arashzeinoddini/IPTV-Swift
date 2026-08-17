import SwiftUI

/// The toast's resolved geometry and colors. Pure, per T1.5a §2.
public struct ZebraToastAppearance: Equatable, Sendable {
    public let width: CGFloat
    public let height: CGFloat
    /// ⚠️ **56 is a literal, not a token.** `CornerRadius.giant` is 40 and the next step up does not
    /// exist; adding a member to `CornerRadius` for one component is not worth polluting the scale
    /// (spec T1.5a §3.7 explicitly says do not change `CornerRadius`). Recorded in §6.
    public let cornerRadius: CGFloat
    /// `bg-white/10` + a light blur. Since T1.5d this is the **fallback** tint only: it is painted
    /// over `.ultraThinMaterial` on tvOS 18–25, while tvOS 26+ uses native glass, which supplies
    /// its own tint. The value is unchanged so the fallback is not degraded.
    public let fill: Color
    public let borderColor: Color
    public let borderWidth: CGFloat
    public let horizontalPadding: CGFloat
    /// The white circle behind the checkmark.
    public let iconDiameter: CGFloat
    /// The checkmark glyph itself.
    public let iconGlyphSize: CGFloat
    /// Gap between the icon chip and the message.
    public let iconSpacing: CGFloat
    public let messageStyle: ZebraTextStyle
    public let messageColor: Color
    /// React clamps the message to two lines.
    public let messageLineLimit: Int

    public init(
        width: CGFloat,
        height: CGFloat,
        cornerRadius: CGFloat,
        fill: Color,
        borderColor: Color,
        borderWidth: CGFloat,
        horizontalPadding: CGFloat,
        iconDiameter: CGFloat,
        iconGlyphSize: CGFloat,
        iconSpacing: CGFloat,
        messageStyle: ZebraTextStyle,
        messageColor: Color,
        messageLineLimit: Int
    ) {
        self.width = width
        self.height = height
        self.cornerRadius = cornerRadius
        self.fill = fill
        self.borderColor = borderColor
        self.borderWidth = borderWidth
        self.horizontalPadding = horizontalPadding
        self.iconDiameter = iconDiameter
        self.iconGlyphSize = iconGlyphSize
        self.iconSpacing = iconSpacing
        self.messageStyle = messageStyle
        self.messageColor = messageColor
        self.messageLineLimit = messageLineLimit
    }

    /// Whether the toast renders on SwiftUI's **native glass** rather than the material fallback.
    ///
    /// T1.5d §4. The SDK in use is `AppleTVSimulator26.5`, whose `SwiftUICore` declares
    /// `glassEffect(_:in:)` as `@available(iOS 26.0, macOS 26.0, tvOS 26.0, watchOS 26.0, *)` — so
    /// glass **does** exist for tvOS — but the deployment target is tvOS 18, so the call has to be
    /// gated at runtime. This flag is the gate's answer, exposed so a test can assert that the
    /// branch the body takes is the branch the platform actually supports.
    ///
    /// The availability list here and the one in `ZebraToast.surface` must stay identical; if they
    /// drift, `testToastGlassFlagMatchesAvailability` fails. macOS is listed because the package
    /// declares it as a platform (that is how `swift test` runs on the host) and the `*` in
    /// `#available(tvOS 26.0, *)` would otherwise read as "available" there, failing to compile
    /// against the macOS 14 deployment target. The list names exactly the platforms in
    /// `Package.swift`, so adding one later is a compile error rather than a silent wrong branch.
    public static var usesNativeGlass: Bool {
        if #available(tvOS 26.0, macOS 26.0, *) {
            return true
        } else {
            return false
        }
    }

    /// React `CheckToast`.
    public static let standard = ZebraToastAppearance(
        width: 352,
        height: 88,
        cornerRadius: 56,
        fill: .white.opacity(0.1),
        borderColor: .white.opacity(0.2),
        borderWidth: 1,
        horizontalPadding: Spacing.xLarge,
        iconDiameter: 24,
        iconGlyphSize: 16,
        iconSpacing: Spacing.medium,
        // `controlLarge` is semibold; the toast is bold, so the weight is re-bound here.
        messageStyle: ZebraTextStyle(
            font: .system(size: 20, weight: ZebraTypography.Weight.bold),
            lineHeight: 28,
            size: 20
        ),
        messageColor: ZebraColors.textPrimary,
        messageLineLimit: 2
    )
}

/// React `CheckToast` — the **visual only**. Presentation, queueing and dismissal are a later
/// slice; the timing constants live here so the presenter has one place to read them from.
///
/// Not focusable: a toast is an announcement, never a target.
public struct ZebraToast: View {
    /// How long a toast stays on screen.
    public static let displayDuration: TimeInterval = 5
    /// `slide-in-right` / `slide-out-right`. The presenter (later slice) owns the actual transition;
    /// React positions the toast top-trailing.
    public static let slideDuration: TimeInterval = 0.3

    public static let appearance = ZebraToastAppearance.standard

    private let message: String

    public init(message: String) {
        self.message = message
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Self.appearance.cornerRadius, style: .continuous)
    }

    public var body: some View {
        surface.allowsHitTesting(false)
    }

    /// The message row, before any background. Identical on both rendering paths, so the glass swap
    /// cannot move a single point of the 352 × 88 layout.
    private var content: some View {
        HStack(spacing: Self.appearance.iconSpacing) {
            checkChip
            Text(message)
                .zebraTextStyle(Self.appearance.messageStyle)
                .foregroundStyle(Self.appearance.messageColor)
                .lineLimit(Self.appearance.messageLineLimit)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, Self.appearance.horizontalPadding)
        .frame(width: Self.appearance.width, height: Self.appearance.height)
    }

    /// T1.5d §4 — native glass where the OS has it, today's material stack everywhere else.
    ///
    /// The availability list must match `ZebraToastAppearance.usesNativeGlass` exactly; a test
    /// pins that. The `else` branch is byte-for-byte the pre-T1.5d rendering — `.ultraThinMaterial`
    /// under white @ 0.1, border, clip — because the spec forbids degrading the fallback.
    ///
    /// The 1 pt white @ 0.2 border is kept on **both** paths: it is part of the tested appearance
    /// value, and `strokeBorder` draws inside the shape, so it neither fights the glass's own edge
    /// treatment nor changes the footprint.
    @ViewBuilder
    private var surface: some View {
        if #available(tvOS 26.0, macOS 26.0, *) {
            content
                // Clip *before* the glass, not after: the fallback's trailing `clipShape` exists to
                // keep content inside the 56 pt corners, and doing it here reproduces that without
                // putting a clip over the glass layer's own edge rendering.
                .clipShape(shape)
                .glassEffect(.regular, in: shape)
                .overlay {
                    shape.strokeBorder(
                        Self.appearance.borderColor,
                        lineWidth: Self.appearance.borderWidth
                    )
                }
        } else {
            content
                .background {
                    shape
                        .fill(.ultraThinMaterial)
                        .overlay { shape.fill(Self.appearance.fill) }
                }
                .overlay {
                    shape.strokeBorder(
                        Self.appearance.borderColor,
                        lineWidth: Self.appearance.borderWidth
                    )
                }
                .clipShape(shape)
        }
    }

    private var checkChip: some View {
        Circle()
            .fill(ZebraColors.invertedFill)
            .frame(width: Self.appearance.iconDiameter, height: Self.appearance.iconDiameter)
            .overlay {
                Image(systemName: "checkmark")
                    .font(.system(size: Self.appearance.iconGlyphSize, weight: .heavy))
                    .foregroundStyle(ZebraColors.textOnInverted)
            }
    }
}
