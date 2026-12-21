import XCTest
@testable import PrismKit

final class MoodsTests: XCTestCase {
    private func track(_ id: String, _ artist: String) -> Track {
        Track(videoId: id, title: "Song \(id)", artist: artist)
    }

    private func filler(_ prefix: String, _ count: Int) -> [Track] {
        (1...count).map { track("\(prefix)\($0)", "Artist \(prefix)\($0)") }
    }

    func testAgreementBeatsOneTopSpot() {
        var a = filler("a", 4)
        a.append(track("shared", "Shared Artist"))
        var b = filler("b", 4)
        b.append(track("shared", "Shared Artist"))
        let mix = MoodMixer.scoreMix(lists: [a, b], taste: .empty, seed: 7, limit: 50)
        XCTAssertEqual(mix.first?.videoId, "shared")
        XCTAssertEqual(mix.count, 9)
    }

    func testTasteMovesPlayedArtistUp() {
        let list = [
            Track(videoId: "x1", title: "First", artist: "First"),
            Track(videoId: "x2", title: "Second", artist: "Second"),
            Track(videoId: "x3", title: "Loved", artist: "Loved")
        ]
        let plain = MoodMixer.scoreMix(lists: [list], taste: .empty, seed: 7)
        XCTAssertNotEqual(plain.first?.videoId, "x3")
        let taste = MoodTasteProfile(
            artists: [.init(name: "Loved", weight: 1)],
            likedIds: [],
            avoidIds: []
        )
        let boosted = MoodMixer.scoreMix(lists: [list], taste: taste, seed: 7)
        XCTAssertEqual(boosted.first?.videoId, "x3")
    }

    func testArtistCapAndNoBackToBack() {
        let list = [
            track("a1", "Prolific"),
            track("a2", "Prolific"),
            track("a3", "Prolific"),
            track("a4", "Prolific"),
            track("b1", "Other"),
            track("b2", "Other"),
            track("c1", "Third")
        ]
        let mix = MoodMixer.scoreMix(lists: [list], taste: .empty, seed: 3, limit: 50)
        XCTAssertEqual(mix.filter { $0.artist == "Prolific" }.count, 3)
        for index in 1..<mix.count {
            XCTAssertNotEqual(mix[index - 1].artist, mix[index].artist)
        }
        XCTAssertEqual(mix.count, 6)
    }

    func testSameSeedGivesSameMix() {
        let lists = [filler("a", 6), filler("b", 6)]
        let first = MoodMixer.scoreMix(lists: lists, taste: .empty, seed: 42, limit: 10)
        let second = MoodMixer.scoreMix(lists: lists, taste: .empty, seed: 42, limit: 10)
        XCTAssertEqual(first.map(\.videoId), second.map(\.videoId))
    }

    func testPickPlaylistsOrder() {
        func playlist(_ id: String) -> HomeItem {
            .playlist(PlaylistSummary(id: id, title: id))
        }
        let sections = [
            HomeSection(id: "s1", title: "S1", items: ["p1", "p2", "p3", "p4", "p5"].map(playlist)),
            HomeSection(id: "s2", title: "S2", items: ["p6", "p7"].map(playlist)),
            HomeSection(id: "s3", title: "S3", items: ["p8"].map(playlist))
        ]
        XCTAssertEqual(
            MoodMixer.pickPlaylists(sections: sections, count: 6),
            ["p1", "p2", "p3", "p4", "p6", "p8"]
        )
    }

    func testTasteProfileWeightsAndAvoid() {
        let t1 = Track(videoId: "t1", title: "One", artist: "Artist A")
        let t2 = Track(videoId: "t2", title: "Two", artist: "Artist B")
        let now = 1_000_000.0
        let profile = MoodMixer.buildTasteProfile(
            catalog: ["t1": t1, "t2": t2],
            playLog: ["t1": [now - 3600], "t2": [now - 30 * 86400]],
            lastPlayedAt: [:],
            history: [t2, t1],
            likedIds: ["t1"],
            now: now,
            avoidAll: false
        )
        XCTAssertEqual(profile.artists.first?.name, "artist a")
        XCTAssertEqual(profile.artists.first?.weight ?? 0, 1.0, accuracy: 0.001)
        XCTAssertTrue(profile.avoidIds.contains("t1"))
        XCTAssertFalse(profile.avoidIds.contains("t2"))

        let all = MoodMixer.buildTasteProfile(
            catalog: ["t1": t1, "t2": t2],
            playLog: ["t1": [now - 3600], "t2": [now - 30 * 86400]],
            lastPlayedAt: [:],
            history: [t2, t1],
            likedIds: ["t1"],
            now: now,
            avoidAll: true
        )
        XCTAssertTrue(all.avoidIds.contains("t1"))
        XCTAssertTrue(all.avoidIds.contains("t2"))
    }

    func testSongKeyAndArtistKey() {
        XCTAssertEqual(
            MoodMixer.songKey(title: "Song (Remastered)", artist: "Artist - Topic"),
            MoodMixer.songKey(title: "Song", artist: "Artist")
        )
        XCTAssertEqual(MoodMixer.mainArtist("Artist & Guest"), "Artist")
        XCTAssertEqual(MoodMixer.artistKey("Artist & Guest"), "artist")
        XCTAssertEqual(MoodMixer.forYouSeeds(history: [track("a", "A"), track("b", "B"), track("a", "A")]).map(\.videoId), ["a", "b"])
    }
}
