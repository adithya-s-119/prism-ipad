import XCTest
@testable import PrismKit

private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}

final class QueueTests: XCTestCase {
    private func makeTracks(_ ids: [String]) -> [Track] {
        ids.map { Track(videoId: $0, title: "Song \($0)", artist: "Artist") }
    }

    func testEmptyQueue() {
        var queue = Queue()
        XCTAssertNil(queue.current)
        XCTAssertNil(queue.next())
        XCTAssertNil(queue.previous())
        XCTAssertNil(queue.jump(to: 0))
        queue.remove(at: 0)
        queue.remove(at: 5)
        XCTAssertTrue(queue.tracks.isEmpty)
    }

    func testNextRespectsRepeatModes() {
        let tracks = makeTracks(["a", "b", "c"])

        var off = Queue(tracks: tracks, startAt: 2)
        XCTAssertEqual(off.next()?.videoId, nil)
        XCTAssertEqual(off.current?.videoId, "c")

        var all = Queue(tracks: tracks, startAt: 2)
        all.repeatMode = .all
        XCTAssertEqual(all.next()?.videoId, "a")
        XCTAssertEqual(all.currentIndex, 0)

        var one = Queue(tracks: tracks, startAt: 2)
        one.repeatMode = .one
        XCTAssertEqual(one.next()?.videoId, "c")
        XCTAssertEqual(one.currentIndex, 2)

        var start = Queue(tracks: tracks)
        XCTAssertNil(start.current)
        XCTAssertEqual(start.next()?.videoId, "a")
        XCTAssertEqual(start.currentIndex, 0)

        var middle = Queue(tracks: tracks, startAt: 0)
        XCTAssertEqual(middle.next()?.videoId, "b")
        XCTAssertEqual(middle.next()?.videoId, "c")
    }

    func testPrevious() {
        let tracks = makeTracks(["a", "b", "c"])
        var queue = Queue(tracks: tracks, startAt: 1)
        XCTAssertEqual(queue.previous()?.videoId, "a")
        XCTAssertEqual(queue.currentIndex, 0)
        XCTAssertNil(queue.previous())
        XCTAssertEqual(queue.currentIndex, 0)

        _ = queue.jump(to: 1)
        queue.repeatMode = .one
        XCTAssertEqual(queue.previous()?.videoId, "a")
        XCTAssertEqual(queue.currentIndex, 0)
        XCTAssertEqual(queue.previous()?.videoId, "a")
        XCTAssertEqual(queue.currentIndex, 0)

        var start = Queue(tracks: tracks)
        XCTAssertEqual(start.previous()?.videoId, "a")
    }

    func testRepeatOneExplicitNextAdvancesMidQueue() {
        // Repeat-one restarts the current song on auto-advance (end of track) and at the
        // last index, but an explicit Next tap mid-queue still moves to the next track.
        var queue = Queue(tracks: makeTracks(["a", "b", "c"]), startAt: 0)
        queue.repeatMode = .one
        XCTAssertEqual(queue.next()?.videoId, "b")
        XCTAssertEqual(queue.currentIndex, 1)
        XCTAssertEqual(queue.next()?.videoId, "c")
        XCTAssertEqual(queue.currentIndex, 2)
        XCTAssertEqual(queue.next()?.videoId, "c")
        XCTAssertEqual(queue.currentIndex, 2)
    }

    func testJump() {
        var queue = Queue(tracks: makeTracks(["a", "b", "c"]), startAt: 0)
        XCTAssertEqual(queue.jump(to: 2)?.videoId, "c")
        XCTAssertEqual(queue.currentIndex, 2)
        XCTAssertNil(queue.jump(to: 3))
        XCTAssertNil(queue.jump(to: -1))
        XCTAssertEqual(queue.currentIndex, 2)
        XCTAssertEqual(queue.current?.videoId, "c")
    }

    func testPlayNextAndAppend() {
        var queue = Queue(tracks: makeTracks(["a", "b"]), startAt: 0)
        queue.playNext(Track(videoId: "x", title: "X", artist: "Artist"))
        XCTAssertEqual(queue.tracks.map(\.videoId), ["a", "x", "b"])
        XCTAssertEqual(queue.current?.videoId, "a")
        XCTAssertEqual(queue.next()?.videoId, "x")

        queue.append(Track(videoId: "y", title: "Y", artist: "Artist"))
        XCTAssertEqual(queue.tracks.map(\.videoId), ["a", "x", "b", "y"])

        var empty = Queue()
        empty.playNext(Track(videoId: "z", title: "Z", artist: "Artist"))
        XCTAssertEqual(empty.tracks.map(\.videoId), ["z"])
        XCTAssertEqual(empty.next()?.videoId, "z")
        XCTAssertEqual(empty.currentIndex, 0)
    }

    func testRemoveAdjustsIndex() {
        var queue = Queue(tracks: makeTracks(["a", "b", "c"]), startAt: 1)
        queue.remove(at: 1)
        XCTAssertEqual(queue.tracks.map(\.videoId), ["a", "c"])
        XCTAssertEqual(queue.currentIndex, 1)
        XCTAssertEqual(queue.current?.videoId, "c")

        queue.remove(at: 1)
        XCTAssertEqual(queue.tracks.map(\.videoId), ["a"])
        XCTAssertNil(queue.currentIndex)
        XCTAssertNil(queue.current)

        var before = Queue(tracks: makeTracks(["a", "b", "c"]), startAt: 2)
        before.remove(at: 0)
        XCTAssertEqual(before.tracks.map(\.videoId), ["b", "c"])
        XCTAssertEqual(before.currentIndex, 1)
        XCTAssertEqual(before.current?.videoId, "c")

        let snapshot = before.tracks
        before.remove(at: 99)
        XCTAssertEqual(before.tracks, snapshot)
        XCTAssertEqual(before.currentIndex, 1)
    }

    func testShufflePreservesCurrentAndRestoresOriginal() {
        let tracks = makeTracks(["a", "b", "c", "d", "e"])
        var queue = Queue(tracks: tracks, startAt: 2)
        var rng = SeededGenerator(seed: 42)

        queue.toggleShuffle(using: &rng)
        XCTAssertTrue(queue.isShuffled)
        XCTAssertEqual(queue.tracks.count, 5)
        XCTAssertEqual(queue.currentIndex, 2)
        XCTAssertEqual(queue.current?.videoId, "c")
        XCTAssertEqual(Set(queue.tracks.map(\.videoId)), Set(["a", "b", "c", "d", "e"]))

        queue.toggleShuffle(using: &rng)
        XCTAssertFalse(queue.isShuffled)
        XCTAssertEqual(queue.tracks, tracks)
        XCTAssertEqual(queue.currentIndex, 2)
        XCTAssertEqual(queue.current?.videoId, "c")
    }

    func testCycleRepeat() {
        var queue = Queue()
        XCTAssertEqual(queue.repeatMode, .off)
        queue.cycleRepeat()
        XCTAssertEqual(queue.repeatMode, .all)
        queue.cycleRepeat()
        XCTAssertEqual(queue.repeatMode, .one)
        queue.cycleRepeat()
        XCTAssertEqual(queue.repeatMode, .off)
    }
}
