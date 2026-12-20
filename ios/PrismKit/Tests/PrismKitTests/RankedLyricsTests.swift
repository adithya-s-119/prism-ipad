import XCTest
@testable import PrismKit

final class RankedLyricsTests: XCTestCase {
    func testSourceOrderMatchesStanza() {
        let actual = RankedLyricsSources.sourceOrder.map { "\($0.source.rawValue):\($0.quality.rawValue)" }
        let expected = [
            "better_lyrics:0",
            "unison:0",
            "binilyrics:0",
            "unison:1",
            "portato:1",
            "musixmatch:1",
            "lrc_red:1",
            "better_lyrics:2",
            "unison:2",
            "binilyrics:2",
            "lrclib:2",
            "legato:2",
            "musixmatch:2",
            "lrc_red:2",
            "unison:3",
            "lrclib:3"
        ]
        XCTAssertEqual(actual, expected)
    }

    func testQRCWordsAndGlue() {
        let qrc = """
        [ti:Test]
        [offset:0]
        [1000,2000]Hel(1000,400)lo(1400,600)
        """
        let lines = RankedLyricsSources.parseQRC(qrc)
        XCTAssertEqual(lines.count, 1)
        XCTAssertEqual(RankedLyricsSources.joinWords(lines[0].words), "Hello")
        XCTAssertEqual(lines[0].words[0].start, 1.0, accuracy: 0.0001)
        XCTAssertEqual(lines[0].words[1].start, 1.4, accuracy: 0.0001)
    }

    func testQRCEnvelopeKeepsNewlines() {
        let qrc = """
        <QrcInfos><LyricInfo><Lyric_1 LyricContent="[ti:Test]
        [1000,2000]Hel(1000,400)lo(1400,600)" /></LyricInfo></QrcInfos>
        """
        let lines = RankedLyricsSources.parseQRC(qrc)
        XCTAssertEqual(lines.count, 1)
        XCTAssertEqual(RankedLyricsSources.joinWords(lines[0].words), "Hello")
    }

    func testRichsyncSyllableGlueAndSpaceToken() {
        let body = """
        [{"ts":1.0,"te":2.0,"l":[{"c":"He","o":0},{"c":"llo","o":0.2}]},{"ts":2.0,"te":3.0,"l":[{"c":"He","o":0},{"c":" ","o":0.2},{"c":"llo","o":0.4}]}]
        """
        let lines = RankedLyricsSources.parseRichsync(body)
        XCTAssertEqual(lines.count, 2)
        XCTAssertEqual(RankedLyricsSources.joinWords(lines[0].words), "Hello")
        XCTAssertEqual(RankedLyricsSources.joinWords(lines[1].words), "He llo")
    }

    func testEnhancedLRCWordTiming() {
        let lyrics = LRCParser.parse("[00:01.00]<00:01.00>He<00:01.20>llo <00:01.50>world")
        XCTAssertEqual(lyrics.synced.count, 1)
        XCTAssertEqual(lyrics.synced[0].text, "Hello world")
        XCTAssertTrue(RankedLyricsSources.hasWordTiming(lyrics))
        let times = lyrics.synced[0].parts.map(\.time)
        XCTAssertEqual(times.count, 3)
        XCTAssertEqual(times[0], 1.0, accuracy: 0.0001)
        XCTAssertEqual(times[1], 1.2, accuracy: 0.0001)
        XCTAssertEqual(times[2], 1.5, accuracy: 0.0001)
    }

    func testMusixmatchMacroShapes() {
        let flat: [String: Any] = ["track.richsync.get": ["body": ["richsync_body": "[]"]]]
        XCTAssertEqual(
            RankedLyricsSources.macroBody(flat, key: "track.richsync.get", field: "richsync_body") as? String,
            "[]"
        )
        let nested: [String: Any] = [
            "track.richsync.get": [
                "message": [
                    "body": [
                        "richsync": ["richsync_body": "[]"]
                    ]
                ]
            ]
        ]
        let body = RankedLyricsSources.macroBody(nested, key: "track.richsync.get", field: "richsync") as? [String: Any]
        XCTAssertEqual(body?["richsync_body"] as? String, "[]")
    }

    func testRankedSelectionPrefersBetterSync() {
        let lineLyrics = Lyrics(synced: [LyricLine(time: 1, text: "line")], source: "Better Lyrics")
        let plainLyrics = Lyrics(synced: [], plain: "plain", source: "Unison")
        let syllableLyrics = Lyrics(synced: [LyricLine(time: 1, text: "syllable")], source: "BiniLyrics")
        let fetched: [LyricsSource: RankedLyricsResult] = [
            .betterLyrics: RankedLyricsResult(lyrics: lineLyrics, quality: .line),
            .unison: RankedLyricsResult(lyrics: plainLyrics, quality: .plain),
            .binilyrics: RankedLyricsResult(lyrics: syllableLyrics, quality: .syllable)
        ]
        XCTAssertEqual(RankedLyricsSources.firstAcceptable(fetched: fetched)?.source, "BiniLyrics")
    }

    func testRankedSelectionAcceptsBetterAnswerAtEarlierRow() {
        let lineLyrics = Lyrics(synced: [LyricLine(time: 1, text: "line")], source: "Better Lyrics")
        let wordLyrics = Lyrics(synced: [LyricLine(time: 1, text: "word")], source: "Unison")
        let fetched: [LyricsSource: RankedLyricsResult] = [
            .betterLyrics: RankedLyricsResult(lyrics: lineLyrics, quality: .line),
            .unison: RankedLyricsResult(lyrics: wordLyrics, quality: .word)
        ]
        XCTAssertEqual(RankedLyricsSources.firstAcceptable(fetched: fetched)?.source, "Unison")
    }

    func testMatchScoreAndTitleCleaning() {
        let score = RankedLyricsSources.matchScore(
            candidateTitle: "Chasing Cars",
            candidateArtist: "Snow Patrol",
            candidateAlbum: "Eyes Open",
            candidateDuration: 266,
            title: "Chasing Cars (Official Video) | Snow Patrol - Topic",
            artist: "Snow Patrol - Topic",
            album: "Eyes Open",
            duration: 267
        )
        XCTAssertGreaterThan(score, 0.9)
        let wrongDuration = RankedLyricsSources.matchScore(
            candidateTitle: "Chasing Cars",
            candidateArtist: "Snow Patrol",
            candidateAlbum: "",
            candidateDuration: 266,
            title: "Chasing Cars",
            artist: "Snow Patrol",
            album: "",
            duration: 400
        )
        XCTAssertEqual(wrongDuration, 0, accuracy: 0.0001)
    }

    func testTTMLDocumentParsesDuration() {
        let parsed = TTMLParser.parseDocument(
            "<tt><body dur=\"3:28.212\"><p begin=\"1\" end=\"2\">Hello</p></body></tt>"
        )
        XCTAssertEqual(parsed.duration ?? 0, 208.212, accuracy: 0.001)
        XCTAssertEqual(parsed.lyrics.synced.first?.text, "Hello")
    }
}
