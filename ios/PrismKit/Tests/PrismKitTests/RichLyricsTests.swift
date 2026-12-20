import XCTest
@testable import PrismKit

final class RichLyricsTests: XCTestCase {
    func testTTMLParsesWordTimedSpans() {
        let xml = """
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:lrc="http://lrc.red/lyric-ttml-internal" lrc:timing="Word" xml:lang="hi">
        <body dur="4:28.165"><div begin="9.615" end="26.118">
        <p begin="9.615" end="15.972"><span begin="9.615" end="13.119">Mujhko</span> <span begin="13.119" end="13.856">itna</span> <span begin="13.856" end="15.062">bataye</span> <span begin="15.062" end="15.972">koyi</span></p>
        <p begin="19.123" end="26.118"><span begin="19.123" end="19.794">Kaise</span> <span begin="19.794" end="23.289">tujhse</span></p>
        </div></body></tt>
        """
        let lyrics = TTMLParser.parse(xml, source: "lrc.red")
        XCTAssertEqual(lyrics.source, "lrc.red")
        XCTAssertTrue(lyrics.isSynced)
        XCTAssertTrue(lyrics.hasTimedParts)
        XCTAssertEqual(lyrics.synced.count, 2)

        let first = lyrics.synced[0]
        XCTAssertEqual(first.time, 9.615, accuracy: 0.0001)
        XCTAssertEqual(first.endTime ?? 0, 15.972, accuracy: 0.0001)
        XCTAssertEqual(first.text, "Mujhko itna bataye koyi")
        XCTAssertEqual(first.parts.map(\.text), ["Mujhko ", "itna ", "bataye ", "koyi"])
        XCTAssertEqual(first.parts[0].time, 9.615, accuracy: 0.0001)
        XCTAssertEqual(first.parts[0].endTime, 13.119, accuracy: 0.0001)
        XCTAssertEqual(first.parts[3].time, 15.062, accuracy: 0.0001)
        XCTAssertEqual(first.parts[3].endTime, 15.972, accuracy: 0.0001)

        let second = lyrics.synced[1]
        XCTAssertEqual(second.time, 19.123, accuracy: 0.0001)
        XCTAssertEqual(second.text, "Kaise tujhse")
        XCTAssertEqual(second.parts.count, 2)
        XCTAssertEqual(second.parts[1].endTime, 23.289, accuracy: 0.0001)
    }

    func testTTMLParsesLineTimedAndColonTimes() {
        let xml = """
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:lrc="http://lrc.red/lyric-ttml-internal" lrc:timing="Line">
        <body dur="5:38.797"><div>
        <p begin="37.291" end="43.405">Kora kagaz tha yeh man mera</p>
        <p begin="43.715" end="1:22.065">Likh liya naam is pe tera</p>
        </div></body></tt>
        """
        let lyrics = TTMLParser.parse(xml, source: "lrc.red")
        XCTAssertEqual(lyrics.synced.count, 2)
        XCTAssertFalse(lyrics.hasTimedParts)
        XCTAssertEqual(lyrics.synced[0].time, 37.291, accuracy: 0.0001)
        XCTAssertEqual(lyrics.synced[0].endTime ?? 0, 43.405, accuracy: 0.0001)
        XCTAssertEqual(lyrics.synced[0].text, "Kora kagaz tha yeh man mera")
        XCTAssertTrue(lyrics.synced[0].parts.isEmpty)
        XCTAssertEqual(lyrics.synced[1].time, 43.715, accuracy: 0.0001)
        XCTAssertEqual(lyrics.synced[1].endTime ?? 0, 82.065, accuracy: 0.0001)
        XCTAssertEqual(lyrics.synced[1].text, "Likh liya naam is pe tera")
    }

    func testTTMLHandlesEntitiesBackgroundAndNestedSpans() {
        let xml = """
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata"><body><div>
        <p begin="1.0" end="2.0"><span ttm:role="x-bg"><span begin="1.0" end="2.0">(ooh)</span></span><span begin="1.0" end="1.5">Rock &amp; roll</span><span begin="1.5" end="2.0"> tonight</span></p>
        <p begin="3.0" end="4.0">Plain <span begin="3.0" end="3.5">line</span> here</p>
        </div></body></tt>
        """
        let lyrics = TTMLParser.parse(xml)
        XCTAssertEqual(lyrics.synced.count, 3)
        XCTAssertEqual(lyrics.synced[0].text, "Rock & roll tonight")
        XCTAssertFalse(lyrics.synced[0].isBackground)
        XCTAssertEqual(lyrics.synced[0].parts.map(\.text), ["Rock & roll ", "tonight"])
        XCTAssertTrue(lyrics.synced[1].isBackground)
        XCTAssertEqual(lyrics.synced[1].text, "(ooh)")
        XCTAssertEqual(lyrics.synced[1].time, 1.0, accuracy: 0.0001)
        XCTAssertEqual(lyrics.synced[1].endTime ?? 0, 2.0, accuracy: 0.0001)
        XCTAssertEqual(lyrics.synced[2].text, "Plain line here")
        XCTAssertEqual(lyrics.synced[2].parts.map(\.text), ["Plain ", "line ", "here"])
        XCTAssertEqual(lyrics.synced[2].parts[1].time, 3.0, accuracy: 0.0001)
        XCTAssertEqual(lyrics.synced[2].parts[1].endTime, 3.5, accuracy: 0.0001)
    }

    func testTTMLParsesOverlappingBackgroundLyrics() {
        let xml = """
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata"><body><div>
        <p begin="10.0" end="15.0"><span begin="10.0" end="14.0">Main line</span><span ttm:role="x-bg" begin="11.0" end="13.0"><span begin="11.0" end="12.0">(ooh</span> <span begin="12.0" end="13.0">ah)</span></span></p>
        </div></body></tt>
        """
        let lyrics = TTMLParser.parse(xml)
        XCTAssertEqual(lyrics.synced.count, 2)
        XCTAssertEqual(lyrics.synced[0].text, "Main line")
        XCTAssertFalse(lyrics.synced[0].isBackground)
        XCTAssertTrue(lyrics.synced[1].isBackground)
        XCTAssertEqual(lyrics.synced[1].text, "(ooh ah)")
        XCTAssertEqual(lyrics.synced[1].time, 11.0, accuracy: 0.0001)
        XCTAssertEqual(lyrics.synced[1].endTime ?? 0, 13.0, accuracy: 0.0001)
        XCTAssertEqual(lyrics.synced[1].parts.map(\.text), ["(ooh ", "ah)"])
    }

    func testTTMLTimeFormats() {
        XCTAssertEqual(TTMLParser.parseTime("9.615") ?? 0, 9.615, accuracy: 0.0001)
        XCTAssertEqual(TTMLParser.parseTime("1:22.065") ?? 0, 82.065, accuracy: 0.0001)
        XCTAssertEqual(TTMLParser.parseTime("01:02:03.500") ?? 0, 3723.5, accuracy: 0.0001)
        XCTAssertEqual(TTMLParser.parseTime("5:38.797") ?? 0, 338.797, accuracy: 0.0001)
        XCTAssertNil(TTMLParser.parseTime(""))
        XCTAssertNil(TTMLParser.parseTime("abc"))
        XCTAssertNil(TTMLParser.parseTime("1:2:3:4"))
    }

    func testTTMLKeepsSplitSyllablesContiguous() {
        let xml = """
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:lrc="http://lrc.red/lyric-ttml-internal" lrc:timing="Word"><body><div>
        <p begin="1.0" end="2.5"><span begin="1.0" end="1.4">Every</span><span begin="1.4" end="2.0">thing</span> <span begin="2.0" end="2.5">now</span></p>
        </div></body></tt>
        """
        let lyrics = TTMLParser.parse(xml)
        XCTAssertEqual(lyrics.synced.count, 1)
        XCTAssertEqual(lyrics.synced[0].text, "Everything now")
        XCTAssertEqual(lyrics.synced[0].parts.map(\.text), ["Every", "thing ", "now"])
    }

    func testTTMLRejectsCorruptClusteredWordTiming() {
        let lines = (0..<8).map { index in
            let start = 250.595 + Double(index) * 0.01
            let end = start + 0.018
            return "<p begin=\"\(start)\" end=\"\(end)\"><span begin=\"\(start)\" end=\"\(end)\">line\(index)</span></p>"
        }.joined()
        let xml = """
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:lrc="http://lrc.red/lyric-ttml-internal" lrc:timing="Word"><body><div>\(lines)</div></body></tt>
        """
        XCTAssertFalse(TTMLParser.parse(xml, source: "lrc.red").isSynced)
    }

    func testTTMLEmptyOrGarbageReturnsEmpty() {
        let empty = TTMLParser.parse("<tt><body></body></tt>")
        XCTAssertFalse(empty.isSynced)
        let garbage = TTMLParser.parse("not xml at all")
        XCTAssertFalse(garbage.isSynced)
    }

    func testEnhancedLRCWordStamps() {
        let lyrics = LRCParser.parse("[00:10.00]<00:10.00>Hello <00:10.60>world <00:11.20>again")
        XCTAssertEqual(lyrics.synced.count, 1)
        let line = lyrics.synced[0]
        XCTAssertEqual(line.time, 10.0, accuracy: 0.0001)
        XCTAssertEqual(line.text, "Hello world again")
        XCTAssertTrue(line.hasTimedParts)
        XCTAssertEqual(line.parts.map(\.text), ["Hello ", "world ", "again"])
        XCTAssertEqual(line.parts[0].time, 10.0, accuracy: 0.0001)
        XCTAssertEqual(line.parts[0].endTime, 10.6, accuracy: 0.0001)
        XCTAssertEqual(line.parts[1].time, 10.6, accuracy: 0.0001)
        XCTAssertEqual(line.parts[2].time, 11.2, accuracy: 0.0001)
        XCTAssertGreaterThan(line.parts[2].endTime, 11.2)
    }

    func testLRCredHitParsingAndRanking() throws {
        let json = """
        {"hits": [
          {"isrc": "INS172203702", "title": "Kesariya (Brahmastra)", "artist": "Pritam, Arijit Singh, Amitabh Bhattacharya", "album": "Kesariya", "duration": 268.165},
          {"isrc": "INS172203799", "title": "Kesariya (Dance Mix)", "artist": "Pritam, Shashwat Singh", "duration": 197.4},
          {"isrc": "BAD-ISRC!", "title": "Kesariya", "artist": "Arijit Singh", "duration": 268.0},
          {"isrc": "INS999999999", "title": "Kesariya", "artist": "Arijit Singh", "duration": 120.0}
        ]}
        """
        let hits = LyricsClient.parseLRCredHits(Data(json.utf8))
        XCTAssertEqual(hits.count, 3)

        let track = Track(
            videoId: "v",
            title: "Kesariya | Brahmastra | Arijit Singh",
            artist: "Arijit Singh",
            durationSeconds: 268
        )
        let best = LyricsClient.pickLRCredHit(hits, track: track)
        XCTAssertEqual(best?.isrc, "INS172203702")
    }

    func testLRCredRankingRelaxesWrongArtistWhenTitleAndDurationMatch() {
        let hits = [
            LRCredHit(isrc: "INH100361760", title: "Kora Kagaz Tha Yeh Man Mera", artist: "LATA MANGESHKAR, Kishore Kumar", duration: 338.797),
            LRCredHit(isrc: "INH100361761", title: "Kora Kagaz Tha Yeh Man Mera", artist: "Lofi Remix", duration: 222.0)
        ]
        let track = Track(
            videoId: "v",
            title: "Kora Kagaz Tha Yeh Man Mera | Aradhana | Kishore Kumar",
            artist: "Geeta Dutt",
            durationSeconds: 339
        )
        XCTAssertEqual(LyricsClient.pickLRCredHit(hits, track: track)?.isrc, "INH100361760")

        let shortTrack = Track(videoId: "v", title: "Kora Kagaz Tha Yeh Man Mera", artist: "", durationSeconds: 100)
        XCTAssertNil(LyricsClient.pickLRCredHit(hits, track: shortTrack))
    }

    func testLRCredRankingPrefersArtistMatch() {
        let hits = [
            LRCredHit(isrc: "A1", title: "Tum Hi Ho", artist: "Cover Singer", duration: 262.0),
            LRCredHit(isrc: "A2", title: "Tum Hi Ho", artist: "Arijit Singh", duration: 262.5)
        ]
        let track = Track(videoId: "v", title: "Tum Hi Ho", artist: "Arijit Singh", durationSeconds: 262)
        XCTAssertEqual(LyricsClient.pickLRCredHit(hits, track: track)?.isrc, "A2")
    }

    func testSimplifiedArtistStripsTopicSuffix() {
        XCTAssertEqual(LyricsClient.simplifiedArtist("Snow Patrol - Topic"), "Snow Patrol")
        XCTAssertEqual(LyricsClient.simplifiedArtist(" Arijit Singh "), "Arijit Singh")
    }
}
