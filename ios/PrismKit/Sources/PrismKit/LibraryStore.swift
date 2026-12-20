import Foundation

public struct LocalPlaylist: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var tracks: [Track]

    public init(id: UUID = UUID(), name: String, tracks: [Track] = []) {
        self.id = id
        self.name = name
        self.tracks = tracks
    }
}

public struct LibrarySnapshot: Codable, Equatable, Sendable {
    public var likedTracks: [Track]
    public var playlists: [LocalPlaylist]
    public var history: [Track]

    public init(
        likedTracks: [Track] = [],
        playlists: [LocalPlaylist] = [],
        history: [Track] = []
    ) {
        self.likedTracks = likedTracks
        self.playlists = playlists
        self.history = history
    }
}

/// On-device library: liked songs, local playlists and recent plays, persisted as JSON.
public final class LibraryStore {
    public static let historyLimit = 500

    private let fileURL: URL
    public private(set) var snapshot: LibrarySnapshot

    public init(fileURL: URL) {
        self.fileURL = fileURL
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode(LibrarySnapshot.self, from: data) {
            self.snapshot = decoded
        } else {
            self.snapshot = LibrarySnapshot()
        }
    }

    // MARK: - Likes

    /// Returns the new liked state.
    @discardableResult
    public func toggleLike(_ track: Track) -> Bool {
        if let index = snapshot.likedTracks.firstIndex(where: { $0.videoId == track.videoId }) {
            snapshot.likedTracks.remove(at: index)
            save()
            return false
        }
        snapshot.likedTracks.insert(track, at: 0)
        save()
        return true
    }

    public func isLiked(_ videoId: String) -> Bool {
        snapshot.likedTracks.contains { $0.videoId == videoId }
    }

    // MARK: - History

    public func recordPlay(_ track: Track) {
        if snapshot.history.first?.videoId == track.videoId {
            return
        }
        snapshot.history.removeAll { $0.videoId == track.videoId }
        snapshot.history.insert(track, at: 0)
        if snapshot.history.count > Self.historyLimit {
            snapshot.history = Array(snapshot.history.prefix(Self.historyLimit))
        }
        save()
    }

    // MARK: - Local playlists

    @discardableResult
    public func createPlaylist(named name: String) -> LocalPlaylist {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let playlist = LocalPlaylist(name: trimmed.isEmpty ? "New Playlist" : trimmed)
        snapshot.playlists.append(playlist)
        save()
        return playlist
    }

    public func add(_ track: Track, toPlaylist id: UUID) {
        guard let index = snapshot.playlists.firstIndex(where: { $0.id == id }) else { return }
        if snapshot.playlists[index].tracks.contains(where: { $0.videoId == track.videoId }) {
            return
        }
        snapshot.playlists[index].tracks.append(track)
        save()
    }

    public func removeTrack(videoId: String, fromPlaylist id: UUID) {
        guard let index = snapshot.playlists.firstIndex(where: { $0.id == id }) else { return }
        let before = snapshot.playlists[index].tracks.count
        snapshot.playlists[index].tracks.removeAll { $0.videoId == videoId }
        if snapshot.playlists[index].tracks.count != before {
            save()
        }
    }

    public func deletePlaylist(_ id: UUID) {
        let before = snapshot.playlists.count
        snapshot.playlists.removeAll { $0.id == id }
        if snapshot.playlists.count != before {
            save()
        }
    }

    public func clearHistory() {
        guard !snapshot.history.isEmpty else { return }
        snapshot.history = []
        save()
    }

    public func clearLiked() {
        guard !snapshot.likedTracks.isEmpty else { return }
        snapshot.likedTracks = []
        save()
    }

    public func deleteAllPlaylists() {
        guard !snapshot.playlists.isEmpty else { return }
        snapshot.playlists = []
        save()
    }

    // MARK: - Persistence

    private func save() {
        let directory = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
