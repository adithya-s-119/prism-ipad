import Foundation

public struct LocalPlaylist: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var tracks: [Track]
    /// YouTube Music playlist id (`VL…`) once this local playlist has been pushed to the account.
    public var remoteId: String?

    public init(id: UUID = UUID(), name: String, tracks: [Track] = [], remoteId: String? = nil) {
        self.id = id
        self.name = name
        self.tracks = tracks
        self.remoteId = remoteId
    }
}

public struct LibrarySnapshot: Codable, Equatable, Sendable {
    public var likedTracks: [Track]
    public var playlists: [LocalPlaylist]
    public var history: [Track]
    /// Video ids known to be liked on the signed-in YouTube Music account (for two-way like sync).
    public var youTubeLikedIds: [String]
    /// Number of times each video id has been played (drives Replay stats).
    public var playCounts: [String: Int]

    public init(
        likedTracks: [Track] = [],
        playlists: [LocalPlaylist] = [],
        history: [Track] = [],
        youTubeLikedIds: [String] = [],
        playCounts: [String: Int] = [:]
    ) {
        self.likedTracks = likedTracks
        self.playlists = playlists
        self.history = history
        self.youTubeLikedIds = youTubeLikedIds
        self.playCounts = playCounts
    }

    private enum CodingKeys: String, CodingKey {
        case likedTracks
        case playlists
        case history
        case youTubeLikedIds
        case playCounts
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        likedTracks = try container.decodeIfPresent([Track].self, forKey: .likedTracks) ?? []
        playlists = try container.decodeIfPresent([LocalPlaylist].self, forKey: .playlists) ?? []
        history = try container.decodeIfPresent([Track].self, forKey: .history) ?? []
        youTubeLikedIds = try container.decodeIfPresent([String].self, forKey: .youTubeLikedIds) ?? []
        playCounts = try container.decodeIfPresent([String: Int].self, forKey: .playCounts) ?? [:]
    }
}

public struct TrackCount: Identifiable, Hashable, Sendable {
    public let track: Track
    public let count: Int
    public var id: String { track.videoId }

    public init(track: Track, count: Int) {
        self.track = track
        self.count = count
    }
}

public struct ArtistCount: Identifiable, Hashable, Sendable {
    public let name: String
    public let count: Int
    public var id: String { name }

    public init(name: String, count: Int) {
        self.name = name
        self.count = count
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

    // MARK: - YouTube Music like sync

    /// Tracks which video ids are liked on the signed-in YouTube Music account.
    public func markYouTubeLike(videoId: String, liked: Bool) {
        var ids = Set(snapshot.youTubeLikedIds)
        if liked {
            ids.insert(videoId)
        } else {
            ids.remove(videoId)
        }
        let updated = Array(ids)
        guard updated != snapshot.youTubeLikedIds else { return }
        snapshot.youTubeLikedIds = updated
        save()
    }

    /// Forgets which likes came from YouTube Music (used on sign-in / sign-out) so the next
    /// sync merges the local likes into the account again instead of deleting them.
    public func resetYouTubeLikesTracking() {
        guard !snapshot.youTubeLikedIds.isEmpty else { return }
        snapshot.youTubeLikedIds = []
        save()
    }

    /// Merges the account's complete liked list into local likes:
    /// - remote likes missing locally are added;
    /// - likes that were previously synced from YouTube but are no longer there (unliked on
    ///   another device) are removed locally;
    /// - local-only likes (never synced) are kept and returned so the caller can push them.
    public func applyRemoteLikes(remoteTracks: [Track]) -> [String] {
        let remoteIds = Set(remoteTracks.map(\.videoId))
        let previousRemote = Set(snapshot.youTubeLikedIds)
        let removedElsewhere = previousRemote.subtracting(remoteIds)

        var local = snapshot.likedTracks.filter { !removedElsewhere.contains($0.videoId) }
        let localIds = Set(local.map(\.videoId))
        for track in remoteTracks.reversed() where !localIds.contains(track.videoId) {
            local.insert(track, at: 0)
        }
        snapshot.likedTracks = local
        snapshot.youTubeLikedIds = Array(remoteIds)
        save()

        return local.filter { !remoteIds.contains($0.videoId) }.map(\.videoId)
    }

    // MARK: - History & stats

    public func recordPlay(_ track: Track) {
        snapshot.playCounts[track.videoId, default: 0] += 1
        if snapshot.history.first?.videoId != track.videoId {
            snapshot.history.removeAll { $0.videoId == track.videoId }
            snapshot.history.insert(track, at: 0)
            if snapshot.history.count > Self.historyLimit {
                snapshot.history = Array(snapshot.history.prefix(Self.historyLimit))
            }
        }
        save()
    }

    public var totalPlays: Int {
        snapshot.playCounts.values.reduce(0, +)
    }

    public func topTracks(limit: Int = 10) -> [TrackCount] {
        let counts = snapshot.playCounts
        let ordered: [(track: Track, count: Int, position: Int)] = snapshot.history.enumerated().compactMap { position, track in
            guard let count = counts[track.videoId], count > 0 else { return nil }
            return (track, count, position)
        }
        return ordered
            .sorted { lhs, rhs in
                if lhs.count != rhs.count { return lhs.count > rhs.count }
                return lhs.position < rhs.position
            }
            .prefix(limit)
            .map { TrackCount(track: $0.track, count: $0.count) }
    }

    public func topArtists(limit: Int = 10) -> [ArtistCount] {
        let counts = snapshot.playCounts
        var totals: [String: Int] = [:]
        for track in snapshot.history {
            let artist = track.artist.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !artist.isEmpty, let count = counts[track.videoId] else { continue }
            totals[artist, default: 0] += count
        }
        return totals
            .sorted { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value > rhs.value }
                return lhs.key < rhs.key
            }
            .prefix(limit)
            .map { ArtistCount(name: $0.key, count: $0.value) }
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

    public func linkPlaylist(_ id: UUID, remoteId: String) {
        guard let index = snapshot.playlists.firstIndex(where: { $0.id == id }) else { return }
        guard snapshot.playlists[index].remoteId != remoteId else { return }
        snapshot.playlists[index].remoteId = remoteId
        save()
    }

    public func renamePlaylist(_ id: UUID, name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = snapshot.playlists.firstIndex(where: { $0.id == id }) else { return }
        guard snapshot.playlists[index].name != trimmed else { return }
        snapshot.playlists[index].name = trimmed
        save()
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
        guard !snapshot.history.isEmpty || !snapshot.playCounts.isEmpty else { return }
        snapshot.history = []
        snapshot.playCounts = [:]
        save()
    }

    public func clearLiked() {
        guard !snapshot.likedTracks.isEmpty || !snapshot.youTubeLikedIds.isEmpty else { return }
        snapshot.likedTracks = []
        snapshot.youTubeLikedIds = []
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
