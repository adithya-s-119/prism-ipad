import SwiftUI
import PrismKit

struct NowPlayingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    enum Mode: String, CaseIterable, Hashable {
        case lyrics = "Lyrics"
        case queue = "Queue"
    }

    @State private var mode: Mode = .lyrics
    @State private var isEditingTime = false
    @State private var editingTime: TimeInterval = 0
    @State private var showLyricsSearch = false

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                backdrop
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
                if let track = model.player.currentTrack {
                    content(for: track, size: proxy.size)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                    VStack(spacing: 0) {
                        topBar(track: track)
                        Spacer(minLength: 0)
                    }
                    .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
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
        }
        .sheet(isPresented: $showLyricsSearch) {
            LyricsSearchSheet()
        }
    }

    // MARK: - Layout

    private func content(for track: Track, size: CGSize) -> some View {
        let isWide = size.width >= 900
        let topInset: CGFloat = 64
        let horizontalInset: CGFloat = 24
        let contentWidth = min(max(size.width - horizontalInset * 2, 320), 1160)
        let wideArtwork = min(
            max((size.height - topInset - 28) * 0.58, 160),
            min(contentWidth * 0.38, 430)
        )
        return VStack(spacing: 0) {
            Color.clear.frame(height: topInset)
            if isWide {
                HStack(alignment: .top, spacing: 28) {
                    artworkColumn(track: track, size: wideArtwork)
                        .frame(width: wideArtwork, alignment: .center)
                    rightColumn(track: track)
                }
                .frame(width: contentWidth)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 20)
            } else {
                ScrollView {
                    VStack(spacing: 16) {
                        artworkColumn(track: track, size: min(size.width * 0.55, 320))
                        controlsBlock(track: track)
                        panel
                            .frame(height: 380)
                    }
                    .padding(.horizontal, horizontalInset)
                    .padding(.bottom, 24)
                }
            }
        }
    }

    // MARK: - Backdrop

    private var backdrop: some View {
        ZStack {
            PrismBackground()
            BackdropArtwork(url: model.player.currentTrack?.thumbnailURL)
            LinearGradient(
                colors: colorScheme == .dark
                    ? [Color.black.opacity(0.30), Color.black.opacity(0.82)]
                    : [Color.white.opacity(0.45), Color.white.opacity(0.86)],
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
                Label("Back", systemImage: "chevron.left")
                    .font(.subheadline.weight(.semibold))
                    .labelStyle(.titleAndIcon)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
            }
            .glassButtonStyle()
            .fixedSize()
            .layoutPriority(1)
            .accessibilityLabel("Back")

            Text(track.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .center)

            Menu {
                Button {
                    model.toggleLike(track)
                } label: {
                    Label(isLiked(track) ? "Unlike" : "Like", systemImage: isLiked(track) ? "heart.slash" : "heart")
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
            } label: {
                Image(systemName: "ellipsis")
                    .font(.headline)
                    .frame(width: 40, height: 40)
            }
            .glassButtonStyle()
            .fixedSize()
            .layoutPriority(1)
            .accessibilityLabel("Track options")
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(
            LinearGradient(
                colors: colorScheme == .dark
                    ? [Color.black.opacity(0.45), Color.black.opacity(0.0)]
                    : [Color.white.opacity(0.6), Color.white.opacity(0.0)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: .top)
        )
    }

    private func isLiked(_ track: Track) -> Bool {
        _ = model.libraryRevision
        return model.library.isLiked(track.videoId)
    }

    // MARK: - Columns

    private func artworkColumn(track: Track, size: CGFloat) -> some View {
        ArtworkView(url: track.thumbnailURL, size: size, cornerRadius: 24)
            .shadow(color: .black.opacity(0.5), radius: 30, y: 14)
    }

    private func rightColumn(track: Track) -> some View {
        VStack(spacing: 16) {
            controlsBlock(track: track)
            panel
                .frame(maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: - Controls

    private func controlsBlock(track: Track) -> some View {
        VStack(spacing: 14) {
            VStack(spacing: 4) {
                Text(track.title)
                    .font(.title2.weight(.bold))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity)
                Text(track.artist)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 4)

            if model.player.isLoading {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Loading audio…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .center)
            }

            if let error = model.player.errorMessage {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text(error)
                        .font(.caption)
                        .lineLimit(4)
                        .textSelection(.enabled)
                }
                .foregroundStyle(.orange)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.black.opacity(0.3), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            seekBar
            volumeRow
            transportRow
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .glassSurface(cornerRadius: 28)
    }

    private var volumeRow: some View {
        HStack(spacing: 10) {
            Button {
                model.player.toggleMute()
            } label: {
                Image(systemName: volumeIcon)
                    .font(.footnote)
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
        }
    }

    private var volumeIcon: String {
        let value = model.player.volume
        if value <= 0.001 { return "speaker.slash.fill" }
        if value < 0.34 { return "speaker.wave.1.fill" }
        if value < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    private var seekBar: some View {
        VStack(spacing: 4) {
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
                Text(Self.timeString(model.player.duration))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }

    private var transportRow: some View {
        GlassContainer(spacing: 14) {
            HStack(spacing: 14) {
                Button {
                    model.player.toggleShuffle()
                } label: {
                    Image(systemName: "shuffle")
                        .frame(width: 44, height: 44)
                }
                .glassButtonStyle()
                .foregroundStyle(model.player.queue.isShuffled ? Color.accentColor : Color.primary)
                .accessibilityLabel("Shuffle")

                Button {
                    Task { await model.player.previous() }
                } label: {
                    Image(systemName: "backward.fill")
                        .frame(width: 48, height: 48)
                }
                .glassButtonStyle()
                .accessibilityLabel("Previous")

                Button {
                    model.player.togglePlayPause()
                } label: {
                    Image(systemName: model.player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title2)
                        .frame(width: 64, height: 64)
                }
                .glassButtonStyle(prominent: true)
                .accessibilityLabel(model.player.isPlaying ? "Pause" : "Play")

                Button {
                    Task { await model.player.next() }
                } label: {
                    Image(systemName: "forward.fill")
                        .frame(width: 48, height: 48)
                }
                .glassButtonStyle()
                .accessibilityLabel("Next")

                Button {
                    model.player.cycleRepeat()
                } label: {
                    Image(systemName: repeatIcon)
                        .frame(width: 44, height: 44)
                }
                .glassButtonStyle()
                .foregroundStyle(model.player.queue.repeatMode == .off ? Color.primary : Color.accentColor)
                .accessibilityLabel("Repeat")
            }
        }
    }

    private var repeatIcon: String {
        switch model.player.queue.repeatMode {
        case .off: return "repeat"
        case .all: return "repeat"
        case .one: return "repeat.1"
        }
    }

    // MARK: - Lyrics / Queue panel

    private var panel: some View {
        VStack(spacing: 10) {
            Picker("Mode", selection: $mode) {
                ForEach(Mode.allCases, id: \.self) { m in
                    Text(m.rawValue).tag(m)
                }
            }
            .pickerStyle(.segmented)
            Group {
                switch mode {
                case .lyrics:
                    LyricsView(showSearch: $showLyricsSearch)
                case .queue:
                    QueueView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glassSurface(cornerRadius: 24)
    }

    static func timeString(_ time: TimeInterval) -> String {
        let total = Int(max(0, time.rounded(.down)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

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
