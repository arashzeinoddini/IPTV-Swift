import XCTest
@testable import ZebraCore

/// `LenientDate` / `LenientBool` (spec T1.2 §6, bullets 11, 12).
final class LenientParsingTests: XCTestCase {
    // MARK: - 11. String dates

    func testParseStringDates() {
        XCTAssertEqual(
            LenientDate.parse("2026-01-12T18:33:27.628Z"),
            Date(timeIntervalSince1970: 1_768_242_807.628)
        )
        XCTAssertEqual(
            LenientDate.parse("2026-01-01T00:00:00Z"),
            Date(timeIntervalSince1970: 1_767_225_600)
        )
        // All-digit strings are unix seconds, matching the web client's `Number(value) * 1000`.
        XCTAssertEqual(LenientDate.parse("1799856714"), Date(timeIntervalSince1970: 1_799_856_714))

        XCTAssertNil(LenientDate.parse(""))
        XCTAssertNil(LenientDate.parse(nil))
        XCTAssertNil(LenientDate.parse("not a date"))
    }

    // MARK: - 12. Numeric dates

    func testParseUnixDates() {
        XCTAssertEqual(LenientDate.parse(unix: 1_768_320_714), Date(timeIntervalSince1970: 1_768_320_714))
        XCTAssertEqual(LenientDate.parse(unix: 1_799_856_714_000), Date(timeIntervalSince1970: 1_799_856_714))
        XCTAssertNil(LenientDate.parse(unix: nil))
    }

    func testIsoStringRoundTripsThroughParse() throws {
        let date = Date(timeIntervalSince1970: 1_768_320_714)

        let text = LenientDate.isoString(from: date)

        XCTAssertTrue(text.hasSuffix("Z"), text)
        XCTAssertEqual(LenientDate.parse(text), date)
    }

    // MARK: - LenientBool

    func testLenientBoolAcceptsStringsAndRejectsEverythingElse() {
        XCTAssertEqual(LenientBool.parse("true"), true)
        XCTAssertEqual(LenientBool.parse("false"), false)
        XCTAssertEqual(LenientBool.parse("TRUE"), true)
        XCTAssertNil(LenientBool.parse("1"))
        XCTAssertNil(LenientBool.parse(""))
        XCTAssertNil(LenientBool.parse(nil))
    }
}
