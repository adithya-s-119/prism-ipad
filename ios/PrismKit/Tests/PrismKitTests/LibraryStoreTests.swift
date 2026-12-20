import XCTest
@testable import PrismKit

final class LibraryStoreTests: XCTestCase {
    private func tempFileURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("prismkit-tests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("library.json")
    }

    private func track(_ id: String, title: String = "Title") -> Track {
        Track(videoId: id, title: title, artist: "Artist")
    }

    func testLikeToggleAndPersist() {
        let fileURL = tempFileURL()
        let store = LibraryStore(fileURL: fileURL)
        XCTAssertTrue(store.snapshot.likedTracks.isEmpty)

        let song = track("v1", title: "Song One")
        XCTAssertTrue(store.toggleLike(song))
        XCTAssertTrue(store.isLiked("v1"))
        XCTAssertEqual(store.snapshot.likedTracks.map(\.videoId), ["v1"])

        let reloaded = LibraryStore(fileURL: fileURL)
        XCTAssertTrue(reloaded.isLiked("v1"))
        XCTAssertEqual(reloaded.snapshot.likedTracks, [song])

        XCTAssertFalse(reloaded.toggleLike(song))
        XCTAssertFalse(reloaded.isLiked("v1"))
        XCTAssertTrue(LibraryStore(fileURL: fileURL).snapshot.likedTracks.isEmpty)
    }

    func testHistoryDedupeAndCap() {
        let fileURL = tempFileURL()
        let store = LibraryStore(fileURL: fileURL)
        let a = track("A")
        let b = track("B")

        store.recordPlay(a)
        store.recordPlay(a)
        XCTAssertEqual(store.snapshot.history.map(\.videoId), ["A"])

        store.recordPlay(b)
        store.recordPlay(a)
        XCTAssertEqual(store.snapshot.history.map(\.videoId), ["A", "B"])

        let capStore = LibraryStore(fileURL: tempFileURL())
        for index in 0..<505 {
            capStore.recordPlay(track("v\(index)"))
        }
        XCTAssertEqual(capStore.snapshot.history.count, 500)
        XCTAssertEqual(capStore.snapshot.history.first?.videoId, "v504")
        XCTAssertEqual(capStore.snapshot.history.last?.videoId, "v5")
        XCTAssertFalse(capStore.snapshot.history.contains { $0.videoId == "v4" })
    }

    func testPlaylistCrudAndPersistence() {
        let fileURL = tempFileURL()
        let store = LibraryStore(fileURL: fileURL)
        let playlist = store.createPlaylist(named: "Road Trip")
        XCTAssertEqual(playlist.name, "Road Trip")
        XCTAssertTrue(playlist.tracks.isEmpty)
        XCTAssertEqual(store.snapshot.playlists.count, 1)

        let song = track("v2", title: "Highway Song")
        store.add(song, toPlaylist: playlist.id)
        store.add(song, toPlaylist: playlist.id)
        XCTAssertEqual(store.snapshot.playlists.first?.tracks.map(\.videoId), ["v2"])

        let reloaded = LibraryStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.snapshot.playlists.first?.tracks, [song])

        reloaded.removeTrack(videoId: "v2", fromPlaylist: playlist.id)
        XCTAssertTrue(reloaded.snapshot.playlists.first?.tracks.isEmpty ?? false)

        reloaded.add(song, toPlaylist: playlist.id)
        reloaded.deletePlaylist(playlist.id)
        XCTAssertTrue(reloaded.snapshot.playlists.isEmpty)
        XCTAssertTrue(LibraryStore(fileURL: fileURL).snapshot.playlists.isEmpty)

        // Unknown IDs are no-ops.
        reloaded.add(song, toPlaylist: UUID())
        reloaded.removeTrack(videoId: "missing", fromPlaylist: UUID())
        reloaded.deletePlaylist(UUID())
        XCTAssertTrue(reloaded.snapshot.playlists.isEmpty)
    }

    func testClearActionsAndPersist() {
        let fileURL = tempFileURL()
        let store = LibraryStore(fileURL: fileURL)
        store.toggleLike(track("v1"))
        store.recordPlay(track("v1"))
        store.createPlaylist(named: "Mix")
        store.clearHistory()
        store.clearLiked()
        store.deleteAllPlaylists()
        XCTAssertTrue(store.snapshot.history.isEmpty)
        XCTAssertTrue(store.snapshot.likedTracks.isEmpty)
        XCTAssertTrue(store.snapshot.playlists.isEmpty)
        let reloaded = LibraryStore(fileURL: fileURL)
        XCTAssertTrue(reloaded.snapshot.history.isEmpty)
        XCTAssertTrue(reloaded.snapshot.likedTracks.isEmpty)
        XCTAssertTrue(reloaded.snapshot.playlists.isEmpty)
    }

    func testCorruptFileLoadsEmpty() throws {
        let fileURL = tempFileURL()
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("{bad".utf8).write(to: fileURL)
        let store = LibraryStore(fileURL: fileURL)
        XCTAssertTrue(store.snapshot.likedTracks.isEmpty)
        XCTAssertTrue(store.snapshot.playlists.isEmpty)
        XCTAssertTrue(store.snapshot.history.isEmpty)
    }
}
