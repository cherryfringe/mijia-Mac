import XCTest
@testable import MijiaLocal

final class MiioTokenTests: XCTestCase {
    func testRejectsDiscoveryPlaceholders() {
        XCTAssertFalse(MiioToken.isUsable(String(repeating: "f", count: 32)))
        XCTAssertFalse(MiioToken.isUsable(String(repeating: "0", count: 32)))
    }

    func testAcceptsNormalHexToken() {
        XCTAssertTrue(MiioToken.isUsable("0123456789abcdef0123456789abcdef"))
    }
}
