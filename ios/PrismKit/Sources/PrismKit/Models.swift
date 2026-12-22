import Foundation

public struct Track: Identifiable, Hashable, Codable, Sendable {
    public var id: String { videoId }
    public let videoId: String
    public let title: String
    public let artist: String
    public let album: String?
    public let durationSeconds: Int?
    public let thumbnailURL: URL?
    /// True when the row is a music video (YouTube Music's VIDEOS results, or a video row in a list).
    public let isVideo: Bool?

    public init(
        videoId: String,
        title: String,
        artist: String,
        album: String? = nil,
        durationSeconds: Int? = nil,
        thumbnailURL: URL? = nil,
        isVideo: Bool? = nil
    ) {
        self.videoId = videoId
        self.title = title
        self.artist = artist
        self.album = album
        self.durationSeconds = durationSeconds
        self.thumbnailURL = thumbnailURL
        self.isVideo = isVideo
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
    /// Optional InnerTube browse params for cards whose destination needs them
    /// (for example Moods & genres category tiles).
    public let params: String?

    public init(
        id: String,
        title: String,
        author: String? = nil,
        trackCount: Int? = nil,
        thumbnailURL: URL? = nil,
        params: String? = nil
    ) {
        self.id = id
        self.title = title
        self.author = author
        self.trackCount = trackCount
        self.thumbnailURL = thumbnailURL
        self.params = params
    }
}

public struct SearchResults: Equatable, Sendable {
    /// YouTube Music's own top-result card (or, when absent, the best-matching song).
    public let topResult: Track?
    public let songs: [Track]
    public let albums: [AlbumSummary]
    public let artists: [ArtistSummary]
    public let playlists: [PlaylistSummary]

    public init(
        topResult: Track? = nil,
        songs: [Track] = [],
        albums: [AlbumSummary] = [],
        artists: [ArtistSummary] = [],
        playlists: [PlaylistSummary] = []
    ) {
        self.topResult = topResult
        self.songs = songs
        self.albums = albums
        self.artists = artists
        self.playlists = playlists
    }
}

public enum HomeItem: Hashable, Sendable {
    case track(Track)
    case album(AlbumSummary)
    case artist(ArtistSummary)
    case playlist(PlaylistSummary)
    /// A browse shortcut tile (Explore / Moods & genres navigation buttons).
    case link(title: String, browseId: String, params: String?)
}

public struct HomeSection: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let items: [HomeItem]

    public init(id: String, title: String, items: [HomeItem]) {
        self.id = id
        self.title = title
        self.items = items
    }
}

public struct HomeFeed: Sendable {
    public let sections: [HomeSection]

    public init(sections: [HomeSection] = []) {
        self.sections = sections
    }
}

public struct CollectionPage: Sendable {
    public let title: String
    public let tracks: [Track]
    public let albums: [AlbumSummary]
    public let playlists: [PlaylistSummary]
    public let artists: [ArtistSummary]
    /// Continuation token for the next page of this collection, when YouTube sent one.
    public let continuation: String?

    public init(
        title: String,
        tracks: [Track] = [],
        albums: [AlbumSummary] = [],
        playlists: [PlaylistSummary] = [],
        artists: [ArtistSummary] = [],
        continuation: String? = nil
    ) {
        self.title = title
        self.tracks = tracks
        self.albums = albums
        self.playlists = playlists
        self.artists = artists
        self.continuation = continuation
    }
}

public struct LibraryLanding: Sendable {
    public let playlists: [PlaylistSummary]
    public let likedSongsBrowseId: String?
    public let albums: [AlbumSummary]
    public let artists: [ArtistSummary]

    public init(
        playlists: [PlaylistSummary] = [],
        likedSongsBrowseId: String? = nil,
        albums: [AlbumSummary] = [],
        artists: [ArtistSummary] = []
    ) {
        self.playlists = playlists
        self.likedSongsBrowseId = likedSongsBrowseId
        self.albums = albums
        self.artists = artists
    }
}

public struct AccountInfo: Equatable, Sendable {
    public let name: String
    public let email: String?
    public let avatarURL: URL?

    public init(name: String, email: String? = nil, avatarURL: URL? = nil) {
        self.name = name
        self.email = email
        self.avatarURL = avatarURL
    }
}

public struct RadioQueue: Sendable {
    public let title: String?
    public let tracks: [Track]
    /// Token for the next page of the same radio station (`nextRadioContinuationData`).
    public let continuation: String?

    public init(title: String? = nil, tracks: [Track] = [], continuation: String? = nil) {
        self.title = title
        self.tracks = tracks
        self.continuation = continuation
    }
}

public struct RawStreamFormat: Equatable, Sendable {
    public let itag: Int
    public let url: URL?
    public let signatureCipher: String?
    public let mimeType: String
    public let bitrate: Int
    public let contentLength: Int?
    public let isAudioOnly: Bool

    public init(
        itag: Int,
        url: URL?,
        signatureCipher: String?,
        mimeType: String,
        bitrate: Int,
        contentLength: Int?,
        isAudioOnly: Bool
    ) {
        self.itag = itag
        self.url = url
        self.signatureCipher = signatureCipher
        self.mimeType = mimeType
        self.bitrate = bitrate
        self.contentLength = contentLength
        self.isAudioOnly = isAudioOnly
    }
}

public struct PlayerInfo: Sendable {
    public let videoId: String
    public let title: String
    public let artist: String
    public let durationSeconds: Int?
    public let formats: [RawStreamFormat]
    public let playerJSURL: URL?
    /// HLS manifest for the music video (VISIONOS returns video+audio as HLS), when available.
    public let hlsManifestURL: URL?

    public init(
        videoId: String,
        title: String,
        artist: String,
        durationSeconds: Int?,
        formats: [RawStreamFormat],
        playerJSURL: URL?,
        hlsManifestURL: URL? = nil
    ) {
        self.videoId = videoId
        self.title = title
        self.artist = artist
        self.durationSeconds = durationSeconds
        self.formats = formats
        self.playerJSURL = playerJSURL
        self.hlsManifestURL = hlsManifestURL
    }
}

public enum CookieHeader {
    /// Trims whitespace/newlines from a pasted Cookie header; empty input means signed out.
    public static func normalize(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
