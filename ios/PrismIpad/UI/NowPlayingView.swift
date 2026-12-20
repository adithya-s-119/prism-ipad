import SwiftUI
import PrismKit

/// Apple Music-style player: blurred artwork backdrop, large cover (or full lyric view when
/// toggled), left-aligned title/artist with like + options, progress with remaining time,
/// glyph transport row (shuffle, previous, play/pause, next, repeat), volume slider, and
/// lyrics / Up Next buttons along the bottom.
struct NowPlayingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var isEditingTime = false
    @State private var editingTime: TimeInterval = 0
    @State private var showLyrics = false
    @State private var showLyricsSearch = false
    @State private var showQueue = false

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                backdrop
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
                if let track = model.player.currentTrack {
                    VStack(spacing: 0) {
                        topBar(track: track)
                        Spacer(minLength: 4)
                        playerColumn(track: track, size: proxy.size)
                        Spacer(minLength: 4)
                        bottomBar
                    }
                    .padding(.horizontal, 24)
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
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .onChange(of: model.player.currentTrack) { _, _ in
            isEditingTime = false
            editingTime = 0
            showLyrics = false
        }
        .sheet(isPresented: $showLyricsSearch) {
            LyricsSearchSheet()
        }
        .sheet(isPresented: $showQueue) {
            PlaybackQueueSheet()
        }
    }

    // MARK: - Backdrop

    private var backdrop: some View {
        ZStack {
            PrismBackground()
            BackdropArtwork(url: model.player.currentTrack?.thumbnailURL)
            LinearGradient(
                colors: colorScheme == .dark
                    ? [Color.black.opacity(0.34), Color.black.opacity(0.84)]
                    : [Color.white.opacity(0.50), Color.white.opacity(0.88)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
    }

    // MARK: - Top bar

    private func topBar(track: Track) -> some View {
        HStack(spacing: 12) {
            Button {
                dismiss()
            } label: {
                Label("Back", systemImage: "chevron.down")
                    .font(.subheadline.weight(.semibold))
                    .labelStyle(.titleAndIcon)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
            }
            .glassButtonStyle()
            .fixedSize()
            .layoutPriority(1)
            .accessibilityLabel("Back")

            Spacer(minLength: 8)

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
            } label: {
                Image(systemName: "ellipsis")
                    .font(.headline)
                    .frame(width: 38, height: 38)
            }
            .glassButtonStyle()
            .fixedSize()
            .layoutPriority(1)
            .accessibilityLabel("Track options")
        }
        .padding(.top, 8)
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

    // MARK: - Center column

    private func playerColumn(track: Track, size: CGSize) -> some View {
        let contentWidth = min(max(size.width - 48, 280), 540)
        let artAreaHeight = min(contentWidth, max(size.height * 0.46, 180), 430)
        let lyricsAreaHeight = min(max(size.height * 0.52, 240), 470)
        return VStack(spacing: 0) {
            Group {
                if showLyrics {
                    AppleMusicLyricsView(track: track, showSearch: $showLyricsSearch)
                } else {
                    ArtworkView(url: track.thumbnailURL, size: artAreaHeight, cornerRadius: 14)
                        .shadow(
                            color: .black.opacity(colorScheme == .dark ? 0.55 : 0.22),
                            radius: 34,
                            y: 16
                        )
                }
            }
            .frame(width: contentWidth, height: showLyrics ? lyricsAreaHeight : artAreaHeight)
            .padding(.bottom, 16)

            titleRow(track: track, width: contentWidth)
                .padding(.bottom, 12)

            if let error = model.player.errorMessage {
                errorBanner(error)
                    .padding(.bottom, 10)
            }
            if model.player.isLoading {
                loadingRow
                    .padding(.bottom, 8)
            }
            if model.player.sleepTimerEndsAt != nil || model.player.stopAfterCurrentTrack {
                sleepStatusRow
                    .padding(.bottom, 8)
            }

            progressSection
                .frame(width: contentWidth)
                .padding(.bottom, 12)

            transportRow
                .frame(width: contentWidth)
                .padding(.bottom, 14)

            volumeRow
                .frame(width: contentWidth)
        }
    }

    private func titleRow(track: Track, width: CGFloat) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.title2.weight(.bold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(track.artist)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Button {
                model.toggleLike(track)
            } label: {
                Image(systemName: isLiked(track) ? "heart.fill" : "heart")
                    .font(.title3)
                    .foregroundStyle(isLiked(track) ? Color.pink : Color.secondary)
                    .frame(width: 38, height: 38)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isLiked(track) ? "Unlike" : "Like")
        }
        .frame(width: width, alignment: .leading)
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
        .frame(maxWidth: 500, alignment: .leading)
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
        }
    }

    // MARK: - Progress

    private var progressSection: some View {
        VStack(spacing: 2) {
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
            HStack {
                Text(Self.timeString(isEditingTime ? editingTime : model.player.currentTime))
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
                    .font(.title3.weight(.medium))
                    .foregroundStyle(model.player.queue.isShuffled ? Color.accentColor : Color.primary)
                    .frame(width: 46, height: 46)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Shuffle")

            Spacer(minLength: 4)

            Button {
                Task { await model.player.previous() }
            } label: {
                Image(systemName: "backward.end.fill")
                    .font(.system(size: 26, weight: .medium))
                    .frame(width: 54, height: 54)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Previous")

            Spacer(minLength: 4)

            Button {
                model.player.togglePlayPause()
            } label: {
                Image(systemName: model.player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 40, weight: .medium))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 70, height: 70)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.player.isPlaying ? "Pause" : "Play")

            Spacer(minLength: 4)

            Button {
                Task { await model.player.next() }
            } label: {
                Image(systemName: "forward.end.fill")
                    .font(.system(size: 26, weight: .medium))
                    .frame(width: 54, height: 54)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Next")

            Spacer(minLength: 4)

            Button {
                model.player.cycleRepeat()
            } label: {
                Image(systemName: repeatIcon)
                    .font(.title3.weight(.medium))
                    .foregroundStyle(model.player.queue.repeatMode == .off ? Color.primary : Color.accentColor)
                    .frame(width: 46, height: 46)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Repeat")
        }
        .frame(maxWidth: 470)
    }

    private var repeatIcon: String {
        switch model.player.queue.repeatMode {
        case .off: return "repeat"
        case .all: return "repeat"
        case .one: return "repeat.1"
        }
    }

    // MARK: - Volume

    private var volumeRow: some View {
        HStack(spacing: 10) {
            Button {
                model.player.toggleMute()
            } label: {
                Image(systemName: model.player.volume <= 0.001 ? "speaker.slash.fill" : "speaker.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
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
            .accessibilityLabel("Volume")

            Image(systemName: "speaker.wave.3.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: 430)
    }

    // MARK: - Bottom bar

    private var bottomBar: some View {
        HStack {
            Button {
                withAnimation(.easeInOut(duration: 0.28)) {
                    showLyrics.toggle()
                }
            } label: {
                Image(systemName: "quote.bubble")
                    .font(.title3)
                    .foregroundStyle(showLyrics ? Color.accentColor : Color.primary)
                    .frame(width: 46, height: 46)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(showLyrics ? "Show cover" : "Show lyrics")

            Spacer()

            AirPlayButton()
                .frame(width: 40, height: 40)
                .accessibilityLabel("AirPlay")

            Button {
                showQueue = true
            } label: {
                Image(systemName: "list.bullet")
                    .font(.title3)
                    .frame(width: 46, height: 46)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Up Next")
        }
        .frame(maxWidth: 560)
        .padding(.bottom, 8)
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

// MARK: - Apple Music-style lyric view

private struct AppleMusicLyricsView: View {
    @Environment(AppModel.self) private var model
    let track: Track
    @Binding var showSearch: Bool
    @AppStorage("lyricsOffsetMs") private var lyricsOffsetMs = 0.0
    @State private var userScrolledRecently = false
    @State private var scrollResetTask: Task<Void, Never>?

    var body: some View {
        Group {
            if let lyrics = model.player.lyrics {
                if lyrics.isSynced {
                    syncedView(lyrics.synced)
                } else if let plain = lyrics.plain, !plain.isEmpty {
                    ScrollView {
                        Text(plain)
                            .font(.title3.weight(.semibold))
                            .multilineTextAlignment(.leading)
                            .lineSpacing(7)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 10)
                    }
                } else {
                    emptyView
                }
            } else if model.player.isLoadingLyrics {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Looking for lyrics…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                emptyView
            }
        }
    }

    private func currentLineIndex(in lines: [LyricLine], time: TimeInterval) -> Int? {
        let offset = lyricsOffsetMs / 1000.0
        var result: Int?
        for (index, line) in lines.enumerated() {
            if line.time <= time + 0.15 - offset {
                result = index
            } else {
                break
            }
        }
        return result
    }

    private func syncedView(_ lines: [LyricLine]) -> some View {
        let activeIndex = currentLineIndex(in: lines, time: model.player.currentTime)
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                        Button {
                            model.player.seek(to: line.time)
                        } label: {
                            Text(line.text)
                                .font(index == activeIndex ? .title2.weight(.bold) : .title3.weight(.semibold))
                                .foregroundStyle(
                                    index == activeIndex
                                        ? Color.primary
                                        : Color.primary.opacity(0.42)
                                )
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .id(index)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 12)
            }
            .onAppear {
                if let activeIndex {
                    proxy.scrollTo(activeIndex, anchor: .center)
                }
            }
            .onChange(of: activeIndex) { _, newValue in
                guard let newValue, !userScrolledRecently else { return }
                withAnimation(.easeInOut(duration: 0.4)) {
                    proxy.scrollTo(newValue, anchor: .center)
                }
            }
            .simultaneousGesture(
                DragGesture()
                    .onChanged { _ in
                        userScrolledRecently = true
                        scrollResetTask?.cancel()
                    }
                    .onEnded { _ in
                        scrollResetTask?.cancel()
                        scrollResetTask = Task {
                            try? await Task.sleep(for: .seconds(4))
                            guard !Task.isCancelled else { return }
                            userScrolledRecently = false
                        }
                    }
            )
        }
    }

    private var emptyView: some View {
        VStack(spacing: 12) {
            Image(systemName: "quote.bubble")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text(model.player.lyricsEnabled ? "No lyrics found" : "Lyrics are turned off in Settings")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if model.player.lyricsEnabled {
                Button {
                    showSearch = true
                } label: {
                    Label("Search lyrics", systemImage: "magnifyingglass")
                }
                .glassButtonStyle()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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

// MARK: - Backdrop artwork

private struct BackdropArtwork: View {
    let url: URL?

    var body: some View {
        Group {
            if let url {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    default:
                        Color.clear
                    }
                }
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .blur(radius: 60)
        .opacity(0.55)
        .scaleEffect(1.2)
    }
}
