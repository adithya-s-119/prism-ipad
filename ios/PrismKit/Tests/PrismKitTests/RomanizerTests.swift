import XCTest
@testable import PrismKit

final class RomanizerTests: XCTestCase {
    func testNeedsRomanizationByScript() {
        XCTAssertFalse(LyricsRomanizer.needsRomanization("Never gonna give you up"))
        XCTAssertFalse(LyricsRomanizer.needsRomanization("Café déjà vu"))
        XCTAssertTrue(LyricsRomanizer.needsRomanization("君の名前を呼ぶよ"))
        XCTAssertTrue(LyricsRomanizer.needsRomanization("夜に駆ける"))
        XCTAssertTrue(LyricsRomanizer.needsRomanization("Tum hi ho, mere sapnon ki rani"))
        XCTAssertTrue(LyricsRomanizer.needsRomanization("사랑해"))
        XCTAssertTrue(LyricsRomanizer.needsRomanization("Привет"))
        XCTAssertTrue(LyricsRomanizer.needsRomanization("مرحبا"))
    }

    func testJapaneseDetection() {
        XCTAssertTrue(
            LyricsRomanizer.shouldUseJapanese(
                title: "夜に駆ける",
                artist: "YOASOBI",
                album: nil,
                texts: ["沈むように溶けてゆくように"]
            )
        )
        XCTAssertFalse(
            LyricsRomanizer.shouldUseJapanese(
                title: "Tum Hi Ho",
                artist: "Arijit Singh",
                album: nil,
                texts: ["मेरे सपनों की रानी"]
            )
        )
    }

    func testLocalRomanizationFallback() {
        let cyrillic = LyricsRomanizer.localRomanization("Привет мир")
        XCTAssertNotNil(cyrillic)
        XCTAssertTrue(cyrillic?.contains("Privet") == true)
        XCTAssertNil(LyricsRomanizer.localRomanization("Already Latin"))
    }
}
