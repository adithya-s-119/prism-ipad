import XCTest
@testable import PrismKit

final class AutoplayTests: XCTestCase {
    private func track(_ id: String, _ title: String, _ artist: String) -> Track {
        Track(videoId: id, title: title, artist: artist)
    }

    func testArrangeSpreadsArtistsAndFreshShare() {
        let own = [
            track("o1", "Own One", "Alpha"),
            track("o2", "Own Two", "Alpha"),
            track("o3", "Own Three", "Beta"),
            track("o4", "Own Four", "Gamma")
        ]
        let fresh = (1...8).map { index in
            track("y\(index)", "Fresh \(index)", "Artist \(index % 4)")
        }
        let result = AutoplayMixer.arrange(known: own, fresh: fresh, size: 12, freshShare: 0.6, perArtist: 3)
        XCTAssertEqual(result.count, 12)
        for index in 1..<result.count {
            XCTAssertNotEqual(
                AutoplayMixer.artistKey(result[index - 1]),
                AutoplayMixer.artistKey(result[index])
            )
        }
        let counts = Dictionary(grouping: result, by: AutoplayMixer.artistKey).mapValues { $0.count }
        XCTAssertTrue(counts.values.allSatisfy { $0 <= 3 })
        let freshCount = result.filter { $0.videoId.hasPrefix("y") }.count
        XCTAssertTrue((7...8).contains(freshCount), "fresh=\(freshCount)")
    }

    func testBatchSongRadioUsesYouTubeOnlyAndFilters() {
        let own = [track("o1", "Own", "Artist O")]
        let youtube = [
            track("y1", "Seed", "A"),
            track("y2", "Recent", "B"),
            track("y3", "Queued", "C"),
            track("y4", "New One", "D"),
            track("y5", "New Two", "E")
        ]
        let batch = AutoplayMixer.batch(
            own: own,
            youtube: youtube,
            songRadio: true,
            inQueue: ["y3"],
            heardLately: ["y2"]
        )
        XCTAssertEqual(batch.map(\.videoId), ["y1", "y4", "y5"])
    }

    func testBatchMixedIncludesOwnAndYouTube() {
        let own = [
            track("o1", "Own One", "O1"),
            track("o2", "Own Two", "O2"),
            track("o3", "Own Three", "O3"),
            track("o4", "Own Four", "O4")
        ]
        let youtube = (1...6).map { track("y\($0)", "YT \($0)", "Y\($0)") }
        let batch = AutoplayMixer.batch(
            own: own,
            youtube: youtube,
            songRadio: false,
            inQueue: [],
            heardLately: []
        )
        XCTAssertEqual(batch.count, 10)
        XCTAssertEqual(batch.filter { $0.videoId.hasPrefix("o") }.count, 4)
        XCTAssertEqual(batch.filter { $0.videoId.hasPrefix("y") }.count, 6)
    }

    func testLocalPicksScoresCoListeningAndSameArtist() {
        let seed = track("seed", "Seed", "Radiohead")
        let sameArtist = track("a1", "Creep", "Radiohead")
        let coListened = track("c2", "Some Other", "Other Band")
        let unrelated = track("u1", "Unrelated", "Nobody")
        let playLog: [String: [TimeInterval]] = [
            "seed": [1000, 5000],
            "c2": [1010, 5010],
            "a1": [2000],
            "u1": [9000]
        ]
        let picks = AutoplayMixer.localPicks(
            seedTracks: [seed],
            pool: [sameArtist, coListened, unrelated, seed],
            playLog: playLog,
            playCounts: ["a1": 5, "c2": 1],
            likedIds: ["a1"],
            exclude: [],
            limit: 10
        )
        XCTAssertFalse(picks.contains { $0.track.videoId == "seed" })
        XCTAssertEqual(picks.first { $0.track.videoId == "a1" }?.close, true)
        XCTAssertEqual(picks.first { $0.track.videoId == "c2" }?.close, true)
        XCTAssertEqual(picks.first { $0.track.videoId == "u1" }?.close, false)

        let youtube = [track("y1", "YT Song", "Other Band")]
        let beside = AutoplayMixer.besideYouTube(picks: picks, seeds: [seed], youtube: youtube)
        let ids = Set(beside.map(\.videoId))
        XCTAssertTrue(ids.contains("a1"))
        XCTAssertTrue(ids.contains("c2"))
        XCTAssertFalse(ids.contains("u1"))
    }
}
