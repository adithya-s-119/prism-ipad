import Foundation

public struct LyricLine: Equatable, Hashable, Sendable {
    public let time: TimeInterval
    public let text: String

    public init(time: TimeInterval, text: String) {
        self.time = time
        self.text = text
    }
}

public struct Lyrics: Equatable, Hashable, Sendable {
    public let synced: [LyricLine]
    public let plain: String?

    public init(synced: [LyricLine] = [], plain: String? = nil) {
        self.synced = synced
        self.plain = plain
    }

    public var isSynced: Bool { !synced.isEmpty }
}

public enum LRCParser {
    private static let timestampPattern = #"\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]"#
    private static let offsetPattern = #"\[offset:\s*([+-]?\d+)\s*\]"#

    public static func parse(_ raw: String) -> Lyrics {
        var offsetSeconds: TimeInterval = 0
        if let offsetRegex = try? NSRegularExpression(pattern: offsetPattern, options: [.caseInsensitive]),
           let match = offsetRegex.firstMatch(in: raw, range: NSRange(location: 0, length: (raw as NSString).length)),
           match.numberOfRanges >= 2,
           let milliseconds = Int((raw as NSString).substring(with: match.range(at: 1))) {
            offsetSeconds = Double(milliseconds) / 1000.0
        }

        guard let timestampRegex = try? NSRegularExpression(pattern: timestampPattern) else {
            return Lyrics()
        }
        let offsetRegex = try? NSRegularExpression(pattern: offsetPattern, options: [.caseInsensitive])

        var indexed: [(index: Int, line: LyricLine)] = []
        var plainLines: [String] = []
        var counter = 0

        for rawLine in raw.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }

            let nsLine = line as NSString
            let fullRange = NSRange(location: 0, length: nsLine.length)
            let matches = timestampRegex.matches(in: line, range: fullRange)

            var text = line
            if let offsetRegex = offsetRegex {
                text = offsetRegex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: "")
            }

            if matches.isEmpty {
                let remainder = text.trimmingCharacters(in: .whitespaces)
                if !remainder.isEmpty {
                    plainLines.append(remainder)
                }
                continue
            }

            let textWithoutTimestamps = timestampRegex.stringByReplacingMatches(
                in: text,
                range: NSRange(location: 0, length: (text as NSString).length),
                withTemplate: ""
            ).trimmingCharacters(in: .whitespaces)
            if textWithoutTimestamps.isEmpty { continue }

            for match in matches {
                guard match.numberOfRanges >= 3,
                      let minutes = Int(nsLine.substring(with: match.range(at: 1))),
                      let seconds = Int(nsLine.substring(with: match.range(at: 2))) else {
                    continue
                }
                var fraction: TimeInterval = 0
                if match.numberOfRanges >= 4, match.range(at: 3).location != NSNotFound {
                    let digits = nsLine.substring(with: match.range(at: 3))
                    if let value = Double(digits) {
                        fraction = value / pow(10.0, Double(digits.count))
                    }
                }
                let parsed = Double(minutes) * 60.0 + Double(seconds) + fraction
                let time = max(0, parsed + offsetSeconds)
                indexed.append((counter, LyricLine(time: time, text: textWithoutTimestamps)))
                counter += 1
            }
        }

        let sorted = indexed.sorted { lhs, rhs in
            if lhs.line.time != rhs.line.time { return lhs.line.time < rhs.line.time }
            return lhs.index < rhs.index
        }.map(\.line)

        let plain = plainLines.isEmpty ? nil : plainLines.joined(separator: "\n")
        return Lyrics(synced: sorted, plain: plain)
    }
}

public enum TrackQuery {
    private static let bracketPattern = #"[\(\[][^\)\]]*[\)\]]"#
    private static let keywordPattern = #"(?i)\b(official|video|audio|lyrics?|hd|4k|mv|visualizer|remaster(?:ed)?)\b"#

    /// Removes release/video noise such as "(Official Video)" or "[HD]" from a title, and
    /// keeps only the song part of YouTube video-style titles ("Song | Movie | Artist | ...").
    public static func cleanTitle(_ title: String) -> String {
        let originalFull = title.trimmingCharacters(in: .whitespacesAndNewlines)
        var original = originalFull
        if let barIndex = original.firstIndex(of: "|") {
            let head = original[..<barIndex].trimmingCharacters(in: .whitespacesAndNewlines)
            if head.count >= 2 {
                original = String(head)
            }
        }
        guard let bracketRegex = try? NSRegularExpression(pattern: bracketPattern),
              let keywordRegex = try? NSRegularExpression(pattern: keywordPattern) else {
            return original
        }
        let ns = original as NSString
        let matches = bracketRegex.matches(in: original, range: NSRange(location: 0, length: ns.length))
        let mutable = NSMutableString(string: original)
        for match in matches.reversed() {
            let segment = ns.substring(with: match.range)
            let segmentNS = segment as NSString
            let keywordRange = NSRange(location: 0, length: segmentNS.length)
            if keywordRegex.firstMatch(in: segment, range: keywordRange) != nil {
                mutable.deleteCharacters(in: match.range)
            }
        }
        let cleaned = mutable
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? original : cleaned
    }
}

public struct LyricsSearchResult: Identifiable, Hashable, Sendable {
    public let id: Int
    public let trackName: String
    public let artistName: String
    public let albumName: String?
    public let duration: TimeInterval?
    public let synced: Lyrics

    public init(
        id: Int,
        trackName: String,
        artistName: String,
        albumName: String?,
        duration: TimeInterval?,
        synced: Lyrics
    ) {
        self.id = id
        self.trackName = trackName
        self.artistName = artistName
        self.albumName = albumName
        self.duration = duration
        self.synced = synced
    }
}

public final class LyricsClient: Sendable {
    public static let userAgent = "PrismIpad/1.0 (https://github.com/adithya-s-119/prism-ipad)"

    private let session: URLSession
    private let baseURL: URL

    public init(session: URLSession = .shared, baseURL: URL = URL(string: "https://lrclib.net/api")!) {
        self.session = session
        self.baseURL = baseURL
    }

    /// Finds lyrics for a track: exact `/get` when album and duration are known, then a
    /// free-text `/search?q=` (handles video-style titles like "Song | Movie | Artist"), then
    /// a structured track/artist search. Candidates are ranked by duration and title match.
    public func lyrics(for track: Track) async throws -> Lyrics? {
        let title = TrackQuery.cleanTitle(track.title)

        if let album = track.album, !album.isEmpty, let duration = track.durationSeconds {
            let getItems = [
                URLQueryItem(name: "track_name", value: title),
                URLQueryItem(name: "artist_name", value: track.artist),
                URLQueryItem(name: "album_name", value: album),
                URLQueryItem(name: "duration", value: String(duration))
            ]
            if let data = try? await fetch(makeURL(path: "get", queryItems: getItems)),
               let lyrics = Self.parseGetResponse(data) {
                return lyrics
            }
        }

        if let queryURL = makeURL(path: "search", queryItems: [URLQueryItem(name: "q", value: title)]),
           let data = try? await fetch(queryURL) {
            let candidates = Self.parseSearchResults(data)
            if let best = Self.pickBest(from: candidates, track: track, cleanedTitle: title) {
                return best.synced
            }
        }

        let structured = (try? await search(query: title, artist: track.artist)) ?? []
        if let best = Self.pickBest(from: structured, track: track, cleanedTitle: title) {
            return best.synced
        }
        return nil
    }

    public func search(query: String, artist: String?) async throws -> [LyricsSearchResult] {
        var items = [URLQueryItem(name: "track_name", value: query)]
        if let artist, !artist.isEmpty {
            items.append(URLQueryItem(name: "artist_name", value: artist))
        }
        if let data = try await fetch(makeURL(path: "search", queryItems: items)) {
            let results = Self.parseSearchResults(data)
            if !results.isEmpty {
                return results
            }
        }
        if let data = try await fetch(makeURL(path: "search", queryItems: [URLQueryItem(name: "q", value: query)])) {
            return Self.parseSearchResults(data)
        }
        return []
    }

    // MARK: - Candidate selection

    static func pickBest(
        from candidates: [LyricsSearchResult],
        track: Track,
        cleanedTitle: String? = nil
    ) -> LyricsSearchResult? {
        guard !candidates.isEmpty else { return nil }
        let expectedTitle = (cleanedTitle ?? TrackQuery.cleanTitle(track.title)).lowercased()
        let synced = candidates.filter { $0.synced.isSynced }

        func normalizedTitle(_ raw: String) -> String {
            raw.lowercased()
                .replacingOccurrences(of: #"\s*[\(\[].*?[\)\]]"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        func titleMatches(_ candidate: LyricsSearchResult) -> Bool {
            let name = normalizedTitle(candidate.trackName)
            guard !name.isEmpty, !expectedTitle.isEmpty else { return false }
            if name == expectedTitle { return true }
            guard name.count >= 3, expectedTitle.count >= 3 else { return false }
            return expectedTitle.hasPrefix(name) || name.hasPrefix(expectedTitle)
        }

        if let target = track.durationSeconds {
            let nearby = synced.filter { candidate in
                guard let duration = candidate.duration else { return false }
                return abs(duration - Double(target)) <= 5.0
            }
            if let best = nearby.min(by: { lhs, rhs in
                let lm = titleMatches(lhs) ? 0 : 1
                let rm = titleMatches(rhs) ? 0 : 1
                if lm != rm { return lm < rm }
                return abs((lhs.duration ?? 0) - Double(target)) < abs((rhs.duration ?? 0) - Double(target))
            }) {
                return best
            }
        }
        if let exactSynced = synced.first(where: titleMatches) {
            return exactSynced
        }
        if let firstSynced = synced.first {
            return firstSynced
        }
        if let exactPlain = candidates.first(where: { titleMatches($0) && $0.synced.plain != nil }) {
            return exactPlain
        }
        return candidates.first(where: { $0.synced.plain != nil })
    }

    // MARK: - Pure parsing helpers

    static func parseGetResponse(_ data: Data) -> Lyrics? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return lyricsFromPlainAndSynced(
            syncedLyrics: object["syncedLyrics"] as? String,
            plainLyrics: object["plainLyrics"] as? String
        )
    }

    static func lyricsFromPlainAndSynced(syncedLyrics: String?, plainLyrics: String?) -> Lyrics? {
        let parsedSynced = LRCParser.parse(syncedLyrics ?? "")
        let plainTrimmed = plainLyrics?.trimmingCharacters(in: .whitespacesAndNewlines)
        let plain = (plainTrimmed?.isEmpty == false) ? plainLyrics : nil
        if !parsedSynced.synced.isEmpty {
            return Lyrics(synced: parsedSynced.synced, plain: plain)
        }
        if let plain = plain {
            return Lyrics(synced: [], plain: plain)
        }
        return nil
    }

    public static func parseSearchResults(_ data: Data) -> [LyricsSearchResult] {
        guard let array = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else {
            return []
        }
        return array.compactMap { entry in
            guard let id = intValue(entry["id"]),
                  let trackName = entry["trackName"] as? String,
                  let artistName = entry["artistName"] as? String else {
                return nil
            }
            let entryLyrics = lyricsFromPlainAndSynced(
                syncedLyrics: entry["syncedLyrics"] as? String,
                plainLyrics: entry["plainLyrics"] as? String
            ) ?? Lyrics()
            let duration: TimeInterval?
            if let number = entry["duration"] as? Double {
                duration = number
            } else if let number = entry["duration"] as? Int {
                duration = Double(number)
            } else {
                duration = nil
            }
            return LyricsSearchResult(
                id: id,
                trackName: trackName,
                artistName: artistName,
                albumName: entry["albumName"] as? String,
                duration: duration,
                synced: entryLyrics
            )
        }
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let number = value as? Int { return number }
        if let string = value as? String { return Int(string) }
        if let number = value as? Double { return Int(number) }
        return nil
    }

    // MARK: - Networking

    private func makeURL(path: String, queryItems: [URLQueryItem]) -> URL? {
        var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)
        components?.queryItems = queryItems
        return components?.url
    }

    /// Returns nil for 404 (no lyrics), throws for other non-2xx responses.
    private func fetch(_ url: URL?) async throws -> Data? {
        guard let url else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.httpMethod = "GET"
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { return nil }
        // 404 (and other 4xx like 400 for incomplete /get parameters) mean "no lyrics".
        if (400..<500).contains(http.statusCode) { return nil }
        guard (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return data
    }
}
