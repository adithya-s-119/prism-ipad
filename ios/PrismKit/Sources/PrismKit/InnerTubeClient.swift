import CryptoKit
import Foundation

public enum InnerTubeError: Error, Equatable {
    case http(Int)
    case badResponse
    case noResults
}

public actor InnerTubeClient {
    public static let webClientVersion = "1.20250101.00.00"
    public static let apiKey = "AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8"
    static let userAgent = "Mozilla/5.0 (iPad; CPU OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/604.1"
    static let visionOSUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"

    static let webClient: [String: Any] = [
        "clientName": "WEB_REMIX",
        "clientVersion": webClientVersion,
        "hl": "en",
        "gl": "US"
    ]

    /// Primary player client. With a `visitorData` value, VISIONOS returns direct,
    /// cipher-free audio URLs that are not capped at the first 1 MiB (the cap YouTube
    /// applies to IOS / ANDROID_VR media URLs under its PO-token policy).
    static let visionOSClient: [String: Any] = [
        "clientName": "VISIONOS",
        "clientVersion": "1.02",
        "deviceMake": "Apple",
        "deviceModel": "RealityDevice17,1",
        "osName": "visionOS",
        "osVersion": "26.5.23O471",
        "userAgent": visionOSUserAgent,
        "hl": "en",
        "timeZone": "UTC",
        "utcOffsetMinutes": 0
    ]

    /// Fallback player clients that return direct stream URLs without a cipher (their media
    /// URLs may be limited to the first 1 MiB by YouTube).
    static let playerClients: [[String: Any]] = [
        [
            "clientName": "IOS",
            "clientVersion": "20.10.4",
            "deviceMake": "Apple",
            "deviceModel": "iPhone16,2",
            "osName": "iPhone",
            "osVersion": "18.3.2.22D82",
            "hl": "en",
            "gl": "US"
        ],
        [
            "clientName": "ANDROID_VR",
            "clientVersion": "1.62.27",
            "deviceMake": "Oculus",
            "deviceModel": "Quest 3",
            "androidSdkVersion": 32,
            "osName": "Android",
            "osVersion": "12",
            "hl": "en",
            "gl": "US"
        ]
    ]

    private let session: URLSession
    private let cookie: @Sendable () -> String?
    private let region: @Sendable () -> String
    private let language: @Sendable () -> String
    private var visitorData: String?

    public init(
        session: URLSession = .shared,
        cookie: @escaping @Sendable () -> String? = { nil },
        region: @escaping @Sendable () -> String = { UserDefaults.standard.string(forKey: "regionCode") ?? "US" },
        language: @escaping @Sendable () -> String = { UserDefaults.standard.string(forKey: "contentLanguage") ?? "en" }
    ) {
        self.session = session
        self.cookie = cookie
        self.region = region
        self.language = language
    }

    // MARK: - Auth and locale helpers

    static func cookieValues(from header: String) -> [String: String] {
        var values: [String: String] = [:]
        for part in header.split(separator: ";") {
            let pieces = part.split(separator: "=", maxSplits: 1)
            guard pieces.count == 2 else { continue }
            let name = pieces[0].trimmingCharacters(in: .whitespacesAndNewlines)
            let value = pieces[1].trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty, values[name] == nil {
                values[name] = value
            }
        }
        return values
    }

    /// Builds the `SAPISIDHASH` Authorization header that YouTube Music's web client sends
    /// with signed-in InnerTube requests (SHA-1 over timestamp, SAPISID cookie and origin).
    static func sapisidHash(
        cookieHeader: String,
        origin: String = "https://music.youtube.com",
        timestamp: Int = Int(Date().timeIntervalSince1970)
    ) -> String? {
        let values = cookieValues(from: cookieHeader)
        guard let sapisid = values["SAPISID"] ?? values["__Secure-3PAPISID"], !sapisid.isEmpty else {
            return nil
        }
        let input = "\(timestamp) \(sapisid) \(origin)"
        let digest = Insecure.SHA1.hash(data: Data(input.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "SAPISIDHASH \(timestamp)_\(hex)"
    }

    static func normalizedRegion(_ raw: String) -> String {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return value.count == 2 ? value : "US"
    }

    static func normalizedLanguage(_ raw: String) -> String {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "en" : value
    }

    // MARK: - Public API

    public func search(query: String, allowAuthenticatedFallback: Bool = true) async throws -> SearchResults {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        // Search anonymously like Prism so results stay generic (not personalised/trending) and
        // never land in the account's YouTube search history. Incognito mode also disables the
        // authenticated fallback below.
        let data = try await post(
            endpoint: "search",
            body: ["query": trimmed],
            client: Self.webClient,
            sendAuth: false
        )
        var results = try InnerTubeParser.parseSearch(data, query: trimmed)
        if results.topResult == nil && results.songs.isEmpty && results.albums.isEmpty
            && results.artists.isEmpty && results.playlists.isEmpty {
            // Some regions (e.g. South Korea) require a signed-in account for search.
            if allowAuthenticatedFallback,
               let authed = try? await post(endpoint: "search", body: ["query": trimmed]) {
                results = try InnerTubeParser.parseSearch(authed, query: trimmed)
            }
        }
        return results
    }

    public func home() async throws -> HomeFeed {
        let data = try await post(endpoint: "browse", body: ["browseId": "FEmusic_home"])
        return try InnerTubeParser.parseHome(data)
    }

    public func browse(browseId: String) async throws -> CollectionPage {
        try await browse(browseId: browseId, params: nil)
    }

    public func browse(browseId: String, params: String?) async throws -> CollectionPage {
        var body: [String: Any] = ["browseId": browseId]
        if let params, !params.isEmpty {
            body["params"] = params
        }
        let data = try await post(endpoint: "browse", body: body)
        return try InnerTubeParser.parseCollection(data)
    }

    /// Loads a collection page and follows its continuation tokens (playlists, liked songs,
    /// library lists) up to `maxPages`, merging rows in order.
    func browseAll(browseId: String, params: String? = nil, maxPages: Int = 20) async throws -> CollectionPage {
        let first = try await browse(browseId: browseId, params: params)
        var title = first.title
        var tracks = first.tracks
        var albums = first.albums
        var playlists = first.playlists
        var artists = first.artists
        var seenTracks = Set(tracks.map(\.videoId))
        var seenAlbums = Set(albums.map(\.browseId))
        var seenPlaylists = Set(playlists.map(\.id))
        var seenArtists = Set(artists.map(\.browseId))
        var seenTokens = Set<String>()
        var token = first.continuation
        var pages = 1
        while let next = token, pages < maxPages, seenTokens.insert(next).inserted {
            let data = try await post(endpoint: "browse", body: ["continuation": next])
            let page = try InnerTubeParser.parseCollection(data)
            if title.isEmpty || title == "Playlist" {
                title = page.title
            }
            for track in page.tracks where seenTracks.insert(track.videoId).inserted {
                tracks.append(track)
            }
            for album in page.albums where seenAlbums.insert(album.browseId).inserted {
                albums.append(album)
            }
            for playlist in page.playlists where seenPlaylists.insert(playlist.id).inserted {
                playlists.append(playlist)
            }
            for artist in page.artists where seenArtists.insert(artist.browseId).inserted {
                artists.append(artist)
            }
            token = page.continuation
            pages += 1
        }
        return CollectionPage(
            title: title,
            tracks: tracks,
            albums: albums,
            playlists: playlists,
            artists: artists,
            continuation: token
        )
    }

    /// Likes or unlikes a video on the signed-in YouTube Music account. Caller must be signed in.
    public func setLiked(videoId: String, liked: Bool) async throws {
        let endpoint = liked ? "like/like" : "like/removelike"
        _ = try await post(
            endpoint: endpoint,
            body: ["target": ["videoId": videoId]],
            client: Self.webClient,
            sendAuth: true
        )
    }

    /// The signed-in account's liked songs ("Liked Music" playlist, `VLLM`), all pages.
    public func likedSongs() async throws -> [Track] {
        let page = try await browseAll(browseId: InnerTubeParser.likedSongsBrowseId, maxPages: 40)
        return page.tracks
    }

    /// The signed-in account's YouTube Music library: playlists, saved albums and artists.
    public func library() async throws -> LibraryLanding {
        let playlistsPage = try await browseAll(browseId: "FEmusic_liked_playlists", maxPages: 20)
        let albumsPage = try? await browseAll(browseId: "FEmusic_liked_albums", maxPages: 20)
        let subscribedArtists = try? await browseAll(browseId: "FEmusic_library_corpus_artists", maxPages: 8)
        let trackArtists = try? await browseAll(browseId: "FEmusic_library_corpus_track_artists", maxPages: 8)
        var artists: [ArtistSummary] = []
        var seenArtists = Set<String>()
        for artist in (subscribedArtists?.artists ?? []) + (trackArtists?.artists ?? [])
        where seenArtists.insert(artist.browseId).inserted {
            artists.append(artist)
        }
        return LibraryLanding(
            playlists: playlistsPage.playlists,
            likedSongsBrowseId: InnerTubeParser.likedSongsBrowseId,
            albums: albumsPage?.albums ?? [],
            artists: artists
        )
    }

    /// Name, email and avatar of the signed-in account.
    public func accountInfo() async throws -> AccountInfo? {
        let data = try await post(endpoint: "account/account_menu", body: [:])
        return InnerTubeParser.parseAccountInfo(data)
    }

    // MARK: - Explore, radio, suggestions

    public func explore() async throws -> HomeFeed {
        let data = try await post(
            endpoint: "browse",
            body: ["browseId": "FEmusic_explore"],
            client: Self.webClient,
            sendAuth: false
        )
        return try InnerTubeParser.parseHome(data)
    }

    public func moodsAndGenres() async throws -> HomeFeed {
        let data = try await post(
            endpoint: "browse",
            body: ["browseId": "FEmusic_moods_and_genres"],
            client: Self.webClient,
            sendAuth: false
        )
        return try InnerTubeParser.parseHome(data)
    }

    public func searchSuggestions(query: String) async throws -> [String] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let data = try await post(
            endpoint: "music/get_search_suggestions",
            body: ["input": trimmed],
            client: Self.webClient,
            sendAuth: false
        )
        return InnerTubeParser.parseSearchSuggestions(data)
    }

    /// YouTube Music's radio/mix queue seeded from `videoId` (full playlist panel). Pass the
    /// previous page's `continuation` to fetch the next page of the same station.
    public func radio(videoId: String, continuation: String? = nil) async throws -> RadioQueue {
        var body: [String: Any]
        if let continuation, !continuation.isEmpty {
            body = ["continuation": continuation]
        } else {
            body = [
                "videoId": videoId,
                "playlistId": "RDAMVM\(videoId)",
                "isAudioOnly": true,
                "enablePersistentPlaylistPanel": true,
                "tunerSettingValue": "AUTOMIX_SETTING_NORMAL"
            ]
        }
        let data = try await post(endpoint: "next", body: body, client: Self.webClient, sendAuth: false)
        return InnerTubeParser.parseRadio(data)
    }

    // MARK: - Playlist mutations (signed in)

    static func rawPlaylistId(_ id: String) -> String {
        id.hasPrefix("VL") ? String(id.dropFirst(2)) : id
    }

    static func ensurePlaylistEditSucceeded(_ data: Data) throws {
        guard let root = try? InnerTubeParser.jsonObject(data) else { return }
        if let status = root["status"] as? String, status != "STATUS_SUCCEEDED" {
            throw InnerTubeError.badResponse
        }
    }

    /// Creates a playlist (optionally seeded with songs) and returns YouTube's playlist id.
    public func createPlaylist(
        title: String,
        videoIds: [String] = [],
        description: String = "",
        privacy: String = "PRIVATE"
    ) async throws -> String {
        let data = try await post(endpoint: "playlist/create", body: [
            "title": title,
            "description": description,
            "privacyStatus": privacy,
            "videoIds": videoIds
        ])
        guard let root = try? InnerTubeParser.jsonObject(data),
              let id = root["playlistId"] as? String,
              !id.isEmpty else {
            throw InnerTubeError.badResponse
        }
        return id
    }

    public func addToPlaylist(playlistId: String, videoId: String) async throws {
        let data = try await post(endpoint: "browse/edit_playlist", body: [
            "playlistId": Self.rawPlaylistId(playlistId),
            "actions": [[
                "action": "ACTION_ADD_VIDEO",
                "addedVideoId": videoId,
                "dedupeOption": "DEDUPE_OPTION_SKIP"
            ]]
        ])
        try Self.ensurePlaylistEditSucceeded(data)
    }

    public func removeFromPlaylist(playlistId: String, videoId: String) async throws {
        let data = try await post(endpoint: "browse/edit_playlist", body: [
            "playlistId": Self.rawPlaylistId(playlistId),
            "actions": [[
                "action": "ACTION_REMOVE_VIDEO_BY_VIDEO_ID",
                "removedVideoId": videoId
            ]]
        ])
        try Self.ensurePlaylistEditSucceeded(data)
    }

    public func renamePlaylist(playlistId: String, title: String) async throws {
        let data = try await post(endpoint: "browse/edit_playlist", body: [
            "playlistId": Self.rawPlaylistId(playlistId),
            "actions": [[
                "action": "ACTION_SET_PLAYLIST_NAME",
                "playlistName": title
            ]]
        ])
        try Self.ensurePlaylistEditSucceeded(data)
    }

    public func deletePlaylist(playlistId: String) async throws {
        _ = try await post(endpoint: "playlist/delete", body: [
            "playlistId": Self.rawPlaylistId(playlistId)
        ])
    }

    public func player(videoId: String) async throws -> PlayerInfo {
        let body: [String: Any] = ["videoId": videoId, "contentCheckOk": true, "racyCheckOk": true]
        var lastError: Error = InnerTubeError.noResults

        // Primary: VISIONOS + visitorData (unrestricted direct audio URLs, no cipher).
        for attempt in 0..<2 {
            if let visitor = await ensureVisitorData(forceRefresh: attempt > 0) {
                var client = Self.visionOSClient
                client["visitorData"] = visitor
                do {
                    let data = try await post(endpoint: "player", body: body, client: client, sendAuth: false)
                    let info = try InnerTubeParser.parsePlayer(data)
                    if !info.formats.isEmpty {
                        return info
                    }
                    lastError = InnerTubeError.noResults
                } catch {
                    lastError = error
                }
            }
        }

        // Fallback: IOS / ANDROID_VR direct URLs (anonymous requests, like the primary path).
        for client in Self.playerClients {
            do {
                let data = try await post(endpoint: "player", body: body, client: client, sendAuth: false)
                let info = try InnerTubeParser.parsePlayer(data)
                if !info.formats.isEmpty {
                    return info
                }
                lastError = InnerTubeError.noResults
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    // MARK: - Music videos

    /// Finds the official music video for a track: the track itself when it is already a video,
    /// YouTube Music's own song/video pairing when signed in, otherwise a VIDEOS search matched
    /// with Prism's MusicVideoMatcher. Returns nil when there is no music video.
    public func findMusicVideo(for track: Track) async throws -> String? {
        if track.isVideo == true { return track.videoId }
        if let cookie = cookie(), !cookie.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let body: [String: Any] = [
                "videoId": track.videoId,
                "isAudioOnly": true,
                "enablePersistentPlaylistPanel": true,
                "tunerSettingValue": "AUTOMIX_SETTING_NORMAL"
            ]
            if let data = try? await post(endpoint: "next", body: body, client: Self.webClient, sendAuth: true),
               let counterpart = InnerTubeParser.counterpartVideoId(data, videoId: track.videoId) {
                return counterpart
            }
        }
        let parts = [track.title, track.artist]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let query = parts.joined(separator: " ")
        guard !query.isEmpty else { return nil }
        let first = try await searchVideos(query: query)
        if let picked = MusicVideoMatcher.pick(song: track, videos: first) {
            return picked
        }
        let more = try await searchVideos(query: query + " official video")
        return MusicVideoMatcher.pick(song: track, videos: first + more)
    }

    private func searchVideos(query: String) async throws -> [Track] {
        let data = try await post(
            endpoint: "search",
            body: [
                "query": query,
                "params": "EgWKAQIQAWoMEA4QChADEAQQCRAF"
            ],
            client: Self.webClient,
            sendAuth: false
        )
        return try InnerTubeParser.parseVideoSearch(data)
    }

    /// Fetches `visitorData` ahead of the first playback request so the first Play doesn't
    /// have to wait for it.
    public func warmUp() async {
        _ = await ensureVisitorData()
    }

    /// Discards the cached guest identity and fetches a fresh `visitorData`.
    /// googlevideo refuses ranges past roughly the first 1 MiB for a small share of guest
    /// sessions, and re-resolving a track under the same identity keeps hitting the cap;
    /// a new identity escapes it.
    public func refreshPlaybackIdentity() async {
        visitorData = nil
        _ = await ensureVisitorData(forceRefresh: true)
    }

    /// Obtains (and caches) the `visitorData` value that the VISIONOS player client needs.
    private func ensureVisitorData(forceRefresh: Bool = false) async -> String? {
        if !forceRefresh, let visitorData, !visitorData.isEmpty {
            return visitorData
        }
        guard let data = try? await post(
            endpoint: "browse",
            body: ["browseId": "FEmusic_home"],
            client: Self.webClient,
            sendAuth: false
        ),
              let root = try? InnerTubeParser.jsonObject(data),
              let context = root["responseContext"] as? [String: Any],
              let value = context["visitorData"] as? String,
              !value.isEmpty else {
            return visitorData
        }
        visitorData = value
        return value
    }

    // MARK: - Transport

    func post(endpoint: String, body: [String: Any]) async throws -> Data {
        try await post(endpoint: endpoint, body: body, client: Self.webClient, sendAuth: true)
    }

    /// `sendAuth` attaches the signed-in Cookie and SAPISIDHASH Authorization headers. Player
    /// requests use `false`: mixing web account credentials with the mobile player client
    /// contexts (VISIONOS/IOS) makes YouTube answer HTTP 400, and public streams don't need them.
    func post(endpoint: String, body: [String: Any], client: [String: Any], sendAuth: Bool = true) async throws -> Data {
        var components = URLComponents(string: "https://music.youtube.com/youtubei/v1/\(endpoint)")!
        components.queryItems = [
            URLQueryItem(name: "prettyPrint", value: "false"),
            URLQueryItem(name: "key", value: Self.apiKey)
        ]
        guard let url = components.url else { throw InnerTubeError.badResponse }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("1", forHTTPHeaderField: "X-Goog-Api-Format-Version")
        request.setValue("https://music.youtube.com", forHTTPHeaderField: "Origin")
        request.setValue("https://music.youtube.com/", forHTTPHeaderField: "Referer")
        let clientName = client["clientName"] as? String
        let headerUserAgent = clientName == "VISIONOS" ? Self.visionOSUserAgent : Self.userAgent
        request.setValue(headerUserAgent, forHTTPHeaderField: "User-Agent")
        if sendAuth, let cookie = cookie(), let normalized = CookieHeader.normalize(cookie) {
            request.setValue(normalized, forHTTPHeaderField: "Cookie")
            if let auth = Self.sapisidHash(cookieHeader: normalized) {
                request.setValue(auth, forHTTPHeaderField: "Authorization")
                request.setValue("0", forHTTPHeaderField: "X-Goog-AuthUser")
                request.setValue("https://music.youtube.com", forHTTPHeaderField: "X-Origin")
            }
        }

        var payload = body
        var effectiveClient = client
        effectiveClient["gl"] = Self.normalizedRegion(region())
        effectiveClient["hl"] = Self.normalizedLanguage(language())
        payload["context"] = ["client": effectiveClient]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw InnerTubeError.badResponse
        }
        guard http.statusCode == 200 else {
            throw InnerTubeError.http(http.statusCode)
        }
        return data
    }
}
