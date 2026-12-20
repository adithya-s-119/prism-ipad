import XCTest
@testable import PrismKit

final class PrismKitTests: XCTestCase {
    func testVersion() {
        XCTAssertEqual(PrismKit.version, "1.0.0")
    }
}
