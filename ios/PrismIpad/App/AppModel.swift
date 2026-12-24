import Foundation
import Observation
import PrismKit
import UIKit
import WidgetKit

@MainActor
@Observable
final class AppModel {
    let client: InnerTubeClient
    let artworkResolver: ArtworkResolver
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

    /// High-resolution cover URL for the current track (from the Apple Music catalogue when a
    /// match is found; views fall back to the track's YouTube thumbnail when nil).
    private(set) var resolvedArtworkURL: URL?
    /// Colors extracted from the current cover, driving the album-art synced theme.
    private(set) var artworkPalette: ArtworkPalette?

    @ObservationIgnored private var artworkTask: Task<Void, Never>?
    @ObservationIgnored private var artworkTrackId: String?
    @ObservationIgnored private var artworkCache: [String: URL] = [:]
    @ObservationIgnored private var widgetArtworkTrackId: String?

    var isSignedIn: Bool { cookies.cookie != nil }

    init() {
        let cookies = CookieStore()
        let library = LibraryStore(fileURL: Self.libraryFileURL())
        let cookieBox = cookies.box
        // Anonymous InnerTube calls (visitor bootstrap, player) must not pick up cookies from
        // URLSession's shared cookie store: a fresh guest identity is what escapes googlevideo's
        // 1 MiB range cap for capped sessions. Signed-in calls send their Cookie header explicitly.
        let innerTubeConfig = URLSessionConfiguration.ephemeral
        innerTubeConfig.httpShouldSetCookies = false
        innerTubeConfig.httpCookieStorage = nil
        innerTubeConfig.httpCookieAcceptPolicy = .never
        innerTubeConfig.urlCache = nil
        innerTubeConfig.requestCachePolicy = .reloadIgnoringLocalCacheData
        let innerTubeSession = URLSession(configuration: innerTubeConfig)
        let client = InnerTubeClient(session: innerTubeSession, cookie: { cookieBox.get() })
        let lyricsClient = LyricsClient()
        let player = PlaybackController(client: client, lyricsClient: lyricsClient)
        let artworkResolver = ArtworkResolver()

        self.cookies = cookies
        self.library = library
        self.client = client
        self.lyricsClient = lyricsClient
        self.player = player
        self.artworkResolver = artworkResolver

        let lyricsEnabled = UserDefaults.standard.object(forKey: "lyricsEnabled") as? Bool ?? true
        player.incognitoMode = UserDefaults.standard.bool(forKey: "incognitoMode")
        player.lyricsEnabled = lyricsEnabled
        player.romanizeLyrics = UserDefaults.standard.bool(forKey: "romanizeLyrics")
        player.karaokeEnabled = UserDefaults.standard.bool(forKey: "karaokeEnabled")
        // Legacy default left 15% of the vocal stem; new installs default to full removal (0%).
        if !UserDefaults.standard.bool(forKey: "karaokeVocalLevelMigrated") {
            if let stored = UserDefaults.standard.object(forKey: "karaokeVocalLevel") as? Double,
               abs(stored - 0.15) < 0.001 {
                UserDefaults.standard.set(0.0, forKey: "karaokeVocalLevel")
            }
            UserDefaults.standard.set(true, forKey: "karaokeVocalLevelMigrated")
        }
        if let storedVocalLevel = UserDefaults.standard.object(forKey: "karaokeVocalLevel") as? Double {
            player.karaokeVocalLevel = min(max(storedVocalLevel, 0), 1)
        }
        player.onTrackStarted = { [weak self] track in
            guard let self else { return }
            if !self.player.incognitoMode {
                self.library.recordPlay(track)
            }
            self.loadArtworkAndPalette(for: track)
        }
        player.onStateChanged = { [weak self] in
            self?.syncWidget()
        }
        player.autoplayProvider = { [weak self] seed, recentSeeds, inQueue, songRadio, continuation in
            guard let self else { return (tracks: [], continuation: nil) }
            return await self.fetchAutoplayBatch(
                seed: seed,
                recentSeeds: recentSeeds,
                inQueue: inQueue,
                songRadio: songRadio,
                continuation: continuation
            )
        }
        if #available(iOS 17.0, *) {
            PrismPlaybackIntent.handler = { [weak self] command in
                self?.handleWidgetCommand(command)
            }
        }
        // Restore the last song/queue so the widget can show it and start playback without
        // opening the app (the widget's AudioPlaybackIntent runs in this process). Incognito
        // starts clean: any remembered session is discarded and the widget stays idle.
        if player.incognitoMode {
            player.clearPersistedSession()
            syncWidget()
        } else {
            player.restoreLastSessionIfAvailable()
            if let restoredTrack = player.currentTrack {
                loadArtworkAndPalette(for: restoredTrack)
            }
        }
        Task { [client] in
            await client.warmUp()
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

    // MARK: - Artwork resolution & cover palette

    /// Resolves a high-resolution cover for `track` (Apple Music / iTunes catalogue via the
    /// public search API) and extracts its theme palette. Falls back to the track's YouTube
    /// thumbnail for the palette when no catalogue match exists.
    func loadArtworkAndPalette(for track: Track?) {
        let newId = track?.videoId
        if track != nil, newId == artworkTrackId {
            return
        }
        if newId != artworkTrackId {
            artworkPalette = nil
            widgetArtworkTrackId = nil
        }
        artworkTrackId = newId
        artworkTask?.cancel()
        guard let track else {
            resolvedArtworkURL = nil
            artworkPalette = nil
            syncWidget()
            return
        }
        let cachedHighRes = artworkCache[track.videoId]
        resolvedArtworkURL = cachedHighRes
        let fallbackURL = track.thumbnailURL
        let resolver = artworkResolver
        artworkTask = Task { [weak self] in
            guard let self else { return }
            var highRes = cachedHighRes
            if highRes == nil {
                highRes = await resolver.resolveArtwork(for: track)
                if let highRes {
                    self.artworkCache[track.videoId] = highRes
                }
            }
            guard !Task.isCancelled, self.player.currentTrack?.videoId == track.videoId else { return }
            if let highRes {
                self.resolvedArtworkURL = highRes
                self.player.updateNowPlayingArtwork(url: highRes, for: track)
            }
            guard let artURL = highRes ?? fallbackURL,
                  let image = await Self.loadArtworkImage(artURL) else {
                self.artworkPalette = nil
                self.syncWidget()
                return
            }
            guard !Task.isCancelled, self.player.currentTrack?.videoId == track.videoId else { return }
            let processed = await Task.detached(priority: .utility) {
                (ArtworkPalette.extract(from: image), Self.widgetArtworkJPEG(from: image))
            }.value
            guard !Task.isCancelled, self.player.currentTrack?.videoId == track.videoId else { return }
            if let data = processed.1,
               PrismWidgetStore.writeArtwork(data: data, fileName: PrismWidgetConfig.artworkFileName) {
                self.widgetArtworkTrackId = track.videoId
            }
            if let palette = processed.0 {
                self.artworkPalette = palette
            }
            self.syncWidget()
        }
    }

    nonisolated private static func loadArtworkImage(_ url: URL) async -> UIImage? {
        guard let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
        return UIImage(data: data)
    }

    /// Downscales the cover to a compact JPEG for the home-screen widget's background/artwork.
    nonisolated private static func widgetArtworkJPEG(from image: UIImage, maxDimension: CGFloat = 700) -> Data? {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = min(1, maxDimension / max(size.width, size.height))
        let target = CGSize(
            width: max(1, (size.width * scale).rounded()),
            height: max(1, (size.height * scale).rounded())
        )
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        let resized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return resized.jpegData(compressionQuality: 0.82)
    }

    // MARK: - Home-screen widget

    /// Handles buttons pressed in the Now Playing widget. Called by `PrismPlaybackIntent`
    /// (an `AudioPlaybackIntent` that iOS runs in the app's process).
    func handleWidgetCommand(_ command: String) {
        switch command {
        case "playPause":
            player.togglePlayPause()
        case "next":
            Task { await player.next() }
        case "previous":
            Task { await player.previous() }
        case "toggleLike":
            if let track = player.currentTrack {
                toggleLike(track)
            }
        default:
            break
        }
    }

    /// Writes the current playback state, cover colors and cover file to the shared App Group
    /// and reloads the widget timelines.
    func syncWidget() {
        let now = Date().timeIntervalSince1970
        let widgetShape = UserDefaults.standard.string(forKey: "widgetShape")
        let widgetLayout = UserDefaults.standard.string(forKey: "widgetLayout")
        guard !player.incognitoMode, let track = player.currentTrack else {
            let idle = PrismNowPlayingSnapshot(
                trackId: nil,
                title: "",
                artist: "",
                album: nil,
                isPlaying: false,
                position: 0,
                duration: 0,
                updatedAt: now,
                canGoPrevious: false,
                canGoNext: false,
                isLiked: false,
                artworkFile: nil,
                widgetShape: widgetShape,
                widgetLayout: widgetLayout
            )
            PrismWidgetStore.write(snapshot: idle)
            WidgetCenter.shared.reloadAllTimelines()
            return
        }
        let isLiked = library.snapshot.likedTracks.contains { $0.videoId == track.videoId }
        let palette = artworkPalette
        // Keep the previous cover/palette while the same track is restored at launch (or while
        // new artwork loads), so the widget never flashes empty on relaunch.
        let previous = PrismWidgetStore.readSnapshot()
        let previousMatches = previous?.trackId == track.videoId
        var artworkFile: String?
        if widgetArtworkTrackId == track.videoId,
           let url = PrismWidgetStore.artworkURL(fileName: PrismWidgetConfig.artworkFileName),
           FileManager.default.fileExists(atPath: url.path) {
            artworkFile = PrismWidgetConfig.artworkFileName
        } else if previousMatches {
            artworkFile = previous?.artworkFile
        }
        let primaryARGB = palette?.primary.argb ?? (previousMatches ? previous?.palettePrimaryARGB : nil)
        let secondaryARGB = palette?.secondary.argb ?? (previousMatches ? previous?.paletteSecondaryARGB : nil)
        let averageARGB = palette?.average.argb ?? (previousMatches ? previous?.paletteAverageARGB : nil)
        let snapshot = PrismNowPlayingSnapshot(
            trackId: track.videoId,
            title: track.title,
            artist: track.artist,
            album: track.album,
            isPlaying: player.isActivelyPlaying,
            position: max(0, player.livePosition),
            duration: max(player.duration, 0),
            updatedAt: now,
            canGoPrevious: true,
            canGoNext: true,
            isLiked: isLiked,
            artworkFile: artworkFile,
            palettePrimaryARGB: primaryARGB,
            paletteSecondaryARGB: secondaryARGB,
            paletteAverageARGB: averageARGB,
            widgetShape: widgetShape,
            widgetLayout: widgetLayout
        )
        PrismWidgetStore.write(snapshot: snapshot)
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: - Likes

    @discardableResult
    func toggleLike(_ track: Track) -> Bool {
        let liked = library.toggleLike(track)
        library.markYouTubeLike(videoId: track.videoId, liked: liked)
        libraryRevision &+= 1
        syncWidget()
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
                    self.syncWidget()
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
    /// local likes, and pushes local playlists that aren't on YouTube yet. Fetching happens
    /// concurrently; pushing pending likes/playlists runs in the background after the lists
    /// are already visible.
    func syncLibrary() async {
        guard isSignedIn, !isSyncingLibrary else { return }
        isSyncingLibrary = true
        librarySyncError = nil
        defer { isSyncingLibrary = false }

        let client = self.client
        let landingTask = Task { () -> Result<LibraryLanding, Error> in
            do {
                return .success(try await client.library())
            } catch {
                return .failure(error)
            }
        }
        let likedTask = Task { () -> [Track]? in
            do {
                return try await client.likedSongs()
            } catch {
                return nil
            }
        }
        let accountTask = Task { () -> AccountInfo? in
            do {
                return try await client.accountInfo()
            } catch {
                return nil
            }
        }

        switch await landingTask.value {
        case .success(let landing):
            guard isSignedIn else { return }
            remotePlaylists = landing.playlists
            remoteAlbums = landing.albums
            remoteArtists = landing.artists
            likedSongsBrowseId = landing.likedSongsBrowseId ?? InnerTubeParser.likedSongsBrowseId
        case .failure:
            librarySyncError = "Couldn't load your YouTube Music library."
            return
        }

        var pendingLikes: [String] = []
        if let liked = await likedTask.value {
            guard isSignedIn else { return }
            pendingLikes = library.applyRemoteLikes(remoteTracks: liked)
            libraryRevision &+= 1
        }
        if let info = await accountTask.value {
            guard isSignedIn else { return }
            account = info
        }
        guard isSignedIn else { return }
        lastLibrarySync = Date()

        if !pendingLikes.isEmpty {
            Task { [weak self] in
                await self?.pushPendingLikes(pendingLikes)
            }
        }
        if library.snapshot.playlists.contains(where: { $0.remoteId == nil }) {
            Task { [weak self] in
                await self?.pushUnlinkedPlaylists()
            }
        }
    }

    private func pushPendingLikes(_ videoIds: [String]) async {
        var changed = false
        for videoId in videoIds {
            guard isSignedIn else { break }
            do {
                try await client.setLiked(videoId: videoId, liked: true)
                library.markYouTubeLike(videoId: videoId, liked: true)
                changed = true
            } catch {
                continue
            }
        }
        if changed {
            libraryRevision &+= 1
        }
    }

    private func pushUnlinkedPlaylists() async {
        let unlinked = library.snapshot.playlists.filter { $0.remoteId == nil }
        for playlist in unlinked {
            guard isSignedIn else { return }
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

    /// Creates a new playlist that already contains `track`. When signed in, the mirrored
    /// YouTube Music playlist is created with the track in it too, avoiding the race where the
    /// remote playlist id has not arrived yet.
    @discardableResult
    func createLocalPlaylist(named name: String, adding track: Track) -> LocalPlaylist {
        let playlist = library.createPlaylist(named: name)
        library.add(track, toPlaylist: playlist.id)
        libraryRevision &+= 1
        if isSignedIn {
            let localId = playlist.id
            let title = playlist.name
            let videoId = track.videoId
            Task { [weak self] in
                guard let self else { return }
                if let remoteId = try? await self.client.createPlaylist(title: title, videoIds: [videoId]) {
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

    // MARK: - Incognito mode

    /// Turns listening privacy on or off. Persisted like the other playback settings, and the
    /// active player state is kept in sync so plays are neither recorded nor remembered.
    func setIncognitoMode(_ enabled: Bool) {
        guard player.incognitoMode != enabled else { return }
        UserDefaults.standard.set(enabled, forKey: "incognitoMode")
        player.setIncognitoMode(enabled)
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
