import Foundation

public struct Track: Identifiable, Hashable, Codable, Sendable {
    public var id: String { videoId }
    public let videoId: String
    public let title: String
    public let artist: String
    public let album: String?
    public let durationSeconds: Int?
    public let thumbnailURL: URL?

    public init(
        videoId: String,
        title: String,
        artist: String,
        album: String? = nil,
        durationSeconds: Int? = nil,
        thumbnailURL: URL? = nil
    ) {
        self.videoId = videoId
        self.title = title
        self.artist = artist
        self.album = album
        self.durationSeconds = durationSeconds
        self.thumbnailURL = thumbnailURL
    }
}

public struct AlbumSummary: Identifiable, Hashable, Codable, Sendable {
    public let browseId: String
    public let title: String
    public let artist: String?
    public let year: String?
    public let thumbnailURL: URL?
    public var id: String { browseId }

    public init(
        browseId: String,
        title: String,
        artist: String? = nil,
        year: String? = nil,
        thumbnailURL: URL? = nil
    ) {
        self.browseId = browseId
        self.title = title
        self.artist = artist
        self.year = year
        self.thumbnailURL = thumbnailURL
    }
}

public struct ArtistSummary: Identifiable, Hashable, Codable, Sendable {
    public let browseId: String
    public let name: String
    public let thumbnailURL: URL?
    public var id: String { browseId }

    public init(browseId: String, name: String, thumbnailURL: URL? = nil) {
        self.browseId = browseId
        self.name = name
        self.thumbnailURL = thumbnailURL
    }
}

public struct PlaylistSummary: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let title: String
    public let author: String?
    public let trackCount: Int?
    public let thumbnailURL: URL?

    public init(
        id: String,
        title: String,
        author: String? = nil,
        trackCount: Int? = nil,
        thumbnailURL: URL? = nil
    ) {
        self.id = id
        self.title = title
        self.author = author
        self.trackCount = trackCount
        self.thumbnailURL = thumbnailURL
    }
}

public struct SearchResults: Equatable, Sendable {
    public let songs: [Track]
    public let albums: [AlbumSummary]
    public let artists: [ArtistSummary]
    public let playlists: [PlaylistSummary]

    public init(
        songs: [Track] = [],
        albums: [AlbumSummary] = [],
        artists: [ArtistSummary] = [],
        playlists: [PlaylistSummary] = []
    ) {
        self.songs = songs
        self.albums = albums
        self.artists = artists
        self.playlists = playlists
    }
}

public enum CookieHeader {
    /// Trims whitespace/newlines from a pasted Cookie header; empty input means signed out.
    public static func normalize(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
