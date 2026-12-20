import Foundation
import Observation
import PrismKit

@MainActor
@Observable
final class AppModel {
    let client: InnerTubeClient
    let lyricsClient: LyricsClient
    let library: LibraryStore
    let cookies: CookieStore
    let player: PlaybackController

    /// Bumped after library mutations so SwiftUI views re-read the store's snapshot.
    private(set) var libraryRevision = 0
    /// Signed-in YouTube Music library, refreshed by `syncLibrary()`.
    private(set) var remotePlaylists: [PlaylistSummary] = []
    private(set) var remoteAlbums: [AlbumSummary] = []
    private(set) var remoteArtists: [ArtistSummary] = []
    private(set) var likedSongsBrowseId: String?
    private(set) var account: AccountInfo?
    private(set) var isSyncingLibrary = false
    private(set) var lastLibrarySync: Date?
    var librarySyncError: String?

    var isSignedIn: Bool { cookies.cookie != nil }

    init() {
        let cookies = CookieStore()
        let library = LibraryStore(fileURL: Self.libraryFileURL())
        let cookieBox = cookies.box
        let client = InnerTubeClient(cookie: { cookieBox.get() })
        let lyricsClient = LyricsClient()
        let player = PlaybackController(client: client, lyricsClient: lyricsClient)

        self.cookies = cookies
        self.library = library
        self.client = client
        self.lyricsClient = lyricsClient
        self.player = player

        let lyricsEnabled = UserDefaults.standard.object(forKey: "lyricsEnabled") as? Bool ?? true
        player.lyricsEnabled = lyricsEnabled
        player.onTrackStarted = { [weak library] track in
            library?.recordPlay(track)
        }
        if cookies.cookie != nil {
            Task { [weak self] in
                await self?.syncLibrary()
            }
        }
    }

    private static func libraryFileURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base
            .appendingPathComponent("Prism", isDirectory: true)
            .appendingPathComponent("library.json")
    }

    func play(_ track: Track, in tracks: [Track]) async {
        let list = tracks.isEmpty ? [track] : tracks
        let index = list.firstIndex(of: track) ?? 0
        await player.play(tracks: list, startAt: index)
    }

    func playShuffled(_ tracks: [Track]) async {
        await player.playShuffled(tracks)
    }

    @discardableResult
    func toggleLike(_ track: Track) -> Bool {
        let liked = library.toggleLike(track)
        library.markYouTubeLike(videoId: track.videoId, liked: liked)
        libraryRevision &+= 1
        if isSignedIn {
            let videoId = track.videoId
            Task { [weak self] in
                guard let self else { return }
                do {
                    try await self.client.setLiked(videoId: videoId, liked: liked)
                } catch {
                    // Keep the account's known state accurate so the next sync reconciles it.
                    self.library.markYouTubeLike(videoId: videoId, liked: !liked)
                    self.libraryRevision &+= 1
                }
            }
        }
        return liked
    }

    // MARK: - Account

    @discardableResult
    func signIn(cookie raw: String) -> Bool {
        let saved = cookies.save(raw)
        if saved {
            player.errorMessage = nil
            library.resetYouTubeLikesTracking()
            libraryRevision &+= 1
            Task { [weak self] in
                await self?.syncLibrary()
            }
        }
        return saved
    }

    func signOut() {
        cookies.clear()
        library.resetYouTubeLikesTracking()
        libraryRevision &+= 1
        remotePlaylists = []
        remoteAlbums = []
        remoteArtists = []
        likedSongsBrowseId = nil
        account = nil
        lastLibrarySync = nil
        librarySyncError = nil
    }

    // MARK: - YouTube Music library sync

    /// Loads the account's playlists, albums and artists, two-way syncs Liked Music with
    /// local likes, and pushes local playlists that aren't on YouTube yet.
    func syncLibrary() async {
        guard isSignedIn, !isSyncingLibrary else { return }
        isSyncingLibrary = true
        librarySyncError = nil
        defer { isSyncingLibrary = false }

        do {
            let landing = try await client.library()
            guard isSignedIn else { return }
            remotePlaylists = landing.playlists
            remoteAlbums = landing.albums
            remoteArtists = landing.artists
            likedSongsBrowseId = landing.likedSongsBrowseId ?? InnerTubeParser.likedSongsBrowseId
        } catch {
            librarySyncError = "Couldn't load your YouTube Music library."
            return
        }

        if let liked = try? await client.likedSongs() {
            guard isSignedIn else { return }
            let pendingUploads = library.applyRemoteLikes(remoteTracks: liked)
            libraryRevision &+= 1
            for videoId in pendingUploads.prefix(50) {
                guard isSignedIn else { return }
                do {
                    try await client.setLiked(videoId: videoId, liked: true)
                    library.markYouTubeLike(videoId: videoId, liked: true)
                } catch {
                    break
                }
            }
            libraryRevision &+= 1
        }

        await pushUnlinkedPlaylists()
        guard isSignedIn else { return }
        if let info = try? await client.accountInfo() {
            account = info
        }
        lastLibrarySync = Date()
    }

    private func pushUnlinkedPlaylists() async {
        for playlist in library.snapshot.playlists where playlist.remoteId == nil {
            do {
                let remoteId = try await client.createPlaylist(
                    title: playlist.name,
                    videoIds: playlist.tracks.map(\.videoId)
                )
                library.linkPlaylist(playlist.id, remoteId: "VL" + remoteId)
                libraryRevision &+= 1
            } catch {
                continue
            }
        }
    }

    // MARK: - Local playlists (mirrored to YouTube Music when signed in)

    @discardableResult
    func createLocalPlaylist(named name: String) -> LocalPlaylist {
        let playlist = library.createPlaylist(named: name)
        libraryRevision &+= 1
        if isSignedIn {
            let localId = playlist.id
            let title = playlist.name
            Task { [weak self] in
                guard let self else { return }
                if let remoteId = try? await self.client.createPlaylist(title: title, videoIds: []) {
                    self.library.linkPlaylist(localId, remoteId: "VL" + remoteId)
                    self.libraryRevision &+= 1
                }
            }
        }
        return playlist
    }

    func addTrack(_ track: Track, toLocalPlaylist id: UUID) {
        library.add(track, toPlaylist: id)
        libraryRevision &+= 1
        guard isSignedIn,
              let remoteId = library.snapshot.playlists.first(where: { $0.id == id })?.remoteId else {
            return
        }
        let videoId = track.videoId
        Task { [weak self] in
            guard let self else { return }
            try? await self.client.addToPlaylist(playlistId: remoteId, videoId: videoId)
        }
    }

    func removeTrack(videoId: String, fromLocalPlaylist id: UUID) {
        let remoteId = library.snapshot.playlists.first(where: { $0.id == id })?.remoteId
        library.removeTrack(videoId: videoId, fromPlaylist: id)
        libraryRevision &+= 1
        guard isSignedIn, let remoteId else { return }
        Task { [weak self] in
            guard let self else { return }
            try? await self.client.removeFromPlaylist(playlistId: remoteId, videoId: videoId)
        }
    }

    func renameLocalPlaylist(_ id: UUID, name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let remoteId = library.snapshot.playlists.first(where: { $0.id == id })?.remoteId
        library.renamePlaylist(id, name: trimmed)
        libraryRevision &+= 1
        guard isSignedIn, let remoteId else { return }
        Task { [weak self] in
            guard let self else { return }
            try? await self.client.renamePlaylist(playlistId: remoteId, title: trimmed)
        }
    }

    func deleteLocalPlaylist(_ id: UUID) {
        let remoteId = library.snapshot.playlists.first(where: { $0.id == id })?.remoteId
        library.deletePlaylist(id)
        libraryRevision &+= 1
        guard isSignedIn, let remoteId else { return }
        Task { [weak self] in
            guard let self else { return }
            try? await self.client.deletePlaylist(playlistId: remoteId)
        }
    }

    func addTrack(_ track: Track, toRemotePlaylist playlistId: String) async {
        guard isSignedIn else { return }
        try? await client.addToPlaylist(playlistId: playlistId, videoId: track.videoId)
    }

    // MARK: - Library bookkeeping

    func touchLibrary() {
        libraryRevision &+= 1
    }

    func clearHistory() {
        library.clearHistory()
        touchLibrary()
    }

    func clearLikes() {
        library.clearLiked()
        touchLibrary()
    }

    func clearPlaylists() {
        library.deleteAllPlaylists()
        touchLibrary()
    }
}
