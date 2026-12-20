import XCTest
@testable import PrismKit

final class ArtworkResolverTests: XCTestCase {
    func testUpgradeArtworkURL() {
        let base = "https://is1-ssl.mzstatic.com/image/thumb/Music112/v4/9f/13/ca/196589311191.jpg/100x100bb.jpg"
        XCTAssertEqual(
            ArtworkResolver.upgradeArtworkURL(base)?.absoluteString,
            "https://is1-ssl.mzstatic.com/image/thumb/Music112/v4/9f/13/ca/196589311191.jpg/1200x1200bb.jpg"
        )
        XCTAssertEqual(
            ArtworkResolver.upgradeArtworkURL(base, size: "3000x3000bb")?.absoluteString,
            "https://is1-ssl.mzstatic.com/image/thumb/Music112/v4/9f/13/ca/196589311191.jpg/3000x3000bb.jpg"
        )
        XCTAssertEqual(
            ArtworkResolver.upgradeArtworkURL("https://example.com/cover.jpg")?.absoluteString,
            "https://example.com/cover.jpg"
        )
        XCTAssertNil(ArtworkResolver.upgradeArtworkURL("   "))
    }

    func testParseITunesSearch() throws {
        let json = """
        {"resultCount": 2, "results": [
          {"trackName": "Kora Kagaz Tha Yeh Man Mera", "artistName": "Lata Mangeshkar & Kishore Kumar",
           "collectionName": "Aradhana", "trackTimeMillis": 338797,
           "artworkUrl100": "https://is1-ssl.mzstatic.com/image/thumb/Music125/v4/69/14/191773202507.jpg/100x100bb.jpg"},
          {"trackName": "Broken", "artistName": "Nobody"}
        ]}
        """
        let hits = ArtworkResolver.parseITunesSearch(Data(json.utf8))
        XCTAssertEqual(hits.count, 1)
        let hit = try XCTUnwrap(hits.first)
        XCTAssertEqual(hit.title, "Kora Kagaz Tha Yeh Man Mera")
        XCTAssertEqual(hit.artist, "Lata Mangeshkar & Kishore Kumar")
        XCTAssertEqual(hit.album, "Aradhana")
        XCTAssertEqual(hit.duration ?? 0, 338.797, accuracy: 0.001)
        XCTAssertEqual(
            hit.artworkURL?.absoluteString,
            "https://is1-ssl.mzstatic.com/image/thumb/Music125/v4/69/14/191773202507.jpg/1200x1200bb.jpg"
        )
        XCTAssertTrue(ArtworkResolver.parseITunesSearch(Data("not json".utf8)).isEmpty)
    }

    func testPickBestPrefersExactTitleArtistAndDuration() {
        let hits = [
            ArtworkHit(title: "Kesariya (Dance Mix)", artist: "Pritam, Shashwat Singh", duration: 197.4, artworkURL: URL(string: "https://example.com/dance.jpg")),
            ArtworkHit(title: "Kesariya (From \"Brahmastra\")", artist: "Pritam, Arijit Singh", duration: 268.2, artworkURL: URL(string: "https://example.com/main.jpg")),
            ArtworkHit(title: "Other Song", artist: "Arijit Singh", duration: 268.0, artworkURL: URL(string: "https://example.com/other.jpg"))
        ]
        let track = Track(
            videoId: "v",
            title: "Kesariya | Brahmastra | Arijit Singh",
            artist: "Arijit Singh",
            durationSeconds: 268
        )
        XCTAssertEqual(ArtworkResolver.pickBest(from: hits, track: track)?.artworkURL?.absoluteString, "https://example.com/main.jpg")
    }

    func testPickBestRejectsDurationMismatch() {
        let hits = [
            ArtworkHit(title: "Kora Kagaz Tha Yeh Man Mera", artist: "Lata Mangeshkar", duration: 338.8, artworkURL: URL(string: "https://example.com/a.jpg"))
        ]
        let wrongVersion = Track(videoId: "v", title: "Kora Kagaz Tha Yeh Man Mera", artist: "Lata Mangeshkar", durationSeconds: 120)
        XCTAssertNil(ArtworkResolver.pickBest(from: hits, track: wrongVersion))
        let noDuration = Track(videoId: "v", title: "Kora Kagaz Tha Yeh Man Mera", artist: "Lata Mangeshkar")
        XCTAssertEqual(ArtworkResolver.pickBest(from: hits, track: noDuration)?.artworkURL?.absoluteString, "https://example.com/a.jpg")
    }
}
