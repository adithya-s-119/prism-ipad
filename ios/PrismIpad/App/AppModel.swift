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

    @discardableResult
    func toggleLike(_ track: Track) -> Bool {
        let liked = library.toggleLike(track)
        libraryRevision &+= 1
        return liked
    }

    @discardableResult
    func signIn(cookie raw: String) -> Bool {
        let saved = cookies.save(raw)
        if saved {
            player.errorMessage = nil
        }
        return saved
    }

    func signOut() {
        cookies.clear()
    }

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
