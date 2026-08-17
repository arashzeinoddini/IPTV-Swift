import SwiftUI
import XCTest
@testable import ZebraDesignSystem

/// `Color(hex:)` parsing and the palette's round-trip (spec T1.4 §5, bullets 10–12).
final class ColorHexTests: XCTestCase {

    private let tolerance = 0.01

    // MARK: - 10. Accepted forms

    func testParsesSixDigitFormWithAndWithoutHash() throws {
        let withHash = try XCTUnwrap(HexColor.components(from: "#121212"))
        let withoutHash = try XCTUnwrap(HexColor.components(from: "121212"))

        XCTAssertEqual(withHash, withoutHash)
        XCTAssertEqual(withHash.red, 18.0 / 255.0, accuracy: 0.0001)
        XCTAssertEqual(withHash.green, 18.0 / 255.0, accuracy: 0.0001)
        XCTAssertEqual(withHash.blue, 18.0 / 255.0, accuracy: 0.0001)
        XCTAssertEqual(withHash.alpha, 1, accuracy: 0.0001)

        XCTAssertEqual(Color(hex: "#121212"), Color(hex: "121212"))
    }

    func testParsesThreeDigitShorthandTheSameWayCssDoes() throws {
        // `#abc` expands to `#aabbcc`.
        let short = try XCTUnwrap(HexColor.components(from: "#abc"))
        let long = try XCTUnwrap(HexColor.components(from: "#aabbcc"))
        XCTAssertEqual(short, long)
        XCTAssertEqual(Color(hex: "#abc"), Color(hex: "#aabbcc"))

        // Uppercase is accepted too.
        XCTAssertEqual(HexColor.components(from: "#ABC"), long)
    }

    func testParsesEightDigitFormAsRgba() throws {
        let rgba = try XCTUnwrap(HexColor.components(from: "#ffffff80"))
        XCTAssertEqual(rgba.red, 1, accuracy: 0.0001)
        XCTAssertEqual(rgba.alpha, 128.0 / 255.0, accuracy: 0.0001)

        // A fully opaque 8-digit string is equivalent to its 6-digit form.
        XCTAssertEqual(Color(hex: "#ff0000ff"), Color(hex: "#ff0000"))

        // The `opacity:` argument multiplies the alpha carried by the string.
        let halfOfHalf = try XCTUnwrap(HexColor.components(from: "#ffffff80"))
        XCTAssertEqual(halfOfHalf.alpha * 0.5, 64.0 / 255.0, accuracy: 0.0001)
        XCTAssertEqual(Color(hex: "#ffffff", opacity: 0.25), Color(hex: "#ffffffff", opacity: 0.25))
    }

    // MARK: - 11. Invalid input degrades, never traps

    func testInvalidInputYieldsTheDocumentedFallbackWithoutCrashing() {
        let invalid = ["nope", "", "#", "#12", "#12345", "#1234567", "#12345g", "   ", "#zzzzzz"]

        for string in invalid {
            XCTAssertNil(HexColor.components(from: string), "\(string.debugDescription) must not parse")
            // Documented fallback: opaque black.
            XCTAssertEqual(Color(hex: string), Color(hex: "#000000"), "\(string.debugDescription) fallback")
        }

        XCTAssertEqual(HexColor.fallback, HexColor.Components(red: 0, green: 0, blue: 0, alpha: 1))
    }

    // MARK: - 12. Palette round-trip through RGBA components

    func testPaletteMembersRoundTripToTheirComponents() throws {
        // `gray400` = #a6a6a6 → 0xa6 / 255 = 0.6510…
        let gray400 = try XCTUnwrap(HexColor.components(from: "#a6a6a6"))
        XCTAssertEqual(gray400.red, 0.65, accuracy: tolerance)
        XCTAssertEqual(gray400.green, 0.65, accuracy: tolerance)
        XCTAssertEqual(gray400.blue, 0.65, accuracy: tolerance)
        XCTAssertEqual(ZebraColors.gray400, Color(hex: "#a6a6a6"))
        // `textTertiary` is documented as the same value as `gray400`.
        XCTAssertEqual(ZebraColors.textTertiary, ZebraColors.gray400)

        // `background` = #121212 → 0x12 / 255 = 0.0706…
        let background = try XCTUnwrap(HexColor.components(from: "#121212"))
        XCTAssertEqual(background.red, 0.07, accuracy: tolerance)
        XCTAssertEqual(background.green, 0.07, accuracy: tolerance)
        XCTAssertEqual(background.blue, 0.07, accuracy: tolerance)
        XCTAssertEqual(ZebraColors.background, Color(hex: "#121212"))

        // A non-gray, to prove the channels are not transposed: `red500` = #ef4444.
        let red500 = try XCTUnwrap(HexColor.components(from: "#ef4444"))
        XCTAssertEqual(red500.red, 0.94, accuracy: tolerance)
        XCTAssertEqual(red500.green, 0.27, accuracy: tolerance)
        XCTAssertEqual(red500.blue, 0.27, accuracy: tolerance)
        XCTAssertEqual(ZebraColors.red500, Color(hex: "#ef4444"))

        // `hoverScrim` is `gray700` (#4f4f4f) at 30%.
        XCTAssertEqual(ZebraColors.hoverScrim, Color(hex: "#4f4f4f", opacity: 0.3))
    }

    // MARK: - Resolved-color cross-check
    //
    // The assertions above test the parser directly. This one goes through SwiftUI's own
    // `Color.Resolved`, proving the components actually survive into the `Color` value.

    func testResolvedPaletteColorMatchesItsHex() throws {
        let resolved = ZebraColors.gray400.resolve(in: EnvironmentValues())
        XCTAssertEqual(Double(resolved.red), 0.65, accuracy: tolerance)
        XCTAssertEqual(Double(resolved.green), 0.65, accuracy: tolerance)
        XCTAssertEqual(Double(resolved.blue), 0.65, accuracy: tolerance)
        XCTAssertEqual(Double(resolved.opacity), 1, accuracy: tolerance)
    }
}
