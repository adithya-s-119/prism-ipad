import Foundation

/// One candidate from the listener's own library, scored for playing beside YouTube's radio.
public struct AutoplayPick: Equatable, Sendable {
    public let track: Track
    public let score: Double
    public let related: Bool
    /// Close enough to the seed to play beside YouTube's radio (same artist or strong co-listening).
    public let close: Bool

    public init(track: Track, score: Double, related: Bool, close: Bool) {
        self.track = track
        self.score = score
        self.related = related
        self.close = close
    }
}

/// Port of Prism's autoplay/radio top-up (`RadioTopUp.batch`, `LocalRadio.pick`,
/// `Variety.arrange`): YouTube Music's radio mixed with the listener's own music, ordered so
/// the mix does not repeat artists back to back and caps each artist at a few songs.
public enum AutoplayMixer {
    public static let batchSize = 25
    public static let perArtist = 3
    /// Songs heard this recently are left out of YouTube's radio suggestions.
    public static let radioRest: TimeInterval = 4 * 3600
    /// Plays within this gap belong to the same sitting for co-listening scores.
    public static let sessionGap: TimeInterval = 30 * 60
    public static let coListenWindow = 3
    public static let coClose = 2.0

    // MARK: Artist / song keys

    public static func artistKey(_ track: Track) -> String {
        track.artist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Title without bracketed parts, plus main artist: catches alternate uploads of one song.
    public static func sameSongKey(_ track: Track) -> String {
        let stripped = track.title
            .replacingOccurrences(of: #"\s*[\(\[][^\)\]]*[\)\]]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return stripped + "|" + artistKey(track)
    }

    // MARK: Ordering

    /// [list] (best first) reordered so its artists take turns, each keeping its own order.
    public static func roundRobin(_ tracks: [Track]) -> [Track] {
        var order: [String] = []
        var queues: [String: [Track]] = [:]
        for track in tracks {
            let key = artistKey(track)
            if queues[key] == nil {
                queues[key] = []
                order.append(key)
            }
            queues[key]?.append(track)
        }
        var out: [Track] = []
        var index: [String: Int] = [:]
        while true {
            var progressed = false
            for key in order {
                let next = index[key] ?? 0
                let list = queues[key] ?? []
                if next < list.count {
                    out.append(list[next])
                    index[key] = next + 1
                    progressed = true
                }
            }
            if !progressed { break }
        }
        return out
    }

    /// Port of `Variety.arrange`: interleaves `fresh` (YouTube's radio) into `known` (own music)
    /// so fresh songs make up roughly `freshShare` of the batch, with at most `perArtist` songs
    /// by anyone and never the same artist twice running.
    public static func arrange(
        known: [Track],
        fresh: [Track],
        size: Int = AutoplayMixer.batchSize,
        freshShare: Double = 1.0,
        perArtist: Int = AutoplayMixer.perArtist
    ) -> [Track] {
        var k = roundRobin(known)
        var f = fresh
        var out: [Track] = []
        var counts: [String: Int] = [:]
        var freshTaken = 0

        func fits(_ track: Track, strict: Bool) -> Bool {
            let artist = artistKey(track)
            if artist.isEmpty { return true }
            if (counts[artist] ?? 0) >= perArtist { return false }
            return !strict || out.isEmpty || artistKey(out[out.count - 1]) != artist
        }

        while out.count < size && (!k.isEmpty || !f.isEmpty) {
            let wantFresh = !f.isEmpty && (
                k.isEmpty || Double(freshTaken) < Double(out.count + 1) * freshShare - 0.001
            )
            var chosen: (track: Track, isFresh: Bool)?
            if wantFresh {
                if let t = f.first(where: { fits($0, strict: true) }) { chosen = (t, true) }
                else if let t = k.first(where: { fits($0, strict: true) }) { chosen = (t, false) }
                else if let t = f.first(where: { fits($0, strict: false) }) { chosen = (t, true) }
                else if let t = k.first(where: { fits($0, strict: false) }) { chosen = (t, false) }
            } else {
                if let t = k.first(where: { fits($0, strict: true) }) { chosen = (t, false) }
                else if let t = f.first(where: { fits($0, strict: true) }) { chosen = (t, true) }
                else if let t = k.first(where: { fits($0, strict: false) }) { chosen = (t, false) }
                else if let t = f.first(where: { fits($0, strict: false) }) { chosen = (t, true) }
            }
            guard let pick = chosen else { break }
            if pick.isFresh {
                if let index = f.firstIndex(of: pick.track) { f.remove(at: index) }
                freshTaken += 1
            } else if let index = k.firstIndex(of: pick.track) {
                k.remove(at: index)
            }
            out.append(pick.track)
            let artist = artistKey(pick.track)
            if !artist.isEmpty { counts[artist, default: 0] += 1 }
        }
        return out
    }

    // MARK: Batch

    /// Port of `RadioTopUp.batch`. `youtube` is the YouTube Music radio page for the seed,
    /// `own` the listener's own radio picks. A song radio uses YouTube's station only; a mixed
    /// autoplay batch is about 60% YouTube and 40% own music when both have songs.
    public static func batch(
        own: [Track],
        youtube: [Track],
        songRadio: Bool,
        inQueue: Set<String>,
        heardLately: Set<String>,
        blocked: Set<String> = []
    ) -> [Track] {
        var seenYouTube = Set<String>()
        let theirs = youtube.filter { track in
            seenYouTube.insert(track.videoId).inserted
                && !heardLately.contains(track.videoId)
                && !blocked.contains(track.videoId)
        }
        var seenOwn = Set<String>()
        // A song radio is YouTube's station on its own, as in Prism; own music fills in only
        // for mixed autoplay or when YouTube had nothing.
        let mine: [Track] = songRadio ? [] : own.filter { track in
            seenOwn.insert(track.videoId).inserted && !blocked.contains(track.videoId)
        }
        let freshShare: Double
        if songRadio || mine.isEmpty {
            freshShare = 1.0
        } else if theirs.isEmpty {
            freshShare = 0.0
        } else {
            freshShare = 0.6
        }
        return arrange(
            known: mine,
            fresh: theirs,
            size: batchSize,
            freshShare: freshShare,
            perArtist: perArtist
        ).filter { !inQueue.contains($0.videoId) && !blocked.contains($0.videoId) }
    }

    // MARK: Own music radio

    /// For each song, the songs played around it in the same sitting, weighted 1/distance.
    public static func coListen(playLog: [String: [TimeInterval]]) -> [String: [String: Double]] {
        var events: [(id: String, time: TimeInterval)] = []
        for (id, times) in playLog {
            for time in times {
                events.append((id, time))
            }
        }
        events.sort { $0.time < $1.time }
        var out: [String: [String: Double]] = [:]
        var start = 0
        for index in events.indices {
            if index > 0, events[index].time - events[index - 1].time > sessionGap {
                start = index
            }
            let lower = max(start, index - coListenWindow)
            if lower < index {
                for previous in lower..<index {
                    let a = events[index].id
                    let b = events[previous].id
                    if a == b { continue }
                    let weight = 1.0 / Double(index - previous)
                    out[a, default: [:]][b, default: 0] += weight
                    out[b, default: [:]][a, default: 0] += weight
                }
            }
        }
        return out
    }

    /// Port of `LocalRadio.pick` without genres/tempo: scores the listener's own songs by
    /// co-listening with the last few seeds, same artist and play/like affinity, with artist
    /// variety in the result.
    public static func localPicks(
        seedTracks: [Track],
        pool: [Track],
        playLog: [String: [TimeInterval]],
        playCounts: [String: Int] = [:],
        likedIds: Set<String> = [],
        exclude: Set<String> = [],
        limit: Int = 15
    ) -> [AutoplayPick] {
        let seeds = Array(seedTracks.suffix(3))
        guard !seeds.isEmpty else { return [] }
        let weights: [Double] = [1.0, 0.6, 0.4]
        let weightedSeeds: [(track: Track, weight: Double)] = seeds.reversed().enumerated().map { index, seed in
            (seed, weights[min(index, weights.count - 1)])
        }
        let seedIds = Set(seeds.map(\.videoId))
        let seedSongs = Set(seeds.map(sameSongKey))
        let co = coListen(playLog: playLog)
        let maxPlays = max(playCounts.values.max() ?? 0, 1)

        var seen = Set<String>()
        var scored: [AutoplayPick] = []
        for candidate in pool {
            guard seen.insert(candidate.videoId).inserted else { continue }
            if exclude.contains(candidate.videoId)
                || seedIds.contains(candidate.videoId)
                || seedSongs.contains(sameSongKey(candidate)) {
                continue
            }
            var relationship = 0.0
            var related = false
            var close = false
            let candidateArtist = artistKey(candidate)
            for seed in weightedSeeds {
                let coScore = co[seed.track.videoId]?[candidate.videoId] ?? 0
                let sameArtist = !candidateArtist.isEmpty && artistKey(seed.track) == candidateArtist
                if coScore > 0 || sameArtist { related = true }
                relationship += seed.weight * (
                    3.0 * min(1.0, coScore / 2.0) + 1.2 * (sameArtist ? 1.0 : 0.0)
                )
                if sameArtist || coScore >= coClose { close = true }
            }
            let plays = Double(playCounts[candidate.videoId] ?? 0)
            let like = min(
                1.0,
                plays / Double(maxPlays) * 0.7 + (likedIds.contains(candidate.videoId) ? 0.3 : 0.0)
            )
            let score = (relationship + like) * (related ? 1.0 : 0.3)
            scored.append(AutoplayPick(track: candidate, score: score, related: related, close: close))
        }
        scored.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.track.videoId < rhs.track.videoId
        }

        var picked: [AutoplayPick] = []
        var pickedSongs = Set<String>()
        var artistCounts: [String: Int] = [:]
        var lastArtist = seeds.last.map(artistKey) ?? ""
        var remaining = scored
        while picked.count < limit {
            guard let index = remaining.firstIndex(where: { candidate in
                let songKey = sameSongKey(candidate.track)
                if pickedSongs.contains(songKey) { return false }
                let artist = artistKey(candidate.track)
                if !artist.isEmpty {
                    if lastArtist == artist { return false }
                    if (artistCounts[artist] ?? 0) >= perArtist { return false }
                }
                return true
            }) else {
                break
            }
            let choice = remaining.remove(at: index)
            picked.append(choice)
            pickedSongs.insert(sameSongKey(choice.track))
            let artist = artistKey(choice.track)
            if !artist.isEmpty {
                artistCounts[artist, default: 0] += 1
                lastArtist = artist
            }
        }
        return picked
    }

    /// Port of `LocalRadio.besideYouTube`: only own picks close to the seeds or by artists on
    /// YouTube's radio page play beside it.
    public static func besideYouTube(
        picks: [AutoplayPick],
        seeds: [Track],
        youtube: [Track]
    ) -> [Track] {
        _ = seeds
        let radioArtists = Set(youtube.map(artistKey).filter { !$0.isEmpty })
        let radioIds = Set(youtube.map(\.videoId))
        return picks.filter { pick in
            let artist = artistKey(pick.track)
            return pick.close
                || radioIds.contains(pick.track.videoId)
                || (!artist.isEmpty && radioArtists.contains(artist))
        }.map(\.track)
    }
}
