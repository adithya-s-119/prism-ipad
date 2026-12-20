import Foundation
import PrismKit

private enum RadioFetchOutcome: Sendable {
    case tracks([Track])
    case timeout
}

/// Prism-style on-device Home shelves: Quick picks around the artists you play, Listen again,
/// On repeat, Repeat rewind and Forgotten favourites, merged ahead of YouTube Music's shelves.
@MainActor
extension AppModel {
    func localHomeSections(refresh: Bool) async -> [HomeSection] {
        var sections: [HomeSection] = []

        let quickPicks = await buildQuickPicks(refresh: refresh)
        if !quickPicks.isEmpty {
            sections.append(
                HomeSection(
                    id: "local-quick-picks",
                    title: "Quick picks",
                    items: quickPicks.map(HomeItem.track)
                )
            )
        }

        let listenAgain = library.listenAgain(limit: 20)
        if !listenAgain.isEmpty {
            sections.append(
                HomeSection(
                    id: "local-listen-again",
                    title: "Listen again",
                    items: listenAgain.map(HomeItem.track)
                )
            )
        }

        let onRepeat = library.onRepeat(limit: 20)
        if !onRepeat.isEmpty {
            sections.append(
                HomeSection(
                    id: "local-on-repeat",
                    title: "On repeat",
                    items: onRepeat.map(HomeItem.track)
                )
            )
        }

        let rewind = library.repeatRewind(limit: 20)
        if !rewind.isEmpty {
            sections.append(
                HomeSection(
                    id: "local-repeat-rewind",
                    title: "Repeat rewind",
                    items: rewind.map(HomeItem.track)
                )
            )
        }

        let forgotten = library.forgottenFavourites(limit: 20)
        if !forgotten.isEmpty {
            sections.append(
                HomeSection(
                    id: "local-forgotten-favourites",
                    title: "Forgotten favourites",
                    items: forgotten.map(HomeItem.track)
                )
            )
        }

        return sections
    }

    /// Merges the local shelves with YouTube Music's Home feed, avoiding duplicate sections and
    /// folding YouTube's own Quick picks into the local Quick picks around known artists.
    func assembleHomeSections(local: [HomeSection], remote: HomeFeed?) -> [HomeSection] {
        let remoteSections = remote?.sections ?? []
        let remoteQuickPicks = remoteSections.first(where: { isQuickPicksTitle($0.title) })?.items.compactMap { item -> Track? in
            if case .track(let track) = item { return track }
            return nil
        } ?? []

        var result = local
        if !remoteQuickPicks.isEmpty,
           let index = result.firstIndex(where: { $0.id == "local-quick-picks" }) {
            let localTracks = result[index].items.compactMap { item -> Track? in
                if case .track(let track) = item { return track }
                return nil
            }
            let merged = mergeQuickPicks(local: localTracks, remote: remoteQuickPicks, limit: 24)
            result[index] = HomeSection(
                id: "local-quick-picks",
                title: "Quick picks",
                items: merged.map(HomeItem.track)
            )
        }

        let localKeys = Set(result.map { normalizedTitle($0.title) })
        let hasQuickPicks = result.contains { isQuickPicksTitle($0.title) }
        let hasListenAgain = result.contains { normalizedTitle($0.title) == "listen again" || normalizedTitle($0.title) == "speed dial" }
        let hasOnRepeat = result.contains { normalizedTitle($0.title) == "on repeat" }
        let hasRewind = result.contains { normalizedTitle($0.title) == "repeat rewind" }
        let hasForgotten = result.contains {
            let key = normalizedTitle($0.title)
            return key == "forgotten favourites" || key == "forgotten favorites"
        }

        for section in remoteSections {
            let key = normalizedTitle(section.title)
            if localKeys.contains(key) { continue }
            if hasQuickPicks, isQuickPicksTitle(section.title) { continue }
            if hasListenAgain, key == "listen again" || key == "speed dial" { continue }
            if hasOnRepeat, key == "on repeat" { continue }
            if hasRewind, key == "repeat rewind" { continue }
            if hasForgotten, key == "forgotten favourites" || key == "forgotten favorites" { continue }
            result.append(section)
        }
        return result
    }

    // MARK: - Quick picks

    private func buildQuickPicks(refresh: Bool) async -> [Track] {
        let snapshot = library.snapshot
        let history = snapshot.history
        let liked = snapshot.likedTracks
        guard !history.isEmpty || !liked.isEmpty else { return [] }

        let now = Date().timeIntervalSince1970
        let recentCutoff = now - 2 * 86400
        let likedIds = Set(liked.map(\.videoId))
        let recentHistoryIds = Set(history.prefix(10).map(\.videoId))

        var artistCounts: [String: Int] = [:]
        for item in library.topArtists(limit: 20) {
            let key = normalizedArtist(item.name)
            guard !key.isEmpty else { continue }
            artistCounts[key, default: 0] += item.count
        }
        for track in history.prefix(30) {
            let key = normalizedArtist(track.artist)
            guard !key.isEmpty else { continue }
            artistCounts[key, default: 0] += 1
        }
        let topArtistKeys = artistCounts
            .sorted { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value > rhs.value }
                return lhs.key < rhs.key
            }
            .prefix(5)
            .map { $0.key }
        let topArtistSet = Set(topArtistKeys)

        // Favourites by artists you play that you haven't heard for a few days.
        var favouriteCandidates: [(track: Track, score: Double)] = []
        var seenFavourites = Set<String>()
        for (index, track) in (liked + history).enumerated() {
            guard seenFavourites.insert(track.videoId).inserted else { continue }
            let artistKey = normalizedArtist(track.artist)
            guard topArtistSet.isEmpty || topArtistSet.contains(artistKey) else { continue }
            if let lastPlayed = snapshot.lastPlayedAt[track.videoId], lastPlayed >= recentCutoff {
                continue
            }
            if snapshot.lastPlayedAt[track.videoId] == nil, recentHistoryIds.contains(track.videoId) {
                continue
            }
            let likedBoost = likedIds.contains(track.videoId) ? 2.0 : 0.0
            let countBoost = Double(snapshot.playCounts[track.videoId] ?? 0) * 0.5
            let recencyBoost = Double(max(0, 40 - index)) * 0.02
            favouriteCandidates.append((track, likedBoost + countBoost + recencyBoost))
        }
        var favouriteTracks = favouriteCandidates
            .sorted { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                return lhs.track.videoId < rhs.track.videoId
            }
            .map { $0.track }
        if refresh { favouriteTracks.shuffle() }
        favouriteTracks = Array(favouriteTracks.prefix(14))

        // New songs from radios of the top three artists.
        var seeds: [(artist: String, videoId: String)] = []
        for artist in topArtistKeys.prefix(3) {
            if let track = (history + liked).first(where: { normalizedArtist($0.artist) == artist }) {
                seeds.append((artist, track.videoId))
            }
        }
        var radioTracks: [Track] = []
        if !seeds.isEmpty {
            let client = self.client
            let results = await fetchRadioTracks(client: client, seeds: seeds.map { $0.videoId })
            let knownIds = Set((history + liked).map(\.videoId))
            var seenRadio = Set<String>()
            for track in results {
                guard !knownIds.contains(track.videoId), seenRadio.insert(track.videoId).inserted else { continue }
                radioTracks.append(track)
                if radioTracks.count >= 12 { break }
            }
            if refresh { radioTracks.shuffle() }
        }

        // Fill with liked/history tracks not picked yet, avoiding the just-played songs first.
        var pickedIds = Set(favouriteTracks.map(\.videoId))
        pickedIds.formUnion(radioTracks.map(\.videoId))
        let orderedFiller = liked + Array(history.dropFirst(5)) + Array(history.prefix(5))
        var filler: [Track] = []
        for track in orderedFiller {
            if pickedIds.insert(track.videoId).inserted {
                filler.append(track)
            }
        }
        if refresh { filler.shuffle() }

        let local = interleavePicks([favouriteTracks, radioTracks, Array(filler.prefix(12))], limit: 20)
        if !local.isEmpty { return local }
        return interleavePicks([favouriteTracks, Array(filler.prefix(20))], limit: 20)
    }

    private func fetchRadioTracks(client: InnerTubeClient, seeds: [String]) async -> [Track] {
        await withTaskGroup(of: RadioFetchOutcome.self) { group in
            for videoId in seeds {
                group.addTask {
                    guard let radio = try? await client.radio(videoId: videoId) else {
                        return .tracks([])
                    }
                    return .tracks(radio.tracks)
                }
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(3))
                return .timeout
            }
            var collected: [Track] = []
            var timedOut = false
            var received = 0
            for await outcome in group {
                switch outcome {
                case .tracks(let tracks):
                    received += 1
                    if !timedOut { collected.append(contentsOf: tracks) }
                    if received >= seeds.count {
                        group.cancelAll()
                        return collected
                    }
                case .timeout:
                    timedOut = true
                    group.cancelAll()
                }
            }
            return collected
        }
    }

    private func mergeQuickPicks(local: [Track], remote: [Track], limit: Int) -> [Track] {
        let knownArtists = Set(
            (library.snapshot.history + library.snapshot.likedTracks)
                .map { normalizedArtist($0.artist) }
                .filter { !$0.isEmpty }
        )
        let filtered = remote.filter { track in
            guard !knownArtists.isEmpty else { return true }
            return knownArtists.contains(normalizedArtist(track.artist))
        }
        let remotePool = Array(filtered.prefix(6))
        if remotePool.isEmpty { return Array(local.prefix(limit)) }
        return interleavePicks([local, remotePool], limit: limit)
    }

    /// Round-robins candidate groups into one list with no duplicate tracks and, where possible,
    /// no artist twice in a row.
    private func interleavePicks(_ groups: [[Track]], limit: Int) -> [Track] {
        var queues = groups.map { $0 }
        var result: [Track] = []
        var seen = Set<String>()
        var lastArtist: String?
        var madeProgress = true
        while result.count < limit, madeProgress {
            madeProgress = false
            for groupIndex in queues.indices {
                guard !queues[groupIndex].isEmpty else { continue }
                var chosen: Track?
                var chosenIndex: Int?
                var fallback: Track?
                var fallbackIndex: Int?
                for (index, track) in queues[groupIndex].enumerated() where !seen.contains(track.videoId) {
                    let artist = normalizedArtist(track.artist)
                    if lastArtist == nil || artist != lastArtist {
                        chosen = track
                        chosenIndex = index
                        break
                    }
                    if fallback == nil {
                        fallback = track
                        fallbackIndex = index
                    }
                }
                if chosen == nil {
                    chosen = fallback
                    chosenIndex = fallbackIndex
                }
                guard let chosen, let chosenIndex else {
                    queues[groupIndex].removeAll()
                    continue
                }
                queues[groupIndex].remove(at: chosenIndex)
                seen.insert(chosen.videoId)
                result.append(chosen)
                lastArtist = normalizedArtist(chosen.artist)
                madeProgress = true
                if result.count >= limit { break }
            }
        }
        return result
    }

    // MARK: - Title helpers

    private func normalizedTitle(_ value: String) -> String {
        value
            .lowercased()
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private func isQuickPicksTitle(_ title: String) -> Bool {
        normalizedTitle(title).contains("quick pick")
    }

    private func normalizedArtist(_ value: String) -> String {
        var text = value.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasSuffix("- topic") {
            text = String(text.dropLast(7)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
