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

        XCTAssertGreaterThanOrEqual(results.songs.count, 8)
        let first = try XCTUnwrap(results.songs.first)
        XCTAssertEqual(first.videoId, "dQw4w9WgXcQ")
        XCTAssertEqual(first.title, "Never Gonna Give You Up")
        XCTAssertEqual(first.artist, "Rick Astley")
        XCTAssertEqual(first.durationSeconds, 214)
        XCTAssertNotNil(first.thumbnailURL)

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

    func testSearchSkipsMalformedItem() throws {
        let data = try fixtureData("search_fixture.json")
        let baseline = try InnerTubeParser.parseSearch(data)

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
        tabs[0] = tab
        tabbed["tabs"] = tabs
        contents["tabbedSearchResultsRenderer"] = tabbed
        root["contents"] = contents
        let mutated = try JSONSerialization.data(withJSONObject: root)
        let mutatedText = String(data: mutated, encoding: .utf8) ?? "<non-utf8>"
        print("MUTATED_BYTES", mutated.count, "PREFIX", String(mutatedText.prefix(300)))
        let roundTrip = try JSONSerialization.jsonObject(with: mutated) as? [String: Any]
        print("ROUNDTRIP_KEYS", roundTrip?.keys.sorted() ?? [], "CONTENTS", type(of: roundTrip?["contents"] ?? "nil"))
        if let c = roundTrip?["contents"] as? [String: Any] {
            print("CONTENTS_KEYS", c.keys.sorted())
        }

        if let roundTrip = roundTrip {
            print("SECTIONS_COUNT", InnerTubeParser.searchSections(in: roundTrip).count)
            if let c = roundTrip["contents"] as? [String: Any],
               let t = c["tabbedSearchResultsRenderer"] as? [String: Any] {
                print("TABBED_KEYS", t.keys.sorted(), "TABS_COUNT", (t["tabs"] as? [Any])?.count ?? -1)
                if let rawTabs = t["tabs"] as? [Any], let first = rawTabs.first as? [String: Any] {
                    print("FIRST_TAB_KEYS", first.keys.sorted())
                    if let tr = first["tabRenderer"] as? [String: Any] {
                        print("TAB_RENDERER_KEYS", tr.keys.sorted())
                        if let content = tr["content"] as? [String: Any] {
                            print("TAB_CONTENT_KEYS", content.keys.sorted())
                        }
                    }
                }
                let typedTabs = t["tabs"] as? [[String: Any]]
                print("TYPED_TABS_COUNT", typedTabs?.count ?? -1)
            }
        }
        let dbg = try InnerTubeParser.parseSearch(mutated)
        print("DBG_PARSE", dbg.songs.count, dbg.albums.count, dbg.artists.count, dbg.playlists.count)

        let results = try InnerTubeParser.parseSearch(mutated)
        XCTAssertEqual(results.songs.count, baseline.songs.count - 1)
        XCTAssertFalse(results.songs.contains { $0.videoId == "dQw4w9WgXcQ" })
        XCTAssertEqual(results.albums.count, baseline.albums.count)
        XCTAssertEqual(results.artists.count, baseline.artists.count)
        XCTAssertEqual(results.playlists.count, baseline.playlists.count)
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
