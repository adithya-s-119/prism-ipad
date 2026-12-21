import Foundation
import PrismKit

struct MoodMixResult: Sendable {
    let tile: MoodTile
    let tracks: [Track]
    /// The mood's own playlists on YouTube Music, shown under the mix.
    let sources: [PlaylistSummary]
    let day: String
    let builtAt: Date
}

enum MoodMixError: LocalizedError {
    case noHistory
    case noPlaylists
    case empty

    var errorDescription: String? {
        switch self {
        case .noHistory:
            return "Play a few songs first to build your For you mix."
        case .noPlaylists:
            return "Could not load this mood's playlists. Check your connection and try again."
        case .empty:
            return "The mix came back empty. Try again in a moment."
        }
    }
}

/// Mood mixes ported from Dot-Play: YouTube Music's mood playlists merged with reciprocal
/// rank fusion, leaned towards the listener's taste and refreshed daily, with "For you" built
/// from the radios of their latest plays.
@MainActor
extension AppModel {
    func availableMoodTiles() -> [MoodTile] {
        _ = libraryRevision
        let hasHistory = !MoodMixer.forYouSeeds(history: library.snapshot.history).isEmpty
        return MoodTile.all.filter { $0.id != MoodTile.forYouId || hasHistory }
    }

    func loadMoodMix(_ tile: MoodTile, force: Bool = false) async throws -> MoodMixResult {
        let now = Date()
        let day = MoodMixer.localDay(now: now)
        let key = "\(tile.id)|\(day)"
        if !force, let cached = moodMixCache[key] {
            return cached
        }
        let snapshot = library.snapshot
        let forYou = tile.id == MoodTile.forYouId
        let taste = buildMoodTaste(snapshot: snapshot, now: now.timeIntervalSince1970, avoidAll: forYou)
        let tracks: [Track]
        var sources: [PlaylistSummary] = []

        if forYou {
            let seeds = MoodMixer.forYouSeeds(history: snapshot.history)
            guard !seeds.isEmpty else { throw MoodMixError.noHistory }
            let seedIds = Set(seeds.map(\.videoId))
            let client = self.client
            var radios: [[Track]] = []
            await withTaskGroup(of: [Track].self) { group in
                for seed in seeds {
                    group.addTask {
                        (try? await client.radio(videoId: seed.videoId))?.tracks ?? []
                    }
                }
                for await radio in group where !radio.isEmpty {
                    radios.append(radio)
                }
            }
            let seedKeys = Set(
                radios.flatMap { $0 }
                    .filter { seedIds.contains($0.videoId) }
                    .map { MoodMixer.songKey(title: $0.title, artist: $0.artist) }
            )
            let lists = radios.map { radio in
                radio.filter { track in
                    !seedIds.contains(track.videoId)
                        && !seedKeys.contains(MoodMixer.songKey(title: track.title, artist: track.artist))
                }
            }.filter { !$0.isEmpty }
            guard !lists.isEmpty else { throw MoodMixError.noPlaylists }
            tracks = MoodMixer.scoreMix(
                lists: lists,
                taste: taste,
                seed: MoodMixer.daySeed(id: MoodTile.forYouId, day: day),
                limit: MoodMixer.mixSize
            )
        } else {
            let feed = try await fetchMoodFeed(tile: tile)
            let playlistIds = MoodMixer.pickPlaylists(
                sections: feed.sections,
                count: MoodMixer.playlistsPerMix
            )
            guard !playlistIds.isEmpty else { throw MoodMixError.noPlaylists }
            let client = self.client
            var lists: [[Track]] = []
            await withTaskGroup(of: [Track].self) { group in
                for playlistId in playlistIds {
                    group.addTask {
                        if let page = try? await client.browse(browseId: playlistId), !page.tracks.isEmpty {
                            return page.tracks
                        }
                        if let page = try? await client.publicBrowse(browseId: playlistId), !page.tracks.isEmpty {
                            return page.tracks
                        }
                        return []
                    }
                }
                for await playlistTracks in group where !playlistTracks.isEmpty {
                    lists.append(playlistTracks)
                }
            }
            guard !lists.isEmpty else { throw MoodMixError.noPlaylists }
            tracks = MoodMixer.scoreMix(
                lists: lists,
                taste: taste,
                seed: MoodMixer.daySeed(id: tile.id, day: day),
                limit: MoodMixer.mixSize
            )
            var seen = Set<String>()
            outer: for section in feed.sections {
                for item in section.items {
                    if case .playlist(let playlist) = item,
                       !playlist.id.hasPrefix("UC"),
                       seen.insert(playlist.id).inserted {
                        sources.append(playlist)
                        if sources.count >= MoodMixer.maxSources { break outer }
                    }
                }
            }
        }
        guard !tracks.isEmpty else { throw MoodMixError.empty }
        let result = MoodMixResult(tile: tile, tracks: tracks, sources: sources, day: day, builtAt: now)
        moodMixCache = moodMixCache.filter { $0.key.hasSuffix("|\(day)") }
        moodMixCache[key] = result
        return result
    }

    private func fetchMoodFeed(tile: MoodTile) async throws -> HomeFeed {
        if let feed = try? await client.moodPage(params: tile.params),
           feed.sections.contains(where: { section in
               section.items.contains { item in
                   if case .playlist = item { return true }
                   return false
               }
           }) {
            return feed
        }
        if let list = try? await client.moodList() {
            var liveParams: String?
            search: for section in list.sections {
                for item in section.items {
                    if case .link(let title, _, let params) = item,
                       title.caseInsensitiveCompare(tile.youtubeTitle) == .orderedSame,
                       let params, !params.isEmpty {
                        liveParams = params
                        break search
                    }
                }
            }
            if let liveParams, liveParams != tile.params,
               let feed = try? await client.moodPage(params: liveParams),
               !feed.sections.isEmpty {
                return feed
            }
        }
        return try await client.moodPage(params: tile.params)
    }

    private func buildMoodTaste(snapshot: LibrarySnapshot, now: TimeInterval, avoidAll: Bool) -> MoodTasteProfile {
        var catalog: [String: Track] = [:]
        for track in snapshot.history + snapshot.likedTracks + snapshot.playlists.flatMap(\.tracks) {
            if catalog[track.videoId] == nil { catalog[track.videoId] = track }
        }
        let likedIds = Set(snapshot.likedTracks.map(\.videoId))
        return MoodMixer.buildTasteProfile(
            catalog: catalog,
            playLog: snapshot.playLog,
            lastPlayedAt: snapshot.lastPlayedAt,
            history: snapshot.history,
            likedIds: likedIds,
            now: now,
            avoidAll: avoidAll
        )
    }
}
