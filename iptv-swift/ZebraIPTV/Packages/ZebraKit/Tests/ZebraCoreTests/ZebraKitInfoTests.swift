import XCTest
@testable import ZebraCore

final class ZebraKitInfoTests: XCTestCase {
    func testVersionIsExpected() {
        XCTAssertEqual(ZebraKitInfo.version, "0.1.0")
    }
}
