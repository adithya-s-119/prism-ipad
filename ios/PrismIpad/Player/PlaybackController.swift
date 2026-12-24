import AVFoundation
import Foundation
import MediaPlayer
import MediaToolbox
import Observation
import os
import PrismKit
import UIKit

@MainActor
@Observable
final class PlaybackController {
    private(set) var queue = Queue()
    private(set) var currentTrack: Track?
    private(set) var isPlaying = false
    private(set) var isLoading = false
    var currentTime: TimeInterval = 0
    private(set) var duration: TimeInterval = 0
    private(set) var lyrics: Lyrics?
    private(set) var isLoadingLyrics = false
    /// Romanized (Latin-letter) text for each synced lyric line, when romanization is enabled.
    private(set) var romanizedLines: [String?]?
    private(set) var isLoadingRomanization = false
    var romanizeLyrics = false
    private(set) var sleepTimerEndsAt: Date?
    private(set) var stopAfterCurrentTrack = false
    var errorMessage: String?
    var lyricsEnabled = true
    /// When on, listening is not remembered: plays are not added to history/Replay, the last
    /// playback session is not saved, and the widget stays idle.
    var incognitoMode = false
    /// Karaoke / Sing-style vocal removal: the aligned vocal stem is subtracted by
    /// `1 - karaokeVocalLevel`. 0 (0%) removes the lead vocal; 1 (100%) leaves the original.
    var karaokeEnabled = false
    var karaokeVocalLevel: Double = 0.0
    /// Status of the Spleeter ML vocal separation for the current song, shown in Settings.
    private(set) var karaokeStemStatus: String?
    /// True while the music video is playing instead of the song's audio track.
    private(set) var videoMode = false
    /// True while the music video is being looked up or resolved.
    private(set) var videoLoading = false
    /// True when the current track's music video has been found (or the track is a video).
    private(set) var videoAvailable = false
    /// True when a lookup finished and found no music video for the current track.
    private(set) var videoUnavailable = false
    @ObservationIgnored var onTrackStarted: ((Track) -> Void)?
    /// Called whenever playback metadata changes (track, play/pause, seek, duration, ...) so the
    /// home-screen widget can refresh its snapshot.
    @ObservationIgnored var onStateChanged: (() -> Void)?
    @ObservationIgnored private var lastNotifiedDuration: TimeInterval = 0
    @ObservationIgnored private var stallWatchdogTask: Task<Void, Never>?
    /// Track/player metadata duration; the MP4 container duration (when parsed from the stream
    /// cache) is preferred over both this and AVPlayerItem.duration.
    @ObservationIgnored private var expectedDuration: TimeInterval = 0

    private let client: InnerTubeClient
    private let resolver: StreamResolver
    private let lyricsClient: LyricsClient
    private let player = AVPlayer()
    @ObservationIgnored private let log = Logger(subsystem: "com.prism.music.ios", category: "playback")
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var timeControlObservation: NSKeyValueObservation?
    @ObservationIgnored private var itemStatusObservation: NSKeyValueObservation?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var failObserver: NSObjectProtocol?
    @ObservationIgnored private var lyricsTask: Task<Void, Never>?
    @ObservationIgnored private var romanizationTask: Task<Void, Never>?
    @ObservationIgnored private var romanizationTrackId: String?
    @ObservationIgnored private var romanizationCache: [String: [String?]] = [:]
    @ObservationIgnored private var sleepTask: Task<Void, Never>?
    @ObservationIgnored private var manualLyricsTrackId: String?
    @ObservationIgnored private var lyricsLoadedTrackId: String?
    @ObservationIgnored private var lyricsTaskTrackId: String?
    @ObservationIgnored private var retryCount = 0
    @ObservationIgnored private var itemGeneration = 0
    @ObservationIgnored private var isHandlingFailure = false
    @ObservationIgnored private var resourceLoader: StreamResourceLoader?
    @ObservationIgnored private var karaokeProcessor: KaraokeAudioProcessor?
    @ObservationIgnored private var karaokeTap: MTAudioProcessingTap?
    @ObservationIgnored private var karaokeAudioMix: AVMutableAudioMix?
    @ObservationIgnored private var currentStream: ResolvedStream?
    @ObservationIgnored private var videoModeWanted = false
    @ObservationIgnored private var currentVideoId: String?
    @ObservationIgnored private var videoIdCache: [String: String] = [:]
    @ObservationIgnored private var noVideoIds: Set<String> = []
    @ObservationIgnored private var videoLookupTask: Task<Void, Never>?
    @ObservationIgnored private var videoTask: Task<Void, Never>?
    @ObservationIgnored private var videoGeneration = 0
    @ObservationIgnored private var audioDurationBeforeVideo: TimeInterval = 0
    @ObservationIgnored private var karaokeStemTask: Task<Void, Never>?
    @ObservationIgnored private var karaokeStemTrackId: String?
    @ObservationIgnored private var loadedVocalStem: MappedVocalStem?
    @ObservationIgnored private var loadedStemKind: KaraokeStemKind?

    private enum KaraokeStemKind: Equatable {
        case quick
        case full
    }
    @ObservationIgnored private var nowPlayingArtworkKey: String?
    @ObservationIgnored private var nowPlayingArtwork: MPMediaItemArtwork?
    @ObservationIgnored private var nowPlayingArtworkToken = 0
    @ObservationIgnored private var prefetchTask: Task<Void, Never>?
    @ObservationIgnored private var prefetchedStream: (videoId: String, quality: AudioQuality, stream: ResolvedStream)?
    @ObservationIgnored private var radioPrefetchTask: Task<[Track], Never>?
    @ObservationIgnored private var prefetchedRadio: (videoId: String, tracks: [Track])?
    @ObservationIgnored private var suppressRadioPrefetchVideoId: String?
    @ObservationIgnored private var lastPersistedPosition: TimeInterval = 0
    @ObservationIgnored private var backgroundObserver: NSObjectProtocol?
    /// The song whose radio this queue is (Quick picks / Start Radio / Radio button), if any.
    /// A song radio keeps going whether or not the Autoplay setting is on.
    @ObservationIgnored private var radioSeedTrack: Track?
    @ObservationIgnored private var autoplayRadioContinuation: String?
    @ObservationIgnored private var autoplayContinuationSeed: String?
    @ObservationIgnored private var queueGeneration = 0
    /// Set by AppModel: builds Prism's autoplay batch (YouTube's radio mixed with own music)
    /// for a seed and the queue's last few tracks.
    @ObservationIgnored var autoplayProvider: (@MainActor (
        _ seed: Track,
        _ recentSeeds: [Track],
        _ inQueue: Set<String>,
        _ songRadio: Bool,
        _ continuation: String?
    ) async -> (tracks: [Track], continuation: String?))?

    /// Live playback clock for karaoke lyrics (reads AVPlayer directly for smooth 30 fps fills).
    var livePosition: TimeInterval {
        guard player.currentItem != nil else { return currentTime }
        let seconds = player.currentTime().seconds
        return seconds.isFinite ? max(0, seconds) : currentTime
    }

    /// True only while audio is actually advancing (not waiting for data), so the widget's live
    /// timer pauses while buffering instead of running ahead.
    /// The AVPlayer rendering audio or the music video (the video surface shares it).
    var avPlayer: AVPlayer { player }

    var isActivelyPlaying: Bool {
        isPlaying && player.timeControlStatus == .playing
    }

    init(
        client: InnerTubeClient,
        resolver: StreamResolver = StreamResolver(),
        lyricsClient: LyricsClient = LyricsClient()
    ) {
        self.client = client
        self.resolver = resolver
        self.lyricsClient = lyricsClient
        // Volume is the iPad's system volume (MPVolumeView); keep AVPlayer at unity so there is
        // no second, app-only volume level.
        player.volume = 1.0
        player.automaticallyWaitsToMinimizeStalling = true
        configureTimeObserver()
        configureTimeControlObserver()
        configureNotifications()
        configureRemoteCommands()
        backgroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.persistSession()
            }
        }
    }

    // MARK: - Last-session persistence

    private struct SavedPlaybackSession: Codable {
        let track: Track
        let tracks: [Track]
        let index: Int
        let position: Double
        let repeatMode: RepeatMode
        let isShuffled: Bool
        let originalTracks: [Track]?
    }

    private static let lastSessionKey = "prism.lastPlaybackSession"

    /// Saves the current song, queue and position so the widget can retain "last now playing"
    /// and start playback from the widget after the app was closed.
    func persistSession() {
        guard !incognitoMode else { return }
        guard let track = currentTrack, !queue.tracks.isEmpty else { return }
        let session = SavedPlaybackSession(
            track: track,
            tracks: queue.tracks,
            index: queue.currentIndex ?? 0,
            position: max(0, currentTime),
            repeatMode: queue.repeatMode,
            isShuffled: queue.isShuffled,
            originalTracks: queue.originalOrder
        )
        guard let data = try? JSONEncoder().encode(session) else { return }
        UserDefaults.standard.set(data, forKey: Self.lastSessionKey)
        lastPersistedPosition = currentTime
    }

    /// Forgets the remembered last song/queue (used when Incognito mode is turned on).
    func clearPersistedSession() {
        UserDefaults.standard.removeObject(forKey: Self.lastSessionKey)
        lastPersistedPosition = 0
    }

    /// Toggles Incognito mode at runtime. Turning it on forgets the saved session (and the
    /// state change refreshes the widget, which goes idle); turning it off resumes remembering
    /// the current song so the widget and next launch can restore it.
    func setIncognitoMode(_ enabled: Bool) {
        guard incognitoMode != enabled else { return }
        incognitoMode = enabled
        // Drop any radio batch prefetched under the previous privacy mode so profile-based
        // picks cannot leak into an incognito queue (or stay missing after turning it off).
        prefetchedRadio = nil
        radioPrefetchTask?.cancel()
        radioPrefetchTask = nil
        if enabled {
            clearPersistedSession()
        }
        updateNowPlayingInfo()
        prefetchRadioIfNeeded()
    }

    /// Loads the last saved song/queue paused, so the widget can show it and its playback
    /// controls can resolve and start it without opening the app UI.
    func restoreLastSessionIfAvailable() {
        guard !incognitoMode else { return }
        guard currentTrack == nil, queue.tracks.isEmpty else { return }
        if let data = UserDefaults.standard.data(forKey: Self.lastSessionKey),
           let saved = try? JSONDecoder().decode(SavedPlaybackSession.self, from: data),
           !saved.track.videoId.isEmpty {
            var tracks = saved.tracks.filter { !$0.videoId.isEmpty }
            if tracks.isEmpty { tracks = [saved.track] }
            var index = saved.index
            if !tracks.indices.contains(index) || tracks[index].videoId != saved.track.videoId {
                if let found = tracks.firstIndex(where: { $0.videoId == saved.track.videoId }) {
                    index = found
                } else {
                    tracks.append(saved.track)
                    index = tracks.count - 1
                }
            }
            var restored = Queue(tracks: tracks, startAt: index)
            restored.repeatMode = saved.repeatMode
            if saved.isShuffled {
                restored.restoreShuffle(originalOrder: saved.originalTracks)
            }
            queue = restored
            currentTrack = saved.track
            currentTime = max(0, saved.position)
            expectedDuration = TimeInterval(saved.track.durationSeconds ?? 0)
            duration = expectedDuration
            lastPersistedPosition = currentTime
            finishRestore(track: saved.track)
            return
        }
        // First launch after an update: rebuild the last track from the widget snapshot.
        if let snapshot = PrismWidgetStore.readSnapshot(),
           let trackId = snapshot.trackId,
           !trackId.isEmpty,
           snapshot.hasTrack {
            let track = Track(
                videoId: trackId,
                title: snapshot.title,
                artist: snapshot.artist,
                album: snapshot.album,
                durationSeconds: snapshot.duration > 0 ? Int(snapshot.duration.rounded()) : nil,
                thumbnailURL: nil
            )
            queue = Queue(tracks: [track], startAt: 0)
            currentTrack = track
            currentTime = min(max(0, snapshot.position), max(snapshot.duration, 0))
            expectedDuration = max(snapshot.duration, 0)
            duration = max(snapshot.duration, 0)
            lastPersistedPosition = currentTime
            finishRestore(track: track)
        }
    }

    private func finishRestore(track: Track) {
        isPlaying = false
        isLoading = false
        errorMessage = nil
        manualLyricsTrackId = nil
        lyricsLoadedTrackId = nil
        lyricsTaskTrackId = nil
        lyrics = nil
        resetRomanizationState()
        log.info("restored last session video=\(track.videoId, privacy: .public) position=\(self.currentTime, privacy: .public) tracks=\(self.queue.tracks.count, privacy: .public)")
        updateNowPlayingInfo()
        loadLyricsIfNeeded(for: track)
    }

    // MARK: - Transport

    func play(tracks: [Track], startAt index: Int) async {
        guard !tracks.isEmpty else { return }
        let safeIndex = tracks.indices.contains(index) ? index : 0
        resetAutoplayState()
        queue = Queue(tracks: tracks, startAt: safeIndex)
        await startCurrentTrack()
    }

    /// Plays a collection in shuffled order: starts on a random song, keeps shuffle mode on,
    /// and remembers the collection's original order so turning shuffle off restores it.
    func playShuffled(_ tracks: [Track]) async {
        guard !tracks.isEmpty else { return }
        resetAutoplayState()
        var shuffledQueue = Queue(tracks: tracks)
        shuffledQueue.startShuffled()
        queue = shuffledQueue
        await startCurrentTrack()
    }

    /// Plays `track` as a song radio: the track starts immediately and Prism's autoplay batch
    /// (YouTube Music's radio for the track, arranged for variety) is queued after it.
    func playRadio(for track: Track) async {
        errorMessage = nil
        resetAutoplayState()
        radioSeedTrack = track
        suppressRadioPrefetchVideoId = track.videoId
        let generation = queueGeneration
        log.info("radio request video=\(track.videoId, privacy: .public)")
        queue = Queue(tracks: [track], startAt: 0)
        await startCurrentTrack()
        guard currentTrack?.videoId == track.videoId, radioSeedTrack?.videoId == track.videoId else {
            if suppressRadioPrefetchVideoId == track.videoId { suppressRadioPrefetchVideoId = nil }
            return
        }
        let batch = await autoplayForSeed(track, songRadio: true, generation: generation)
        if suppressRadioPrefetchVideoId == track.videoId { suppressRadioPrefetchVideoId = nil }
        guard generation == queueGeneration, currentTrack?.videoId == track.videoId else { return }
        let added = appendAutoplayTracks(batch, seedId: track.videoId)
        log.info("radio ready video=\(track.videoId, privacy: .public) added=\(added, privacy: .public)")
        prefetchNextTrackIfNeeded()
    }

    func togglePlayPause() {
        guard currentTrack != nil else { return }
        if isPlaying {
            player.pause()
            isPlaying = false
            cancelStallWatchdog()
            updateNowPlayingInfo()
        } else {
            playOrResume()
        }
    }

    /// Resumes the current item, or re-resolves when there is no usable item (for example
    /// after an earlier resolve failure or a failed stream) so Play is never a dead button.
    private func playOrResume() {
        guard let track = currentTrack else { return }
        let item = player.currentItem
        if item == nil || item?.status == .failed || errorMessage != nil {
            if videoMode, let videoId = currentVideoId {
                errorMessage = nil
                beginVideoSwitch(trackId: track.videoId, videoId: videoId)
                return
            }
            log.info("play pressed with no usable item; re-resolving video=\(track.videoId, privacy: .public)")
            errorMessage = nil
            isLoading = true
            retryCount = 0
            let resumeAt = currentTime > 0 ? currentTime : nil
            Task { [weak self] in
                await self?.resolveAndPlay(track: track, resumeAt: resumeAt)
            }
            return
        }
        log.info("resuming playback")
        errorMessage = nil
        activateAudioSession()
        player.play()
        isPlaying = true
        updateNowPlayingInfo()
    }

    func next() async {
        guard let target = queue.next() else {
            if await extendWithRadioIfNeeded(), let nextTarget = queue.next() {
                if nextTarget == currentTrack {
                    restartCurrent()
                } else {
                    await startCurrentTrack()
                }
                return
            }
            player.pause()
            isPlaying = false
            updateNowPlayingInfo()
            return
        }
        if target == currentTrack {
            restartCurrent()
            return
        }
        await startCurrentTrack()
    }

    func previous() async {
        guard let target = queue.previous() else { return }
        if target == currentTrack {
            restartCurrent()
            return
        }
        await startCurrentTrack()
    }

    func jump(to index: Int) async {
        guard queue.jump(to: index) != nil else { return }
        await startCurrentTrack()
    }

    func seek(to time: TimeInterval) {
        let upperBound = duration > 0 ? duration : time
        let clamped = max(0, min(time, upperBound))
        player.seek(
            to: CMTime(seconds: clamped, preferredTimescale: 600),
            toleranceBefore: .zero,
            toleranceAfter: .zero
        )
        currentTime = clamped
        karaokeProcessor?.setReferenceTime(clamped)
        updateNowPlayingInfo()
    }

    func playNext(_ track: Track) {
        queue.playNext(track)
    }

    func enqueue(_ track: Track) {
        queue.append(track)
    }

    func toggleShuffle() {
        queue.toggleShuffle()
    }

    func cycleRepeat() {
        queue.cycleRepeat()
    }

    // MARK: - Queue editing

    func removeFromQueue(at index: Int) {
        guard queue.tracks.indices.contains(index), index != queue.currentIndex else { return }
        queue.remove(at: index)
    }

    func clearUpcoming() {
        guard let current = queue.current else { return }
        var trimmed = Queue(tracks: [current], startAt: 0)
        trimmed.repeatMode = queue.repeatMode
        queue = trimmed
    }

    // MARK: - Sleep timer

    func startSleepTimer(minutes: Int) {
        cancelSleepTimer()
        guard minutes > 0 else { return }
        let end = Date().addingTimeInterval(TimeInterval(minutes * 60))
        sleepTimerEndsAt = end
        stopAfterCurrentTrack = false
        sleepTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(minutes * 60))
            guard !Task.isCancelled else { return }
            guard let self else { return }
            guard self.sleepTimerEndsAt == end else { return }
            self.sleepTimerEndsAt = nil
            self.sleepTask = nil
            self.pauseForSleepTimer()
        }
    }

    func sleepAfterCurrentTrack() {
        cancelSleepTimer()
        stopAfterCurrentTrack = true
    }

    func cancelSleepTimer() {
        sleepTask?.cancel()
        sleepTask = nil
        sleepTimerEndsAt = nil
        stopAfterCurrentTrack = false
    }

    private func pauseForSleepTimer() {
        player.pause()
        isPlaying = false
        log.info("sleep timer paused playback")
        updateNowPlayingInfo()
    }

    // MARK: - Lyrics

    func searchLyrics(query: String, artist: String?) async -> [LyricsSearchResult] {
        (try? await lyricsClient.search(query: query, artist: artist)) ?? []
    }

    func chooseLyrics(_ result: LyricsSearchResult) {
        if !lyricsEnabled {
            lyricsEnabled = true
            UserDefaults.standard.set(true, forKey: "lyricsEnabled")
        }
        manualLyricsTrackId = currentTrack?.videoId
        lyricsTask?.cancel()
        lyricsTaskTrackId = nil
        isLoadingLyrics = false
        lyricsLoadedTrackId = currentTrack?.videoId
        lyrics = result.synced
        resetRomanizationState()
        if romanizeLyrics, let track = currentTrack {
            loadRomanizationIfNeeded(for: track)
        }
    }

    /// True when the current synced lyrics have lines in a non-Latin script that can be romanized.
    var canRomanizeCurrentLyrics: Bool {
        guard let lyrics, lyrics.isSynced else { return false }
        return lyrics.synced.contains { LyricsRomanizer.needsRomanization($0.text) }
    }

    func setRomanizeLyrics(_ enabled: Bool) {
        romanizeLyrics = enabled
        UserDefaults.standard.set(enabled, forKey: "romanizeLyrics")
        guard enabled, let track = currentTrack else { return }
        loadRomanizationIfNeeded(for: track)
    }

    func setLyricsEnabled(_ enabled: Bool) {
        let changed = lyricsEnabled != enabled
        lyricsEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "lyricsEnabled")
        guard changed, let track = currentTrack else { return }
        if enabled {
            loadLyricsIfNeeded(for: track)
        }
        // Turning lyrics off keeps the loaded lyrics (and any in-flight fetch) in memory, so
        // turning them back on is instant instead of reloading as if for the first time.
    }

    // MARK: - Track loading

    private func restartCurrent() {
        player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
        currentTime = 0
        karaokeProcessor?.setReferenceTime(0)
        activateAudioSession()
        player.play()
        isPlaying = true
        updateNowPlayingInfo()
    }

    private func startCurrentTrack() async {
        guard let track = queue.current else { return }
        currentTrack = track
        currentTime = 0
        expectedDuration = TimeInterval(track.durationSeconds ?? 0)
        duration = expectedDuration
        retryCount = 0
        videoTask?.cancel()
        videoTask = nil
        videoGeneration &+= 1
        videoLookupTask?.cancel()
        videoLookupTask = nil
        videoMode = false
        videoLoading = false
        videoAvailable = false
        videoUnavailable = false
        currentVideoId = nil
        audioDurationBeforeVideo = 0
        manualLyricsTrackId = nil
        lyricsLoadedTrackId = nil
        lyricsTaskTrackId = nil
        lyrics = nil
        resetRomanizationState()
        errorMessage = nil
        nowPlayingArtworkKey = nil
        nowPlayingArtwork = nil
        cancelStallWatchdog()
        itemGeneration &+= 1
        itemStatusObservation?.invalidate()
        if player.currentItem != nil {
            player.replaceCurrentItem(with: nil)
        }
        isPlaying = false
        isLoading = true
        log.info("start track video=\(track.videoId, privacy: .public) durationHint=\(track.durationSeconds ?? -1, privacy: .public)")
        onTrackStarted?(track)
        updateNowPlayingInfo()
        loadLyricsIfNeeded(for: track)
        await resolveAndPlay(track: track, resumeAt: nil)
        if currentTrack?.videoId == track.videoId {
            prefetchVideoId(for: track)
        }
    }

    private func resolveAndPlay(track: Track, resumeAt: TimeInterval?) async {
        isLoading = true
        let startedAt = Date()
        let quality = currentQuality()
        log.info("resolve begin video=\(track.videoId, privacy: .public) quality=\(quality.rawValue, privacy: .public)")

        if let prefetched = prefetchedStream, prefetched.videoId == track.videoId, prefetched.quality == quality {
            prefetchedStream = nil
            guard currentTrack?.videoId == track.videoId else { return }
            isLoading = false
            if videoMode {
                // The music video took over while the song was resolving; keep the audio stream for switching back.
                currentStream = prefetched.stream
                updateNowPlayingInfo()
                prefetchNextTrackIfNeeded()
                prefetchRadioIfNeeded()
                return
            }
            attachAndPlay(stream: prefetched.stream, resumeAt: resumeAt)
            errorMessage = nil
            updateNowPlayingInfo()
            log.info("used prefetched stream video=\(track.videoId, privacy: .public) ms=\(Int(Date().timeIntervalSince(startedAt) * 1000), privacy: .public)")
            prefetchNextTrackIfNeeded()
            prefetchRadioIfNeeded()
            return
        }

        do {
            let info = try await client.player(videoId: track.videoId)
            let formatSummary = info.formats
                .filter(\.isAudioOnly)
                .map { "\($0.itag):\($0.bitrate):\($0.url != nil ? "url" : "cipher")" }
                .joined(separator: ",")
            log.info("player ok video=\(track.videoId, privacy: .public) formats=\(info.formats.count, privacy: .public) audio=\(formatSummary, privacy: .public) js=\(info.playerJSURL != nil ? "yes" : "no", privacy: .public)")
            let stream = try await resolver.resolve(info, quality: quality)
            guard currentTrack?.videoId == track.videoId else {
                log.info("resolve dropped: track changed video=\(track.videoId, privacy: .public)")
                return
            }
            if videoMode {
                // The music video took over while the song was resolving; keep the audio stream for switching back.
                currentStream = stream
                isLoading = false
                updateNowPlayingInfo()
                prefetchNextTrackIfNeeded()
                prefetchRadioIfNeeded()
                return
            }
            let host = stream.url.host ?? "-"
            let scheme = stream.url.scheme ?? "-"
            log.info("resolved mime=\(stream.mimeType, privacy: .public) bitrate=\(stream.bitrate, privacy: .public) scheme=\(scheme, privacy: .public) host=\(host, privacy: .public)")
            isLoading = false
            if let infoDuration = info.durationSeconds, infoDuration > 0 {
                let resolvedDuration = TimeInterval(infoDuration)
                if expectedDuration <= 0 || abs(expectedDuration - resolvedDuration) > 2 {
                    expectedDuration = resolvedDuration
                    duration = resolvedDuration
                    onStateChanged?()
                }
            }
            attachAndPlay(stream: stream, resumeAt: resumeAt)
            errorMessage = nil
            updateNowPlayingInfo()
            log.info("resolve total ms=\(Int(Date().timeIntervalSince(startedAt) * 1000), privacy: .public) video=\(track.videoId, privacy: .public)")
            prefetchNextTrackIfNeeded()
            prefetchRadioIfNeeded()
        } catch {
            guard currentTrack?.videoId == track.videoId else { return }
            if videoMode {
                // The music video is already playing; an audio resolve failure must not stop it.
                isLoading = false
                log.info("audio resolve failed after video took over video=\(track.videoId, privacy: .public)")
                return
            }
            isLoading = false
            isPlaying = false
            let summary = Self.errorSummary(error)
            log.error("resolve failed video=\(track.videoId, privacy: .public) error=\(summary, privacy: .public)")
            errorMessage = "Couldn't play this track: \(error.localizedDescription)"
            updateNowPlayingInfo()
        }
    }

    private func attachAndPlay(
        stream: ResolvedStream,
        resumeAt: TimeInterval?,
        shouldPlay: Bool = true,
        isVideo: Bool = false
    ) {
        itemGeneration &+= 1
        let generation = itemGeneration
        cancelStallWatchdog()
        let item = makePlayerItem(for: stream, generation: generation)
        log.info("attach gen=\(generation, privacy: .public) host=\(stream.url.host ?? "-", privacy: .public) video=\(isVideo, privacy: .public) resumeAt=\(resumeAt ?? 0, privacy: .public)")
        observeStatus(of: item, generation: generation)
        player.replaceCurrentItem(with: item)
        if !isVideo {
            currentStream = stream
        }
        if isVideo {
            // Karaoke removes the song's vocals; a music video carries its own sound (Prism leaves it alone).
            karaokeTap = nil
            karaokeProcessor = nil
            karaokeAudioMix = nil
            cancelKaraokeStem()
        } else if karaokeEnabled {
            installKaraokeTap(on: item)
            karaokeProcessor?.setReferenceTime(resumeAt ?? 0)
            prepareKaraokeStem(for: currentTrack, stream: stream)
        } else {
            karaokeTap = nil
            karaokeProcessor = nil
            karaokeAudioMix = nil
            cancelKaraokeStem()
        }
        errorMessage = nil
        activateAudioSession()
        if let resumeAt, resumeAt > 0 {
            let target = expectedDuration > 0 ? min(resumeAt, expectedDuration) : resumeAt
            player.seek(
                to: CMTime(seconds: target, preferredTimescale: 600),
                toleranceBefore: .zero,
                toleranceAfter: .zero
            )
            currentTime = target
        }
        if shouldPlay {
            player.play()
            isPlaying = true
        } else {
            player.pause()
            isPlaying = false
        }
        log.info("play requested gen=\(generation, privacy: .public) shouldPlay=\(shouldPlay, privacy: .public)")
    }

    /// Builds an AVPlayerItem whose media requests are served by `StreamResourceLoader`
    /// (explicit finite byte ranges over TCP+TLS HTTP/1.1) instead of AVPlayer's own HTTP stack.
    /// If a range is refused mid-stream, the loader reports it so the track re-resolves a fresh URL.
    private func makePlayerItem(for stream: ResolvedStream, generation: Int) -> AVPlayerItem {
        if stream.mimeType.lowercased().contains("mpegurl") || stream.url.pathExtension.lowercased() == "m3u8" {
            // HLS is played by AVPlayer's own stack (video + audio renditions), not the byte-range proxy.
            resourceLoader = nil
            return AVPlayerItem(url: stream.url)
        }
        guard let proxyURL = StreamResourceLoader.proxyURL(for: stream.url) else {
            resourceLoader = nil
            return AVPlayerItem(url: stream.url)
        }
        let loader = StreamResourceLoader(
            realURL: stream.url,
            mimeType: stream.mimeType,
            contentLength: stream.contentLength,
            onFailure: { [weak self] error in
                Task { @MainActor [weak self] in
                    guard let self, self.itemGeneration == generation else { return }
                    await self.handleFailure(error: error, statusCode: nil, generation: generation)
                }
            }
        )
        resourceLoader = loader
        let asset = AVURLAsset(url: proxyURL)
        asset.resourceLoader.setDelegate(loader, queue: DispatchQueue(label: "com.prism.music.ios.asset-resource"))
        return AVPlayerItem(asset: asset)
    }

    // MARK: - Video mode (music video)

    /// Switches the current track between its audio stream and its music video. Turning it on
    /// keeps the current position and play/pause state; turning it off returns to the song.
    func setVideoMode(_ enabled: Bool) {
        if enabled {
            guard !videoMode, !videoLoading else { return }
            guard let track = currentTrack else { return }
            videoModeWanted = true
            errorMessage = nil
            let trackId = track.videoId
            if let videoId = currentVideoId ?? videoIdCache[trackId] {
                videoAvailable = true
                beginVideoSwitch(trackId: trackId, videoId: videoId)
            } else if noVideoIds.contains(trackId) {
                videoModeWanted = false
                videoUnavailable = true
                errorMessage = "No music video for this song"
            } else {
                videoLoading = true
                videoLookupTask?.cancel()
                videoLookupTask = Task { [weak self] in
                    guard let self else { return }
                    do {
                        let found = try await self.client.findMusicVideo(for: track)
                        guard !Task.isCancelled, self.currentTrack?.videoId == trackId, self.videoModeWanted else {
                            if self.currentTrack?.videoId == trackId { self.videoLoading = false }
                            return
                        }
                        guard let found else {
                            self.videoLoading = false
                            self.videoModeWanted = false
                            self.videoUnavailable = true
                            self.noVideoIds.insert(trackId)
                            self.errorMessage = "No music video for this song"
                            return
                        }
                        self.videoIdCache[trackId] = found
                        self.currentVideoId = found
                        self.videoAvailable = true
                        self.videoUnavailable = false
                        self.beginVideoSwitch(trackId: trackId, videoId: found)
                    } catch {
                        guard !Task.isCancelled, self.currentTrack?.videoId == trackId else { return }
                        self.videoLoading = false
                        self.videoModeWanted = false
                        self.errorMessage = "Couldn't find the music video: \(error.localizedDescription)"
                    }
                }
            }
        } else {
            videoModeWanted = false
            videoTask?.cancel()
            videoTask = nil
            videoLookupTask?.cancel()
            videoLookupTask = nil
            if videoMode || videoLoading {
                videoLoading = false
                Task { [weak self] in await self?.exitVideoMode() }
            }
        }
    }

    /// Looks up the current track's music video in the background so the Video button is ready.
    private func prefetchVideoId(for track: Track) {
        let trackId = track.videoId
        if let cached = videoIdCache[trackId] {
            currentVideoId = cached
            videoAvailable = true
            videoUnavailable = false
            if videoModeWanted && !videoMode && !videoLoading {
                beginVideoSwitch(trackId: trackId, videoId: cached)
            }
            return
        }
        if noVideoIds.contains(trackId) {
            videoAvailable = false
            videoUnavailable = true
            if videoModeWanted { videoModeWanted = false }
            return
        }
        videoLookupTask?.cancel()
        videoLookupTask = Task { [weak self] in
            guard let self else { return }
            do {
                let found = try await self.client.findMusicVideo(for: track)
                guard !Task.isCancelled, self.currentTrack?.videoId == trackId else { return }
                if let found {
                    self.videoIdCache[trackId] = found
                    self.currentVideoId = found
                    self.videoAvailable = true
                    self.videoUnavailable = false
                    if self.videoModeWanted && !self.videoMode && !self.videoLoading {
                        self.beginVideoSwitch(trackId: trackId, videoId: found)
                    }
                } else {
                    self.noVideoIds.insert(trackId)
                    self.videoAvailable = false
                    self.videoUnavailable = true
                    if self.videoModeWanted {
                        self.videoModeWanted = false
                        self.errorMessage = "No music video for this song"
                    }
                }
            } catch {
                guard !Task.isCancelled, self.currentTrack?.videoId == trackId else { return }
                self.log.error("video lookup failed track=\(trackId, privacy: .public) error=\(Self.errorSummary(error), privacy: .public)")
            }
        }
    }

    private func beginVideoSwitch(trackId: String, videoId: String) {
        videoTask?.cancel()
        videoGeneration &+= 1
        let generation = videoGeneration
        videoLoading = true
        errorMessage = nil
        videoTask = Task { [weak self] in
            guard let self else { return }
            do {
                let info = try await self.client.player(videoId: videoId)
                guard !Task.isCancelled, self.videoGeneration == generation, self.currentTrack?.videoId == trackId, self.videoModeWanted else {
                    if self.videoGeneration == generation, self.currentTrack?.videoId == trackId { self.videoLoading = false }
                    return
                }
                let stream = try await self.resolver.resolveVideo(info)
                guard !Task.isCancelled, self.videoGeneration == generation, self.currentTrack?.videoId == trackId, self.videoModeWanted else {
                    if self.videoGeneration == generation, self.currentTrack?.videoId == trackId { self.videoLoading = false }
                    return
                }
                self.audioDurationBeforeVideo = self.duration > 0 ? self.duration : self.expectedDuration
                if let duration = info.durationSeconds, duration > 0 {
                    self.expectedDuration = TimeInterval(duration)
                    self.duration = self.expectedDuration
                }
                self.videoMode = true
                self.videoLoading = true
                self.videoAvailable = true
                self.videoUnavailable = false
                self.currentVideoId = videoId
                let seconds = self.player.currentTime().seconds
                let resumeAt = seconds.isFinite && seconds > 0 ? seconds : self.currentTime
                self.attachAndPlay(stream: stream, resumeAt: resumeAt, shouldPlay: self.isPlaying, isVideo: true)
                self.updateNowPlayingInfo()
                self.log.info("video mode on id=\(videoId, privacy: .public) hls=\(stream.mimeType.contains("mpegurl"), privacy: .public)")
            } catch is CancellationError {
                if self.videoGeneration == generation, self.currentTrack?.videoId == trackId { self.videoLoading = false }
            } catch {
                guard self.videoGeneration == generation, self.currentTrack?.videoId == trackId else { return }
                self.videoLoading = false
                self.videoMode = false
                self.videoModeWanted = false
                self.errorMessage = "Couldn't play the music video: \(error.localizedDescription)"
                self.log.error("video resolve failed id=\(videoId, privacy: .public) error=\(Self.errorSummary(error), privacy: .public)")
            }
        }
    }

    private func exitVideoMode() async {
        guard let track = currentTrack else {
            videoMode = false
            videoLoading = false
            return
        }
        let wasVideo = videoMode
        let seconds = player.currentTime().seconds
        let resumeAt = seconds.isFinite && seconds > 0 ? seconds : currentTime
        let shouldPlay = isPlaying
        videoMode = false
        videoLoading = false
        videoGeneration &+= 1
        videoTask?.cancel()
        videoTask = nil
        guard wasVideo else { return }
        let audioHint = audioDurationBeforeVideo > 0 ? audioDurationBeforeVideo : TimeInterval(track.durationSeconds ?? 0)
        if audioHint > 0 {
            expectedDuration = audioHint
            duration = audioHint
        }
        if let audioStream = currentStream {
            attachAndPlay(stream: audioStream, resumeAt: resumeAt, shouldPlay: shouldPlay, isVideo: false)
            updateNowPlayingInfo()
            return
        }
        isLoading = true
        await resolveAndPlay(track: track, resumeAt: resumeAt)
    }

    private func handleVideoFailure(
        track: Track,
        videoId: String,
        error: Error?,
        code: Int?,
        generation: Int?
    ) async {
        let resumeAt = currentTime
        let shouldPlay = isPlaying
        if retryCount < 2 {
            retryCount += 1
            if code == 403 || error == nil {
                prefetchTask?.cancel()
                prefetchTask = nil
                prefetchedStream = nil
                await client.refreshPlaybackIdentity()
            }
            do {
                let info = try await client.player(videoId: videoId)
                let stream = try await resolver.resolveVideo(info)
                guard currentTrack?.videoId == track.videoId, videoMode else { return }
                videoLoading = true
                let seconds = player.currentTime().seconds
                let attachAt = seconds.isFinite && seconds > 0 ? seconds : resumeAt
                attachAndPlay(stream: stream, resumeAt: attachAt, shouldPlay: shouldPlay || isPlaying, isVideo: true)
                updateNowPlayingInfo()
                return
            } catch {
                log.error("video retry failed id=\(videoId, privacy: .public) error=\(Self.errorSummary(error), privacy: .public)")
            }
        }
        log.info("video failed; falling back to audio track=\(track.videoId, privacy: .public)")
        videoMode = false
        videoModeWanted = false
        videoLoading = false
        videoGeneration &+= 1
        videoTask?.cancel()
        videoTask = nil
        let audioHint = audioDurationBeforeVideo > 0 ? audioDurationBeforeVideo : TimeInterval(track.durationSeconds ?? 0)
        if audioHint > 0 {
            expectedDuration = audioHint
            duration = audioHint
        }
        if let audioStream = currentStream {
            attachAndPlay(stream: audioStream, resumeAt: resumeAt, shouldPlay: shouldPlay, isVideo: false)
            errorMessage = "Music video didn't load; playing the song."
            updateNowPlayingInfo()
            return
        }
        await resolveAndPlay(track: track, resumeAt: resumeAt)
        errorMessage = "Music video didn't load; playing the song."
        updateNowPlayingInfo()
    }

    // MARK: - Karaoke (lower vocals)

    private var karaokeReduction: Float {
        karaokeEnabled ? Float(1 - min(max(karaokeVocalLevel, 0), 1)) : 0
    }

    func setKaraokeEnabled(_ enabled: Bool) {
        guard karaokeEnabled != enabled else { return }
        karaokeEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "karaokeEnabled")
        if enabled {
            if videoMode {
                // Applies to the song's audio; when switching back from video the tap is installed fresh.
            } else if let item = player.currentItem, karaokeTap == nil {
                installKaraokeTap(on: item)
            } else {
                karaokeProcessor?.setReduction(karaokeReduction)
                karaokeProcessor?.setReferenceTime(livePosition)
            }
            if !videoMode {
                prepareKaraokeStem(for: currentTrack, stream: currentStream)
            }
        } else {
            karaokeProcessor?.setReduction(0)
            cancelKaraokeStem()
        }
    }

    func setKaraokeVocalLevel(_ level: Double) {
        karaokeVocalLevel = min(max(level, 0), 1)
        UserDefaults.standard.set(karaokeVocalLevel, forKey: "karaokeVocalLevel")
        karaokeProcessor?.setReduction(karaokeReduction)
    }

    /// Starts (or reuses) vocal separation for the current song: a quick spectral centre stem
    /// first (Prism's quick way, ready in seconds), then the full Spleeter ML stem which
    /// replaces it with the alignment kept. Nothing is subtracted until a stem is aligned, so
    /// the audio stays untouched instead of using the old harsh centre filter.
    private func prepareKaraokeStem(for track: Track?, stream: ResolvedStream?) {
        guard karaokeEnabled, !videoMode, let track, let stream else {
            cancelKaraokeStem()
            return
        }
        let videoId = track.videoId
        if karaokeStemTrackId == videoId {
            if let stem = loadedVocalStem {
                // A new tap (attach/retry) needs the already-loaded stem put back on it.
                karaokeProcessor?.setVocalStem(stem)
            }
            if karaokeStemTask != nil { return }
        }
        karaokeStemTask?.cancel()
        karaokeStemTask = nil
        karaokeStemTrackId = nil
        loadedVocalStem = nil
        loadedStemKind = nil
        karaokeProcessor?.setVocalStem(nil)
        let fullURL = KaraokeStemSeparator.stemURL(for: videoId)
        if let stem = MappedVocalStem(url: fullURL) {
            loadedVocalStem = stem
            loadedStemKind = .full
            karaokeProcessor?.setVocalStem(stem)
            karaokeStemStatus = "ML vocals ready"
            return
        }
        let quickURL = KaraokeStemSeparator.quickStemURL(for: videoId)
        if let quick = MappedVocalStem(url: quickURL) {
            loadedVocalStem = quick
            loadedStemKind = .quick
            karaokeProcessor?.setVocalStem(quick)
            karaokeStemStatus = "Quick vocals active \u{00B7} preparing ML..."
        } else {
            karaokeStemStatus = "Preparing karaoke vocals... 0%"
        }
        karaokeStemTrackId = videoId
        karaokeStemTask = Task { [weak self] in
            let result = await KaraokeStemSeparator.separate(
                stream: stream,
                videoId: videoId,
                progress: { [weak self] (progress: Double) in
                    let percent = Int((progress * 100).rounded())
                    Task { @MainActor in
                        guard let self, self.karaokeStemTrackId == videoId else { return }
                        switch self.loadedStemKind {
                        case .some(.quick):
                            self.karaokeStemStatus = "Quick vocals active \u{00B7} preparing ML... \(percent)%"
                        case .some(.full):
                            break
                        case .none:
                            self.karaokeStemStatus = "Preparing karaoke vocals... \(percent)%"
                        }
                    }
                },
                onQuickStem: { [weak self] url in
                    Task { @MainActor in
                        guard let self,
                              self.karaokeEnabled,
                              self.currentTrack?.videoId == videoId,
                              self.karaokeStemTrackId == videoId else { return }
                        guard self.loadedStemKind == nil,
                              let stem = MappedVocalStem(url: url) else { return }
                        self.loadedVocalStem = stem
                        self.loadedStemKind = .quick
                        self.karaokeProcessor?.setVocalStem(stem)
                        self.karaokeStemStatus = "Quick vocals active \u{00B7} preparing ML..."
                    }
                }
            )
            guard !Task.isCancelled, let self else { return }
            guard self.karaokeEnabled,
                  self.currentTrack?.videoId == videoId,
                  self.karaokeStemTrackId == videoId else { return }
            switch result {
            case .success(let url):
                if let stem = MappedVocalStem(url: url) {
                    let keepAlignment = self.loadedStemKind == .quick
                    self.loadedVocalStem = stem
                    self.loadedStemKind = .full
                    self.karaokeProcessor?.setVocalStem(stem, keepAlignment: keepAlignment)
                    self.karaokeStemStatus = "ML vocals ready"
                } else {
                    self.karaokeStemTask = nil
                    self.karaokeStemTrackId = nil
                    if self.loadedStemKind == .quick {
                        self.karaokeStemStatus = "Quick vocals active (couldn't load ML stem)"
                    } else {
                        self.karaokeStemStatus = "Couldn't load the separated vocals"
                    }
                }
            case .failure(let message):
                self.karaokeStemTask = nil
                self.karaokeStemTrackId = nil
                if self.loadedStemKind == .quick {
                    self.karaokeStemStatus = "Quick vocals active (ML failed: \(message))"
                } else {
                    self.karaokeStemStatus = "Karaoke separation failed: \(message)"
                }
            }
        }
    }

    private func cancelKaraokeStem() {
        karaokeStemTask?.cancel()
        karaokeStemTask = nil
        karaokeStemTrackId = nil
        loadedVocalStem = nil
        loadedStemKind = nil
        karaokeProcessor?.setVocalStem(nil)
        karaokeStemStatus = nil
    }

    /// Attaches an MTAudioProcessingTap to the current item's audio track. The item's audio track
    /// is loaded asynchronously (the asset is served by StreamResourceLoader), then the mix is set.
    private func installKaraokeTap(on item: AVPlayerItem) {
        let processor = KaraokeAudioProcessor(reduction: karaokeReduction)
        guard let tap = processor.makeTap() else { return }
        karaokeProcessor = processor
        karaokeTap = tap
        processor.setReferenceTime(livePosition)
        let generation = itemGeneration
        let asset = item.asset
        Task { [weak self, weak item] in
            let tracks = (try? await asset.loadTracks(withMediaType: .audio)) ?? []
            guard let track = tracks.first else { return }
            guard let self, let item, self.itemGeneration == generation, item === self.player.currentItem else { return }
            let params = AVMutableAudioMixInputParameters(track: track)
            params.audioTapProcessor = tap
            let mix = AVMutableAudioMix()
            mix.inputParameters = [params]
            self.karaokeAudioMix = mix
            item.audioMix = mix
        }
    }

    // MARK: - Stall watchdog

    /// If playback is stuck waiting (for example a range request was refused without failing the
    /// item), re-resolve a fresh stream URL once instead of sitting silently at 0:00.
    private func cancelStallWatchdog() {
        stallWatchdogTask?.cancel()
        stallWatchdogTask = nil
    }

    private func updateStallWatchdog(waiting: Bool) {
        cancelStallWatchdog()
        guard waiting, isPlaying else { return }
        let generation = itemGeneration
        let retryAtStart = retryCount
        stallWatchdogTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            guard !Task.isCancelled else { return }
            guard let self else { return }
            guard self.isPlaying,
                  self.itemGeneration == generation,
                  self.retryCount == retryAtStart,
                  self.player.timeControlStatus == .waitingToPlayAtSpecifiedRate else {
                return
            }
            self.stallWatchdogTask = nil
            self.log.error("stall watchdog fired gen=\(generation, privacy: .public) video=\(self.currentTrack?.videoId ?? "-", privacy: .public) retry=\(self.retryCount, privacy: .public)")
            await self.handleFailure(error: nil, statusCode: nil, generation: generation)
        }
    }

    // MARK: - Prefetching (next track stream & end-of-queue radio)

    private func prefetchNextTrackIfNeeded() {
        prefetchTask?.cancel()
        guard let index = queue.currentIndex, queue.tracks.indices.contains(index + 1) else { return }
        let next = queue.tracks[index + 1]
        let quality = currentQuality()
        if let existing = prefetchedStream, existing.videoId == next.videoId, existing.quality == quality {
            return
        }
        let client = self.client
        let resolver = self.resolver
        prefetchTask = Task { [weak self] in
            do {
                let info = try await client.player(videoId: next.videoId)
                try Task.checkCancellation()
                let stream = try await resolver.resolve(info, quality: quality)
                try Task.checkCancellation()
                guard let self, self.currentTrack?.videoId != next.videoId else { return }
                let stillNext: Bool = {
                    guard let idx = self.queue.currentIndex, self.queue.tracks.indices.contains(idx + 1) else { return false }
                    return self.queue.tracks[idx + 1].videoId == next.videoId
                }()
                if stillNext {
                    self.prefetchedStream = (next.videoId, quality, stream)
                    self.log.info("prefetched next video=\(next.videoId, privacy: .public)")
                }
            } catch {
                // Prefetch failures are ignored; normal resolution will fetch the stream.
            }
        }
    }

    private func resetAutoplayState() {
        queueGeneration &+= 1
        radioSeedTrack = nil
        autoplayRadioContinuation = nil
        autoplayContinuationSeed = nil
        prefetchedRadio = nil
        radioPrefetchTask?.cancel()
        radioPrefetchTask = nil
        suppressRadioPrefetchVideoId = nil
    }

    /// The song seeding autoplay: a radio's original seed, otherwise the last queued track
    /// (Prism uses the queue's source seed, or its last track when the queue is a list).
    private func autoplaySeedTrack() -> Track? {
        if let radioSeedTrack { return radioSeedTrack }
        return queue.tracks.last ?? currentTrack
    }

    /// Asks the autoplay provider (or YouTube's radio directly) for the next batch and keeps
    /// the station's continuation token so later batches read the next page.
    private func autoplayForSeed(_ seed: Track, songRadio: Bool, generation: Int) async -> [Track] {
        let recentSeeds = Array(queue.tracks.suffix(3))
        let inQueue = Set(queue.tracks.map(\.videoId))
        let prior = autoplayContinuationSeed == seed.videoId ? autoplayRadioContinuation : nil
        let result: (tracks: [Track], continuation: String?)
        if let provider = autoplayProvider {
            result = await provider(seed, recentSeeds, inQueue, songRadio, prior)
        } else {
            let radio = (try? await client.radio(videoId: seed.videoId, continuation: prior)) ?? RadioQueue()
            result = (
                AutoplayMixer.batch(
                    own: [],
                    youtube: radio.tracks,
                    songRadio: songRadio,
                    inQueue: inQueue,
                    heardLately: []
                ),
                radio.continuation
            )
        }
        if generation == queueGeneration {
            autoplayRadioContinuation = result.continuation
            autoplayContinuationSeed = seed.videoId
        }
        return result.tracks
    }

    @discardableResult
    private func appendAutoplayTracks(_ tracks: [Track], seedId: String?) -> Int {
        let existing = Set(queue.tracks.map(\.videoId))
        var added = 0
        for track in tracks where !existing.contains(track.videoId) && track.videoId != seedId {
            queue.append(track)
            added += 1
        }
        return added
    }

    private func prefetchRadioIfNeeded() {
        guard let current = currentTrack else { return }
        if suppressRadioPrefetchVideoId == current.videoId { return }
        let autoplay = UserDefaults.standard.object(forKey: "autoplayEnabled") as? Bool ?? true
        let isRadio = radioSeedTrack != nil
        guard autoplay || isRadio else { return }
        if !isRadio, queue.repeatMode != .off { return }
        guard let index = queue.currentIndex, index == queue.tracks.count - 1 else { return }
        guard let seed = autoplaySeedTrack() else { return }
        if let existing = prefetchedRadio, existing.videoId == seed.videoId { return }
        radioPrefetchTask?.cancel()
        let generation = queueGeneration
        radioPrefetchTask = Task { [weak self] in
            guard let self else { return [Track]() }
            let tracks = await self.autoplayForSeed(seed, songRadio: isRadio, generation: generation)
            if !Task.isCancelled,
               generation == self.queueGeneration,
               self.currentTrack?.videoId == current.videoId,
               !tracks.isEmpty {
                self.prefetchedRadio = (seed.videoId, tracks)
                self.log.info("prefetched autoplay seed=\(seed.videoId, privacy: .public) tracks=\(tracks.count, privacy: .public)")
            }
            return tracks
        }
    }

    // MARK: - Failure handling

    private func handleFailure(
        error: Error?,
        statusCode: Int?,
        generation: Int? = nil,
        item: AVPlayerItem? = nil
    ) async {
        // Ignore duplicate/stale failure events: one failure can arrive both through KVO
        // and AVPlayerItemFailedToPlayToEndTime, and old items can report after a retry.
        if let generation, generation != itemGeneration { return }
        if let item, item !== player.currentItem { return }
        guard !isHandlingFailure else { return }
        guard let track = currentTrack else { return }
        isHandlingFailure = true
        cancelStallWatchdog()
        defer { isHandlingFailure = false }

        let code = Self.httpStatus(from: error) ?? (statusCode.flatMap { $0 > 0 ? $0 : nil }) ?? Self.statusCode(from: error)
        let summary = Self.errorSummary(error)
        let isForbidden: Bool
        if code == 403 {
            isForbidden = true
        } else if let rangeError = error as? RangeHTTPClientError, rangeError == .http(403) {
            isForbidden = true
        } else {
            isForbidden = false
        }
        if videoMode, let videoId = currentVideoId {
            await handleVideoFailure(track: track, videoId: videoId, error: error, code: code, generation: generation)
            return
        }
        let isTransientRecoverable: Bool
        if let error {
            isTransientRecoverable = (error as? RangeHTTPClientError) != nil
        } else {
            isTransientRecoverable = true
        }
        let willRetry: Bool
        if isTransientRecoverable || isForbidden {
            willRetry = retryCount < 3
        } else {
            willRetry = StreamResolver.shouldRetry(statusCode: code, attempts: retryCount)
        }
        log.error("failure video=\(track.videoId, privacy: .public) code=\(code ?? -1, privacy: .public) retryCount=\(self.retryCount, privacy: .public) willRetry=\(willRetry ? "yes" : "no", privacy: .public) error=\(summary, privacy: .public)")
        if willRetry {
            retryCount += 1
            let resumeAt = currentTime
            if isForbidden || error == nil {
                // googlevideo caps ranges past ~1 MiB for a small share of guest sessions and
                // keeps doing so for the same visitorData; get a fresh identity and drop any
                // stream prefetched under the capped identity before re-resolving.
                log.info("refreshing guest identity video=\(track.videoId, privacy: .public) retry=\(self.retryCount, privacy: .public)")
                prefetchTask?.cancel()
                prefetchTask = nil
                prefetchedStream = nil
                await client.refreshPlaybackIdentity()
            }
            do {
                let info = try await client.player(videoId: track.videoId)
                let stream = try await resolver.resolve(info, quality: currentQuality())
                guard currentTrack?.videoId == track.videoId else { return }
                attachAndPlay(stream: stream, resumeAt: resumeAt)
                updateNowPlayingInfo()
                prefetchNextTrackIfNeeded()
                prefetchRadioIfNeeded()
                return
            } catch {
                guard currentTrack?.videoId == track.videoId else { return }
                isPlaying = false
                let retrySummary = Self.errorSummary(error)
                log.error("retry resolve failed error=\(retrySummary, privacy: .public)")
                errorMessage = "Playback stopped: \(error.localizedDescription)"
                updateNowPlayingInfo()
                return
            }
        }
        isPlaying = false
        player.pause()
        errorMessage = "Playback stopped: \(Self.failureReason(error: error, code: code))"
        updateNowPlayingInfo()
    }

    /// Maps AVFoundation/CoreMedia/NSURLError codes to an HTTP-like status when known.
    private static func httpStatus(from error: Error?) -> Int? {
        guard let error else { return nil }
        var current: NSError? = error as NSError
        var depth = 0
        while let nsError = current, depth < 6 {
            if nsError.domain == "CoreMediaErrorDomain" {
                switch nsError.code {
                case -12660: return 403
                case -12661: return 503
                case -12937: return 401
                case -12938: return 404
                case -16840: return 401
                default: break
                }
            }
            if nsError.domain == NSURLErrorDomain, nsError.code == 403 { return 403 }
            current = nsError.userInfo[NSUnderlyingErrorKey] as? NSError
            depth += 1
        }
        return nil
    }

    private static func failureReason(error: Error?, code: Int?) -> String {
        if code == 403 {
            return "the stream was refused by the server (403)."
        }
        if let error {
            return error.localizedDescription
        }
        return "the stream stopped loading."
    }

    private func handleTrackEnded() async {
        guard currentTrack != nil else { return }
        log.info("track ended")
        if stopAfterCurrentTrack {
            stopAfterCurrentTrack = false
            pauseForSleepTimer()
            return
        }
        // Repeat-one always restarts the current song on auto-advance, even mid-queue.
        if queue.repeatMode == .one {
            restartCurrent()
            return
        }
        guard let target = queue.next() else {
            if await extendWithRadioIfNeeded(), let nextTarget = queue.next() {
                if nextTarget == currentTrack {
                    restartCurrent()
                } else {
                    await startCurrentTrack()
                }
                return
            }
            isPlaying = false
            updateNowPlayingInfo()
            return
        }
        if target == currentTrack {
            restartCurrent()
            return
        }
        await startCurrentTrack()
    }

    /// End-of-queue autoplay using Prism's algorithm: YouTube Music's radio for the seed mixed
    /// with Prism's own radio picks (60% YouTube / 40% own; a song radio plays YouTube only),
    /// filtered for recent plays and arranged so artists never repeat back to back.
    private func extendWithRadioIfNeeded() async -> Bool {
        let autoplay = UserDefaults.standard.object(forKey: "autoplayEnabled") as? Bool ?? true
        let isRadio = radioSeedTrack != nil
        guard autoplay || isRadio, let current = currentTrack, let seed = autoplaySeedTrack() else { return false }
        if !isRadio, queue.repeatMode != .off { return false }
        let generation = queueGeneration
        var tracks: [Track]
        if let prefetched = prefetchedRadio, prefetched.videoId == seed.videoId {
            prefetchedRadio = nil
            tracks = prefetched.tracks
            log.info("autoplay using prefetched seed=\(seed.videoId, privacy: .public)")
        } else {
            log.info("autoplay seed=\(seed.videoId, privacy: .public) radio=\(isRadio, privacy: .public)")
            tracks = await autoplayForSeed(seed, songRadio: isRadio, generation: generation)
        }
        guard generation == queueGeneration else { return false }
        let existing = Set(queue.tracks.map(\.videoId))
        var added = 0
        for track in tracks where !existing.contains(track.videoId) && track.videoId != current.videoId {
            queue.append(track)
            added += 1
        }
        log.info("autoplay added=\(added, privacy: .public)")
        return added > 0
    }

    private static func statusCode(from error: Error?) -> Int? {
        guard let error else { return nil }
        let nsError = error as NSError
        if nsError.code == 403 { return 403 }
        if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError, underlying.code == 403 {
            return 403
        }
        return nil
    }

    // MARK: - Observers

    private func refreshKaraokeAlignmentStatus() {
        guard karaokeEnabled,
              let status = karaokeStemStatus,
              status.hasPrefix("ML vocals ready"),
              let description = karaokeProcessor?.alignmentDescription,
              description != status else { return }
        karaokeStemStatus = description
    }

    private func configureTimeObserver() {
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            let seconds = time.seconds
            Task { @MainActor [weak self] in
                guard let self else { return }
                if seconds.isFinite {
                    self.currentTime = max(0, seconds)
                }
                if let item = self.player.currentItem {
                    self.applyItemDuration(for: item, generation: self.itemGeneration)
                }
                self.refreshKaraokeAlignmentStatus()
                if self.isPlaying, abs(self.currentTime - self.lastPersistedPosition) >= 5 {
                    self.persistSession()
                }
            }
        }
    }

    /// Resolves the true playback duration and caps the item when AVFoundation reports an
    /// inflated duration (some YouTube fMP4 streams make AVPlayer report roughly double the
    /// real length, which used to leave the second half playing as silence). The MP4 `mvhd`
    /// duration parsed by the stream cache is authoritative; metadata is the fallback.
    private func applyItemDuration(for item: AVPlayerItem, generation: Int) {
        guard generation == itemGeneration else { return }
        let itemDuration = item.duration.seconds
        let expected = expectedDuration
        let container = resourceLoader?.parsedDuration
        let resolved: TimeInterval
        if let container, container > 0 {
            resolved = container
        } else if itemDuration.isFinite, itemDuration > 0 {
            if expected > 0, itemDuration > expected * 1.5 {
                resolved = expected
            } else {
                resolved = itemDuration
            }
        } else if expected > 0 {
            resolved = expected
        } else {
            return
        }
        if abs(duration - resolved) > 0.1 {
            duration = resolved
            lastNotifiedDuration = resolved
            onStateChanged?()
        }
        if itemDuration.isFinite, itemDuration > resolved + 1.0 {
            let end = CMTime(seconds: resolved, preferredTimescale: 600)
            if CMTimeCompare(item.forwardPlaybackEndTime, end) != 0 {
                item.forwardPlaybackEndTime = end
                log.info("capped item duration item=\(itemDuration, privacy: .public) resolved=\(resolved, privacy: .public)")
            }
        }
    }

    private func configureNotifications() {
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let endedItem = notification.object as? AVPlayerItem
            Task { @MainActor [weak self] in
                guard let self, endedItem === self.player.currentItem else { return }
                await self.handleTrackEnded()
            }
        }
        failObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let nsError = notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? NSError
            let code = nsError?.code
            let failedItem = notification.object as? AVPlayerItem
            Task { @MainActor [weak self] in
                await self?.handleFailure(error: nsError, statusCode: code, item: failedItem)
            }
        }
    }

    private func observeStatus(of item: AVPlayerItem, generation: Int) {
        itemStatusObservation?.invalidate()
        itemStatusObservation = item.observe(\.status, options: [.new, .initial]) { [weak self] item, _ in
            let status = item.status
            let nsError = item.error.map { $0 as NSError }
            let code = nsError?.code
            let statusText: String
            switch status {
            case .unknown: statusText = "unknown"
            case .readyToPlay: statusText = "readyToPlay"
            case .failed: statusText = "failed"
            @unknown default: statusText = "other"
            }
            let summary = PlaybackController.errorSummary(nsError)
            var eventStatus = 0
            var eventDomain = "-"
            var eventComment = "-"
            if status == .failed, let event = item.errorLog()?.events.last {
                eventStatus = event.errorStatusCode
                eventDomain = event.errorDomain
                let rawComment = (event.errorComment ?? "-").replacingOccurrences(of: "\n", with: " ")
                eventComment = String(rawComment.prefix(160))
                    .replacingOccurrences(of: #"https?://\S+"#, with: "<url>", options: .regularExpression)
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard generation == self.itemGeneration else { return }
                self.log.info("item status=\(statusText, privacy: .public) gen=\(generation, privacy: .public) error=\(summary, privacy: .public)")
                if status == .readyToPlay {
                    if self.videoMode { self.videoLoading = false }
                    let itemDuration = item.duration.seconds
                    let container = self.resourceLoader?.parsedDuration ?? -1
                    self.log.info("duration item=\(itemDuration.isFinite ? itemDuration : -1, privacy: .public) container=\(container, privacy: .public) expected=\(self.expectedDuration, privacy: .public)")
                    self.applyItemDuration(for: item, generation: generation)
                    return
                }
                guard status == .failed else { return }
                if eventStatus != 0 || eventDomain != "-" {
                    self.log.error("item errorLog httpStatus=\(eventStatus, privacy: .public) domain=\(eventDomain, privacy: .public) comment=\(eventComment, privacy: .public)")
                }
                await self.handleFailure(error: nsError, statusCode: code, generation: generation)
            }
        }
    }

    private func configureTimeControlObserver() {
        timeControlObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            let status = player.timeControlStatus
            let reason = player.reasonForWaitingToPlay?.rawValue ?? "-"
            let name: String
            switch status {
            case .paused: name = "paused"
            case .waitingToPlayAtSpecifiedRate: name = "waiting"
            case .playing: name = "playing"
            @unknown default: name = "other"
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.log.info("timeControl=\(name, privacy: .public) reason=\(reason, privacy: .public)")
                if status == .playing, !self.isPlaying || self.errorMessage != nil {
                    // Audio started after a transient failure or retry: keep UI, widget and error state in sync.
                    self.isPlaying = true
                    self.errorMessage = nil
                    self.updateNowPlayingInfo()
                } else {
                    // Re-anchor the widget timer whenever playback pauses, buffers or resumes.
                    self.onStateChanged?()
                }
                self.updateStallWatchdog(waiting: status == .waitingToPlayAtSpecifiedRate)
            }
        }
    }

    /// Domain/code chain plus a URL-sanitized description for syslog diagnostics.
    nonisolated static func errorSummary(_ error: Error?) -> String {
        guard let error else { return "none" }
        let nsError = error as NSError
        var parts: [String] = ["\(nsError.domain)(\(nsError.code))"]
        if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError {
            parts.append("under=\(underlying.domain)(\(underlying.code))")
        }
        var description = nsError.localizedDescription.replacingOccurrences(of: "\n", with: " ")
        description = description.replacingOccurrences(
            of: #"https?://\S+"#,
            with: "<url>",
            options: .regularExpression
        )
        parts.append(String(description.prefix(140)))
        return parts.joined(separator: " | ")
    }

    // MARK: - Remote commands

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        _ = center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resumeFromRemote() }
            return .success
        }
        _ = center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pauseFromRemote() }
            return .success
        }
        _ = center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        _ = center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in await self?.next() }
            return .success
        }
        _ = center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in await self?.previous() }
            return .success
        }
        _ = center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let positionEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            let position = positionEvent.positionTime
            Task { @MainActor in self?.seek(to: position) }
            return .success
        }
    }

    private func resumeFromRemote() {
        guard currentTrack != nil, !isPlaying else { return }
        playOrResume()
    }

    private func pauseFromRemote() {
        guard isPlaying else { return }
        player.pause()
        isPlaying = false
        updateNowPlayingInfo()
    }

    // MARK: - Audio session and now playing

    private func activateAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
            log.info("audio session active")
        } catch {
            let summary = Self.errorSummary(error)
            log.error("audio session failed error=\(summary, privacy: .public)")
            errorMessage = "Audio session error: \(error.localizedDescription)"
        }
    }

    private func currentQuality() -> AudioQuality {
        let raw = UserDefaults.standard.string(forKey: "audioQuality") ?? AudioQuality.high.rawValue
        return AudioQuality(rawValue: raw) ?? .high
    }

    private func updateNowPlayingInfo() {
        guard let track = currentTrack else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            onStateChanged?()
            return
        }
        lastNotifiedDuration = duration
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if let artwork = nowPlayingArtwork {
            info[MPMediaItemPropertyArtwork] = artwork
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        loadArtworkIfNeeded(for: track)
        persistSession()
        onStateChanged?()
    }

    private func loadArtworkIfNeeded(for track: Track) {
        guard let url = track.thumbnailURL, nowPlayingArtworkKey != track.videoId else { return }
        nowPlayingArtworkKey = track.videoId
        nowPlayingArtwork = nil
        nowPlayingArtworkToken &+= 1
        let token = nowPlayingArtworkToken
        Task { [weak self] in
            guard let self else { return }
            guard let image = await Self.loadImage(from: url) else { return }
            guard self.currentTrack?.videoId == track.videoId, self.nowPlayingArtworkToken == token else { return }
            self.nowPlayingArtwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            self.updateNowPlayingInfo()
        }
    }

    /// Replaces the lock-screen artwork once a high-resolution cover URL has been resolved.
    func updateNowPlayingArtwork(url: URL, for track: Track) {
        guard currentTrack?.videoId == track.videoId else { return }
        nowPlayingArtworkKey = track.videoId
        nowPlayingArtworkToken &+= 1
        let token = nowPlayingArtworkToken
        Task { [weak self] in
            guard let self else { return }
            guard let image = await Self.loadImage(from: url) else { return }
            guard self.currentTrack?.videoId == track.videoId, self.nowPlayingArtworkToken == token else { return }
            self.nowPlayingArtwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            self.updateNowPlayingInfo()
        }
    }

    nonisolated private static func loadImage(from url: URL) async -> UIImage? {
        guard let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
        return UIImage(data: data)
    }

    // MARK: - Lyrics loading

    func loadLyricsIfNeeded(for track: Track, force: Bool = false) {
        guard lyricsEnabled || force else { return }
        if lyricsLoadedTrackId == track.videoId {
            isLoadingLyrics = false
            return
        }
        if lyricsTaskTrackId == track.videoId {
            // A fetch for this track is already running (for example toggled off and on mid-load).
            isLoadingLyrics = true
            return
        }
        lyricsTask?.cancel()
        isLoadingLyrics = true
        lyricsTaskTrackId = track.videoId
        lyricsTask = Task { [weak self] in
            guard let self else { return }
            let fetched = try? await self.lyricsClient.lyrics(for: track)
            guard !Task.isCancelled else { return }
            guard self.currentTrack?.videoId == track.videoId else { return }
            guard self.manualLyricsTrackId != track.videoId else { return }
            self.lyricsTaskTrackId = nil
            self.lyricsLoadedTrackId = track.videoId
            self.isLoadingLyrics = false
            self.lyrics = fetched
            self.resetRomanizationState()
            if self.romanizeLyrics {
                self.loadRomanizationIfNeeded(for: track)
            }
        }
    }

    private func resetRomanizationState() {
        romanizationTask?.cancel()
        romanizationTask = nil
        romanizationTrackId = nil
        isLoadingRomanization = false
        romanizedLines = nil
    }

    private func loadRomanizationIfNeeded(for track: Track) {
        guard romanizeLyrics, let lyrics, lyrics.isSynced, !lyrics.synced.isEmpty else { return }
        let texts = lyrics.synced.map(\.text)
        guard texts.contains(where: { LyricsRomanizer.needsRomanization($0) }) else {
            isLoadingRomanization = false
            romanizedLines = nil
            return
        }
        if let cached = romanizationCache[track.videoId], cached.count == texts.count {
            romanizedLines = cached
            isLoadingRomanization = false
            return
        }
        if romanizationTrackId == track.videoId, isLoadingRomanization { return }
        romanizationTask?.cancel()
        romanizationTrackId = track.videoId
        isLoadingRomanization = true
        let client = lyricsClient
        romanizationTask = Task { [weak self] in
            let results = await client.romanize(
                texts: texts,
                title: track.title,
                artist: track.artist,
                album: track.album
            )
            guard !Task.isCancelled else { return }
            guard let self, self.currentTrack?.videoId == track.videoId else { return }
            guard self.lyrics?.synced.count == texts.count else { return }
            self.romanizationCache[track.videoId] = results
            self.romanizedLines = results
            self.isLoadingRomanization = false
            self.romanizationTrackId = nil
        }
    }
}
