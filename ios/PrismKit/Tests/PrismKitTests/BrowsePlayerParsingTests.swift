import XCTest
@testable import PrismKit

final class BrowsePlayerParsingTests: XCTestCase {
    private func fixtureData(_ name: String) throws -> Data {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures")
            .appendingPathComponent(name)
        return try Data(contentsOf: url)
    }

    // MARK: - Home

    func testParseHome() throws {
        let feed = try InnerTubeParser.parseHome(try fixtureData("home_fixture.json"))
        XCTAssertGreaterThanOrEqual(feed.sections.count, 2)

        let first = try XCTUnwrap(feed.sections.first)
        XCTAssertTrue(first.title.contains("Cosy season"), "unexpected title: \(first.title)")
        XCTAssertEqual(first.items.count, 10)

        let firstItem = try XCTUnwrap(first.items.first)
        guard case .playlist(let playlist) = firstItem else {
            return XCTFail("expected playlist item, got \(firstItem)")
        }
        XCTAssertEqual(playlist.id, "VLRDCLAK5uy_nLOvZAnN86K4f-fJ6tUi0xHUPBHLBBkVE")
        XCTAssertEqual(playlist.title, "Old Hindi Romantic Songs")
        XCTAssertTrue((playlist.author ?? "").contains("Lata Mangeshkar"))
        XCTAssertNotNil(playlist.thumbnailURL)

        for item in first.items {
            guard case .playlist = item else {
                return XCTFail("expected only playlist items in first carousel, got \(item)")
            }
        }

        let second = try XCTUnwrap(feed.sections.dropFirst().first)
        XCTAssertTrue(second.title.contains("Brb"), "unexpected title: \(second.title)")
        XCTAssertEqual(second.items.count, 10)
    }

    // MARK: - Collection / playlist

    func testParseCollection() throws {
        let page = try InnerTubeParser.parseCollection(try fixtureData("playlist_fixture.json"))
        XCTAssertEqual(page.title, "Rick Astley Videos")
        XCTAssertEqual(page.tracks.count, 21)

        let first = try XCTUnwrap(page.tracks.first)
        XCTAssertEqual(first.videoId, "dQw4w9WgXcQ")
        XCTAssertEqual(first.title, "Never Gonna Give You Up")
        XCTAssertEqual(first.artist, "Rick Astley")
        XCTAssertEqual(first.durationSeconds, 214)
        XCTAssertNotNil(first.thumbnailURL)

        let second = try XCTUnwrap(page.tracks.first { $0.videoId == "E9de-cmycx8" })
        XCTAssertEqual(second.title, "Together Forever (2022 Remaster)")
        XCTAssertEqual(second.artist, "Rick Astley")
        XCTAssertEqual(second.durationSeconds, 204)

        for track in page.tracks {
            XCTAssertFalse(track.videoId.isEmpty)
            XCTAssertFalse(track.title.isEmpty)
        }
    }

    func testCollectionSkipsMalformedRow() throws {
        let json = """
        {"contents":{"twoColumnBrowseResultsRenderer":{"tabs":[{"tabRenderer":{"content":{"sectionListRenderer":{"contents":[{"musicResponsiveHeaderRenderer":{"title":{"runs":[{"text":"Tiny Playlist"}]}}}]}}}}],"secondaryContents":{"sectionListRenderer":{"contents":[{"musicPlaylistShelfRenderer":{"contents":[{"musicResponsiveListItemRenderer":{"navigationEndpoint":{"watchEndpoint":{"videoId":"ok1"}},"flexColumns":[{"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"Good Song"}]}}},{"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"Good Artist"}]}}},{"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"3:05"}]}}}]}},{"musicResponsiveListItemRenderer":{"flexColumns":[{"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"Broken Row"}]}}}]}}]}}]}}}}}
        """
        let page = try InnerTubeParser.parseCollection(Data(json.utf8))
        XCTAssertEqual(page.title, "Tiny Playlist")
        XCTAssertEqual(page.tracks.count, 1)
        let track = try XCTUnwrap(page.tracks.first)
        XCTAssertEqual(track.videoId, "ok1")
        XCTAssertEqual(track.title, "Good Song")
        XCTAssertEqual(track.artist, "Good Artist")
        XCTAssertEqual(track.durationSeconds, 185)
    }

    // MARK: - Library landing

    func testParseLibraryLandingSignedOut() throws {
        let landing = try InnerTubeParser.parseLibraryLanding(try fixtureData("library_fixture.json"))
        XCTAssertTrue(landing.playlists.isEmpty)
        XCTAssertNil(landing.likedSongsBrowseId)
    }

    func testParseLibraryLandingSignedIn() throws {
        let landing = try InnerTubeParser.parseLibraryLanding(try fixtureData("library_signed_in_fixture.json"))
        XCTAssertEqual(landing.likedSongsBrowseId, "VLLM")
        XCTAssertEqual(landing.playlists.count, 1)
        let playlist = try XCTUnwrap(landing.playlists.first)
        XCTAssertEqual(playlist.id, "VLPLchill")
        XCTAssertEqual(playlist.title, "Chill Mix")
        XCTAssertEqual(playlist.author, "Prism")
        XCTAssertNotNil(playlist.thumbnailURL)
    }

    // MARK: - Player

    func testParsePlayer() throws {
        let info = try InnerTubeParser.parsePlayer(try fixtureData("player_fixture.json"))
        XCTAssertEqual(info.videoId, "dQw4w9WgXcQ")
        XCTAssertTrue(info.title.contains("Never Gonna Give You Up"))
        XCTAssertTrue(info.artist.contains("Rick Astley"))
        XCTAssertEqual(info.durationSeconds, 213)
        XCTAssertNil(info.playerJSURL)
        XCTAssertEqual(info.formats.count, 5)

        for format in info.formats {
            XCTAssertTrue(format.isAudioOnly)
            XCTAssertTrue(format.mimeType.hasPrefix("audio/"), "unexpected mime \(format.mimeType)")
            XCTAssertTrue(format.url != nil || format.signatureCipher != nil)
        }

        let bestM4A = try XCTUnwrap(info.formats.first { $0.itag == 140 })
        XCTAssertEqual(bestM4A.bitrate, 130677)
        XCTAssertTrue(bestM4A.mimeType.hasPrefix("audio/mp4"))
        XCTAssertEqual(bestM4A.contentLength, 3449447)
        XCTAssertNotNil(bestM4A.url)
        XCTAssertNil(bestM4A.signatureCipher)
    }

    func testParsePlayerSkipsFormatWithoutUrlOrCipher() throws {
        let data = try fixtureData("player_fixture.json")
        var root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        var streaming = try XCTUnwrap(root["streamingData"] as? [String: Any])
        var adaptive = try XCTUnwrap(streaming["adaptiveFormats"] as? [[String: Any]])

        let audioIndex = try XCTUnwrap(adaptive.firstIndex { entry in
            ((entry["mimeType"] as? String) ?? "").hasPrefix("audio/")
        })
        var broken = adaptive[audioIndex]
        broken.removeValue(forKey: "url")
        broken.removeValue(forKey: "signatureCipher")
        broken.removeValue(forKey: "cipher")
        adaptive[audioIndex] = broken
        streaming["adaptiveFormats"] = adaptive
        root["streamingData"] = streaming
        let mutated = try JSONSerialization.data(withJSONObject: root)

        let info = try InnerTubeParser.parsePlayer(mutated)
        XCTAssertEqual(info.formats.count, 4)
        for format in info.formats {
            XCTAssertTrue(format.url != nil || format.signatureCipher != nil)
        }
    }

    func testFixturesContainNoLiveStreamHosts() throws {
        for name in [
            "player_fixture.json",
            "search_fixture.json",
            "home_fixture.json",
            "playlist_fixture.json",
            "library_fixture.json"
        ] {
            let text = String(data: try fixtureData(name), encoding: .utf8) ?? ""
            XCTAssertFalse(text.contains("googlevideo.com"), "\(name) contains live googlevideo URLs")
            XCTAssertFalse(text.contains("&ip="), "\(name) contains a recorder IP parameter")
        }
    }

    func testParsePlayerThrowsOnUnplayable() {
        let json = """
        {"playabilityStatus":{"status":"UNPLAYABLE","reason":"The page needs to be reloaded."},"videoDetails":{"videoId":"dQw4w9WgXcQ","title":"Never Gonna Give You Up","author":"Rick Astley","lengthSeconds":"213"}}
        """
        XCTAssertThrowsError(try InnerTubeParser.parsePlayer(Data(json.utf8))) { error in
            XCTAssertEqual(error as? InnerTubeError, .noResults)
        }
    }
}
