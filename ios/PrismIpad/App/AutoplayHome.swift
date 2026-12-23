import Foundation
import PrismKit

/// Prism's autoplay for Home and every other queue: YouTube Music's radio for the seed mixed
/// with Prism's own radio picks from what the listener plays and likes, filtered for recent
/// plays and arranged for artist variety.
@MainActor
extension AppModel {
    func fetchAutoplayBatch(
        seed: Track,
        recentSeeds: [Track],
        inQueue: Set<String>,
        songRadio: Bool,
        continuation: String?
    ) async -> (tracks: [Track], continuation: String?) {
        let snapshot = library.snapshot
        let incognito = player.incognitoMode
        let now = Date().timeIntervalSince1970
        var heardLately = Set<String>()
        if !incognito {
            for (id, times) in snapshot.playLog where times.contains(where: { $0 <= now && now - $0 < AutoplayMixer.radioRest }) {
                heardLately.insert(id)
            }
        }
        // YouTube Music's radio station for the seed, reading the next page with the token.
        var radio = (try? await client.radio(videoId: seed.videoId, continuation: continuation)) ?? RadioQueue()
        if radio.tracks.isEmpty, continuation != nil {
            radio = (try? await client.radio(videoId: seed.videoId)) ?? RadioQueue()
        }
        // Incognito keeps local likes/history/play counts out of recommendations and relies on
        // YouTube Music's radio for the seed alone.
        let picks: [AutoplayPick] = incognito
            ? []
            : ownRadioPicks(recentSeeds: recentSeeds, inQueue: inQueue, snapshot: snapshot, now: now)
        let own: [Track]
        if songRadio || incognito {
            // A song radio (Quick picks, Radio) is YouTube's station on its own, as in Prism.
            own = []
        } else {
            own = AutoplayMixer.besideYouTube(picks: picks, seeds: recentSeeds, youtube: radio.tracks)
        }
        let tracks = AutoplayMixer.batch(
            own: own,
            youtube: radio.tracks,
            songRadio: songRadio,
            inQueue: inQueue,
            heardLately: heardLately
        )
        return (tracks, radio.continuation)
    }

    private func ownRadioPicks(
        recentSeeds: [Track],
        inQueue: Set<String>,
        snapshot: LibrarySnapshot,
        now: TimeInterval
    ) -> [AutoplayPick] {
        var seen = Set<String>()
        var pool: [Track] = []
        let all = snapshot.likedTracks + snapshot.history + snapshot.playlists.flatMap(\.tracks)
        for track in all where seen.insert(track.videoId).inserted {
            pool.append(track)
        }
        // Like Prism's own radio, leave out songs played in the last two hours.
        var exclude = inQueue
        for (id, times) in snapshot.playLog where times.contains(where: { $0 <= now && now - $0 < 2 * 3600 }) {
            exclude.insert(id)
        }
        let likedIds = Set(snapshot.likedTracks.map(\.videoId))
        return AutoplayMixer.localPicks(
            seedTracks: recentSeeds,
            pool: pool,
            playLog: snapshot.playLog,
            playCounts: snapshot.playCounts,
            likedIds: likedIds,
            exclude: exclude,
            limit: 15
        )
    }
}
