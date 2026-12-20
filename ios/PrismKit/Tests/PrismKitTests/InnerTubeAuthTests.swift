import XCTest
@testable import PrismKit

final class InnerTubeAuthTests: XCTestCase {
    func testSapisidHashUsesSapisidCookie() {
        let hash = InnerTubeClient.sapisidHash(cookieHeader: "SAPISID=abc123; HSID=x", timestamp: 1700000000)
        XCTAssertEqual(hash, "SAPISIDHASH 1700000000_597a8411c1c01f9c14cea84b6ec377b76d93be6e")
    }

    func testSapisidHashFallsBackToSecure3Papisid() {
        let hash = InnerTubeClient.sapisidHash(
            cookieHeader: "SID=y; __Secure-3PAPISID=papisid9",
            timestamp: 1700000000
        )
        XCTAssertEqual(hash, "SAPISIDHASH 1700000000_007df96020d24d8f319b89e3c8d36d758668b5ae")
    }

    func testSapisidHashNilWithoutAuthCookie() {
        XCTAssertNil(InnerTubeClient.sapisidHash(cookieHeader: "HSID=x; PREF=en", timestamp: 1700000000))
        XCTAssertNil(InnerTubeClient.sapisidHash(cookieHeader: "", timestamp: 1700000000))
    }

    func testRegionAndLanguageNormalization() {
        XCTAssertEqual(InnerTubeClient.normalizedRegion(" in "), "IN")
        XCTAssertEqual(InnerTubeClient.normalizedRegion("india"), "US")
        XCTAssertEqual(InnerTubeClient.normalizedLanguage(" hi "), "hi")
        XCTAssertEqual(InnerTubeClient.normalizedLanguage("  "), "en")
    }
}
