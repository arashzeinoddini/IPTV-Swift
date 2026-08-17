import XCTest
@testable import ZebraCore

/// **The EPG's two string rules, and the four places they used to live.**
///
/// Provider EPG titles and descriptions are base64 (`useGetEpgQuery.ts:12-24`). `LiveEPGEntry.decode` is
/// the rule; the Live TV screen had **three more copies** of it in one file, and all three were missing
/// both guards asserted below. The clock formatter had two identical copies in the same file, each building
/// a `DateFormatter` per call inside a list.
///
/// Neither `LiveTVService` nor `LiveEPGEntry` had any tests, which is how three near-copies of a
/// five-line function drifted from the original without anything noticing.
final class LiveEPGDecodingTests: XCTestCase {

    // MARK: - decode

    func testItDecodesBase64() {
        XCTAssertEqual(LiveEPGEntry.decode("VGhlIE5pbmUgTydDbG9jayBOZXdz"), "The Nine O'Clock News")
    }

    /// **The guard the three copies were missing.** `Data(base64Encoded:)` without
    /// `.ignoreUnknownCharacters` rejects anything a provider has wrapped or padded, so a perfectly good
    /// title came back as base64 on screen.
    func testItDecodesBase64ThatCarriesWhitespaceOrLineBreaks() {
        XCTAssertEqual(LiveEPGEntry.decode("VGhlIE5pbmUgTydDbG9jayBOZXdz\n"), "The Nine O'Clock News")
        XCTAssertEqual(LiveEPGEntry.decode("VGhlIE5pbmUg\nTydDbG9jayBOZXdz"), "The Nine O'Clock News")
    }

    /// Plain text passes through: providers are inconsistent, and a title that was never encoded must not
    /// be mangled.
    func testItReturnsPlainTextUnchanged() {
        XCTAssertEqual(LiveEPGEntry.decode("Match of the Day"), "Match of the Day")
    }

    /// **The other guard the three copies were missing**, and the one that actually blanked rows.
    /// `"===="` decodes to zero bytes, `String(data:encoding:)` hands back `""`, and the row rendered
    /// empty — where the documented behaviour is to fall back to the raw value.
    func testADecodeThatYieldsNothingFallsBackToTheRawValue() {
        XCTAssertEqual(LiveEPGEntry.decode("===="), "====")
    }

    func testNilAndEmptyDecodeToEmpty() {
        XCTAssertEqual(LiveEPGEntry.decode(nil), "")
        XCTAssertEqual(LiveEPGEntry.decode(""), "")
    }

    // MARK: - clockTime

    func testClockTimeFormatsAUnixSecondsStringInTheViewersZone() {
        // 2024-01-01T12:34:00Z. The expectation is built the same way rather than hardcoded, because the
        // whole point of the formatter is that it renders in the *device's* zone.
        let expected: String = {
            let formatter = DateFormatter()
            formatter.dateFormat = "HH:mm"
            formatter.timeZone = .current
            return formatter.string(from: Date(timeIntervalSince1970: 1_704_112_440))
        }()

        XCTAssertEqual(LiveEPGEntry.clockTime("1704112440"), expected)
    }

    /// Providers send `""` and occasionally a word. Neither is a crash and neither is `00:00`.
    func testClockTimeReturnsANonNumberUnchanged() {
        XCTAssertEqual(LiveEPGEntry.clockTime(""), "")
        XCTAssertEqual(LiveEPGEntry.clockTime("unknown"), "unknown")
    }
}
