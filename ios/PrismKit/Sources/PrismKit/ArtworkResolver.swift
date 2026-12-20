import Foundation

/// A candidate song match from Apple's iTunes Search API (the Apple Music catalogue).
public struct ArtworkHit: Equatable, Sendable {
    public let title: String
    public let artist: String
    public let album: String?
    public let duration: TimeInterval?
    public let artworkURL: URL?
    public let source: String

    public init(
        title: String,
        artist: String,
        album: String? = nil,
        duration: TimeInterval? = nil,
        artworkURL: URL? = nil,
        source: String = "Apple Music"
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.artworkURL = artworkURL
        self.source = source
    }
}

/// Resolves high-resolution cover art from Apple's public iTunes Search API (no key needed):
/// `artworkUrl100` is upgraded to a 1200×1200 JPEG. Used as a better cover source than the
/// small YouTube Music thumbnails, falling back to the track's own thumbnail when no match
/// is found.
public final class ArtworkResolver: Sendable {
    public static let defaultArtworkSize = "1200x1200bb"
    public static let userAgent = "PrismIpad/1.0 (+https://github.com/adithya-s-119/prism-ipad)"

    private let session: URLSession
    private let region: @Sendable () -> String

    public init(
        session: URLSession = .shared,
        region: @escaping @Sendable () -> String = {
            UserDefaults.standard.string(forKey: "regionCode") ?? "US"
        }
    ) {
        self.session = session
        self.region = region
    }

    /// Returns a high-resolution artwork URL for `track`, or nil when nothing matches.
    public func resolveArtwork(for track: Track) async -> URL? {
        let query = [track.title, track.artist]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !query.isEmpty else { return nil }
        let country = Self.normalizedCountry(region())
        var hits = await search(term: query, country: country)
        var best = Self.pickBest(from: hits, track: track)
        if best == nil, country != "US" {
            let usHits = await search(term: query, country: "US")
            hits.append(contentsOf: usHits)
            best = Self.pickBest(from: hits, track: track)
        }
        return best?.artworkURL
    }

    static func normalizedCountry(_ raw: String) -> String {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return value.count == 2 ? value : "US"
    }

    private func search(term: String, country: String) async -> [ArtworkHit] {
        var components = URLComponents(string: "https://itunes.apple.com/search")
        components?.queryItems = [
            URLQueryItem(name: "term", value: term),
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "10"),
            URLQueryItem(name: "country", value: country)
        ]
        guard let url = components?.url else { return [] }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.httpMethod = "GET"
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            return []
        }
        return Self.parseITunesSearch(data)
    }

    public static func parseITunesSearch(_ data: Data) -> [ArtworkHit] {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let results = root["results"] as? [[String: Any]] else {
            return []
        }
        return results.compactMap { entry in
            guard let title = entry["trackName"] as? String, !title.isEmpty,
                  let artist = entry["artistName"] as? String, !artist.isEmpty,
                  let artwork = entry["artworkUrl100"] as? String, !artwork.isEmpty,
                  let artworkURL = upgradeArtworkURL(artwork) else {
                return nil
            }
            let duration: TimeInterval?
            if let milliseconds = entry["trackTimeMillis"] as? Double {
                duration = milliseconds / 1000.0
            } else if let milliseconds = entry["trackTimeMillis"] as? Int {
                duration = Double(milliseconds) / 1000.0
            } else if let text = entry["trackTimeMillis"] as? String, let milliseconds = Double(text) {
                duration = milliseconds / 1000.0
            } else {
                duration = nil
            }
            return ArtworkHit(
                title: title,
                artist: artist,
                album: entry["collectionName"] as? String,
                duration: duration,
                artworkURL: artworkURL,
                source: "Apple Music"
            )
        }
    }

    /// Replaces the `100x100bb` size suffix in an Apple artwork URL with a larger one
    /// (e.g. `1200x1200bb`), which Apple's image hosts serve on demand.
    public static func upgradeArtworkURL(_ urlString: String, size: String = defaultArtworkSize) -> URL? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let range = trimmed.range(of: #"\d{2,4}x\d{2,4}bb"#, options: .regularExpression) {
            return URL(string: trimmed.replacingCharacters(in: range, with: size))
        }
        return URL(string: trimmed)
    }

    static func pickBest(from hits: [ArtworkHit], track: Track) -> ArtworkHit? {
        guard !hits.isEmpty else { return nil }
        let expectedTitle = LyricsClient.foldTitle(TrackQuery.cleanTitle(track.title))
        let expectedArtist = LyricsClient.fold(track.artist)
        let artistTokens = Set(expectedArtist.split(separator: " ").map(String.init))
        let expectedDuration = track.durationSeconds.map(Double.init)

        func titleScore(_ hit: ArtworkHit) -> Int? {
            let candidate = LyricsClient.foldTitle(hit.title)
            guard !candidate.isEmpty, !expectedTitle.isEmpty else { return nil }
            if candidate == expectedTitle { return 0 }
            let shorter = min(candidate.count, expectedTitle.count)
            if shorter >= 4, candidate.contains(expectedTitle) || expectedTitle.contains(candidate) {
                return 1
            }
            return nil
        }

        func artistMatches(_ hit: ArtworkHit) -> Bool {
            guard !expectedArtist.isEmpty else { return true }
            let candidate = LyricsClient.fold(hit.artist)
            guard !candidate.isEmpty else { return false }
            if candidate.contains(expectedArtist) || expectedArtist.contains(candidate) {
                return true
            }
            let tokens = Set(candidate.split(separator: " ").map(String.init))
            return !tokens.isDisjoint(with: artistTokens)
        }

        func isBetter(_ lhs: (t: Int, a: Int, diff: Double), than rhs: (t: Int, a: Int, diff: Double)) -> Bool {
            if lhs.t != rhs.t { return lhs.t < rhs.t }
            if lhs.a != rhs.a { return lhs.a < rhs.a }
            return lhs.diff < rhs.diff
        }

        var best: (hit: ArtworkHit, score: (t: Int, a: Int, diff: Double))?
        for hit in hits {
            guard let titleRank = titleScore(hit) else { continue }
            let artistRank = artistMatches(hit) ? 0 : 1
            let diff: Double
            if let expectedDuration, let hitDuration = hit.duration {
                diff = abs(hitDuration - expectedDuration)
                if diff > 20 { continue }
            } else {
                diff = 30
            }
            let score = (t: titleRank, a: artistRank, diff: diff)
            if let current = best {
                if isBetter(score, than: current.score) {
                    best = (hit, score)
                }
            } else {
                best = (hit, score)
            }
        }
        return best?.hit
    }
}
