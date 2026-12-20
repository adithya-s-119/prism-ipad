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

    func testRemoteLikeSyncMergesAndReturnsLocalOnly() {
        let fileURL = tempFileURL()
        let store = LibraryStore(fileURL: fileURL)
        let localOnly = track("local1", title: "Local One")
        let remoteKept = track("remote2", title: "Remote Two")
        let unlikedElsewhere = track("remote3", title: "Remote Three")
        store.toggleLike(localOnly)
        store.toggleLike(remoteKept)
        store.toggleLike(unlikedElsewhere)
        // Simulate a previous sync that knew remote2 and remote3 were on YouTube.
        store.markYouTubeLike(videoId: "remote2", liked: true)
        store.markYouTubeLike(videoId: "remote3", liked: true)

        let remoteNow = [track("remote4", title: "Remote Four"), remoteKept]
        let pending = store.applyRemoteLikes(remoteTracks: remoteNow)

        // local1 was never synced → pending upload; remote3 was unliked elsewhere → removed.
        XCTAssertEqual(pending, ["local1"])
        let ids = store.snapshot.likedTracks.map(\.videoId)
        XCTAssertTrue(ids.contains("local1"))
        XCTAssertTrue(ids.contains("remote4"))
        XCTAssertTrue(ids.contains("remote2"))
        XCTAssertFalse(ids.contains("remote3"))
        XCTAssertEqual(Set(store.snapshot.youTubeLikedIds), ["remote4", "remote2"])

        // After the push succeeds, the local-only like is no longer pending.
        store.markYouTubeLike(videoId: "local1", liked: true)
        XCTAssertEqual(store.applyRemoteLikes(remoteTracks: remoteNow + [localOnly]), [])
    }

    func testPlayCountsAndTopLists() {
        let store = LibraryStore(fileURL: tempFileURL())
        let a = Track(videoId: "a", title: "A", artist: "Singer One")
        let b = Track(videoId: "b", title: "B", artist: "Singer Two")
        let c = Track(videoId: "c", title: "C", artist: "Singer One")
        store.recordPlay(a)
        store.recordPlay(a)
        store.recordPlay(a)
        store.recordPlay(b)
        store.recordPlay(b)
        store.recordPlay(c)
        XCTAssertEqual(store.totalPlays, 6)

        let top = store.topTracks(limit: 2)
        XCTAssertEqual(top.map(\.track.videoId), ["a", "b"])
        XCTAssertEqual(top.map(\.count), [3, 2])

        let artists = store.topArtists(limit: 2)
        XCTAssertEqual(artists.first?.name, "Singer One")
        XCTAssertEqual(artists.first?.count, 4)
        XCTAssertEqual(artists.last?.name, "Singer Two")

        store.clearHistory()
        XCTAssertEqual(store.totalPlays, 0)
        XCTAssertTrue(store.topTracks().isEmpty)
    }

    func testPlaylistLinkAndRenamePersist() {
        let fileURL = tempFileURL()
        let store = LibraryStore(fileURL: fileURL)
        let playlist = store.createPlaylist(named: "Mix")
        store.linkPlaylist(playlist.id, remoteId: "VLPLxyz")
        store.renamePlaylist(playlist.id, name: "Road Mix")
        let reloaded = LibraryStore(fileURL: fileURL)
        let saved = reloaded.snapshot.playlists.first
        XCTAssertEqual(saved?.name, "Road Mix")
        XCTAssertEqual(saved?.remoteId, "VLPLxyz")
    }

    func testLegacySnapshotDecodesWithDefaults() throws {
        let fileURL = tempFileURL()
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let legacy = """
        {"likedTracks":[],"playlists":[{"id":"\(UUID().uuidString)","name":"Old","tracks":[]}],"history":[]}
        """
        try Data(legacy.utf8).write(to: fileURL)
        let store = LibraryStore(fileURL: fileURL)
        XCTAssertEqual(store.snapshot.playlists.first?.name, "Old")
        XCTAssertNil(store.snapshot.playlists.first?.remoteId)
        XCTAssertTrue(store.snapshot.youTubeLikedIds.isEmpty)
        XCTAssertTrue(store.snapshot.playCounts.isEmpty)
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

    func testHomeHighlightsUsePlayTimestamps() {
        let store = LibraryStore(fileURL: tempFileURL())
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let a = Track(videoId: "a", title: "A", artist: "Artist One")
        let b = Track(videoId: "b", title: "B", artist: "Artist Two")
        let c = Track(videoId: "c", title: "C", artist: "Artist Three")
        let old = Track(videoId: "old", title: "Old", artist: "Artist Four")
        let recent = Track(videoId: "recent", title: "Recent", artist: "Artist Five")

        store.recordPlay(a, at: now.addingTimeInterval(-5 * 86400))
        store.recordPlay(a, at: now.addingTimeInterval(-4 * 86400))
        store.recordPlay(a, at: now.addingTimeInterval(-3 * 86400))
        store.recordPlay(b, at: now.addingTimeInterval(-6 * 86400))
        store.recordPlay(b, at: now.addingTimeInterval(-2 * 86400))
        store.recordPlay(c, at: now.addingTimeInterval(-1 * 86400))
        store.recordPlay(old, at: now.addingTimeInterval(-70 * 86400))
        store.recordPlay(old, at: now.addingTimeInterval(-65 * 86400))
        store.recordPlay(recent, at: now.addingTimeInterval(-3600))

        XCTAssertEqual(store.onRepeat(limit: 2, now: now).map(\.videoId), ["a", "b"])
        XCTAssertEqual(store.repeatRewind(limit: 5, now: now).map(\.videoId), ["old"])

        store.toggleLike(c)
        store.toggleLike(recent)
        store.toggleLike(old)
        let forgotten = store.forgottenFavourites(limit: 10, now: now)
        XCTAssertTrue(forgotten.contains { $0.videoId == "old" })
        XCTAssertFalse(forgotten.contains { $0.videoId == "recent" })
        XCTAssertFalse(forgotten.contains { $0.videoId == "c" })
        XCTAssertEqual(store.listenAgain(limit: 2).map(\.videoId), ["recent", "old"])
    }
}
