import SwiftUI
import PrismKit

/// Two-column player modelled on BitChord/Prism: the left column holds the large cover (high
/// resolution from the Apple Music catalogue), title/artist with like + options, progress,
/// transport, volume and utility buttons; the right column shows karaoke lyrics (word/syllable
/// fill on the live playback clock) with album-art colors behind everything.
struct NowPlayingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @AppStorage("syncThemeWithArtwork") private var syncThemeWithArtwork = true
    @AppStorage("themeLightPreset") private var themeLightPreset = "PRISM"
    @AppStorage("accentColorName") private var accentColorName = "Purple"
    @AppStorage("lyricsOffsetMs") private var lyricsOffsetMs = 0.0
    @AppStorage("audioQuality") private var audioQuality = AudioQuality.high.rawValue
    @State private var isEditingTime = false
    @State private var editingTime: TimeInterval = 0
    @State private var showLyricsSearch = false
    @State private var showQueue = false

    var body: some View {
        ZStack {
            PrismBackground()
                .ignoresSafeArea()
            scrim
                .ignoresSafeArea()
                .allowsHitTesting(false)
            GeometryReader { proxy in
                if let track = model.player.currentTrack {
                    VStack(spacing: 0) {
                        topBar
                        HStack(alignment: .center, spacing: 28) {
                            leftColumn(track: track, size: proxy.size)
                            if model.player.lyricsEnabled {
                                rightColumn(track: track)
                            }
                        }
                        .padding(.horizontal, 28)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                        .animation(.easeInOut(duration: 0.25), value: model.player.lyricsEnabled)
                    }
                    .frame(width: proxy.size.width, height: proxy.size.height)
                } else {
                    VStack(spacing: 16) {
                        Text("Nothing playing")
                            .font(.title2.weight(.semibold))
                        Button("Close") { dismiss() }
                            .glassButtonStyle()
                    }
                    .frame(width: proxy.size.width, height: proxy.size.height)
                }
            }
        }
        .onAppear {
            model.loadArtworkAndPalette(for: model.player.currentTrack)
        }
        .onChange(of: model.player.currentTrack) { _, track in
            isEditingTime = false
            editingTime = 0
            model.loadArtworkAndPalette(for: track)
        }
        .sheet(isPresented: $showLyricsSearch) {
            LyricsSearchSheet()
        }
        .sheet(isPresented: $showQueue) {
            PlaybackQueueSheet()
        }
    }

    private var themeAccent: Color {
        ThemeResolver.resolve(
            syncArtwork: syncThemeWithArtwork,
            palette: model.artworkPalette,
            presetKey: themeLightPreset,
            accentName: accentColorName,
            dark: colorScheme == .dark
        ).accent.color
    }

    // MARK: - Backdrop scrim

    private var scrim: some View {
        LinearGradient(
            colors: colorScheme == .dark
                ? [Color.black.opacity(0.18), Color.black.opacity(0.46)]
                : [Color.white.opacity(0.32), Color.white.opacity(0.58)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    // MARK: - Top bar

    private var topBar: some View {
        HStack(spacing: 12) {
            Button {
                dismiss()
            } label: {
                Label("Back", systemImage: "chevron.down")
                    .font(.subheadline.weight(.semibold))
                    .labelStyle(.titleAndIcon)
            }
            .glassButtonStyle()
            .accessibilityLabel("Back")
            Spacer(minLength: 8)
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 4)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 24)
                .onEnded { value in
                    if value.translation.height > 60 && abs(value.translation.width) < 160 {
                        dismiss()
                    }
                }
        )
    }

    // MARK: - Left column

    private func leftColumn(track: Track, size: CGSize) -> some View {
        let leftWidth = min(max(size.width * 0.34, 274), 440)
        let availableHeight = max(size.height - 96, 420)
        let artSize = min(leftWidth, max(availableHeight * 0.45, 150))
        let artworkURL = model.resolvedArtworkURL ?? track.thumbnailURL
        return VStack(spacing: 0) {
            Spacer(minLength: 0)
            ArtworkView(url: artworkURL, size: artSize, cornerRadius: 12)
                .shadow(
                    color: .black.opacity(colorScheme == .dark ? 0.55 : 0.22),
                    radius: 34,
                    y: 16
                )
                .padding(.bottom, 14)
            titleRow(track: track, width: leftWidth)
                .padding(.bottom, 10)
            if let error = model.player.errorMessage {
                errorBanner(error)
                    .padding(.bottom, 8)
            }
            if model.player.isLoading {
                loadingRow
                    .padding(.bottom, 6)
            }
            if model.player.sleepTimerEndsAt != nil || model.player.stopAfterCurrentTrack {
                sleepStatusRow
                    .padding(.bottom, 6)
            }
            progressSection
                .frame(width: leftWidth)
                .padding(.bottom, 8)
            transportRow
                .frame(width: leftWidth)
                .padding(.bottom, 12)
            volumeRow
                .frame(maxWidth: min(leftWidth, 330))
                .padding(.bottom, 10)
            utilityRow
                .frame(width: leftWidth)
            Spacer(minLength: 0)
        }
        .frame(width: leftWidth)
    }

    private func titleRow(track: Track, width: CGFloat) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(subtitle(for: track))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                model.toggleLike(track)
            } label: {
                Image(systemName: isLiked(track) ? "heart.fill" : "heart")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(isLiked(track) ? Color.pink : Color.primary.opacity(0.85))
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isLiked(track) ? "Unlike" : "Like")

            menuButton(track: track)
        }
        .frame(width: width)
    }

    private func menuButton(track: Track) -> some View {
        Menu {
            Button {
                model.toggleLike(track)
            } label: {
                Label(isLiked(track) ? "Unlike" : "Like", systemImage: isLiked(track) ? "heart.slash" : "heart")
            }
            Button {
                Task { await model.player.playRadio(for: track) }
            } label: {
                Label("Start Radio", systemImage: "dot.radiowaves.left.and.right")
            }
            Button {
                model.player.playNext(track)
            } label: {
                Label("Play Next", systemImage: "arrow.uturn.forward")
            }
            Button {
                model.player.enqueue(track)
            } label: {
                Label("Add to Queue", systemImage: "plus.circle")
            }
            if let shareURL = URL(string: "https://music.youtube.com/watch?v=\(track.videoId)") {
                ShareLink(item: shareURL) {
                    Label("Share Song", systemImage: "square.and.arrow.up")
                }
            }
            Menu {
                Button("Off") { model.player.cancelSleepTimer() }
                Button("15 Minutes") { model.player.startSleepTimer(minutes: 15) }
                Button("30 Minutes") { model.player.startSleepTimer(minutes: 30) }
                Button("60 Minutes") { model.player.startSleepTimer(minutes: 60) }
                Button("End of Track") { model.player.sleepAfterCurrentTrack() }
            } label: {
                Label("Sleep Timer", systemImage: "moon.zzz")
            }
            Menu {
                Button("Earlier by 0.25 s") { lyricsOffsetMs -= 250 }
                Button("Earlier by 0.5 s") { lyricsOffsetMs -= 500 }
                Button("Later by 0.25 s") { lyricsOffsetMs += 250 }
                Button("Later by 0.5 s") { lyricsOffsetMs += 500 }
                Button("Reset Sync") { lyricsOffsetMs = 0 }
            } label: {
                Label("Lyrics Sync", systemImage: "waveform")
            }
            Button {
                showLyricsSearch = true
            } label: {
                Label("Search Lyrics", systemImage: "magnifyingglass")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.primary.opacity(0.85))
                .frame(width: 36, height: 36)
                .background(Circle().fill(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08)))
        }
        .accessibilityLabel("Track options")
    }

    private func subtitle(for track: Track) -> String {
        if let album = track.album?.trimmingCharacters(in: .whitespacesAndNewlines), !album.isEmpty {
            return "\(track.artist) — \(album)"
        }
        return track.artist
    }

    private func errorBanner(_ error: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(error)
                .font(.caption)
                .lineLimit(3)
                .textSelection(.enabled)
        }
        .foregroundStyle(.orange)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color.black.opacity(colorScheme == .dark ? 0.30 : 0.08),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
    }

    private var loadingRow: some View {
        HStack(spacing: 8) {
            ProgressView()
            Text("Loading audio…")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var sleepStatusRow: some View {
        if let endsAt = model.player.sleepTimerEndsAt {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let remaining = max(0, Int(endsAt.timeIntervalSince(context.date)))
                HStack(spacing: 6) {
                    Image(systemName: "moon.zzz.fill")
                    Text("Sleep timer \(String(format: "%d:%02d", remaining / 60, remaining % 60))")
                    Button("Cancel") { model.player.cancelSleepTimer() }
                        .font(.caption.weight(.semibold))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            HStack(spacing: 6) {
                Image(systemName: "moon.zzz.fill")
                Text("Stops after this song")
                Button("Cancel") { model.player.cancelSleepTimer() }
                    .font(.caption.weight(.semibold))
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Progress

    private var progressSection: some View {
        VStack(spacing: 3) {
            Slider(
                value: Binding(
                    get: {
                        isEditingTime
                            ? editingTime
                            : min(model.player.currentTime, max(model.player.duration, 0.1))
                    },
                    set: { newValue in
                        isEditingTime = true
                        editingTime = newValue
                    }
                ),
                in: 0...max(model.player.duration, 0.1),
                onEditingChanged: { editing in
                    if editing {
                        isEditingTime = true
                        editingTime = model.player.currentTime
                    } else {
                        model.player.seek(to: editingTime)
                        isEditingTime = false
                    }
                }
            )
            .tint(themeAccent)
            HStack {
                Text(Self.timeString(isEditingTime ? editingTime : model.player.currentTime))
                Spacer()
                Text(audioQuality == AudioQuality.normal.rawValue ? "AAC · Normal" : "AAC · High")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Spacer()
                Text("-" + Self.timeString(remainingTime))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }

    private var remainingTime: TimeInterval {
        let total = model.player.duration
        let current = isEditingTime ? editingTime : model.player.currentTime
        return max(total - current, 0)
    }

    // MARK: - Transport

    private var transportRow: some View {
        HStack(spacing: 0) {
            Button {
                model.player.toggleShuffle()
            } label: {
                Image(systemName: "shuffle")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(model.player.queue.isShuffled ? themeAccent : Color.primary)
                    .frame(width: 40, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Shuffle")

            Spacer(minLength: 2)

            Button {
                Task { await model.player.previous() }
            } label: {
                Image(systemName: "backward.end.fill")
                    .font(.system(size: 22, weight: .medium))
                    .frame(width: 46, height: 46)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Previous")

            Spacer(minLength: 2)

            Button {
                model.player.togglePlayPause()
            } label: {
                Image(systemName: model.player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 34, weight: .medium))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 62, height: 62)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.player.isPlaying ? "Pause" : "Play")

            Spacer(minLength: 2)

            Button {
                Task { await model.player.next() }
            } label: {
                Image(systemName: "forward.end.fill")
                    .font(.system(size: 22, weight: .medium))
                    .frame(width: 46, height: 46)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Next")

            Spacer(minLength: 2)

            Button {
                model.player.cycleRepeat()
            } label: {
                Image(systemName: repeatIcon)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(model.player.queue.repeatMode == .off ? Color.primary : themeAccent)
                    .frame(width: 40, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Repeat")
        }
    }

    private var repeatIcon: String {
        switch model.player.queue.repeatMode {
        case .off, .all: return "repeat"
        case .one: return "repeat.1"
        }
    }

    // MARK: - Volume & utility

    private var volumeRow: some View {
        HStack(spacing: 8) {
            Button {
                model.player.toggleMute()
            } label: {
                Image(systemName: model.player.volume <= 0.001 ? "speaker.slash.fill" : "speaker.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.player.volume <= 0.001 ? "Unmute" : "Mute")

            Slider(
                value: Binding(
                    get: { model.player.volume },
                    set: { model.player.setVolume($0) }
                ),
                in: 0...1
            )
            .tint(themeAccent)
            .accessibilityLabel("Volume")

            Image(systemName: "speaker.wave.3.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var utilityRow: some View {
        HStack(spacing: 8) {
            Button {
                model.player.setLyricsEnabled(!model.player.lyricsEnabled)
            } label: {
                Label("Lyrics", systemImage: model.player.lyricsEnabled ? "quote.bubble.fill" : "quote.bubble")
                    .font(.caption.weight(.semibold))
            }
            .glassButtonStyle()
            .accessibilityLabel(model.player.lyricsEnabled ? "Hide lyrics" : "Show lyrics")

            Spacer(minLength: 4)

            AirPlayButton()
                .frame(width: 34, height: 34)
                .accessibilityLabel("AirPlay")

            Spacer(minLength: 4)

            Button {
                showQueue = true
            } label: {
                Label("Queue", systemImage: "list.bullet")
                    .font(.caption.weight(.semibold))
            }
            .glassButtonStyle()
            .accessibilityLabel("Up Next")
        }
    }

    // MARK: - Right column (lyrics)

    private func rightColumn(track: Track) -> some View {
        VStack(spacing: 6) {
            lyricsHeader
            lyricsBody(track: track)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var lyricsHeader: some View {
        if let lyrics = model.player.lyrics {
            HStack(spacing: 8) {
                Text(lyricsBadge(lyrics))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary.opacity(0.85))
                Spacer()
                if lyricsOffsetMs != 0 {
                    Text(String(format: "Sync %+.2fs", lyricsOffsetMs / 1000.0))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Button("Reset") { lyricsOffsetMs = 0 }
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(themeAccent)
                }
            }
            .padding(.horizontal, 4)
        } else {
            Color.clear.frame(height: 14)
        }
    }

    private func lyricsBadge(_ lyrics: Lyrics) -> String {
        let source = lyrics.source ?? "Lyrics"
        if lyrics.hasTimedParts {
            return "\(source) · Word synced"
        }
        if lyrics.isSynced {
            return "\(source) · Synced"
        }
        return source
    }

    @ViewBuilder
    private func lyricsBody(track: Track) -> some View {
        if let lyrics = model.player.lyrics, lyrics.isSynced {
            KaraokeLyricsView(lyrics: lyrics)
                .id("\(track.videoId)|\(lyrics.source ?? "")|\(lyrics.synced.count)")
        } else if let lyrics = model.player.lyrics, let plain = lyrics.plain, !plain.isEmpty {
            ScrollView {
                Text(plain)
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.leading)
                    .lineSpacing(7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 10)
            }
        } else if model.player.isLoadingLyrics && model.player.lyricsEnabled {
            VStack(spacing: 12) {
                ProgressView()
                Text("Looking for lyrics…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 12) {
                Image(systemName: "quote.bubble")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text(model.player.lyricsEnabled ? "No lyrics found" : "Lyrics are turned off in Settings")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if model.player.lyricsEnabled {
                    Button {
                        showLyricsSearch = true
                    } label: {
                        Label("Search Lyrics", systemImage: "magnifyingglass")
                    }
                    .glassButtonStyle()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Helpers

    private func isLiked(_ track: Track) -> Bool {
        _ = model.libraryRevision
        return model.library.isLiked(track.videoId)
    }

    static func timeString(_ time: TimeInterval) -> String {
        let total = Int(max(0, time.rounded(.down)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

// MARK: - Queue sheet

private struct PlaybackQueueSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            QueueView()
                .navigationTitle("Up Next")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") { dismiss() }
                    }
                }
        }
    }
}
