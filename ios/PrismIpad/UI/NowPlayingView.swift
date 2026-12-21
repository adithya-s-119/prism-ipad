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
    @AppStorage("progressBarStyle") private var progressBarStyle = PrismProgressStyle.hairline.rawValue
    @AppStorage("reduceMotion") private var reduceMotion = false
    @AppStorage("glassStyle") private var glassStyle = GlassStyle.off.rawValue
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
                    let isPortrait = proxy.size.width < proxy.size.height
                    VStack(spacing: 0) {
                        topBar
                        if isPortrait {
                            portraitLayout(track: track, size: proxy.size)
                        } else {
                            landscapeLayout(track: track, size: proxy.size)
                        }
                    }
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .animation(.spring(response: 0.44, dampingFraction: 0.88), value: model.player.lyricsEnabled)
                    .animation(.easeInOut(duration: 0.28), value: model.player.currentTrack?.videoId)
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
        ZStack {
            Capsule()
                .fill(Color.primary.opacity(0.35))
                .frame(width: 38, height: 5)
            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.primary.opacity(0.9))
                        .frame(width: 40, height: 40)
                        .background { backButtonBackground }
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back")
                Spacer(minLength: 8)
            }
        }
        .padding(.horizontal, 20)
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

    @ViewBuilder
    private var backButtonBackground: some View {
        let isLiquid = (GlassStyle(rawValue: glassStyle) ?? .off).isLiquid
        if isLiquid, #available(iOS 26.0, *) {
            Circle()
                .fill(Color.clear)
                .glassEffect(.regular, in: Circle())
        } else {
            Circle()
                .fill(.ultraThinMaterial)
                .overlay(Circle().fill(Color.black.opacity(colorScheme == .dark ? 0.16 : 0.0)))
                .overlay(
                    Circle().strokeBorder(
                        Color.white.opacity(colorScheme == .dark ? 0.16 : 0.45),
                        lineWidth: 0.8
                    )
                )
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.30 : 0.10), radius: 8, y: 3)
        }
    }

    // MARK: - Layouts

    @ViewBuilder
    private func portraitLayout(track: Track, size: CGSize) -> some View {
        let contentWidth = min(size.width - 48, 640)
        if model.player.lyricsEnabled {
            // Portrait with lyrics: compact song header, big lyrics in the middle, controls at the bottom.
            VStack(spacing: 0) {
                portraitHeader(track: track)
                    .padding(.horizontal, 24)
                    .padding(.top, 2)
                    .padding(.bottom, 4)
                lyricsArea(track: track)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 16)
                VStack(spacing: 10) {
                    if let error = model.player.errorMessage {
                        errorBanner(error)
                    }
                    if model.player.isLoading {
                        loadingRow
                    }
                    if model.player.sleepTimerEndsAt != nil || model.player.stopAfterCurrentTrack {
                        sleepStatusRow
                    }
                    progressSection
                        .frame(width: contentWidth)
                    transportRow
                        .frame(width: contentWidth)
                    volumeRow
                        .frame(maxWidth: min(contentWidth, 420))
                    portraitUtilityRow(width: contentWidth)
                }
                .padding(.horizontal, 24)
                .padding(.top, 4)
                .padding(.bottom, 10)
            }
            .transition(.opacity.combined(with: .scale(scale: 0.985, anchor: .center)))
        } else {
            // Portrait without lyrics: the cover and player controls fill the whole screen.
            let artSize = min(contentWidth, max(size.height * 0.52, 200))
            VStack(spacing: 0) {
                Spacer(minLength: 6)
                ArtworkView(url: model.resolvedArtworkURL ?? track.thumbnailURL, size: artSize, cornerRadius: 18)
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.55 : 0.22), radius: 34, y: 16)
                    .padding(.bottom, 18)
                titleRow(track: track, width: contentWidth)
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
                    .frame(width: contentWidth)
                    .padding(.bottom, 10)
                transportRow
                    .frame(width: contentWidth)
                    .padding(.bottom, 14)
                volumeRow
                    .frame(maxWidth: min(contentWidth, 420))
                    .padding(.bottom, 14)
                portraitUtilityRow(width: contentWidth)
                    .padding(.bottom, 8)
                Spacer(minLength: 6)
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.opacity.combined(with: .scale(scale: 0.985, anchor: .center)))
        }
    }

    @ViewBuilder
    private func landscapeLayout(track: Track, size: CGSize) -> some View {
        if model.player.lyricsEnabled {
            let leftWidth = min(max(size.width * 0.35, 280), 440)
            let artSize = min(leftWidth, max(size.height * 0.50, 180))
            VStack(spacing: 0) {
                HStack(alignment: .center, spacing: 32) {
                    playerColumn(track: track, width: leftWidth, artSize: artSize)
                    lyricsArea(track: track)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(.horizontal, 32)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                landscapeUtilityBar
            }
            .transition(.opacity)
        } else {
            let width = min(max(size.width * 0.42, 320), 560)
            let artSize = min(width, max(size.height * 0.50, 200))
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                playerColumn(track: track, width: width, artSize: artSize)
                Spacer(minLength: 0)
                landscapeUtilityBar
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.opacity)
        }
    }

    private func playerColumn(track: Track, width: CGFloat, artSize: CGFloat) -> some View {
        let artworkURL = model.resolvedArtworkURL ?? track.thumbnailURL
        return VStack(spacing: 0) {
            Spacer(minLength: 0)
            ArtworkView(url: artworkURL, size: artSize, cornerRadius: 14)
                .shadow(
                    color: .black.opacity(colorScheme == .dark ? 0.55 : 0.22),
                    radius: 34,
                    y: 16
                )
                .padding(.bottom, 16)
            titleRow(track: track, width: width)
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
                .frame(width: width)
                .padding(.bottom, 8)
            transportRow
                .frame(width: width)
                .padding(.bottom, 12)
            volumeRow
                .frame(maxWidth: min(width, 340))
            Spacer(minLength: 0)
        }
        .frame(width: width)
    }

    private func portraitHeader(track: Track) -> some View {
        HStack(alignment: .center, spacing: 12) {
            ArtworkView(url: model.resolvedArtworkURL ?? track.thumbnailURL, size: 56, cornerRadius: 10)
                .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
            VStack(alignment: .leading, spacing: 1) {
                Text(track.title)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .contentTransition(.opacity)
                Text(track.artist)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .contentTransition(.opacity)
                if let album = track.album?.trimmingCharacters(in: .whitespacesAndNewlines), !album.isEmpty {
                    Text(album)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .contentTransition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                model.toggleLike(track)
            } label: {
                Image(systemName: isLiked(track) ? "heart.fill" : "heart")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(isLiked(track) ? Color.pink : Color.primary.opacity(0.9))
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isLiked(track) ? "Unlike" : "Like")

            menuButton(track: track)
        }
    }

    private func titleRow(track: Track, width: CGFloat) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .contentTransition(.opacity)
                Text(subtitle(for: track))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .contentTransition(.opacity)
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
            if model.player.canRomanizeCurrentLyrics {
                Button {
                    model.player.setRomanizeLyrics(!model.player.romanizeLyrics)
                } label: {
                    Label(
                        model.player.romanizeLyrics ? "Hide Romanization" : "Romanize Lyrics",
                        systemImage: "textformat.abc"
                    )
                }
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

    private var displayedProgress: Double {
        let duration = model.player.duration
        guard duration > 0 else { return 0 }
        let current = isEditingTime ? editingTime : model.player.currentTime
        return min(max(current / duration, 0), 1)
    }

    private var progressSection: some View {
        VStack(spacing: 1) {
            PrismProgressBar(
                value: displayedProgress,
                style: PrismProgressStyle(rawValue: progressBarStyle) ?? .hairline,
                isPlaying: model.player.isPlaying && !isEditingTime,
                accent: themeAccent,
                seed: model.player.currentTrack?.videoId ?? "",
                reduceMotion: reduceMotion,
                onScrub: { fraction in
                    let duration = model.player.duration
                    guard duration > 0 else { return }
                    isEditingTime = true
                    editingTime = fraction * duration
                },
                onCommit: { fraction in
                    let duration = model.player.duration
                    guard duration > 0 else {
                        isEditingTime = false
                        return
                    }
                    let target = fraction * duration
                    editingTime = target
                    model.player.seek(to: target)
                    isEditingTime = false
                }
            )
            .frame(height: 30)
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
        .animation(.spring(response: 0.3, dampingFraction: 0.78), value: model.player.isPlaying)
        .animation(.easeInOut(duration: 0.2), value: model.player.queue.isShuffled)
        .animation(.easeInOut(duration: 0.2), value: model.player.queue.repeatMode)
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
            Image(systemName: "speaker.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
            SystemVolumeSlider()
                .frame(height: 32)
            Image(systemName: "speaker.wave.3.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var lyricsToggleButton: some View {
        Button {
            model.player.setLyricsEnabled(!model.player.lyricsEnabled)
        } label: {
            Image(systemName: model.player.lyricsEnabled ? "quote.bubble.fill" : "quote.bubble")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(model.player.lyricsEnabled ? Color.white : Color.primary.opacity(0.85))
                .frame(width: 42, height: 42)
                .background(
                    Circle().fill(
                        model.player.lyricsEnabled
                            ? themeAccent.opacity(0.9)
                            : Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.08)
                    )
                )
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.8), value: model.player.lyricsEnabled)
        .animation(.easeInOut(duration: 0.2), value: model.player.isPlaying)
        .buttonStyle(.plain)
        .accessibilityLabel(model.player.lyricsEnabled ? "Hide lyrics" : "Show lyrics")
    }

    private var showsRomanizeButton: Bool {
        model.player.lyricsEnabled && model.player.canRomanizeCurrentLyrics
    }

    private var romanizeToggleButton: some View {
        Button {
            model.player.setRomanizeLyrics(!model.player.romanizeLyrics)
        } label: {
            Image(systemName: "textformat.abc")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(model.player.romanizeLyrics ? Color.white : Color.primary.opacity(0.85))
                .frame(width: 42, height: 42)
                .background(
                    Circle().fill(
                        model.player.romanizeLyrics
                            ? themeAccent.opacity(0.9)
                            : Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.08)
                    )
                )
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.8), value: model.player.romanizeLyrics)
        .buttonStyle(.plain)
        .accessibilityLabel(model.player.romanizeLyrics ? "Hide romanization" : "Show romanization")
    }

    private var airPlayCircle: some View {
        AirPlayButton()
            .frame(width: 42, height: 42)
            .background(Circle().fill(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.08)))
            .accessibilityLabel("AirPlay")
    }

    private var queueButton: some View {
        Button {
            showQueue = true
        } label: {
            Image(systemName: "list.bullet")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.primary.opacity(0.85))
                .frame(width: 42, height: 42)
                .background(Circle().fill(Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.08)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Up Next")
    }

    private func portraitUtilityRow(width: CGFloat) -> some View {
        HStack(spacing: 10) {
            lyricsToggleButton
            if showsRomanizeButton {
                romanizeToggleButton
                    .transition(.opacity.combined(with: .scale(scale: 0.85)))
            }
            Spacer(minLength: 0)
            airPlayCircle
            Spacer(minLength: 0)
            queueButton
        }
        .frame(width: width)
        .animation(.spring(response: 0.32, dampingFraction: 0.82), value: showsRomanizeButton)
    }

    private var landscapeUtilityBar: some View {
        HStack {
            airPlayCircle
            Spacer(minLength: 0)
            HStack(spacing: 12) {
                if showsRomanizeButton {
                    romanizeToggleButton
                        .transition(.opacity.combined(with: .scale(scale: 0.85)))
                }
                lyricsToggleButton
                queueButton
            }
            .animation(.spring(response: 0.32, dampingFraction: 0.82), value: showsRomanizeButton)
        }
        .padding(.horizontal, 32)
        .padding(.bottom, 10)
    }

    // MARK: - Lyrics area

    private func lyricsArea(track: Track) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if lyricsOffsetMs != 0 {
                HStack(spacing: 8) {
                    Text(String(format: "Sync %+.2fs", lyricsOffsetMs / 1000.0))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Button("Reset") { lyricsOffsetMs = 0 }
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(themeAccent)
                    Spacer()
                }
                .padding(.horizontal, 8)
            }
            lyricsBody(track: track)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func lyricsBody(track: Track) -> some View {
        if let lyrics = model.player.lyrics, lyrics.isSynced {
            KaraokeLyricsView(
                lyrics: lyrics,
                romanized: model.player.romanizeLyrics ? model.player.romanizedLines : nil
            )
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
