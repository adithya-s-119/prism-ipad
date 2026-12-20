import XCTest
@testable import PrismKit

final class LyricsTests: XCTestCase {
    private func fixtureData(_ name: String) throws -> Data {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures")
            .appendingPathComponent(name)
        return try Data(contentsOf: url)
    }

    func testParsesStandardSynced() {
        let lyrics = LRCParser.parse("[00:12.34]Hello\n[00:15.50]World")
        XCTAssertTrue(lyrics.isSynced)
        XCTAssertEqual(lyrics.synced.count, 2)
        XCTAssertEqual(lyrics.synced[0].time, 12.34, accuracy: 0.0001)
        XCTAssertEqual(lyrics.synced[0].text, "Hello")
        XCTAssertEqual(lyrics.synced[1].time, 15.5, accuracy: 0.0001)
        XCTAssertEqual(lyrics.synced[1].text, "World")
    }

    func testMultipleTimestampsAndFractionDigits() {
        let raw = "[00:10.00][01:05.123]Chorus\n[00:20]Verse\n[00:30:25]Colon"
        let lyrics = LRCParser.parse(raw)
        XCTAssertEqual(lyrics.synced.map(\.time), [10.0, 20.0, 30.25, 65.123])
        XCTAssertEqual(lyrics.synced.map(\.text), ["Chorus", "Verse", "Colon", "Chorus"])
    }

    func testOffset() {
        let negative = LRCParser.parse("[offset:-500]\n[00:02.00]A\n[00:00.10]B")
        XCTAssertEqual(negative.synced.count, 2)
        XCTAssertEqual(negative.synced[0].time, 0.0, accuracy: 0.0001)
        XCTAssertEqual(negative.synced[0].text, "B")
        XCTAssertEqual(negative.synced[1].time, 1.5, accuracy: 0.0001)
        XCTAssertEqual(negative.synced[1].text, "A")

        let positive = LRCParser.parse("[00:02.00]C\n[offset:250]")
        XCTAssertEqual(positive.synced.count, 1)
        XCTAssertEqual(positive.synced[0].time, 2.25, accuracy: 0.0001)
    }

    func testUnsyncedAndMalformed() {
        let plain = LRCParser.parse("Just some lines\nWithout timestamps")
        XCTAssertFalse(plain.isSynced)
        XCTAssertEqual(plain.plain, "Just some lines\nWithout timestamps")

        let mixed = LRCParser.parse("[xx:yy]bad\n[00:05.00]ok\n[00:06.00]   ")
        XCTAssertEqual(mixed.synced.count, 1)
        XCTAssertEqual(mixed.synced[0].time, 5.0, accuracy: 0.001)
        XCTAssertEqual(mixed.synced[0].text, "ok")

        let whitespace = LRCParser.parse("  [00:01.00]  Hello  ")
        XCTAssertEqual(whitespace.synced.map(\.text), ["Hello"])
    }

    func testCleanTitle() {
        XCTAssertEqual(TrackQuery.cleanTitle("Song Name (Official Video) [HD]"), "Song Name")
        XCTAssertEqual(TrackQuery.cleanTitle("Song (feat. X)"), "Song (feat. X)")
        XCTAssertEqual(TrackQuery.cleanTitle("Track (Remastered 2011)"), "Track")
        XCTAssertEqual(TrackQuery.cleanTitle("Video [4K] (Visualizer)"), "Video")
        XCTAssertEqual(TrackQuery.cleanTitle("Plain Title"), "Plain Title")
        XCTAssertEqual(TrackQuery.cleanTitle("(Official Video)"), "(Official Video)")
    }

    func testSearchParsesCandidates() throws {
        let results = LyricsClient.parseSearchResults(try fixtureData("lrclib_search.json"))
        XCTAssertEqual(results.count, 2)

        let first = results[0]
        XCTAssertEqual(first.id, 101)
        XCTAssertEqual(first.trackName, "Never Gonna Give You Up")
        XCTAssertEqual(first.artistName, "Rick Astley")
        XCTAssertEqual(first.albumName, "Whenever You Need Somebody")
        XCTAssertEqual(first.duration, 213)
        XCTAssertTrue(first.synced.isSynced)
        XCTAssertEqual(first.synced.synced.count, 2)
        XCTAssertEqual(first.synced.synced[0].time, 1.0, accuracy: 0.001)
        XCTAssertEqual(first.synced.synced[0].text, "We're no strangers to love")

        let second = results[1]
        XCTAssertEqual(second.id, 102)
        XCTAssertFalse(second.synced.isSynced)
        XCTAssertEqual(second.synced.plain, "We're no strangers to love")
        XCTAssertEqual(second.duration, 210.5)
        XCTAssertNil(second.albumName)
    }

    func testLyricsFromPlainAndSynced() {
        let synced = LyricsClient.lyricsFromPlainAndSynced(
            syncedLyrics: "[00:01.00]Hi\n[00:02.00]There",
            plainLyrics: "Hi\nThere"
        )
        XCTAssertEqual(synced?.synced.count, 2)
        XCTAssertEqual(synced?.plain, "Hi\nThere")

        let plain = LyricsClient.lyricsFromPlainAndSynced(syncedLyrics: nil, plainLyrics: "Hello")
        XCTAssertFalse(plain?.isSynced ?? true)
        XCTAssertEqual(plain?.plain, "Hello")

        XCTAssertNil(LyricsClient.lyricsFromPlainAndSynced(syncedLyrics: nil, plainLyrics: "  \n"))
        XCTAssertNil(LyricsClient.lyricsFromPlainAndSynced(syncedLyrics: nil, plainLyrics: nil))
    }
}
