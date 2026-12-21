import Foundation

/// A mood card on Home (ported from Dot-Play's mood tiles). Its id is what the app and
/// YouTube Music know the mood by; "For you" is built from the listener's own plays.
public struct MoodTile: Identifiable, Hashable, Sendable {
    public let id: String
    public let label: String
    /// YouTube Music's name for the mood page ("Workout", "Chill", ...); empty for For you.
    public let youtubeTitle: String
    /// Saved `params` for the mood's `FEmusic_moods_and_genres_category` page (as of 2026-12-08).
    public let params: String
    /// Fallback tile gradient (3 hex colours, from Dot-Play) used until/without a photo.
    public let gradientHex: [UInt32]
    /// Asset-catalog image name for the bundled Unsplash photo.
    public let photoName: String

    public init(
        id: String,
        label: String,
        youtubeTitle: String,
        params: String,
        gradientHex: [UInt32],
        photoName: String
    ) {
        self.id = id
        self.label = label
        self.youtubeTitle = youtubeTitle
        self.params = params
        self.gradientHex = gradientHex
        self.photoName = photoName
    }

    public static let forYouId = "for-you"

    public static let all: [MoodTile] = [
        MoodTile(
            id: forYouId,
            label: "For you",
            youtubeTitle: "",
            params: "",
            gradientHex: [0xD71921, 0x7A1F4F, 0x1A1A36],
            photoName: "mood-for-you"
        ),
        MoodTile(
            id: "workout",
            label: "Gym",
            youtubeTitle: "Workout",
            params: "ggMPOg1uX09LWkhnTjRGRUJh",
            gradientHex: [0xFF7A18, 0xB3261E, 0x2A0F0F],
            photoName: "mood-workout"
        ),
        MoodTile(
            id: "chill",
            label: "Chill",
            youtubeTitle: "Chill",
            params: "ggMPOg1uX1JOQWZFeDByc2Jm",
            gradientHex: [0x2BB3A3, 0x1C6E8C, 0x0D2233],
            photoName: "mood-chill"
        ),
        MoodTile(
            id: "focus",
            label: "Focus",
            youtubeTitle: "Focus",
            params: "ggMPOg1uX0NvNGNhWThMYWRh",
            gradientHex: [0x5B6CFF, 0x3A2F8F, 0x14122E],
            photoName: "mood-focus"
        ),
        MoodTile(
            id: "party",
            label: "Party",
            youtubeTitle: "Party",
            params: "ggMPOg1uX0pmQ0s2V0JRclZs",
            gradientHex: [0xFF3D9A, 0x8A2BE2, 0x1D0B33],
            photoName: "mood-party"
        ),
        MoodTile(
            id: "romance",
            label: "Romance",
            youtubeTitle: "Romance",
            params: "ggMPOg1uX0FzQ2FhZWtUY211",
            gradientHex: [0xFF6B81, 0xA8324A, 0x2B0D18],
            photoName: "mood-romance"
        ),
        MoodTile(
            id: "sad",
            label: "Sad",
            youtubeTitle: "Sad",
            params: "ggMPOg1uX0JLQ0gySWZKZVY1",
            gradientHex: [0x6F8FB3, 0x3B4F6B, 0x10161F],
            photoName: "mood-sad"
        ),
        MoodTile(
            id: "sleep",
            label: "Sleep",
            youtubeTitle: "Sleep",
            params: "ggMPOg1uX1MxaFQ3Z0JMZkN4",
            gradientHex: [0x3C3F8F, 0x1B1F4D, 0x070818],
            photoName: "mood-sleep"
        )
    ]
}

/// What the listener plays, for leaning a mood mix towards their taste.
public struct MoodTasteProfile: Sendable {
    public struct ArtistWeight: Sendable {
        public let name: String
        public let weight: Double

        public init(name: String, weight: Double) {
            self.name = name
            self.weight = weight
        }
    }

    public let artists: [ArtistWeight]
    public let likedIds: Set<String>
    /// Songs to push down: heard in the last day (moods) or heard at all (For you).
    public let avoidIds: Set<String>

    public init(
        artists: [ArtistWeight] = [],
        likedIds: Set<String> = [],
        avoidIds: Set<String> = []
    ) {
        self.artists = artists
        self.likedIds = likedIds
        self.avoidIds = avoidIds
    }

    public static let empty = MoodTasteProfile()
}

/// Mood-mix builder ported from Dot-Play's `src-tauri/src/moods.rs`:
/// 1. Reciprocal rank fusion across a mood's YouTube Music playlists (1 / (60 + position)).
/// 2. Taste boost for played artists and liked songs (up to 1/61), recent-play penalty (×0.5).
/// 3. Daily jitter (±5%) seeded by mood + date so the mix changes a little each day.
/// 4. Top 50 songs, at most 3 per main artist, spread so an artist never repeats back to back.
public enum MoodMixer {
    public static let mixSize = 50
    public static let maxPerArtist = 3
    public static let playlistsPerMix = 6
    public static let maxSources = 24
    public static let rrfK = 60.0
    public static let tasteMax = 1.0 / 61.0
    public static let likedBonus = 0.5
    public static let avoidFactor = 0.5
    public static let jitter = 0.05
    public static let halfLifeDays = 30.0
    public static let youtubePlayWeight = 0.25
    public static let maxTasteArtists = 40
    public static let maxSeeds = 5

    // MARK: Hashing

    /// Stable 64-bit hash (FNV-1a mixed, as in Dot-Play).
    public static func hash64(seed: UInt64, text: String) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325 ^ seed
        for byte in text.utf8 {
            h ^= UInt64(byte)
            h = h &* 0x0000_0100_0000_01b3
        }
        h ^= h >> 30
        h = h &* 0xbf58_476d_1ce4_e5b9
        h ^= h >> 27
        h = h &* 0x94d0_49bb_1331_11eb
        return h ^ (h >> 31)
    }

    static func unit(seed: UInt64, text: String) -> Double {
        Double(hash64(seed: seed, text: text) >> 11) / 9007199254740992.0
    }

    // MARK: Keys

    /// Main artist: strips " - Topic"/" - VEVO" and guest credits ("Artist & Guest").
    public static func mainArtist(_ artist: String) -> String {
        var value = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        for suffix in [" - Topic", " - VEVO", "VEVO"] where value.hasSuffix(suffix) {
            value = String(value.dropLast(suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let separators = [" feat", " ft", " featuring", " & ", ", ", " and ", " x ", " X "]
        var cut = value.endIndex
        for separator in separators {
            if let range = value.range(of: separator, options: [.caseInsensitive]) {
                if range.lowerBound < cut { cut = range.lowerBound }
            }
        }
        return String(value[..<cut]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// One key per main artist: lowercased letters/digits only.
    public static func artistKey(_ artist: String) -> String {
        var out = ""
        for scalar in mainArtist(artist).lowercased().unicodeScalars where CharacterSet.alphanumerics.contains(scalar) {
            out.unicodeScalars.append(scalar)
        }
        return out
    }

    /// Same song under another upload: title without brackets/feat/dash tail, plus main artist.
    public static func songKey(title: String, artist: String) -> String {
        var cleaned = title.lowercased()
        cleaned = cleaned.replacingOccurrences(of: #"\s*[\(\[][^\)\]]*[\)\]]"#, with: "", options: .regularExpression)
        cleaned = cleaned.replacingOccurrences(of: #"\s+-\s+.*$"#, with: "", options: .regularExpression)
        cleaned = cleaned.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned + "|" + artistKey(artist)
    }

    // MARK: Day / seeds

    public static func localDay(now: Date = Date(), calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: now)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    public static func daySeed(id: String, day: String) -> UInt64 {
        hash64(seed: 0, text: "\(id)|\(day)")
    }

    /// Latest played songs that "For you" grows from (newest first, unique).
    public static func forYouSeeds(history: [Track], limit: Int = maxSeeds) -> [Track] {
        var seen = Set<String>()
        var seeds: [Track] = []
        for track in history {
            guard !track.videoId.isEmpty, seen.insert(track.videoId).inserted else { continue }
            seeds.append(track)
            if seeds.count >= limit { break }
        }
        return seeds
    }

    // MARK: Taste

    public static func buildTasteProfile(
        catalog: [String: Track],
        playLog: [String: [TimeInterval]],
        lastPlayedAt: [String: Double] = [:],
        history: [Track],
        likedIds: Set<String>,
        now: TimeInterval,
        avoidAll: Bool
    ) -> MoodTasteProfile {
        let daySeconds = 24.0 * 3600.0
        var weights: [String: Double] = [:]
        func add(_ track: Track, _ weight: Double) {
            let artist = mainArtist(track.artist)
            guard !artist.isEmpty else { return }
            weights[artist.lowercased(), default: 0] += weight
        }
        var lookup = catalog
        for track in history where lookup[track.videoId] == nil {
            lookup[track.videoId] = track
        }
        var tracksWithTimestamps = Set<String>()
        for (id, times) in playLog {
            guard let track = lookup[id] else { continue }
            for timestamp in times {
                tracksWithTimestamps.insert(id)
                let ageDays = max(0, now - timestamp) / daySeconds
                add(track, pow(0.5, ageDays / halfLifeDays))
            }
        }
        // Tracks in history with no local timestamps count as old plays (like YouTube history).
        for track in history where !tracksWithTimestamps.contains(track.videoId) {
            add(track, youtubePlayWeight)
        }
        let top = weights.values.max() ?? 0
        let artists = weights
            .map { (name: $0.key, weight: top > 0 ? $0.value / top : 0) }
            .sorted { lhs, rhs in
                if lhs.weight != rhs.weight { return lhs.weight > rhs.weight }
                return lhs.name < rhs.name
            }
            .prefix(maxTasteArtists)
            .map { MoodTasteProfile.ArtistWeight(name: $0.name, weight: $0.weight) }

        var avoid = Set<String>()
        if avoidAll {
            avoid.formUnion(playLog.keys)
            avoid.formUnion(history.map(\.videoId))
            avoid.formUnion(likedIds)
        } else {
            for (id, times) in playLog where times.contains(where: { $0 <= now && now - $0 < daySeconds }) {
                avoid.insert(id)
            }
            for (id, timestamp) in lastPlayedAt where timestamp <= now && now - timestamp < daySeconds {
                avoid.insert(id)
            }
        }
        return MoodTasteProfile(
            artists: artists,
            likedIds: likedIds,
            avoidIds: Set(avoid.filter { !$0.isEmpty })
        )
    }

    // MARK: Scoring

    public static func scoreMix(
        lists: [[Track]],
        taste: MoodTasteProfile = .empty,
        seed: UInt64,
        limit: Int = mixSize
    ) -> [Track] {
        struct Entry {
            let track: Track
            let key: String
            let artist: String
            var score: Double
        }
        var index: [String: Int] = [:]
        var entries: [Entry] = []
        for list in lists {
            var seen = Set<String>()
            var position = 0.0
            for track in list {
                if track.videoId.isEmpty { continue }
                let key = songKey(title: track.title, artist: track.artist)
                guard seen.insert(key).inserted else { continue }
                position += 1
                let gain = 1.0 / (rrfK + position)
                if let existing = index[key] {
                    entries[existing].score += gain
                } else {
                    index[key] = entries.count
                    entries.append(Entry(
                        track: track,
                        key: key,
                        artist: artistKey(track.artist),
                        score: gain
                    ))
                }
            }
        }

        var weights: [String: Double] = [:]
        for artist in taste.artists {
            let key = artistKey(artist.name)
            guard !key.isEmpty, artist.weight.isFinite else { continue }
            let clamped = min(max(artist.weight, 0), 1)
            weights[key] = max(weights[key] ?? 0, clamped)
        }
        for i in entries.indices {
            var match = weights[entries[i].artist] ?? 0
            if taste.likedIds.contains(entries[i].track.videoId) {
                match += likedBonus
            }
            entries[i].score += min(match, 1.0) * tasteMax
            if taste.avoidIds.contains(entries[i].track.videoId) {
                entries[i].score *= avoidFactor
            }
            entries[i].score *= 1.0 + jitter * (2.0 * unit(seed: seed, text: entries[i].key) - 1.0)
        }
        entries.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.key < rhs.key
        }

        var perArtist: [String: Int] = [:]
        var picked: [Entry] = []
        for entry in entries {
            if picked.count == limit { break }
            let count = perArtist[entry.artist] ?? 0
            if count >= maxPerArtist { continue }
            perArtist[entry.artist] = count + 1
            picked.append(entry)
        }

        var ordered: [Entry] = []
        while !picked.isEmpty {
            let last: String? = ordered.last?.artist
            let before: String? = ordered.count >= 2 ? ordered[ordered.count - 2].artist : nil
            var next = picked.firstIndex { entry in
                let artist = Optional(entry.artist)
                return artist != last && artist != before
            }
            if next == nil {
                next = picked.firstIndex { Optional($0.artist) != last }
            }
            ordered.append(picked.remove(at: next ?? 0))
        }
        return ordered.map(\.track)
    }

    /// Which playlists a mix is built from: up to four from the mood's first shelf, then the
    /// first of each later shelf, then whatever is left, until `count`.
    public static func pickPlaylists(sections: [HomeSection], count: Int = playlistsPerMix) -> [String] {
        var shelves: [[String]] = []
        for section in sections {
            let ids = section.items.compactMap { item -> String? in
                if case .playlist(let playlist) = item, !playlist.id.hasPrefix("UC") {
                    return playlist.id
                }
                return nil
            }
            if !ids.isEmpty { shelves.append(ids) }
        }
        var out: [String] = []
        func push(_ id: String) {
            if out.count < count, !out.contains(id) {
                out.append(id)
            }
        }
        if let first = shelves.first {
            first.prefix(4).forEach(push)
        }
        for shelf in shelves.dropFirst() {
            if let id = shelf.first { push(id) }
        }
        for shelf in shelves {
            shelf.forEach(push)
        }
        return out
    }
}
