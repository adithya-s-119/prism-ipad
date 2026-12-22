import XCTest
@testable import PrismKit

final class MusicVideoMatcherTests: XCTestCase {
    private func track(
        _ id: String,
        _ title: String,
        _ artist: String,
        duration: Int? = nil,
        isVideo: Bool? = nil
    ) -> Track {
        Track(videoId: id, title: title, artist: artist, durationSeconds: duration, isVideo: isVideo)
    }

    func testPicksArtistOfficialVideo() {
        let song = track("song", "Bohemian Rhapsody", "Queen", duration: 355)
        let videos = [
            track("piano", "Queen - Bohemian Rhapsody Piano Track", "campbellboy14", duration: 360, isVideo: true),
            track("lyric", "Queen - Bohemian Rhapsody (Lyrics)", "Lyrics World", duration: 355, isVideo: true),
            track("cover", "Bohemian Rhapsody (Cover)", "Someone", duration: 355, isVideo: true),
            track("official", "Queen - Bohemian Rhapsody (Official Video)", "Queen", duration: 363, isVideo: true)
        ]
        XCTAssertEqual(MusicVideoMatcher.pick(song: song, videos: videos), "official")
    }

    func testRejectsLyricAndKaraokeVideos() {
        let song = track("song", "Blinding Lights", "The Weeknd", duration: 260)
        let videos = [
            track("lyric", "The Weeknd - Blinding Lights (Lyrics)", "The Weeknd", duration: 260, isVideo: true),
            track("karaoke", "The Weeknd - Blinding Lights (Karaoke Version)", "Sing King", duration: 260, isVideo: true),
            track("slowed", "the weeknd - blinding lights (slowed + reverb)", "The Weeknd", duration: 260, isVideo: true)
        ]
        XCTAssertNil(MusicVideoMatcher.pick(song: song, videos: videos))
    }

    func testRejectsFanUploadForStudioSong() {
        let song = track("song", "Never Gonna Give You Up", "Rick Astley", duration: 214)
        let videos = [
            track("fan", "Rick Astley - Never Gonna Give You Up (Official Video)", "Random Uploads", duration: 214, isVideo: true)
        ]
        XCTAssertNil(MusicVideoMatcher.pick(song: song, videos: videos))
    }

    func testAllowsNamedSessionUploadWhenSourceMatches() {
        let song = track("song", "Linger (SiriusXM Session)", "Royel Otis", duration: 190)
        let videos = [
            track("session", "Royel Otis — Linger (The Cranberries Cover) [Live @ SiriusXM]", "SiriusXM", duration: 187, isVideo: true)
        ]
        XCTAssertEqual(MusicVideoMatcher.pick(song: song, videos: videos), "session")
    }

    func testResolveVideoPrefersHLSManifest() async throws {
        let resolver = StreamResolver()
        let hls = try XCTUnwrap(URL(string: "https://example.com/index.m3u8"))
        let info = PlayerInfo(
            videoId: "v",
            title: "t",
            artist: "a",
            durationSeconds: 10,
            formats: [],
            playerJSURL: nil,
            hlsManifestURL: hls
        )
        let stream = try await resolver.resolveVideo(info)
        XCTAssertEqual(stream.url, hls)
        XCTAssertTrue(stream.mimeType.contains("mpegurl"))
    }

    func testResolveVideoFallsBackToMuxedFormat() async throws {
        let resolver = StreamResolver()
        let muxed = RawStreamFormat(
            itag: 18,
            url: try XCTUnwrap(URL(string: "https://example.com/muxed.mp4")),
            signatureCipher: nil,
            mimeType: "video/mp4; codecs=\"avc1, mp4a\"",
            bitrate: 500_000,
            contentLength: 9_000_000,
            isAudioOnly: false
        )
        let info = PlayerInfo(
            videoId: "v",
            title: "t",
            artist: "a",
            durationSeconds: 10,
            formats: [muxed],
            playerJSURL: nil
        )
        let stream = try await resolver.resolveVideo(info)
        XCTAssertEqual(stream.url, try XCTUnwrap(muxed.url))
    }

    func testParsePlayerKeepsHLSManifest() throws {
        let payload: [String: Any] = [
            "playabilityStatus": ["status": "OK"],
            "videoDetails": ["videoId": "v", "title": "Song", "author": "Artist", "lengthSeconds": "180"],
            "streamingData": [
                "hlsManifestUrl": "https://example.com/video/index.m3u8",
                "formats": [],
                "adaptiveFormats": []
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let info = try InnerTubeParser.parsePlayer(data)
        XCTAssertEqual(info.hlsManifestURL?.absoluteString, "https://example.com/video/index.m3u8")
    }

    func testParseVideoSearchReadsChannelAndDuration() throws {
        let payload: [String: Any] = [
            "contents": [
                "sectionListRenderer": [
                    "contents": [
                        [
                            "musicShelfRenderer": [
                                "contents": [
                                    [
                                        "musicResponsiveListItemRenderer": [
                                            "flexColumns": [
                                                [
                                                    "musicResponsiveListItemFlexColumnRenderer": [
                                                        "text": [
                                                            "runs": [
                                                                [
                                                                    "text": "Queen-Bohemian Rhapsody(official music video)",
                                                                    "navigationEndpoint": ["watchEndpoint": ["videoId": "vid1"]]
                                                                ]
                                                            ]
                                                        ]
                                                    ]
                                                ],
                                                [
                                                    "musicResponsiveListItemFlexColumnRenderer": [
                                                        "text": [
                                                            "runs": [
                                                                ["text": "Queen Music videos"],
                                                                ["text": "\u{2022}"],
                                                                ["text": "25K views"],
                                                                ["text": "\u{2022}"],
                                                                ["text": "6:03"]
                                                            ]
                                                        ]
                                                    ]
                                                ]
                                            ]
                                        ]
                                    ]
                                ]
                            ]
                        ]
                    ]
                ]
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let tracks = try InnerTubeParser.parseVideoSearch(data)
        XCTAssertEqual(tracks.count, 1)
        XCTAssertEqual(tracks.first?.videoId, "vid1")
        XCTAssertEqual(tracks.first?.artist, "Queen Music videos")
        XCTAssertEqual(tracks.first?.durationSeconds, 363)
        XCTAssertEqual(tracks.first?.isVideo, true)
    }
}
