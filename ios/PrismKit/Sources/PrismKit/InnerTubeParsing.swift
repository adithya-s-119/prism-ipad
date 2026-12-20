import Foundation

public enum InnerTubeParser {
    // MARK: - Search

    public static func parseSearch(_ data: Data) throws -> SearchResults {
        let root = try jsonObject(data)
        var songs: [Track] = []
        var albums: [AlbumSummary] = []
        var artists: [ArtistSummary] = []
        var playlists: [PlaylistSummary] = []

        for section in searchSections(in: root) {
            if let card = section["musicCardShelfRenderer"] as? [String: Any] {
                if let track = track(fromCard: card) {
                    songs.append(track)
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
                            playlists: &playlists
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
                        playlists: &playlists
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

        return SearchResults(songs: songs, albums: albums, artists: artists, playlists: playlists)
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
        guard let dictionary = endpoint as? [String: Any],
              let browse = dictionary["browseEndpoint"] as? [String: Any],
              let browseId = browse["browseId"] as? String,
              !browseId.isEmpty else {
            return nil
        }
        return browseId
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
        if let thumbnail = item["thumbnail"] as? [String: Any] {
            if let music = thumbnail["musicThumbnailRenderer"] as? [String: Any],
               let url = thumbnailURL(fromThumbnails: music["thumbnail"]) {
                return url
            }
            if let url = thumbnailURL(fromThumbnails: thumbnail) {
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
        return Track(
            videoId: videoId,
            title: title,
            artist: artist,
            album: nil,
            durationSeconds: duration,
            thumbnailURL: thumbnailURL(in: card)
        )
    }

    static func classify(
        responsiveItem renderer: [String: Any],
        songs: inout [Track],
        albums: inout [AlbumSummary],
        artists: inout [ArtistSummary],
        playlists: inout [PlaylistSummary]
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
        let browse = browseId(renderer["navigationEndpoint"])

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
                        thumbnailURL: thumbnail
                    )
                )
            }
        case "podcast", "episode", "profile":
            return
        default:
            if let watchId = watchId {
                let duration = durationSeconds(inRuns: secondRuns)
                let artist = cleanedName(from: metadata)
                songs.append(
                    Track(
                        videoId: watchId,
                        title: title,
                        artist: artist,
                        album: nil,
                        durationSeconds: duration,
                        thumbnailURL: thumbnail
                    )
                )
            } else if let browse = browse, browse.hasPrefix("VL") {
                playlists.append(
                    PlaylistSummary(
                        id: browse,
                        title: title,
                        author: cleanedName(from: metadata),
                        trackCount: nil,
                        thumbnailURL: thumbnail
                    )
                )
            }
        }
    }

    static func classify(
        twoRowItem renderer: [String: Any],
        albums: inout [AlbumSummary],
        artists: inout [ArtistSummary],
        playlists: inout [PlaylistSummary]
    ) {
        let title = (text(of: renderer["title"]) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let browse = browseId(renderer["navigationEndpoint"]) else { return }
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
                    thumbnailURL: thumbnail
                )
            )
        }
    }
}
