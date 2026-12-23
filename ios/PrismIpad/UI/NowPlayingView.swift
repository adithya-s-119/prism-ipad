import AVFoundation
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
    @AppStorage("playerSkin") private var playerSkin = PlayerSkin.apple.rawValue
    @State private var isEditingTime = false
    @State private var editingTime: TimeInterval = 0
    @State private var showLyricsSearch = false
    @State private var showQueue = false
    @State private var showImmersive = false
    @State private var videoFill = false
    @State private var showFullscreenVideo = false
    @State private var showNewPlaylist = false
    @State private var newPlaylistName = ""
    @State private var pendingPlaylistTrack: Track?

    private var skin: PlayerSkin {
        PlayerSkin(rawValue: playerSkin) ?? .apple
    }

    var body: some View {
        ZStack {
            skinBackground
            if skin == .cassette, !model.player.videoMode, let track = model.player.currentTrack {
                CassettePlayerView(
                    track: track,
                    onDismiss: { dismiss() },
                    onShowQueue: { showQueue = true }
                )
                .ignoresSafeArea()
                VStack(spacing: 0) {
                    topBar
                    Spacer(minLength: 0)
                }
            } else {
                GeometryReader { proxy in
                    if let track = model.player.currentTrack {
                        let isPortrait = proxy.size.width < proxy.size.height
                        VStack(spacing: 0) {
                            topBar
                            skinContent(track: track, size: proxy.size, isPortrait: isPortrait)
                        }
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .animation(.spring(response: 0.44, dampingFraction: 0.88), value: model.player.lyricsEnabled)
                        .animation(.easeInOut(duration: 0.28), value: model.player.currentTrack?.videoId)
                        .animation(.spring(response: 0.42, dampingFraction: 0.86), value: playerSkin)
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
        .fullScreenCover(isPresented: $showImmersive) {
            ImmersiveView()
        }
        .fullScreenCover(isPresented: $showFullscreenVideo) {
            fullscreenVideoView
        }
        .onChange(of: model.player.videoMode) { _, isVideo in
            if !isVideo { showFullscreenVideo = false }
        }
        .alert("New Playlist", isPresented: $showNewPlaylist) {
            TextField("Playlist name", text: $newPlaylistName)
            Button("Create") {
                let name = newPlaylistName.trimmingCharacters(in: .whitespacesAndNewlines)
                newPlaylistName = ""
                if !name.isEmpty, let track = pendingPlaylistTrack {
                    model.createLocalPlaylist(named: name, adding: track)
                }
                pendingPlaylistTrack = nil
            }
            Button("Cancel", role: .cancel) {
                newPlaylistName = ""
                pendingPlaylistTrack = nil
            }
        } message: {
            Text("Create a playlist with this song.")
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

    @ViewBuilder
    private var skinBackground: some View {
        switch skin {
        case .nothing:
            ZStack {
                Color.black
                DotGridBackground()
                RadialGradient(
                    colors: [Color.clear, Color.black.opacity(0.6)],
                    center: .center,
                    startRadius: 80,
                    endRadius: 520
                )
            }
            .ignoresSafeArea()
        case .cassette:
            ZStack {
                Color(red: 0.055, green: 0.055, blue: 0.062)
                PrismBackground()
                    .opacity(0.30)
                scrim
                    .allowsHitTesting(false)
            }
            .ignoresSafeArea()
        case .flow, .apple, .vinyl:
            ZStack {
                PrismBackground()
                scrim
                    .allowsHitTesting(false)
            }
            .ignoresSafeArea()
        }
    }

    @ViewBuilder
    private func skinContent(track: Track, size: CGSize, isPortrait: Bool) -> some View {
        if model.player.videoMode {
            let darkVideoSkin = skin == .cassette || skin == .nothing || skin == .vinyl
            videoModeLayout(track: track, size: size, isPortrait: isPortrait)
                .environment(\.colorScheme, darkVideoSkin ? .dark : colorScheme)
        } else {
            switch skin {
            case .apple:
                if isPortrait {
                    portraitLayout(track: track, size: size)
                } else {
                    landscapeLayout(track: track, size: size)
                }
            case .flow:
                flowSkin(track: track, size: size, isPortrait: isPortrait)
            case .nothing:
                nothingSkin(track: track, size: size, isPortrait: isPortrait)
            case .vinyl:
                vinylSkin(track: track, size: size, isPortrait: isPortrait)
            case .cassette:
                CassettePlayerView(
                    track: track,
                    onDismiss: { dismiss() },
                    onShowQueue: { showQueue = true }
                )
            }
        }
    }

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
            skinPicker
            HStack(spacing: 8) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(topBarIconColor)
                        .frame(width: 40, height: 40)
                        .background { backButtonBackground }
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back")
                if model.player.incognitoMode {
                    incognitoBadge
                }
                Spacer(minLength: 8)
                Button {
                    showImmersive = true
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(topBarIconColor)
                        .frame(width: 40, height: 40)
                        .background { backButtonBackground }
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Immersive mode")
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

    private var skinPicker: some View {
        HStack(spacing: 2) {
            ForEach(PlayerSkin.allCases) { option in
                let selected = skin == option
                Button {
                    playerSkin = option.rawValue
                } label: {
                    Text(option.title)
                        .font(.subheadline.weight(selected ? .semibold : .medium))
                        .foregroundStyle(selected ? Color.black : Color.white.opacity(0.72))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(selected ? Color.white : Color.clear))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(option.title) player style")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Capsule().fill(Color.black.opacity(0.55)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8))
    }

    private var topBarIconColor: Color {
        if skin == .nothing { return Color.white.opacity(0.9) }
        if skin == .cassette { return Color.white.opacity(0.92) }
        return Color.primary.opacity(0.9)
    }

    private var incognitoBadge: some View {
        Image(systemName: "eyeglasses")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(topBarIconColor)
            .frame(width: 40, height: 40)
            .background { backButtonBackground }
            .contentShape(Circle())
            .accessibilityLabel("Incognito mode is on")
    }

    @ViewBuilder
    private var backButtonBackground: some View {
        let isLiquid = (GlassStyle(rawValue: glassStyle) ?? .off).isLiquid
        if skin == .cassette {
            Circle()
                .fill(Color.black.opacity(0.38))
                .overlay(Circle().stroke(Color.white.opacity(0.18), lineWidth: 0.8))
                .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
        } else if isLiquid, #available(iOS 26.0, *) {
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

    private func previewSeek(_ fraction: Double) {
        let total = model.player.duration
        guard total > 0 else { return }
        isEditingTime = true
        editingTime = fraction * total
    }

    private func commitSeek(_ fraction: Double) {
        let total = model.player.duration
        guard total > 0 else {
            isEditingTime = false
            return
        }
        let target = fraction * total
        editingTime = target
        model.player.seek(to: target)
        isEditingTime = false
    }

    private var videoGravity: AVLayerVideoGravity {
        videoFill ? .resizeAspectFill : .resizeAspect
    }

    // MARK: - Video mode layout

    @ViewBuilder
    private func videoModeLayout(track: Track, size: CGSize, isPortrait: Bool) -> some View {
        let contentWidth = min(size.width - 40, 760)
        if isPortrait {
            if model.player.lyricsEnabled {
                VStack(spacing: 0) {
                    videoStage(track: track, width: contentWidth, height: min(contentWidth * 9 / 16, size.height * 0.34))
                        .padding(.horizontal, 20)
                        .padding(.top, 2)
                        .padding(.bottom, 6)
                    lyricsArea(track: track)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.horizontal, 16)
                    VStack(spacing: 10) {
                        if let error = model.player.errorMessage { errorBanner(error) }
                        if model.player.isLoading { loadingRow }
                        if model.player.sleepTimerEndsAt != nil || model.player.stopAfterCurrentTrack { sleepStatusRow }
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
            } else {
                let videoHeight = min(contentWidth * 9 / 16, size.height * 0.46)
                VStack(spacing: 0) {
                    Spacer(minLength: 4)
                    videoStage(track: track, width: contentWidth, height: videoHeight)
                        .padding(.bottom, 14)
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
                        .padding(.bottom, 12)
                    volumeRow
                        .frame(maxWidth: min(contentWidth, 420))
                        .padding(.bottom, 12)
                    portraitUtilityRow(width: contentWidth)
                        .padding(.bottom, 8)
                    Spacer(minLength: 4)
                }
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            let videoWidth = min(max(size.width * 0.48, 360), 840)
            let videoHeight = min(videoWidth * 9 / 16, size.height - 150)
            VStack(spacing: 0) {
                HStack(alignment: .center, spacing: 28) {
                    VStack(spacing: 10) {
                        videoStage(track: track, width: videoWidth, height: max(videoHeight, 200))
                        titleRow(track: track, width: videoWidth)
                        if let error = model.player.errorMessage {
                            errorBanner(error)
                        }
                        progressSection
                            .frame(width: videoWidth)
                        transportRow
                            .frame(width: videoWidth)
                        volumeRow
                            .frame(maxWidth: min(videoWidth, 420))
                    }
                    .frame(width: videoWidth)
                    if model.player.lyricsEnabled {
                        lyricsArea(track: track)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        Spacer(minLength: 0)
                    }
                }
                .padding(.horizontal, 28)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                landscapeUtilityBar
            }
        }
    }

    private func videoStage(track: Track, width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            if model.player.videoLoading {
                FillArtwork(url: model.resolvedArtworkURL ?? track.thumbnailURL)
                    .frame(width: width, height: height)
                    .clipped()
            } else {
                VideoSurfaceView(player: model.player.avPlayer, videoGravity: videoGravity)
                    .frame(width: width, height: height)
                    .background(Color.black)
            }
            if model.player.videoLoading {
                VStack(spacing: 8) {
                    ProgressView()
                        .tint(.white)
                    Text("Loading music video...")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.85))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.black.opacity(0.6)))
            }
            VStack {
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    Button {
                        videoFill.toggle()
                    } label: {
                        Image(systemName: "aspectratio")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(Color.black.opacity(0.5)))
                            .overlay(Circle().stroke(Color.white.opacity(0.18), lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(videoFill ? "Fit video" : "Fill video")
                    Button {
                        showFullscreenVideo = true
                    } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(Color.black.opacity(0.5)))
                            .overlay(Circle().stroke(Color.white.opacity(0.18), lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Full screen video")
                }
                Spacer(minLength: 0)
            }
            .padding(10)
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.white.opacity(0.12), lineWidth: 1)
        )
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.5 : 0.25), radius: 24, y: 12)
    }

    private var fullscreenVideoView: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VideoSurfaceView(player: model.player.avPlayer, videoGravity: videoGravity)
                .ignoresSafeArea()
            VStack {
                HStack {
                    Button {
                        showFullscreenVideo = false
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 42, height: 42)
                            .background(Circle().fill(Color.black.opacity(0.5)))
                            .overlay(Circle().stroke(Color.white.opacity(0.2), lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close full screen video")
                    Spacer()
                    Button {
                        videoFill.toggle()
                    } label: {
                        Image(systemName: "aspectratio")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 42, height: 42)
                            .background(Circle().fill(Color.black.opacity(0.5)))
                            .overlay(Circle().stroke(Color.white.opacity(0.2), lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(videoFill ? "Fit video" : "Fill video")
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                Spacer()
            }
        }
        .statusBarHidden()
    }

    // MARK: - Flow skin

    private func flowSkin(track: Track, size: CGSize, isPortrait: Bool) -> some View {
        let lyricsBeside = model.player.lyricsEnabled
        if isPortrait {
            return AnyView(VStack(spacing: 0) {
                if lyricsBeside {
                    flowStage(track: track, compact: true, isPortrait: true)
                        .frame(height: max(size.height * 0.40, 250))
                    lyricsArea(track: track)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.horizontal, 16)
                        .padding(.top, 2)
                } else {
                    flowStage(track: track, compact: false, isPortrait: true)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                flowBar(track: track, width: min(size.width - 28, 840))
                    .padding(.bottom, 8)
            })
        }
        return AnyView(VStack(spacing: 0) {
            HStack(spacing: 12) {
                flowStage(track: track, compact: lyricsBeside, isPortrait: false)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if lyricsBeside {
                    lyricsArea(track: track)
                        .frame(width: min(size.width * 0.36, 460))
                        .padding(.trailing, 16)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            flowBar(track: track, width: min(size.width - 40, 840))
                .padding(.bottom, 10)
        })
    }

    private func flowStage(track: Track, compact: Bool, isPortrait: Bool) -> some View {
        let tracks = model.player.queue.tracks
        let index = model.player.queue.currentIndex ?? 0
        return GeometryReader { proxy in
            // Dot-Play: tall 5:7 cards (width = height * 0.715). Landscape shows three each side;
            // portrait shows one each side so the front card stays large instead of shrinking.
            let visible = isPortrait ? 1 : 3
            let baseHeight: CGFloat = isPortrait
                ? min(max(proxy.size.height * 0.78, 220), 420)
                : min(max(proxy.size.height * 0.60, 280), 560)
            let baseWidth = baseHeight * 0.715
            let span = baseWidth * (2 * (0.66 + CGFloat(visible - 1) * 0.5) + 0.9)
            let fitMax: CGFloat = isPortrait ? 1.15 : 1.0
            let fit = min(fitMax, proxy.size.width / max(span, 1), proxy.size.height / max(baseHeight * 1.06, 1))
            ZStack {
                ForEach(-visible...visible, id: \.self) { offset in
                    let target = index + offset
                    if tracks.indices.contains(target) {
                        let cardTrack = tracks[target]
                        let a = abs(offset)
                        let sign = offset == 0 ? 0.0 : (offset > 0 ? 1.0 : -1.0)
                        let x = offset == 0
                            ? CGFloat(0)
                            : CGFloat(sign * (0.66 + Double(a - 1) * 0.5)) * baseWidth
                        let rotate = offset == 0 ? 0.0 : -sign * (30.0 + Double(min(a - 1, 2)) * 4.0)
                        let scale = CGFloat(1.0 - Double(min(a, visible + 1)) * 0.075)
                        flowCard(cardTrack: cardTrack, cardWidth: baseWidth, cardHeight: baseHeight, isFront: offset == 0)
                            .rotation3DEffect(
                                .degrees(rotate),
                                axis: (x: 0, y: 1, z: 0),
                                anchor: .center,
                                perspective: 0.66
                            )
                            .scaleEffect(scale)
                            .offset(x: x, y: 0)
                            .zIndex(Double(20 - a))
                            .opacity(a > visible ? 0 : 1)
                            .overlay(
                                RoundedRectangle(cornerRadius: baseHeight * 0.052, style: .continuous)
                                    .fill(Color.black.opacity(Double(min(a, visible)) * 0.10))
                            )
                            .onTapGesture {
                                if offset == 0 {
                                    model.player.togglePlayPause()
                                } else {
                                    Task { await model.player.jump(to: target) }
                                }
                            }
                    }
                }
            }
            .scaleEffect(fit)
            .frame(width: proxy.size.width, height: proxy.size.height)
            .animation(.spring(response: 0.56, dampingFraction: 0.84), value: track.videoId)
        }
    }

    private func flowCard(cardTrack: Track, cardWidth: CGFloat, cardHeight: CGFloat, isFront: Bool) -> some View {
        let radius = cardHeight * 0.052
        let bezel = cardHeight * 0.007
        return ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 42 / 255, green: 43 / 255, blue: 48 / 255),
                            Color(red: 12 / 255, green: 12 / 255, blue: 15 / 255),
                            Color(red: 8 / 255, green: 8 / 255, blue: 10 / 255),
                            Color(red: 29 / 255, green: 30 / 255, blue: 34 / 255)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            ZStack(alignment: .bottomLeading) {
                FillArtwork(url: cardTrack.thumbnailURL)
                    .frame(width: cardWidth - bezel * 2, height: cardHeight - bezel * 2)
                    .clipped()
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.66),
                        .init(color: Color.black.opacity(0.22), location: 0.82),
                        .init(color: Color.black.opacity(0.50), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                if isFront {
                    VStack(alignment: .leading, spacing: max(cardHeight * 0.005, 1)) {
                        Text(cardTrack.title)
                            .font(.system(size: max(cardHeight * 0.058, 10), weight: .bold))
                            .foregroundStyle(Color.white.opacity(0.96))
                            .lineLimit(1)
                        Text(cardTrack.artist)
                            .font(.system(size: max(cardHeight * 0.046, 9), weight: .bold))
                            .foregroundStyle(Color.white.opacity(0.72))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, cardHeight * 0.04)
                    .padding(.bottom, cardHeight * 0.045)
                    .shadow(color: .black.opacity(0.55), radius: 4, y: 2)
                }
            }
            .frame(width: cardWidth - bezel * 2, height: cardHeight - bezel * 2)
            .clipShape(RoundedRectangle(cornerRadius: radius - bezel, style: .continuous))
            .padding(bezel)
            if isFront {
                VStack {
                    HStack {
                        Spacer()
                        FlowEqualizerBars(isPlaying: model.player.isPlaying)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(Color(red: 10 / 255, green: 10 / 255, blue: 12 / 255).opacity(0.62)))
                            .overlay(Capsule().stroke(Color.white.opacity(0.10), lineWidth: 0.8))
                    }
                    Spacer()
                }
                .padding(cardHeight * 0.04)
            }
        }
        .frame(width: cardWidth, height: cardHeight)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .stroke(Color.white.opacity(0.10), lineWidth: 1)
        )
        .shadow(color: .black.opacity(isFront ? 0.55 : 0.35), radius: isFront ? 20 : 12, y: isFront ? 14 : 8)
    }

    private func flowBar(track: Track, width: CGFloat) -> some View {
        HStack(spacing: 12) {
            // Left: transport
            HStack(spacing: 2) {
                Button {
                    Task { await model.player.previous() }
                } label: {
                    Image(systemName: "backward.end.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 32, height: 34)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Previous")

                Button {
                    model.player.togglePlayPause()
                } label: {
                    Image(systemName: model.player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.player.isPlaying ? "Pause" : "Play")

                Button {
                    Task { await model.player.next() }
                } label: {
                    Image(systemName: "forward.end.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 32, height: 34)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Next")
            }

            // Center chip: cover, title/artist, time, more, progress line
            VStack(spacing: 2) {
                HStack(spacing: 8) {
                    ArtworkView(url: model.resolvedArtworkURL ?? track.thumbnailURL, size: 28, cornerRadius: 6)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(track.title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(track.artist)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    Text("\(Self.timeString(isEditingTime ? editingTime : model.player.currentTime)) / \(Self.timeString(model.player.duration))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    menuButton(track: track)
                }
                PrismProgressBar(
                    value: displayedProgress,
                    style: .hairline,
                    isPlaying: model.player.isPlaying && !isEditingTime,
                    accent: themeAccent,
                    seed: track.videoId,
                    reduceMotion: reduceMotion,
                    height: 12,
                    onScrub: previewSeek,
                    onCommit: commitSeek
                )
                .padding(.horizontal, 4)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(Color.white.opacity(0.08)))
            .overlay(Capsule().stroke(Color.white.opacity(0.10), lineWidth: 0.8))

            // Right: karaoke, lyrics, queue, volume
            HStack(spacing: 4) {
                videoToggleButton
                karaokeToggleButton
                lyricsToggleButton
                queueButton
                HStack(spacing: 4) {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    SystemVolumeSlider()
                        .frame(width: 68, height: 26)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(width: width)
        .playerGlassSurface(cornerRadius: 32)
    }

    // MARK: - Nothing skin

    private func nothingSkin(track: Track, size: CGSize, isPortrait: Bool) -> some View {
        let lyricsBeside = model.player.lyricsEnabled
        if isPortrait {
            return AnyView(VStack(spacing: 0) {
                if lyricsBeside {
                    nothingArtColumn(track: track, size: size, isPortrait: true)
                        .padding(.top, 2)
                    lyricsArea(track: track)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.horizontal, 12)
                } else {
                    Spacer(minLength: 0)
                    nothingArtColumn(track: track, size: size, isPortrait: true)
                    Spacer(minLength: 0)
                }
                nothingDock(track: track, width: min(size.width - 28, 720))
                    .padding(.bottom, 8)
            })
        }
        return AnyView(VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 28) {
                if lyricsBeside {
                    nothingArtColumn(track: track, size: size, isPortrait: false)
                    lyricsArea(track: track)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Spacer(minLength: 0)
                    nothingArtColumn(track: track, size: size, isPortrait: false)
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 28)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            nothingDock(track: track, width: min(size.width - 56, 720))
                .padding(.bottom, 12)
        })
    }

    private func nothingArtColumn(track: Track, size: CGSize, isPortrait: Bool) -> some View {
        let artSize: CGFloat
        if isPortrait {
            let ratio: CGFloat = model.player.lyricsEnabled ? 0.38 : 0.52
            artSize = min(max(size.width * ratio, 180), model.player.lyricsEnabled ? 280 : 380)
        } else {
            artSize = min(max(size.width * 0.30, 190), 360)
        }
        let columnWidth: CGFloat = isPortrait ? min(size.width - 40, 560) : max(artSize, 260)
        return VStack(spacing: 16) {
            ArtworkView(url: model.resolvedArtworkURL ?? track.thumbnailURL, size: artSize, cornerRadius: 4)
                .overlay(Rectangle().stroke(Color.white.opacity(0.12), lineWidth: 1))
                .shadow(color: .black.opacity(0.6), radius: 24, y: 12)
            VStack(spacing: 6) {
                Text(track.title.uppercased())
                    .font(.system(size: 22, weight: .bold, design: .monospaced))
                    .tracking(3)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color(red: 1.0, green: 0.18, blue: 0.18))
                        .frame(width: 5, height: 5)
                    Text(track.artist.uppercased())
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .tracking(2)
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                }
            }
            if let error = model.player.errorMessage {
                errorBanner(error)
            }
        }
        .frame(width: columnWidth)
    }

    private func nothingDock(track: Track, width: CGFloat) -> some View {
        let red = Color(red: 1.0, green: 0.18, blue: 0.18)
        return VStack(spacing: 8) {
            NothingProgressBar(
                value: displayedProgress,
                onScrub: previewSeek,
                onCommit: commitSeek
            )
            HStack {
                Text(Self.timeString(isEditingTime ? editingTime : model.player.currentTime))
                Spacer()
                Text(Self.timeString(model.player.duration))
            }
            .font(.system(size: 10, weight: .medium, design: .monospaced))
            .foregroundStyle(.white.opacity(0.5))
            HStack(spacing: 8) {
                Button {
                    model.player.toggleShuffle()
                } label: {
                    Image(systemName: "shuffle")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(model.player.queue.isShuffled ? red : Color.white.opacity(0.65))
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Shuffle")
                Button {
                    model.player.cycleRepeat()
                } label: {
                    Image(systemName: repeatIcon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(model.player.queue.repeatMode == .off ? Color.white.opacity(0.65) : red)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Repeat")
                Spacer(minLength: 4)
                Button {
                    Task { await model.player.previous() }
                } label: {
                    Image(systemName: "backward.end.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Previous")
                Button {
                    model.player.togglePlayPause()
                } label: {
                    Image(systemName: model.player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.black)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 46, height: 46)
                        .background(Circle().fill(Color.white))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.player.isPlaying ? "Pause" : "Play")
                Button {
                    Task { await model.player.next() }
                } label: {
                    Image(systemName: "forward.end.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Next")
                Spacer(minLength: 4)
                if showsRomanizeButton {
                    romanizeToggleButton
                }
                videoToggleButton
                karaokeToggleButton
                lyricsToggleButton
                queueButton
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(width: width)
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(Color(white: 0.07))
                .overlay(
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .stroke(Color.white.opacity(0.10), lineWidth: 1)
                )
        )
    }

    // MARK: - Vinyl skin

    private func vinylSkin(track: Track, size: CGSize, isPortrait: Bool) -> some View {
        let lyricsBeside = model.player.lyricsEnabled
        if isPortrait {
            let recordSize: CGFloat = min(
                max(size.width * (lyricsBeside ? 0.48 : 0.68), 200),
                lyricsBeside ? 360 : 460
            )
            return AnyView(VStack(spacing: 0) {
                vinylRecordColumn(track: track, recordSize: recordSize, spacing: 10)
                    .padding(.top, 4)
                if lyricsBeside {
                    lyricsArea(track: track)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.horizontal, 16)
                } else {
                    Spacer(minLength: 0)
                }
                vinylDock(track: track, width: min(size.width - 28, 760))
                    .padding(.bottom, 8)
            })
        }
        let columnWidth = min(max(size.width * (lyricsBeside ? 0.38 : 0.5), 280), 460)
        let recordSize = min(columnWidth, max(size.height * 0.46, 180))
        return AnyView(VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 24) {
                if !lyricsBeside { Spacer(minLength: 0) }
                vinylRecordColumn(track: track, recordSize: recordSize, spacing: 14)
                    .frame(width: max(columnWidth, recordSize))
                if lyricsBeside {
                    lyricsArea(track: track)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 28)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            vinylDock(track: track, width: min(size.width - 56, 760))
                .padding(.bottom, 10)
        })
    }

    private func vinylRecordColumn(track: Track, recordSize: CGFloat, spacing: CGFloat) -> some View {
        let cream = Color(red: 239 / 255, green: 227 / 255, blue: 203 / 255)
        return VStack(spacing: spacing) {
            VinylPlayerRecordView(
                track: track,
                recordSize: recordSize,
                isPlaying: model.player.isPlaying,
                progress: displayedProgress,
                reduceMotion: reduceMotion
            )
            .frame(width: recordSize, height: recordSize)
            VStack(spacing: 3) {
                Text(track.title)
                    .font(.system(size: 28, weight: .regular, design: .serif))
                    .foregroundStyle(cream)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                Text(track.artist.lowercased())
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(cream.opacity(0.8))
                    .lineLimit(1)
            }
        }
    }

    private func vinylDock(track: Track, width: CGFloat) -> some View {
        let cream = Color(red: 239 / 255, green: 227 / 255, blue: 203 / 255)
        return VStack(spacing: 8) {
            progressSection
                .frame(width: width - 32)
            transportRow
                .frame(width: width - 32)
            HStack(spacing: 10) {
                volumeRow
                    .frame(maxWidth: 240)
                Spacer(minLength: 8)
                if showsRomanizeButton {
                    romanizeToggleButton
                }
                videoToggleButton
                karaokeToggleButton
                lyricsToggleButton
                airPlayCircle
                queueButton
            }
            .frame(width: width - 32)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(width: width)
        .playerGlassSurface(
            cornerRadius: 28,
            tint: Color(red: 38 / 255, green: 26 / 255, blue: 16 / 255).opacity(0.42)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(cream.opacity(0.18), lineWidth: 1)
        )
    }

    @ViewBuilder
    private func portraitLayout(track: Track, size: CGSize) -> some View {
        let contentWidth = min(size.width - 40, 660)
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
            ArtworkView(url: model.resolvedArtworkURL ?? track.thumbnailURL, size: 64, cornerRadius: 12)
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
            AddToPlaylistMenu(track: track) {
                pendingPlaylistTrack = track
                newPlaylistName = ""
                showNewPlaylist = true
            }
            if let shareURL = URL(string: "https://music.youtube.com/watch?v=\(track.videoId)") {
                ShareLink(item: shareURL) {
                    Label("Share Song", systemImage: "square.and.arrow.up")
                }
            }
            Button {
                model.player.setVideoMode(!model.player.videoMode)
            } label: {
                Label(
                    model.player.videoMode ? "Back to the Song" : (model.player.videoUnavailable ? "No Music Video" : "Music Video"),
                    systemImage: model.player.videoMode ? "music.note" : "play.rectangle"
                )
            }
            .disabled(model.player.videoLoading || (model.player.videoUnavailable && !model.player.videoMode))
            Button {
                model.setIncognitoMode(!model.player.incognitoMode)
            } label: {
                Label(
                    model.player.incognitoMode ? "Turn Incognito Off" : "Incognito Mode",
                    systemImage: "eyeglasses"
                )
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
                model.player.setKaraokeEnabled(!model.player.karaokeEnabled)
            } label: {
                Label(
                    model.player.karaokeEnabled ? "Turn Karaoke Off" : "Karaoke (lower vocals)",
                    systemImage: "music.mic"
                )
            }
            Menu {
                karaokeLevelButton("0% - remove vocals", level: 0)
                karaokeLevelButton("10% vocals", level: 0.10)
                karaokeLevelButton("15% vocals", level: 0.15)
                karaokeLevelButton("25% vocals", level: 0.25)
                karaokeLevelButton("50% vocals", level: 0.50)
                karaokeLevelButton("100% - original", level: 1.0)
            } label: {
                Label("Karaoke vocal level", systemImage: "slider.horizontal.3")
            }
            Button {
                showImmersive = true
            } label: {
                Label("Immersive Mode", systemImage: "arrow.up.left.and.arrow.down.right")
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

    @ViewBuilder
    private func karaokeLevelButton(_ title: String, level: Double) -> some View {
        Button {
            model.player.setKaraokeVocalLevel(level)
            if level < 1 {
                model.player.setKaraokeEnabled(true)
            }
        } label: {
            if abs(model.player.karaokeVocalLevel - level) < 0.005 {
                Label(title, systemImage: "checkmark")
            } else {
                Text(title)
            }
        }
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

    private var videoToggleButton: some View {
        Button {
            model.player.setVideoMode(!model.player.videoMode)
        } label: {
            ZStack {
                if model.player.videoLoading {
                    ProgressView()
                        .tint(model.player.videoMode ? Color.white : Color.primary)
                        .scaleEffect(0.75)
                } else {
                    Image(systemName: model.player.videoMode ? "play.rectangle.fill" : "play.rectangle")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(model.player.videoMode ? Color.white : Color.primary.opacity(0.85))
                }
            }
            .frame(width: 42, height: 42)
            .background(
                Circle().fill(
                    model.player.videoMode
                        ? themeAccent.opacity(0.9)
                        : Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.08)
                )
            )
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.8), value: model.player.videoMode)
        .buttonStyle(.plain)
        .accessibilityLabel(model.player.videoMode ? "Back to song" : "Music video")
    }

    private var karaokeToggleButton: some View {
        Button {
            model.player.setKaraokeEnabled(!model.player.karaokeEnabled)
        } label: {
            Image(systemName: "music.mic")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(model.player.karaokeEnabled ? Color.white : Color.primary.opacity(0.85))
                .frame(width: 42, height: 42)
                .background(
                    Circle().fill(
                        model.player.karaokeEnabled
                            ? themeAccent.opacity(0.9)
                            : Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.08)
                    )
                )
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.8), value: model.player.karaokeEnabled)
        .buttonStyle(.plain)
        .accessibilityLabel(model.player.karaokeEnabled ? "Turn karaoke off" : "Karaoke (lower vocals)")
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
            videoToggleButton
            karaokeToggleButton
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
                videoToggleButton
                karaokeToggleButton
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
