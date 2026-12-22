import Foundation

public enum InnerTubeParser {
    // MARK: - Search

    public static func parseSearch(_ data: Data, query: String? = nil) throws -> SearchResults {
        let root = try jsonObject(data)
        var topResult: Track?
        var topResultIsVideo = false
        var songs: [Track] = []
        var songMeta: [String: (isVideo: Bool, popularity: Int)] = [:]
        var albums: [AlbumSummary] = []
        var artists: [ArtistSummary] = []
        var playlists: [PlaylistSummary] = []

        for section in searchSections(in: root) {
            if let card = section["musicCardShelfRenderer"] as? [String: Any] {
                if topResult == nil, let track = track(fromCard: card) {
                    topResult = track
                    let kind = (textRuns(of: card["subtitle"]).first ?? "").lowercased()
                    topResultIsVideo = kind.contains("video")
                }
            } else if let itemSection = section["itemSectionRenderer"] as? [String: Any],
                      let items = itemSection["contents"] as? [[String: Any]] {
                for item in items {
                    if let renderer = item["musicResponsiveListItemRenderer"] as? [String: Any] {
                        classify(
                            responsiveItem: renderer,
                            songs: &songs,
                            albums: &albums,
                            artists: &artists,
                            playlists: &playlists,
                            songMeta: &songMeta
                        )
                    } else if let renderer = item["musicTwoRowItemRenderer"] as? [String: Any] {
                        classify(
                            twoRowItem: renderer,
                            albums: &albums,
                            artists: &artists,
                            playlists: &playlists
                        )
                    }
                }
            } else if let shelf = section["musicShelfRenderer"] as? [String: Any],
                      let items = shelf["contents"] as? [[String: Any]] {
                for item in items {
                    guard let renderer = item["musicResponsiveListItemRenderer"] as? [String: Any] else { continue }
                    classify(
                        responsiveItem: renderer,
                        songs: &songs,
                        albums: &albums,
                        artists: &artists,
                        playlists: &playlists,
                        songMeta: &songMeta
                    )
                }
            } else if let carousel = section["musicCarouselShelfRenderer"] as? [String: Any],
                      let items = carousel["contents"] as? [[String: Any]] {
                for item in items {
                    guard let renderer = item["musicTwoRowItemRenderer"] as? [String: Any] else { continue }
                    classify(
                        twoRowItem: renderer,
                        albums: &albums,
                        artists: &artists,
                        playlists: &playlists
                    )
                }
            }
        }

        let trimmedQuery = query?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmedQuery.isEmpty {
            songs = rankSongs(songs, meta: songMeta, query: trimmedQuery)
            albums = rankItems(
                albums,
                query: trimmedQuery,
                weight: { $0.title.lowercased().hasPrefix("single") ? 0.8 : 0.93 },
                title: { $0.title },
                extra: { $0.artist ?? "" }
            )
            artists = rankItems(
                artists,
                query: trimmedQuery,
                weight: { _ in 1.0 },
                title: { $0.name },
                extra: { _ in "" }
            )
            playlists = rankItems(
                playlists,
                query: trimmedQuery,
                weight: { _ in 0.62 },
                title: { $0.title },
                extra: { $0.author ?? "" }
            )

            // YouTube's top card is kept unless it's a cover/remix the query didn't ask for,
            // or a music video where a plain song version is available.
            if let top = topResult, !SearchRanker.knockoffMarks(title: top.title, query: trimmedQuery).isEmpty {
                topResult = nil
            }
            if let top = topResult, topResultIsVideo {
                let replacement = songs.first { track in
                    let meta = songMeta[track.videoId] ?? (isVideo: false, popularity: 0)
                    return !meta.isVideo && SearchRanker.match(query: trimmedQuery, title: track.title, extra: track.artist) >= 0.95
                }
                if let replacement {
                    topResult = replacement
                }
            }
            if topResult == nil {
                topResult = songs.first
            }
            if let top = topResult {
                songs.removeAll { $0.videoId == top.videoId }
            }
        }

        return SearchResults(
            topResult: topResult,
            songs: songs,
            albums: albums,
            artists: artists,
            playlists: playlists
        )
    }

    private static func rankSongs(
        _ songs: [Track],
        meta: [String: (isVideo: Bool, popularity: Int)],
        query: String
    ) -> [Track] {
        var scored: [(track: Track, score: Double, position: Int)] = []
        scored.reserveCapacity(songs.count)
        for (index, track) in songs.enumerated() {
            let info = meta[track.videoId]
            let score = SearchRanker.songScore(
                query: query,
                title: track.title,
                artist: track.artist,
                isVideo: info?.isVideo ?? false,
                popularity: info?.popularity ?? 0,
                position: index
            )
            scored.append((track, score, index))
        }
        scored.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.position < rhs.position
        }
        return scored.map { $0.track }
    }

    private static func rankItems<T>(
        _ items: [T],
        query: String,
        weight: (T) -> Double,
        title: (T) -> String,
        extra: (T) -> String
    ) -> [T] {
        var scored: [(item: T, score: Double, position: Int)] = []
        scored.reserveCapacity(items.count)
        for (index, item) in items.enumerated() {
            let score = SearchRanker.itemScore(
                query: query,
                title: title(item),
                extra: extra(item),
                weight: weight(item),
                position: index
            )
            scored.append((item, score, index))
        }
        scored.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.position < rhs.position
        }
        return scored.map { $0.item }
    }

    // MARK: - Shared JSON helpers

    static func jsonObject(_ data: Data) throws -> [String: Any] {
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let dictionary = object as? [String: Any] else {
            throw InnerTubeError.badResponse
        }
        return dictionary
    }

    static func searchSections(in root: [String: Any]) -> [[String: Any]] {
        guard let contents = root["contents"] as? [String: Any] else { return [] }
        if let tabbed = contents["tabbedSearchResultsRenderer"] as? [String: Any],
           let tabs = tabbed["tabs"] as? [[String: Any]] {
            var sections: [[String: Any]] = []
            for tab in tabs {
                guard let tabRenderer = tab["tabRenderer"] as? [String: Any],
                      let content = tabRenderer["content"] as? [String: Any],
                      let sectionList = content["sectionListRenderer"] as? [String: Any],
                      let tabSections = sectionList["contents"] as? [[String: Any]] else {
                    continue
                }
                sections.append(contentsOf: tabSections)
            }
            return sections
        }
        if let sectionList = contents["sectionListRenderer"] as? [String: Any],
           let sections = sectionList["contents"] as? [[String: Any]] {
            return sections
        }
        return []
    }

    /// Text of a `simpleText` / `runs` / `content` / plain-string value.
    static func text(of value: Any?) -> String? {
        if let string = value as? String { return string }
        guard let dictionary = value as? [String: Any] else { return nil }
        if let simple = dictionary["simpleText"] as? String { return simple }
        if let content = dictionary["content"] as? String { return content }
        if let runs = dictionary["runs"] as? [[String: Any]] {
            return runs.compactMap { $0["text"] as? String }.joined()
        }
        return nil
    }

    static func textRuns(of value: Any?) -> [String] {
        if let string = value as? String { return [string] }
        guard let dictionary = value as? [String: Any] else { return [] }
        if let runs = dictionary["runs"] as? [[String: Any]] {
            return runs.compactMap { $0["text"] as? String }
        }
        if let simple = dictionary["simpleText"] as? String { return [simple] }
        return []
    }

    /// Column text runs after the leading kind token ("Song", "Playlist", ...), excluding bullet separators.
    static func metadataTokens(from runs: [String]) -> [String] {
        guard runs.count > 1 else { return [] }
        return runs.dropFirst().map { $0.trimmingCharacters(in: .whitespaces) }.filter { token in
            !token.isEmpty && token != "•" && token != "·" && token != "-" && token != "|"
        }
    }

    static func isStatToken(_ token: String) -> Bool {
        let lowered = token.lowercased()
        let pattern = #"^[\d.,]+\s*[kmb]?\s+(views|plays|subscribers|likes|videos)$"#
        return lowered.range(of: pattern, options: .regularExpression) != nil
    }

    /// Parses "3:34" or "1:02:03" style durations.
    static func parseDuration(_ token: String) -> Int? {
        let trimmed = token.trimmingCharacters(in: .whitespaces)
        guard trimmed.range(of: #"^\d{1,2}:\d{2}(:\d{2})?$"#, options: .regularExpression) != nil else {
            return nil
        }
        let parts = trimmed.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 || parts.count == 3 else { return nil }
        if parts.count == 2 {
            return parts[0] * 60 + parts[1]
        }
        return parts[0] * 3600 + parts[1] * 60 + parts[2]
    }

    static func durationSeconds(inRuns runs: [String]) -> Int? {
        for token in runs.reversed() {
            if let seconds = parseDuration(token) { return seconds }
        }
        return nil
    }

    static func formatDuration(_ seconds: Int) -> String {
        let minutes = seconds / 60
        let remainder = seconds % 60
        return String(format: "%d:%02d", minutes, remainder)
    }

    /// Joins artist/author tokens, dropping stats and duration tokens.
    static func cleanedName(from tokens: [String], excluding durations: [String] = []) -> String {
        let kept = tokens.filter { token in
            !isStatToken(token) && parseDuration(token) == nil && !durations.contains(token)
        }
        return kept.joined().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func watchVideoId(_ endpoint: Any?) -> String? {
        guard let dictionary = endpoint as? [String: Any],
              let watch = dictionary["watchEndpoint"] as? [String: Any],
              let videoId = watch["videoId"] as? String,
              !videoId.isEmpty else {
            return nil
        }
        return videoId
    }

    static func browseId(_ endpoint: Any?) -> String? {
        browseEndpointInfo(endpoint)?.id
    }

    /// Reads the `browseEndpoint` (browse id and optional params) out of a navigation endpoint
    /// or a command object such as `clickCommand`.
    static func browseEndpointInfo(_ node: Any?) -> (id: String, params: String?)? {
        guard let dictionary = node as? [String: Any],
              let browse = dictionary["browseEndpoint"] as? [String: Any],
              let id = nonEmpty(browse["browseId"] as? String) else {
            return nil
        }
        return (id, nonEmpty(browse["params"] as? String))
    }

    /// Depth-first search for the first dictionary stored under `name`.
    static func findFirstValue(named name: String, in node: Any) -> [String: Any]? {
        if let dictionary = node as? [String: Any] {
            if let found = dictionary[name] as? [String: Any] { return found }
            for value in dictionary.values {
                if let found = findFirstValue(named: name, in: value) { return found }
            }
        } else if let array = node as? [Any] {
            for item in array {
                if let found = findFirstValue(named: name, in: item) { return found }
            }
        }
        return nil
    }

    /// Finds the `continuationCommand.token` (or legacy `nextContinuationData.continuation`)
    /// anywhere in a browse/search response.
    static func continuationToken(in root: [String: Any]) -> String? {
        if let command = findFirstValue(named: "continuationCommand", in: root),
           let token = nonEmpty(command["token"] as? String) {
            return token
        }
        if let next = findFirstValue(named: "nextContinuationData", in: root),
           let token = nonEmpty(next["continuation"] as? String) {
            return token
        }
        return nil
    }

    static func thumbnailURL(fromThumbnails container: Any?) -> URL? {
        guard let dictionary = container as? [String: Any],
              let thumbnails = dictionary["thumbnails"] as? [[String: Any]] else {
            return nil
        }
        let sorted = thumbnails.sorted { lhs, rhs in
            let lw = (lhs["width"] as? Int) ?? 0
            let rw = (rhs["width"] as? Int) ?? 0
            return lw < rw
        }
        for thumb in sorted.reversed() {
            if let urlString = thumb["url"] as? String, let url = URL(string: urlString) {
                return url
            }
        }
        return nil
    }

    static func thumbnailURL(in item: [String: Any]) -> URL? {
        for key in ["thumbnail", "thumbnailRenderer"] {
            guard let container = item[key] as? [String: Any] else { continue }
            if let music = container["musicThumbnailRenderer"] as? [String: Any],
               let url = thumbnailURL(fromThumbnails: music["thumbnail"]) {
                return url
            }
            if let url = thumbnailURL(fromThumbnails: container) {
                return url
            }
        }
        return nil
    }

    // MARK: - Items

    static func track(fromCard card: [String: Any]) -> Track? {
        guard let videoId = watchVideoId(card["onTap"]) else { return nil }
        guard let title = text(of: card["title"])?.trimmingCharacters(in: .whitespacesAndNewlines),
              !title.isEmpty else {
            return nil
        }
        let subtitleRuns = textRuns(of: card["subtitle"])
        let metadata = metadataTokens(from: subtitleRuns)
        let duration = durationSeconds(inRuns: subtitleRuns)
        let artist = cleanedName(from: metadata)
        let kind = (subtitleRuns.first ?? "").lowercased()
        return Track(
            videoId: videoId,
            title: title,
            artist: artist,
            album: nil,
            durationSeconds: duration,
            thumbnailURL: thumbnailURL(in: card),
            isVideo: kind.contains("video") || isVideoRenderer(card)
        )
    }

    static func classify(
        responsiveItem renderer: [String: Any],
        songs: inout [Track],
        albums: inout [AlbumSummary],
        artists: inout [ArtistSummary],
        playlists: inout [PlaylistSummary]
    ) {
        var ignoredMeta: [String: (isVideo: Bool, popularity: Int)] = [:]
        classify(
            responsiveItem: renderer,
            songs: &songs,
            albums: &albums,
            artists: &artists,
            playlists: &playlists,
            songMeta: &ignoredMeta
        )
    }

    static func classify(
        responsiveItem renderer: [String: Any],
        songs: inout [Track],
        albums: inout [AlbumSummary],
        artists: inout [ArtistSummary],
        playlists: inout [PlaylistSummary],
        songMeta: inout [String: (isVideo: Bool, popularity: Int)]
    ) {
        let flex = (renderer["flexColumns"] as? [[String: Any]] ?? []).compactMap {
            $0["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any]
        }
        guard let titleColumn = flex.first else { return }
        let title = (text(of: titleColumn["text"]) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }

        let secondRuns = flex.count > 1 ? textRuns(of: flex[1]["text"]) : []
        let kind = (secondRuns.first ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let metadata = metadataTokens(from: secondRuns)
        let thumbnail = thumbnailURL(in: renderer)

        var watchId = watchVideoId(renderer["navigationEndpoint"])
        if watchId == nil {
            let titleRuns = (titleColumn["text"] as? [String: Any])?["runs"] as? [[String: Any]] ?? []
            for run in titleRuns {
                if let id = watchVideoId(run["navigationEndpoint"]) {
                    watchId = id
                    break
                }
            }
        }
        let browseInfo = browseEndpointInfo(renderer["navigationEndpoint"])
        let browse = browseInfo?.id

        switch kind {
        case "artist":
            if let browse = browse {
                artists.append(ArtistSummary(browseId: browse, name: title, thumbnailURL: thumbnail))
            }
        case "album", "single", "ep":
            if let browse = browse {
                let year = metadata.last { $0.range(of: #"^\d{4}$"#, options: .regularExpression) != nil }
                let others = metadata.filter { $0 != year }
                albums.append(
                    AlbumSummary(
                        browseId: browse,
                        title: title,
                        artist: cleanedName(from: others),
                        year: year,
                        thumbnailURL: thumbnail
                    )
                )
            }
        case "playlist":
            if let browse = browse {
                playlists.append(
                    PlaylistSummary(
                        id: browse,
                        title: title,
                        author: cleanedName(from: metadata),
                        trackCount: nil,
                        thumbnailURL: thumbnail,
                        params: browseInfo?.params
                    )
                )
            }
        case "podcast", "episode", "profile":
            return
        default:
            if let watchId = watchId {
                let duration = durationSeconds(inRuns: secondRuns)
                let artist = cleanedName(from: metadata)
                let video = kind == "video" || isVideoRenderer(renderer)
                songs.append(
                    Track(
                        videoId: watchId,
                        title: title,
                        artist: artist,
                        album: nil,
                        durationSeconds: duration,
                        thumbnailURL: thumbnail,
                        isVideo: video
                    )
                )
                songMeta[watchId] = (
                    isVideo: video,
                    popularity: SearchRanker.popularity(in: secondRuns)
                )
            } else if let browse = browse, browse.hasPrefix("VL") {
                playlists.append(
                    PlaylistSummary(
                        id: browse,
                        title: title,
                        author: cleanedName(from: metadata),
                        trackCount: nil,
                        thumbnailURL: thumbnail,
                        params: browseInfo?.params
                    )
                )
            }
        }
    }

    /// True when the row's watch endpoint is a music video rather than an album-track song.
    static func isVideoRenderer(_ renderer: [String: Any]) -> Bool {
        guard let endpoint = renderer["navigationEndpoint"] as? [String: Any],
              let watch = endpoint["watchEndpoint"] as? [String: Any],
              let configs = watch["watchEndpointMusicSupportedConfigs"] as? [String: Any],
              let music = configs["watchEndpointMusicConfig"] as? [String: Any],
              let type = music["musicVideoType"] as? String else {
            return false
        }
        return type == "MUSIC_VIDEO_TYPE_OMV"
            || type == "MUSIC_VIDEO_TYPE_UGC"
            || type == "MUSIC_VIDEO_TYPE_OFFICIAL_SOURCE_MUSIC"
    }

    static func classify(
        twoRowItem renderer: [String: Any],
        albums: inout [AlbumSummary],
        artists: inout [ArtistSummary],
        playlists: inout [PlaylistSummary]
    ) {
        let title = (text(of: renderer["title"]) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let browseInfo = browseEndpointInfo(renderer["navigationEndpoint"]) else { return }
        let browse = browseInfo.id
        let subtitleRuns = textRuns(of: renderer["subtitle"])
        let kind = (subtitleRuns.first ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let metadata = metadataTokens(from: subtitleRuns)
        let thumbnail = thumbnailURL(in: renderer)

        if browse.hasPrefix("MPRE") || kind == "album" || kind == "single" {
            let year = metadata.last { $0.range(of: #"^\d{4}$"#, options: .regularExpression) != nil }
            let others = metadata.filter { $0 != year }
            albums.append(
                AlbumSummary(
                    browseId: browse,
                    title: title,
                    artist: cleanedName(from: others),
                    year: year,
                    thumbnailURL: thumbnail
                )
            )
        } else if browse.hasPrefix("UC") || kind == "artist" {
            artists.append(ArtistSummary(browseId: browse, name: title, thumbnailURL: thumbnail))
        } else if browse.hasPrefix("VL") || browse.hasPrefix("RD") || browse.hasPrefix("OLAK") || kind == "playlist" {
            playlists.append(
                PlaylistSummary(
                    id: browse,
                    title: title,
                    author: cleanedName(from: metadata),
                    trackCount: nil,
                    thumbnailURL: thumbnail,
                    params: browseInfo.params
                )
            )
        }
    }

    // MARK: - Browse sections

    static func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    static func tabSections(_ tabs: [[String: Any]]) -> [[String: Any]] {
        var result: [[String: Any]] = []
        for tab in tabs {
            guard let tabRenderer = tab["tabRenderer"] as? [String: Any],
                  let content = tabRenderer["content"] as? [String: Any],
                  let sectionList = content["sectionListRenderer"] as? [String: Any],
                  let sections = sectionList["contents"] as? [[String: Any]] else {
                continue
            }
            result.append(contentsOf: sections)
        }
        return result
    }

    static func browseSections(in root: [String: Any]) -> [[String: Any]] {
        guard let contents = root["contents"] as? [String: Any] else { return [] }
        var sections: [[String: Any]] = []
        if let single = contents["singleColumnBrowseResultsRenderer"] as? [String: Any],
           let tabs = single["tabs"] as? [[String: Any]] {
            sections.append(contentsOf: tabSections(tabs))
        }
        if let two = contents["twoColumnBrowseResultsRenderer"] as? [String: Any] {
            if let tabs = two["tabs"] as? [[String: Any]] {
                sections.append(contentsOf: tabSections(tabs))
            }
            if let primary = two["primaryContents"] as? [String: Any],
               let sectionList = primary["sectionListRenderer"] as? [String: Any],
               let primarySections = sectionList["contents"] as? [[String: Any]] {
                sections.append(contentsOf: primarySections)
            }
            if let secondary = two["secondaryContents"] as? [String: Any],
               let sectionList = secondary["sectionListRenderer"] as? [String: Any],
               let secondarySections = sectionList["contents"] as? [[String: Any]] {
                sections.append(contentsOf: secondarySections)
            }
        }
        if let sectionList = contents["sectionListRenderer"] as? [String: Any],
           let directSections = sectionList["contents"] as? [[String: Any]] {
            sections.append(contentsOf: directSections)
        }
        return sections
    }

    static func carouselTitle(_ carousel: [String: Any]) -> String? {
        guard let header = carousel["header"] as? [String: Any],
              let basic = header["musicCarouselShelfBasicHeaderRenderer"] as? [String: Any] else {
            return nil
        }
        return nonEmpty(text(of: basic["title"]))
    }

    // MARK: - Home

    public static func parseHome(_ data: Data) throws -> HomeFeed {
        let root = try jsonObject(data)
        var sections: [HomeSection] = []
        for (index, section) in browseSections(in: root).enumerated() {
            if let carousel = section["musicCarouselShelfRenderer"] as? [String: Any] {
                guard let title = carouselTitle(carousel) else { continue }
                var items: [HomeItem] = []
                for item in carousel["contents"] as? [[String: Any]] ?? [] {
                    items.append(contentsOf: homeItems(in: item))
                }
                if !items.isEmpty {
                    sections.append(HomeSection(id: "home-\(index)-\(title)", title: title, items: items))
                }
            } else if let shelf = section["musicShelfRenderer"] as? [String: Any] {
                guard let title = nonEmpty(text(of: shelf["title"])) else { continue }
                var items: [HomeItem] = []
                for item in shelf["contents"] as? [[String: Any]] ?? [] {
                    items.append(contentsOf: homeItems(in: item))
                }
                if !items.isEmpty {
                    sections.append(HomeSection(id: "home-\(index)-\(title)", title: title, items: items))
                }
            } else if let grid = section["gridRenderer"] as? [String: Any] {
                let gridHeader = (grid["header"] as? [String: Any])?["gridHeaderRenderer"] as? [String: Any]
                let title = nonEmpty(text(of: (gridHeader ?? [:])["title"])) ?? "Browse"
                var items: [HomeItem] = []
                for item in grid["items"] as? [[String: Any]] ?? [] {
                    items.append(contentsOf: homeItems(in: item))
                }
                if !items.isEmpty {
                    sections.append(HomeSection(id: "home-\(index)-\(title)", title: title, items: items))
                }
            }
        }
        return HomeFeed(sections: sections)
    }

    static func homeItems(in item: [String: Any]) -> [HomeItem] {
        if let button = item["musicNavigationButtonRenderer"] as? [String: Any] {
            guard let title = nonEmpty(text(of: button["buttonText"])),
                  let info = browseEndpointInfo(button["clickCommand"] ?? button["navigationEndpoint"]) else {
                return []
            }
            return [.link(title: title, browseId: info.id, params: info.params)]
        }
        if let renderer = item["musicTwoRowItemRenderer"] as? [String: Any] {
            return homeItem(fromTwoRow: renderer).map { [$0] } ?? []
        }
        if let renderer = item["musicResponsiveListItemRenderer"] as? [String: Any] {
            var songs: [Track] = []
            var albums: [AlbumSummary] = []
            var artists: [ArtistSummary] = []
            var playlists: [PlaylistSummary] = []
            classify(
                responsiveItem: renderer,
                songs: &songs,
                albums: &albums,
                artists: &artists,
                playlists: &playlists
            )
            return songs.map(HomeItem.track)
                + albums.map(HomeItem.album)
                + artists.map(HomeItem.artist)
                + playlists.map(HomeItem.playlist)
        }
        return []
    }

    static func homeItem(fromTwoRow renderer: [String: Any]) -> HomeItem? {
        guard let title = nonEmpty(text(of: renderer["title"])),
              let browseInfo = browseEndpointInfo(renderer["navigationEndpoint"]) else {
            return nil
        }
        let browse = browseInfo.id
        let subtitle = textRuns(of: renderer["subtitle"])
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let thumbnail = thumbnailURL(in: renderer)
        if browse.hasPrefix("VL") || browse.hasPrefix("RD") || browse.hasPrefix("OLAK") {
            return .playlist(
                PlaylistSummary(
                    id: browse,
                    title: title,
                    author: subtitle.isEmpty ? nil : subtitle,
                    trackCount: nil,
                    thumbnailURL: thumbnail,
                    params: browseInfo.params
                )
            )
        }
        if browse.hasPrefix("FEmusic_moods") {
            return .link(title: title, browseId: browse, params: browseInfo.params)
        }
        if browse.hasPrefix("MPRE") {
            return .album(
                AlbumSummary(
                    browseId: browse,
                    title: title,
                    artist: subtitle.isEmpty ? nil : subtitle,
                    year: nil,
                    thumbnailURL: thumbnail
                )
            )
        }
        if browse.hasPrefix("UC") {
            return .artist(ArtistSummary(browseId: browse, name: title, thumbnailURL: thumbnail))
        }
        return nil
    }

    // MARK: - Collection (playlist, album, artist)

    public static func parseCollection(_ data: Data) throws -> CollectionPage {
        let root = try jsonObject(data)
        var sections = browseSections(in: root)
        // Continuation pages wrap their rows in `continuationContents` instead of a tab layout.
        if let continuation = root["continuationContents"] as? [String: Any] {
            if let shelf = continuation["musicPlaylistShelfContinuation"] as? [String: Any] {
                sections.append(["musicPlaylistShelfRenderer": shelf])
            }
            if let shelf = continuation["musicShelfContinuation"] as? [String: Any] {
                sections.append(["musicShelfRenderer": shelf])
            }
            if let grid = continuation["gridContinuation"] as? [String: Any] {
                sections.append(["gridRenderer": grid])
            }
        }
        let rawTitle = collectionTitle(in: root, sections: sections)

        var tracks: [Track] = []
        var seenTrackIds = Set<String>()
        var albums: [AlbumSummary] = []
        var seenAlbumIds = Set<String>()
        var playlists: [PlaylistSummary] = []
        var seenPlaylistIds = Set<String>()
        var artists: [ArtistSummary] = []
        var seenArtistIds = Set<String>()

        func addTrack(_ track: Track) {
            if seenTrackIds.insert(track.videoId).inserted { tracks.append(track) }
        }
        func addAlbum(_ album: AlbumSummary) {
            if seenAlbumIds.insert(album.browseId).inserted { albums.append(album) }
        }
        func addPlaylist(_ playlist: PlaylistSummary) {
            if seenPlaylistIds.insert(playlist.id).inserted { playlists.append(playlist) }
        }
        func addArtist(_ artist: ArtistSummary) {
            if seenArtistIds.insert(artist.browseId).inserted { artists.append(artist) }
        }

        func consume(_ item: [String: Any]) {
            if let row = item["musicResponsiveListItemRenderer"] as? [String: Any] {
                if let track = collectionTrack(fromRow: row) {
                    addTrack(track)
                    return
                }
                var songs: [Track] = []
                var localAlbums: [AlbumSummary] = []
                var localArtists: [ArtistSummary] = []
                var localPlaylists: [PlaylistSummary] = []
                classify(
                    responsiveItem: row,
                    songs: &songs,
                    albums: &localAlbums,
                    artists: &localArtists,
                    playlists: &localPlaylists
                )
                localAlbums.forEach(addAlbum)
                localPlaylists.forEach(addPlaylist)
                localArtists.forEach(addArtist)
            } else if let row = item["playlistVideoRenderer"] as? [String: Any] {
                if let track = legacyPlaylistTrack(from: row) { addTrack(track) }
            } else if let row = item["musicTwoRowItemRenderer"] as? [String: Any] {
                if let parsed = homeItem(fromTwoRow: row) {
                    switch parsed {
                    case .album(let album): addAlbum(album)
                    case .playlist(let playlist): addPlaylist(playlist)
                    case .artist(let artist): addArtist(artist)
                    default: break
                    }
                }
            }
        }

        for section in sections {
            if let shelf = section["musicPlaylistShelfRenderer"] as? [String: Any],
               let items = shelf["contents"] as? [[String: Any]] {
                items.forEach(consume)
            } else if let shelf = section["musicShelfRenderer"] as? [String: Any],
                      let items = shelf["contents"] as? [[String: Any]] {
                items.forEach(consume)
            } else if let carousel = section["musicCarouselShelfRenderer"] as? [String: Any],
                      let items = carousel["contents"] as? [[String: Any]] {
                items.forEach(consume)
            } else if let grid = section["gridRenderer"] as? [String: Any],
                      let items = grid["items"] as? [[String: Any]] {
                items.forEach(consume)
            } else if let itemSection = section["itemSectionRenderer"] as? [String: Any],
                      let items = itemSection["contents"] as? [[String: Any]] {
                items.forEach(consume)
            }
        }

        return CollectionPage(
            title: rawTitle ?? "Playlist",
            tracks: tracks,
            albums: albums,
            playlists: playlists,
            artists: artists,
            continuation: continuationToken(in: root)
        )
    }

    static func collectionTitle(in root: [String: Any], sections: [[String: Any]]) -> String? {
        for section in sections {
            if let header = section["musicResponsiveHeaderRenderer"] as? [String: Any],
               let title = nonEmpty(text(of: header["title"])) {
                return title
            }
            if let header = section["musicDetailHeaderRenderer"] as? [String: Any],
               let title = nonEmpty(text(of: header["title"])) {
                return title
            }
            if let header = section["musicImmersiveHeaderRenderer"] as? [String: Any],
               let title = nonEmpty(text(of: header["title"])) {
                return title
            }
            if let header = section["musicVisualHeaderRenderer"] as? [String: Any],
               let title = nonEmpty(text(of: header["title"])) {
                return title
            }
            if let editable = section["musicEditablePlaylistDetailHeaderRenderer"] as? [String: Any],
               let header = editable["header"] as? [String: Any],
               let responsive = header["musicResponsiveHeaderRenderer"] as? [String: Any],
               let title = nonEmpty(text(of: responsive["title"])) {
                return title
            }
        }
        return nil
    }

    static func collectionTrack(fromRow row: [String: Any]) -> Track? {
        let flex = (row["flexColumns"] as? [[String: Any]] ?? []).compactMap {
            $0["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any]
        }
        guard let titleColumn = flex.first,
              let title = nonEmpty(text(of: titleColumn["text"])) else {
            return nil
        }
        var videoId = watchVideoId(row["navigationEndpoint"])
        if videoId == nil {
            let titleRuns = (titleColumn["text"] as? [String: Any])?["runs"] as? [[String: Any]] ?? []
            for run in titleRuns {
                if let id = watchVideoId(run["navigationEndpoint"]) {
                    videoId = id
                    break
                }
            }
        }
        guard let videoId = videoId else { return nil }

        let secondRuns = flex.count > 1 ? textRuns(of: flex[1]["text"]) : []
        let kind = (secondRuns.first ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let artist: String
        if kind == "song" || kind == "video" {
            artist = cleanedName(from: metadataTokens(from: secondRuns))
        } else {
            artist = secondRuns.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        }

        var duration: Int?
        for column in flex.dropFirst() {
            if let seconds = durationSeconds(inRuns: textRuns(of: column["text"])) {
                duration = seconds
                break
            }
        }
        if duration == nil {
            duration = durationSeconds(inRuns: secondRuns)
        }

        return Track(
            videoId: videoId,
            title: title,
            artist: artist,
            album: nil,
            durationSeconds: duration,
            thumbnailURL: thumbnailURL(in: row),
            isVideo: kind == "video" || isVideoRenderer(row)
        )
    }

    static func legacyPlaylistTrack(from row: [String: Any]) -> Track? {
        guard let videoId = nonEmpty(row["videoId"] as? String),
              let title = nonEmpty(text(of: row["title"])) else {
            return nil
        }
        let artist = (text(of: row["shortBylineText"]) ?? text(of: row["longBylineText"]) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let duration = parseDuration(text(of: row["lengthText"]) ?? "")
        return Track(
            videoId: videoId,
            title: title,
            artist: artist,
            album: nil,
            durationSeconds: duration,
            thumbnailURL: thumbnailURL(in: row)
        )
    }

    // MARK: - Library landing

    /// Default browse id of the signed-in account's "Liked Music" playlist on YouTube Music.
    public static let likedSongsBrowseId = "VLLM"

    public static func parseLibraryLanding(_ data: Data) throws -> LibraryLanding {
        let root = try jsonObject(data)
        var playlists: [PlaylistSummary] = []
        var seen = Set<String>()
        var albums: [AlbumSummary] = []
        var seenAlbums = Set<String>()
        var likedSongsBrowseId: String?

        func add(_ playlist: PlaylistSummary) {
            let lowered = playlist.title.lowercased()
            if playlist.id == "VLLM" || lowered == "liked music" || lowered == "liked songs" {
                if likedSongsBrowseId == nil {
                    likedSongsBrowseId = playlist.id.isEmpty ? "VLLM" : playlist.id
                }
                return
            }
            if seen.insert(playlist.id).inserted {
                playlists.append(playlist)
            }
        }

        func addAlbum(_ album: AlbumSummary) {
            if seenAlbums.insert(album.browseId).inserted {
                albums.append(album)
            }
        }

        // Walk the whole browse response: signed-in Library landing pages put their rows in
        // carousels, grids or plain item sections depending on the account and YT version.
        func walk(_ node: Any) {
            if let array = node as? [Any] {
                for item in array { walk(item) }
                return
            }
            guard let dictionary = node as? [String: Any] else { return }
            if let row = dictionary["musicTwoRowItemRenderer"] as? [String: Any],
               let item = homeItem(fromTwoRow: row) {
                switch item {
                case .playlist(let playlist): add(playlist)
                case .album(let album): addAlbum(album)
                default: break
                }
            }
            if let row = dictionary["musicResponsiveListItemRenderer"] as? [String: Any] {
                var songs: [Track] = []
                var foundAlbums: [AlbumSummary] = []
                var artists: [ArtistSummary] = []
                var found: [PlaylistSummary] = []
                classify(
                    responsiveItem: row,
                    songs: &songs,
                    albums: &foundAlbums,
                    artists: &artists,
                    playlists: &found
                )
                found.forEach(add)
                foundAlbums.forEach(addAlbum)
            }
            for value in dictionary.values {
                walk(value)
            }
        }
        walk(root["contents"] ?? [:])

        return LibraryLanding(playlists: playlists, likedSongsBrowseId: likedSongsBrowseId, albums: albums)
    }

    // MARK: - Search suggestions

    public static func parseSearchSuggestions(_ data: Data) -> [String] {
        guard let root = try? jsonObject(data) else { return [] }
        var result: [String] = []
        var seen = Set<String>()
        func walk(_ node: Any) {
            if let array = node as? [Any] {
                for item in array { walk(item) }
                return
            }
            guard let dictionary = node as? [String: Any] else { return }
            if let renderer = dictionary["searchSuggestionRenderer"] as? [String: Any],
               let suggestion = nonEmpty(text(of: renderer["suggestion"])),
               seen.insert(suggestion).inserted {
                result.append(suggestion)
            }
            for value in dictionary.values { walk(value) }
        }
        walk(root["contents"] ?? root)
        return result
    }

    // MARK: - Account

    public static func parseAccountInfo(_ data: Data) -> AccountInfo? {
        guard let root = try? jsonObject(data) else { return nil }
        guard let header = findFirstValue(named: "activeAccountHeaderRenderer", in: root) else { return nil }
        let name = nonEmpty(text(of: header["accountName"])) ?? "YouTube Music"
        let email = nonEmpty(text(of: header["email"])) ?? nonEmpty(text(of: header["channelHandle"]))
        let avatar = thumbnailURL(fromThumbnails: header["accountPhoto"])
        return AccountInfo(name: name, email: email, avatarURL: avatar)
    }

    // MARK: - Radio / queue panel

    static func bylineArtist(_ runs: [String]) -> String {
        let joined = runs.joined()
        let parts = joined
            .components(separatedBy: CharacterSet(charactersIn: "•·"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { token in
                !token.isEmpty && parseDuration(token) == nil && !isStatToken(token)
            }
        if let first = parts.first { return first }
        return joined.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func panelVideoTrack(from renderer: [String: Any]) -> Track? {
        guard let videoId = nonEmpty(renderer["videoId"] as? String),
              let title = nonEmpty(text(of: renderer["title"])) else {
            return nil
        }
        let bylineSource: Any? = renderer["longBylineText"] != nil
            ? renderer["longBylineText"]
            : renderer["shortBylineText"]
        let byline = textRuns(of: bylineSource)
        let duration = parseDuration(text(of: renderer["lengthText"]) ?? "")
        return Track(
            videoId: videoId,
            title: title,
            artist: bylineArtist(byline),
            album: nil,
            durationSeconds: duration,
            thumbnailURL: thumbnailURL(in: renderer),
            isVideo: isVideoRenderer(renderer)
        )
    }

    public static func parseRadio(_ data: Data) -> RadioQueue {
        guard let root = try? jsonObject(data) else { return RadioQueue() }
        guard let panel = findFirstValue(named: "playlistPanelRenderer", in: root)
            ?? findFirstValue(named: "playlistPanelContinuation", in: root) else {
            return RadioQueue()
        }
        var tracks: [Track] = []
        var seen = Set<String>()
        func add(_ track: Track?) {
            guard let track, seen.insert(track.videoId).inserted else { return }
            tracks.append(track)
        }
        for item in panel["contents"] as? [Any] ?? [] {
            guard let dictionary = item as? [String: Any] else { continue }
            if let renderer = dictionary["playlistPanelVideoRenderer"] as? [String: Any] {
                add(panelVideoTrack(from: renderer))
            } else if let wrapper = dictionary["playlistPanelVideoWrapperRenderer"] as? [String: Any] {
                let primary = (wrapper["primaryRenderer"] as? [String: Any])?["playlistPanelVideoRenderer"] as? [String: Any]
                if let primary {
                    add(panelVideoTrack(from: primary))
                } else if let fallback = wrapper["primaryRenderer"] as? [String: Any], fallback["videoId"] != nil {
                    add(panelVideoTrack(from: fallback))
                }
            }
        }
        let header = findFirstValue(named: "musicQueueHeaderRenderer", in: root)
        let title = nonEmpty(text(of: (header ?? [:])["subtitle"]))
        let nextToken = findFirstValue(named: "nextRadioContinuationData", in: root)?["continuation"] as? String
        let continuation = nonEmpty(nextToken) ?? nonEmpty(continuationToken(in: root))
        return RadioQueue(title: title, tracks: tracks, continuation: continuation)
    }

    // MARK: - Player

    public static func parsePlayer(_ data: Data) throws -> PlayerInfo {
        let root = try jsonObject(data)
        let status = ((root["playabilityStatus"] as? [String: Any])?["status"] as? String) ?? ""
        guard status == "OK" else {
            throw InnerTubeError.noResults
        }

        let details = root["videoDetails"] as? [String: Any] ?? [:]
        let videoId = (details["videoId"] as? String) ?? ""
        let title = ((details["title"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let artist = ((details["author"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let duration: Int?
        if let lengthString = details["lengthSeconds"] as? String {
            duration = Int(lengthString)
        } else if let lengthNumber = details["lengthSeconds"] as? Int {
            duration = lengthNumber
        } else {
            duration = nil
        }

        var formats: [RawStreamFormat] = []
        let streaming = root["streamingData"] as? [String: Any] ?? [:]
        for entry in streaming["formats"] as? [[String: Any]] ?? [] {
            if let format = rawStreamFormat(from: entry, isAudioOnly: false) {
                formats.append(format)
            }
        }
        for entry in streaming["adaptiveFormats"] as? [[String: Any]] ?? [] {
            guard let mimeType = entry["mimeType"] as? String, mimeType.hasPrefix("audio/") else { continue }
            if let format = rawStreamFormat(from: entry, isAudioOnly: true) {
                formats.append(format)
            }
        }

        var playerJSURL: URL?
        if let assets = root["assets"] as? [String: Any], let js = assets["js"] as? String {
            playerJSURL = URL(string: js)
        }

        let hlsManifestURL = (streaming["hlsManifestUrl"] as? String)
            .flatMap { URL(string: $0) }

        return PlayerInfo(
            videoId: videoId,
            title: title,
            artist: artist,
            durationSeconds: duration,
            formats: formats,
            playerJSURL: playerJSURL,
            hlsManifestURL: hlsManifestURL
        )
    }

    /// Rows from YouTube Music's VIDEOS-filtered search, kept in YouTube's order. VIDEOS rows
    /// put the channel first in their second column (no leading "Video" kind token).
    public static func parseVideoSearch(_ data: Data) throws -> [Track] {
        let root = try jsonObject(data)
        var songs: [Track] = []
        let kindTokens: Set<String> = ["video", "song", "episode", "podcast", "album", "single", "artist", "playlist"]
        for section in searchSections(in: root) {
            let items: [[String: Any]]
            if let shelf = section["musicShelfRenderer"] as? [String: Any] {
                items = shelf["contents"] as? [[String: Any]] ?? []
            } else if let itemSection = section["itemSectionRenderer"] as? [String: Any] {
                items = itemSection["contents"] as? [[String: Any]] ?? []
            } else {
                continue
            }
            for item in items {
                guard let renderer = item["musicResponsiveListItemRenderer"] as? [String: Any] else { continue }
                let flex = (renderer["flexColumns"] as? [[String: Any]] ?? []).compactMap {
                    $0["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any]
                }
                guard let titleColumn = flex.first,
                      let title = nonEmpty(text(of: titleColumn["text"])) else { continue }
                var watchId = watchVideoId(renderer["navigationEndpoint"])
                if watchId == nil {
                    let titleRuns = (titleColumn["text"] as? [String: Any])?["runs"] as? [[String: Any]] ?? []
                    for run in titleRuns {
                        if let id = watchVideoId(run["navigationEndpoint"]) {
                            watchId = id
                            break
                        }
                    }
                }
                guard let watchId = watchId else { continue }
                var secondRuns = flex.count > 1 ? textRuns(of: flex[1]["text"]) : []
                if let first = secondRuns.first?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                   kindTokens.contains(first) {
                    secondRuns.removeFirst()
                }
                let metadata = secondRuns
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { token in
                        !token.isEmpty && token != "\u{2022}" && token != "\u{00B7}" && token != "-" && token != "|"
                    }
                let duration = durationSeconds(inRuns: secondRuns)
                let artist = cleanedName(from: metadata)
                songs.append(
                    Track(
                        videoId: watchId,
                        title: title,
                        artist: artist,
                        album: nil,
                        durationSeconds: duration,
                        thumbnailURL: thumbnailURL(in: renderer),
                        isVideo: true
                    )
                )
            }
        }
        return songs
    }

    /// YouTube Music's own song -> music video pairing from a `next` watch queue, when present.
    public static func counterpartVideoId(_ data: Data, videoId: String) -> String? {
        guard let root = try? jsonObject(data) else { return nil }
        func find(in node: Any) -> String? {
            if let dictionary = node as? [String: Any] {
                if let wrapper = dictionary["playlistPanelVideoWrapperRenderer"] as? [String: Any] {
                    let primary = (wrapper["primaryRenderer"] as? [String: Any])?["playlistPanelVideoRenderer"] as? [String: Any]
                    let primaryId = primary?["videoId"] as? String
                    if primaryId == videoId {
                        let counterparts = wrapper["counterpart"] as? [[String: Any]] ?? []
                        for entry in counterparts {
                            if let other = (entry["counterpartRenderer"] as? [String: Any])?["playlistPanelVideoRenderer"] as? [String: Any],
                               let otherId = other["videoId"] as? String,
                               !otherId.isEmpty,
                               otherId != videoId,
                               isVideoRenderer(other) {
                                return otherId
                            }
                        }
                    }
                }
                for value in dictionary.values {
                    if let found = find(in: value) { return found }
                }
            } else if let array = node as? [Any] {
                for item in array {
                    if let found = find(in: item) { return found }
                }
            }
            return nil
        }
        return find(in: root)
    }

    static func rawStreamFormat(from entry: [String: Any], isAudioOnly: Bool) -> RawStreamFormat? {
        guard let mimeType = entry["mimeType"] as? String, !mimeType.isEmpty else { return nil }
        let urlString = nonEmpty(entry["url"] as? String)
        let cipher = nonEmpty((entry["signatureCipher"] as? String) ?? (entry["cipher"] as? String))
        let url = urlString.flatMap { URL(string: $0) }
        guard url != nil || cipher != nil else { return nil }

        let itag: Int
        if let number = entry["itag"] as? Int {
            itag = number
        } else if let string = entry["itag"] as? String, let number = Int(string) {
            itag = number
        } else {
            itag = -1
        }

        let bitrate: Int
        if let number = entry["bitrate"] as? Int {
            bitrate = number
        } else if let string = entry["bitrate"] as? String, let number = Int(string) {
            bitrate = number
        } else {
            bitrate = 0
        }

        let contentLength: Int?
        if let string = entry["contentLength"] as? String {
            contentLength = Int(string)
        } else if let number = entry["contentLength"] as? Int {
            contentLength = number
        } else {
            contentLength = nil
        }

        return RawStreamFormat(
            itag: itag,
            url: url,
            signatureCipher: cipher,
            mimeType: mimeType,
            bitrate: bitrate,
            contentLength: contentLength,
            isAudioOnly: isAudioOnly
        )
    }
}
