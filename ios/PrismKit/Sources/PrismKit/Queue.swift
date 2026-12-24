import Foundation

public enum RepeatMode: String, Codable, Sendable {
    case off
    case all
    case one
}

public struct Queue: Equatable, Sendable {
    public private(set) var tracks: [Track]
    public private(set) var currentIndex: Int?
    public var repeatMode: RepeatMode = .off
    public var isShuffled: Bool = false

    /// Original order kept while shuffled so turning shuffle off restores it.
    private var unshuffledTracks: [Track]?

    public var current: Track? {
        guard let index = currentIndex, tracks.indices.contains(index) else { return nil }
        return tracks[index]
    }

    public init(tracks: [Track] = [], startAt index: Int? = nil) {
        self.tracks = tracks
        if let index, tracks.indices.contains(index) {
            self.currentIndex = index
        } else {
            self.currentIndex = nil
        }
    }

    // MARK: - Navigation

    public mutating func next() -> Track? {
        guard !tracks.isEmpty else { return nil }
        guard let index = currentIndex, tracks.indices.contains(index) else {
            currentIndex = 0
            return tracks[0]
        }
        if index + 1 < tracks.count {
            currentIndex = index + 1
            return tracks[index + 1]
        }
        switch repeatMode {
        case .one:
            return tracks[index]
        case .all:
            currentIndex = 0
            return tracks[0]
        case .off:
            return nil
        }
    }

    public mutating func previous() -> Track? {
        guard !tracks.isEmpty else { return nil }
        guard let index = currentIndex, tracks.indices.contains(index) else {
            currentIndex = 0
            return tracks[0]
        }
        if index > 0 {
            currentIndex = index - 1
            return tracks[index - 1]
        }
        if repeatMode == .one {
            return tracks[index]
        }
        return nil
    }

    @discardableResult
    public mutating func jump(to index: Int) -> Track? {
        guard tracks.indices.contains(index) else { return nil }
        currentIndex = index
        return tracks[index]
    }

    // MARK: - Mutation

    public mutating func playNext(_ track: Track) {
        guard let index = currentIndex, tracks.indices.contains(index) else {
            tracks.insert(track, at: 0)
            if var original = unshuffledTracks {
                original.insert(track, at: 0)
                unshuffledTracks = original
            }
            return
        }
        let playing = tracks[index]
        tracks.insert(track, at: index + 1)
        if var original = unshuffledTracks {
            if let originalIndex = original.firstIndex(of: playing) {
                original.insert(track, at: originalIndex + 1)
            } else {
                original.append(track)
            }
            unshuffledTracks = original
        }
    }

    public mutating func append(_ track: Track) {
        tracks.append(track)
        if var original = unshuffledTracks {
            original.append(track)
            unshuffledTracks = original
        }
    }

    public mutating func remove(at index: Int) {
        guard tracks.indices.contains(index) else { return }
        let removed = tracks.remove(at: index)
        if var original = unshuffledTracks, let originalIndex = original.firstIndex(of: removed) {
            original.remove(at: originalIndex)
            unshuffledTracks = original
        }
        guard let current = currentIndex else { return }
        if index < current {
            currentIndex = current - 1
        } else if index == current {
            if tracks.isEmpty || index >= tracks.count {
                currentIndex = nil
            } else {
                currentIndex = index
            }
        }
    }

    // MARK: - Modes

    public mutating func toggleShuffle() {
        var rng = SystemRandomNumberGenerator()
        toggleShuffle(using: &rng)
    }

    /// Turning shuffle on makes the current song first in the shuffled play order and shuffles
    /// every other song after it, so everything still plays before the queue ends. Turning it
    /// off restores the original order with the current song still selected.
    public mutating func toggleShuffle<R: RandomNumberGenerator>(using rng: inout R) {
        if isShuffled {
            let playing = current
            if let original = unshuffledTracks {
                tracks = original
                if let playing, let index = tracks.firstIndex(of: playing) {
                    currentIndex = index
                } else {
                    currentIndex = nil
                }
            }
            unshuffledTracks = nil
            isShuffled = false
        } else {
            unshuffledTracks = tracks
            guard let index = currentIndex, tracks.indices.contains(index) else {
                tracks.shuffle(using: &rng)
                isShuffled = true
                return
            }
            let playing = tracks.remove(at: index)
            tracks.shuffle(using: &rng)
            tracks.insert(playing, at: 0)
            currentIndex = 0
            isShuffled = true
        }
    }

    /// Starts a fresh shuffle of the queue: a random song becomes current and every other song
    /// follows in shuffled order. Shuffle mode is on, and turning it off restores `tracks` as
    /// it was before this call.
    public mutating func startShuffled<R: RandomNumberGenerator>(using rng: inout R) {
        guard !tracks.isEmpty else {
            currentIndex = nil
            unshuffledTracks = nil
            isShuffled = false
            return
        }
        let original = tracks
        let start = Int.random(in: original.indices, using: &rng)
        let playing = original[start]
        var rest = original
        rest.remove(at: start)
        rest.shuffle(using: &rng)
        unshuffledTracks = original
        tracks = [playing] + rest
        currentIndex = 0
        isShuffled = true
    }

    public mutating func startShuffled() {
        var rng = SystemRandomNumberGenerator()
        startShuffled(using: &rng)
    }

    /// The order to restore when shuffle is turned off, if the queue started unshuffled.
    public var originalOrder: [Track]? {
        unshuffledTracks
    }

    /// Re-enables shuffle mode on a saved shuffled queue, remembering `originalOrder` so
    /// turning shuffle off can still restore it.
    public mutating func restoreShuffle(originalOrder: [Track]?) {
        guard !tracks.isEmpty else {
            unshuffledTracks = nil
            isShuffled = false
            return
        }
        unshuffledTracks = originalOrder
        isShuffled = true
    }

    public mutating func cycleRepeat() {
        switch repeatMode {
        case .off: repeatMode = .all
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        }
    }
}
