import SwiftUI

/// Hex-string parsing for the palette in `ZebraColors`.
///
/// Deliberately total: there are no force-unwraps and no traps. An unparseable string
/// resolves to `HexColor.fallback` (opaque black, `#000000`) — see `Color.init(hex:opacity:)`.
/// Opaque black is chosen because the app shell is near-black (`ZebraColors.background`),
/// so a bad literal degrades into something invisible rather than a magenta flash on a TV.
enum HexColor {
    /// sRGB components in the 0...1 range. Non-linear (i.e. the same numbers as the hex bytes / 255).
    struct Components: Equatable, Sendable {
        let red: Double
        let green: Double
        let blue: Double
        let alpha: Double
    }

    /// Documented fallback for unparseable input: opaque black.
    static let fallback = Components(red: 0, green: 0, blue: 0, alpha: 1)

    /// Parses `#RGB`, `RGB`, `#RRGGBB`, `RRGGBB`, `#RRGGBBAA` and `RRGGBBAA`.
    /// Returns `nil` for anything else (wrong length, non-hex digits, empty string).
    static func components(from hex: String) -> Components? {
        var digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        digits = digits.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !digits.isEmpty else { return nil }
        guard digits.allSatisfy({ $0.isHexDigit }) else { return nil }

        switch digits.count {
        case 3:
            // `#abc` expands to `#aabbcc`, matching CSS.
            digits = digits.map { "\($0)\($0)" }.joined()
        case 6, 8:
            break
        default:
            return nil
        }

        guard let value = UInt32(digits, radix: 16) else { return nil }

        if digits.count == 8 {
            return Components(
                red: Double((value >> 24) & 0xFF) / 255,
                green: Double((value >> 16) & 0xFF) / 255,
                blue: Double((value >> 8) & 0xFF) / 255,
                alpha: Double(value & 0xFF) / 255
            )
        }
        return Components(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255,
            alpha: 1
        )
    }
}

public extension Color {
    /// Builds a color from a CSS-style hex string.
    ///
    /// Accepts `#RGB`, `#RRGGBB` and `#RRGGBBAA` (the leading `#` is optional).
    /// Unparseable input falls back to opaque black instead of trapping.
    ///
    /// - Parameters:
    ///   - hex: the hex string.
    ///   - opacity: multiplies any alpha carried by an 8-digit hex string. Defaults to `1`.
    init(hex: String, opacity: Double = 1) {
        let components = HexColor.components(from: hex) ?? HexColor.fallback
        self.init(
            .sRGB,
            red: components.red,
            green: components.green,
            blue: components.blue,
            opacity: components.alpha * opacity
        )
    }
}
