import SwiftUI
import XCTest
@testable import ZebraDesignSystem

/// **The P-FINAL-1 contract.**
///
/// The frozen Player currently reads seven values from the KMP `Spacing` / `CornerRadius` objects.
/// P-FINAL-1 replaces that import with `ZebraDesignSystem` and nothing else — no arithmetic changes,
/// no renames. These assertions are what keeps that swap purely mechanical: if one of them goes red,
/// the Player's layout has silently moved. Do not "update" a failing expectation here; fix the token.
///
/// Spec T1.4 §5, bullets 7–9.
final class PlayerTokenParityTests: XCTestCase {

    // MARK: - 7. The five Spacing values the Player consumes

    func testPlayerSpacingValuesAreByteIdentical() {
        XCTAssertEqual(Spacing.small, 12)
        XCTAssertEqual(Spacing.medium, 16)
        XCTAssertEqual(Spacing.large, 20)
        XCTAssertEqual(Spacing.xLarge, 24)
        XCTAssertEqual(Spacing.xxLarge, 32)
    }

    // MARK: - 8. The two CornerRadius values the Player consumes

    func testPlayerCornerRadiusValuesAreByteIdentical() {
        XCTAssertEqual(CornerRadius.medium, 8)
        XCTAssertEqual(CornerRadius.xLarge, 16)
    }

    // MARK: - 9. The three arithmetic sites the Player performs

    func testPlayerDerivedArithmeticStillProducesTheOldNumbers() {
        XCTAssertEqual(Spacing.xxLarge * 2, 64)
        XCTAssertEqual(Spacing.xLarge * 1.5, 36)
        XCTAssertEqual(Spacing.small / 2, 6)
    }
}
