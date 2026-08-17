import XCTest
@testable import ZebraCore

/// S1a §6 bullet 17.
final class EmailValidatorTests: XCTestCase {
    func testEmptyInputAsksForAnEmail() {
        XCTAssertEqual(EmailValidator.validate(""), EmailValidator.emptyMessage)
    }

    func testWellFormedAddressesPass() {
        let valid = [
            "a@b.com",
            "a@b.co", // Two letters is the shortest TLD zod accepts.
            "first.last@sub.domain.co.uk",
            "user+tag@example.io",
            "u_1'x@my-host.example.com",
            // Long but legal.
            String(repeating: "a", count: 60) + "." + String(repeating: "b", count: 60)
                + "@" + String(repeating: "c", count: 60) + ".example.com"
        ]

        for email in valid {
            XCTAssertNil(EmailValidator.validate(email), email)
        }
    }

    func testMalformedAddressesAreRejected() {
        let invalid = [
            "a@b",           // no dot in the domain
            "a@b.c",         // zod's `.email()` requires a TLD of two or more letters
            "a@b.c1",        // …and a letters-only one
            "a b@c.com",     // whitespace
            "a@ b.com",
            "a@b.com ",
            " a@b.com",
            "a@@b.com",      // two `@`
            ".a@b.com",      // leading dot in the local part
            "a.@b.com",      // trailing dot in the local part
            "a@b..com",      // consecutive dots
            "a..b@c.com",
            "a@.b.com",      // leading dot in the domain
            "a@b.com.",      // trailing dot in the domain
            "@b.com",        // empty local part
            "a@",
            "plainaddress"
        ]

        for email in invalid {
            XCTAssertEqual(EmailValidator.validate(email), EmailValidator.invalidMessage, email)
        }
    }

    func testEmptinessIsCheckedOnTheRawStringWithoutTrimming() {
        // The web client's `min(1)` runs on the raw value, so whitespace is "not empty" — and then
        // fails the shape check instead.
        XCTAssertEqual(EmailValidator.validate("   "), EmailValidator.invalidMessage)
    }
}
