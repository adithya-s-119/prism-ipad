import XCTest
@testable import PrismKit

final class SearchParsingTests: XCTestCase {
    private func fixtureData(_ name: String) throws -> Data {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures")
            .appendingPathComponent(name)
        return try Data(contentsOf: url)
    }

    func testSearchParsesAllSections() throws {
        let results = try InnerTubeParser.parseSearch(try fixtureData("search_fixture.json"))

        // YouTube Music's top-result card is kept separately from the song rows.
        let top = try XCTUnwrap(results.topResult)
        XCTAssertEqual(top.videoId, "dQw4w9WgXcQ")
        XCTAssertEqual(top.title, "Never Gonna Give You Up")
        XCTAssertEqual(top.artist, "Rick Astley")
        XCTAssertEqual(top.durationSeconds, 214)
        XCTAssertNotNil(top.thumbnailURL)
        XCTAssertFalse(results.songs.contains { $0.videoId == "dQw4w9WgXcQ" })

        XCTAssertGreaterThanOrEqual(results.songs.count, 8)
        let flatSong = try XCTUnwrap(results.songs.first { $0.videoId == "lYBUbBu4W08" })
        XCTAssertEqual(flatSong.title, "Never Gonna Give You Up")
        XCTAssertEqual(flatSong.artist, "Rick Astley")
        XCTAssertNil(flatSong.durationSeconds)
        XCTAssertNotNil(flatSong.thumbnailURL)

        let album = try XCTUnwrap(results.albums.first { $0.browseId == "MPREb_L01wjAz5WP3" })
        XCTAssertEqual(album.title, "Never Gonna Give You Up (2025 Remix EP)")
        XCTAssertEqual(album.artist, "Rick Rolled")
        XCTAssertEqual(album.year, "2025")
        XCTAssertNotNil(album.thumbnailURL)

        let artist = try XCTUnwrap(results.artists.first { $0.browseId == "UCwZEU0wAwIyZb4x5G_KJp2w" })
        XCTAssertEqual(artist.name, "Rick Astley")
        XCTAssertNotNil(artist.thumbnailURL)

        let playlist = try XCTUnwrap(results.playlists.first { $0.id == "VLPL2MI040U_GXq1L5JUxNOulWCyXn-7QyZK" })
        XCTAssertEqual(playlist.title, "Rick Astley Videos")
        XCTAssertEqual(playlist.author, "Rick Astley")
        XCTAssertNotNil(playlist.thumbnailURL)

        // Non-music results (profiles, episodes, podcasts) are skipped.
        XCTAssertFalse(results.songs.contains { $0.title == "Ash Tea" })
        XCTAssertFalse(results.artists.contains { $0.name == "Lyrics of the Lost" })
    }

    func testSearchWithQueryRanksExactTitleFirst() throws {
        let data = try fixtureData("search_fixture.json")
        let ranked = try InnerTubeParser.parseSearch(data, query: "never gonna give you up")
        // A plain song version wins over YouTube's official music video card.
        let top = try XCTUnwrap(ranked.topResult)
        XCTAssertEqual(top.videoId, "lYBUbBu4W08")
        XCTAssertEqual(top.title, "Never Gonna Give You Up")
        XCTAssertFalse(ranked.songs.contains { $0.videoId == top.videoId })
        let first = try XCTUnwrap(ranked.songs.first)
        XCTAssertEqual(first.videoId, "82DM9j80ETo")
        XCTAssertEqual(first.title, "Never Gonna Give You Up")
        // The slowed + reverb knock-off is demoted below exact matches.
        let mashupIndex = try XCTUnwrap(ranked.songs.firstIndex { $0.videoId == "-PB_XHb93bk" })
        XCTAssertGreaterThan(mashupIndex, 0)
    }

    func testSearchSkipsMalformedItem() throws {
        let data = try fixtureData("search_fixture.json")
        let baseline = try InnerTubeParser.parseSearch(data)
        XCTAssertNotNil(baseline.topResult)

        var root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        var contents = try XCTUnwrap(root["contents"] as? [String: Any])
        var tabbed = try XCTUnwrap(contents["tabbedSearchResultsRenderer"] as? [String: Any])
        var tabs = try XCTUnwrap(tabbed["tabs"] as? [[String: Any]])
        var tab = try XCTUnwrap(tabs[0]["tabRenderer"] as? [String: Any])
        var content = try XCTUnwrap(tab["content"] as? [String: Any])
        var sectionList = try XCTUnwrap(content["sectionListRenderer"] as? [String: Any])
        var sections = try XCTUnwrap(sectionList["contents"] as? [[String: Any]])
        var card = try XCTUnwrap(sections[0]["musicCardShelfRenderer"] as? [String: Any])
        var onTap = try XCTUnwrap(card["onTap"] as? [String: Any])
        onTap.removeValue(forKey: "watchEndpoint")
        card["onTap"] = onTap
        sections[0]["musicCardShelfRenderer"] = card
        sectionList["contents"] = sections
        content["sectionListRenderer"] = sectionList
        tab["content"] = content
        tabs[0]["tabRenderer"] = tab
        tabbed["tabs"] = tabs
        contents["tabbedSearchResultsRenderer"] = tabbed
        root["contents"] = contents
        let mutated = try JSONSerialization.data(withJSONObject: root)

        let results = try InnerTubeParser.parseSearch(mutated)
        XCTAssertNil(results.topResult)
        XCTAssertEqual(results.songs.count, baseline.songs.count)
        XCTAssertFalse(results.songs.contains { $0.videoId == "dQw4w9WgXcQ" })
        XCTAssertEqual(results.albums.count, baseline.albums.count)
        XCTAssertEqual(results.artists.count, baseline.artists.count)
        XCTAssertEqual(results.playlists.count, baseline.playlists.count)
    }

    func testSearchRankerMatchQualityAndAbbreviations() {
        XCTAssertEqual(SearchRanker.match(query: "let down", title: "Let Down"), 1.0)
        XCTAssertGreaterThan(
            SearchRanker.match(query: "let down", title: "Let Down (Remastered)"),
            SearchRanker.match(query: "let down", title: "Let Me Down Slowly")
        )
        // Cover versions are demoted unless the query asks for a cover.
        XCTAssertLessThan(
            SearchRanker.match(query: "let down", title: "Let Down (Cover)"),
            SearchRanker.match(query: "let down", title: "Let Down")
        )
        XCTAssertFalse(SearchRanker.knockoffMarks(title: "Let Down (Cover)", query: "let down cover").contains("cover"))
        // Abbreviations: "adtr" -> A Day To Remember, "rhcp" -> Red Hot Chili Peppers.
        XCTAssertEqual(SearchRanker.match(query: "adtr", title: "A Day To Remember"), 0.9)
        XCTAssertEqual(SearchRanker.match(query: "rhcp", title: "Red Hot Chili Peppers"), 0.9)
        XCTAssertEqual(SearchRanker.popularity(in: ["3.3M views", "4:43"]), 3_300_000)
        XCTAssertEqual(SearchRanker.popularity(in: ["1.8B views"]), 1_800_000_000)
    }

    func testSearchThrowsOnGarbage() {
        XCTAssertThrowsError(try InnerTubeParser.parseSearch(Data("not json".utf8))) { error in
            XCTAssertEqual(error as? InnerTubeError, .badResponse)
        }
    }

    func testCookieNormalize() {
        XCTAssertEqual(CookieHeader.normalize(" SID=a; HSID=b\r\n"), "SID=a; HSID=b")
        XCTAssertNil(CookieHeader.normalize("  \n"))
        XCTAssertNil(CookieHeader.normalize(""))
    }
}
