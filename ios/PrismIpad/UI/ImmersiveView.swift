import SwiftUI
import Foundation
import PrismKit

/// Full-screen Immersive mode, ported from Dot-Play: a big clock with the song (Clock),
/// big synced lyrics (Lyrics), word-by-word kinetic lyrics (Kinetic) and an artwork
/// centrepiece (Artwork), all dressed in the chosen player style. Tap to reveal the
/// floating control pill; it hides again after a few seconds.
struct ImmersiveView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("playerSkin") private var playerSkin = PlayerSkin.apple.rawValue
    @AppStorage("immersiveView") private var viewRaw = "stage"
    @AppStorage("kineticStyle") private var kineticStyleRaw = "auto"
    @AppStorage("kineticMotionLevel") private var motionLevelRaw = "calm"
    @AppStorage("reduceMotion") private var reduceMotion = false
    @State private var controlsVisible = true
    @State private var hideTask: Task<Void, Never>?
    @State private var moodOverride: KineticMood?

    private enum ViewMode: String, CaseIterable, Identifiable {
        case stage
        case lyrics
        case kinetic
        case art

        var id: String { rawValue }

        var title: String {
            switch self {
            case .stage: return "Clock"
            case .lyrics: return "Lyrics"
            case .kinetic: return "Kinetic"
            case .art: return "Artwork"
            }
        }

        var systemImage: String {
            switch self {
            case .stage: return "clock"
            case .lyrics: return "quote.bubble"
            case .kinetic: return "textformat.size"
            case .art: return "photo"
            }
        }
    }

    private var viewMode: ViewMode {
        ViewMode(rawValue: viewRaw) ?? .stage
    }

    private var skin: PlayerSkin {
        PlayerSkin(rawValue: playerSkin) ?? .apple
    }

    private var inkColor: Color {
        switch skin {
        case .vinyl:
            return Color(red: 239.0 / 255.0, green: 227.0 / 255.0, blue: 203.0 / 255.0)
        case .cassette:
            return Color(red: 1.0, green: 178.0 / 255.0, blue: 72.0 / 255.0)
        default:
            return .white
        }
    }

    /// Kinetic lyrics stay white/cream for body text on every skin (including Cassette, whose
    /// amber phosphor ink would otherwise turn every kinetic word yellow); colour comes from
    /// the cover accent.
    private var kineticInk: Color {
        skin == .vinyl ? inkColor : .white
    }

    private var hasSyncedLyrics: Bool {
        model.player.lyrics?.isSynced == true
    }

    private var lineOnly: Bool {
        guard let lyrics = model.player.lyrics, lyrics.isSynced else { return false }
        return KineticTimeline.lineOnly(lyrics)
    }

    private var kineticWords: [KineticWord] {
        guard let lyrics = model.player.lyrics, lyrics.isSynced else { return [] }
        return KineticTimeline.buildWords(from: lyrics, lineOnly: lineOnly)
    }

    private var resolvedMood: KineticMood {
        guard let track = model.player.currentTrack else { return .pop }
        return KineticTimeline.resolveMood(track: track, words: kineticWords, override: moodOverride)
    }

    private var resolvedStyle: KineticStyle {
        if lineOnly { return .dust }
        let choice = KineticStyleChoice(rawValue: kineticStyleRaw) ?? .auto
        if let style = choice.style { return style }
        return resolvedMood.style
    }

    private var motionAmount: Double {
        let base = resolvedMood.motion
        return motionLevelRaw == "lively" ? min(1, base * 1.6) : base
    }

    private var resolvedView: ViewMode {
        guard let lyrics = model.player.lyrics else {
            return viewMode == .stage ? .stage : .art
        }
        if viewMode == .kinetic && !lyrics.isSynced { return .art }
        if viewMode == .lyrics && !lyrics.isSynced && (lyrics.plain ?? "").isEmpty { return .art }
        return viewMode
    }

    private var lyricsMissing: Bool {
        guard model.player.currentTrack != nil else { return false }
        guard !model.player.isLoadingLyrics else { return false }
        let hasSynced = hasSyncedLyrics
        let hasPlain = !(model.player.lyrics?.plain ?? "").isEmpty
        if viewMode == .kinetic { return !hasSynced }
        if viewMode == .lyrics { return !hasSynced && !hasPlain }
        return false
    }

    private func accentForMood(_ mood: KineticMood) -> Color {
        // While the cover palette is still loading, use Dot-Play's neutral accent instead of a
        // mood colour that can read as yellow for every song.
        guard let palette = model.artworkPalette else { return Color(white: 0.92) }
        var pool: [RGBColor] = [palette.primary, palette.secondary]
        pool.append(contentsOf: palette.colors)
        let vivid = pool.filter { $0.hsb.s >= 0.20 }
        let scored = vivid.max { a, b in
            let sa = a.hsb.s * 0.75 + a.hsb.b * 0.25
            let sb = b.hsb.s * 0.75 + b.hsb.b * 0.25
            return sa < sb
        }
        let best = scored ?? palette.primary
        let hsb = best.hsb
        let saturation = min(max(hsb.s * 1.10, 0.35), 0.90)
        let brightness = max(hsb.b, 0.82)
        return RGBColor(hue: hsb.h, saturation: saturation, brightness: brightness).color
    }

    var body: some View {
        ZStack {
            ImmersiveBackdrop(
                skin: skin,
                mood: resolvedMood,
                isKinetic: resolvedView == .kinetic,
                reduceMotion: reduceMotion
            )
            if let track = model.player.currentTrack {
                content(track: track)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if lyricsMissing {
                    VStack {
                        Text("No synced lyrics for this song")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.white.opacity(0.72))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(Color.black.opacity(0.35)))
                            .padding(.top, resolvedView == .kinetic ? 110 : 76)
                        Spacer()
                    }
                    .allowsHitTesting(false)
                }
                controls(track: track)
                    .padding(.horizontal, 16)
            } else {
                VStack(spacing: 14) {
                    Text("Nothing playing")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.white)
                    Button("Close") { dismiss() }
                        .glassButtonStyle()
                }
            }
        }
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
        .contentShape(Rectangle())
        .onTapGesture {
            revealControls()
        }
        .onAppear {
            model.loadArtworkAndPalette(for: model.player.currentTrack)
            if let track = model.player.currentTrack {
                model.player.loadLyricsIfNeeded(for: track, force: true)
                loadMood(for: track)
            }
            scheduleHide()
        }
        .onChange(of: model.player.currentTrack) { _, track in
            model.loadArtworkAndPalette(for: track)
            if let track {
                model.player.loadLyricsIfNeeded(for: track, force: true)
                loadMood(for: track)
            }
            scheduleHide()
        }
        .onChange(of: viewRaw) { _, _ in
            if let track = model.player.currentTrack {
                model.player.loadLyricsIfNeeded(for: track, force: true)
            }
            scheduleHide()
        }
        .onChange(of: model.player.isPlaying) { _, _ in
            scheduleHide()
        }
        .onDisappear {
            hideTask?.cancel()
        }
    }

    // MARK: Content

    @ViewBuilder
    private func content(track: Track) -> some View {
        switch resolvedView {
        case .stage:
            if skin == .cassette {
                CassetteStageView(track: track)
            } else {
                ImmersiveStageView(
                    track: track,
                    skin: skin,
                    ink: inkColor,
                    accent: accentForMood(resolvedMood),
                    reduceMotion: reduceMotion
                )
            }
        case .lyrics:
            if let lyrics = model.player.lyrics, lyrics.isSynced {
                ImmersiveLyricsScreen(
                    track: track,
                    lyrics: lyrics,
                    skin: skin,
                    ink: inkColor,
                    reduceMotion: reduceMotion
                )
            } else if let plain = model.player.lyrics?.plain, !plain.isEmpty {
                ImmersivePlainLyricsView(track: track, plain: plain, ink: inkColor)
            } else {
                fallbackArt(track: track)
            }
        case .kinetic:
            if let lyrics = model.player.lyrics, lyrics.isSynced {
                KineticLyricsView(
                    lyrics: lyrics,
                    track: track,
                    style: resolvedStyle,
                    mood: resolvedMood,
                    accent: accentForMood(resolvedMood),
                    ink: kineticInk,
                    motionAmount: motionAmount,
                    reduceMotion: reduceMotion
                )
                .id("\(track.videoId)|\(resolvedStyle.rawValue)|\(resolvedMood.rawValue)")
            } else {
                fallbackArt(track: track)
            }
        case .art:
            if skin == .cassette {
                CassetteArtView(track: track)
            } else {
                ImmersiveArtScreen(
                    track: track,
                    skin: skin,
                    ink: inkColor,
                    accent: accentForMood(resolvedMood),
                    reduceMotion: reduceMotion
                )
            }
        }
    }

    @ViewBuilder
    private func fallbackArt(track: Track) -> some View {
        if skin == .cassette {
            CassetteArtView(track: track)
        } else {
            ImmersiveArtScreen(
                track: track,
                skin: skin,
                ink: inkColor,
                accent: accentForMood(resolvedMood),
                reduceMotion: reduceMotion
            )
        }
    }

    // MARK: Controls

    private func controls(track: Track) -> some View {
        VStack(spacing: 8) {
            mainControlsBar(track: track)
            if resolvedView == .kinetic && hasSyncedLyrics {
                kineticControlsBar(track: track)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(.top, 14)
        .opacity(controlsVisible ? 1 : 0)
        .allowsHitTesting(controlsVisible)
        .animation(.easeInOut(duration: 0.25), value: controlsVisible)
    }

    private func mainControlsBar(track: Track) -> some View {
        HStack(spacing: 4) {
            Button {
                Task { await model.player.previous() }
                revealControls()
            } label: {
                controlIcon("backward.end.fill")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Previous")

            Button {
                model.player.togglePlayPause()
                revealControls()
            } label: {
                Image(systemName: model.player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Color.white.opacity(0.16)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.player.isPlaying ? "Pause" : "Play")

            Button {
                Task { await model.player.next() }
                revealControls()
            } label: {
                controlIcon("forward.end.fill")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Next")

            Rectangle()
                .fill(Color.white.opacity(0.16))
                .frame(width: 1, height: 24)

            ForEach(ViewMode.allCases) { mode in
                let selected = viewMode == mode
                Button {
                    viewRaw = mode.rawValue
                    revealControls()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: mode.systemImage)
                            .font(.system(size: 12, weight: .semibold))
                        Text(mode.title)
                            .font(.subheadline.weight(selected ? .semibold : .medium))
                    }
                    .foregroundStyle(selected ? Color.black : Color.white.opacity(0.75))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(selected ? Color.white : Color.clear))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(mode.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }

            Rectangle()
                .fill(Color.white.opacity(0.16))
                .frame(width: 1, height: 24)

            Button {
                dismiss()
            } label: {
                controlIcon("xmark")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Leave immersive mode")
        }
        .foregroundStyle(Color.white.opacity(0.9))
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(controlBarBackground)
        .shadow(color: .black.opacity(0.4), radius: 18, y: 8)
    }

    private func kineticControlsBar(track: Track) -> some View {
        let choice = KineticStyleChoice(rawValue: kineticStyleRaw) ?? .auto
        let mood = resolvedMood
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(KineticStyleChoice.allCases) { option in
                    let isDust = option == .dust
                    let on = lineOnly ? isDust : (choice == option)
                    let disabled = lineOnly && !isDust
                    Button {
                        kineticStyleRaw = option.rawValue
                        revealControls()
                    } label: {
                        Text(styleLabel(option, choice: choice, mood: mood, lineOnly: lineOnly))
                            .font(.subheadline.weight(on ? .semibold : .medium))
                            .foregroundStyle(on ? Color.black : Color.white.opacity(disabled ? 0.28 : 0.75))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(on ? Color.white : Color.clear))
                    }
                    .buttonStyle(.plain)
                    .disabled(disabled)
                    .accessibilityLabel(option.title)
                }

                Rectangle()
                    .fill(Color.white.opacity(0.16))
                    .frame(width: 1, height: 22)

                Button {
                    cycleMood(for: track)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "wand.and.stars")
                            .font(.system(size: 11, weight: .semibold))
                        Text(moodLabel(mood))
                            .font(.subheadline.weight(.medium))
                    }
                    .foregroundStyle(Color.white.opacity(0.85))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Color.white.opacity(0.10)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Mood \(mood.title)\(moodOverride == nil ? ", auto" : "")")

                Rectangle()
                    .fill(Color.white.opacity(0.16))
                    .frame(width: 1, height: 22)

                ForEach(["calm", "lively"], id: \.self) { level in
                    let on = motionLevelRaw == level
                    Button {
                        motionLevelRaw = level
                        revealControls()
                    } label: {
                        Text(level == "calm" ? "Calm" : "Lively")
                            .font(.subheadline.weight(on ? .semibold : .medium))
                            .foregroundStyle(on ? Color.black : Color.white.opacity(0.75))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(on ? Color.white : Color.clear))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(level == "calm" ? "Calm motion" : "Lively motion")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(controlBarBackground)
            .shadow(color: .black.opacity(0.4), radius: 16, y: 8)
            .padding(.horizontal, 4)
        }
        .frame(maxWidth: 920)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var controlBarBackground: some View {
        Capsule()
            .fill(.ultraThinMaterial)
            .overlay(
                Capsule()
                    .fill(Color(red: 30.0 / 255.0, green: 30.0 / 255.0, blue: 32.0 / 255.0).opacity(0.55))
            )
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8))
    }

    private func controlIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 15, weight: .semibold))
            .frame(width: 34, height: 36)
            .contentShape(Rectangle())
    }

    private func styleLabel(
        _ option: KineticStyleChoice,
        choice: KineticStyleChoice,
        mood: KineticMood,
        lineOnly: Bool
    ) -> String {
        if lineOnly { return option == .dust ? "Dust" : option.title }
        if option == .auto {
            return choice == .auto ? "Auto · \(mood.style.title)" : "Auto"
        }
        return option.title
    }

    private func moodLabel(_ mood: KineticMood) -> String {
        moodOverride == nil ? "\(mood.title) · Auto" : mood.title
    }

    private func loadMood(for track: Track) {
        moodOverride = KineticMoodStore.override(for: track.videoId)
    }

    private func cycleMood(for track: Track) {
        var order: [KineticMood?] = [nil]
        order.append(contentsOf: KineticMood.allCases.map { $0 })
        let currentIndex = order.firstIndex { $0 == moodOverride } ?? 0
        let next = order[(currentIndex + 1) % order.count]
        moodOverride = next
        KineticMoodStore.setOverride(next, for: track.videoId)
        revealControls()
    }

    private func revealControls() {
        controlsVisible = true
        scheduleHide()
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(3.4))
            guard !Task.isCancelled else { return }
            controlsVisible = false
        }
    }
}

// MARK: - Backdrop

private struct ImmersiveBackdrop: View {
    @Environment(AppModel.self) private var model
    let skin: PlayerSkin
    let mood: KineticMood
    let isKinetic: Bool
    let reduceMotion: Bool

    var body: some View {
        GeometryReader { proxy in
            let maxSide = max(proxy.size.width, proxy.size.height)
            ZStack {
                Color.black
                if skin != .nothing && skin != .cassette,
                   let url = model.resolvedArtworkURL ?? model.player.currentTrack?.thumbnailURL {
                    TimelineView(.animation(minimumInterval: 1.0 / 15.0, paused: reduceMotion)) { context in
                        let angle = reduceMotion
                            ? 0
                            : context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 180) / 180 * 360
                        AsyncImage(url: url) { phase in
                            if case .success(let image) = phase {
                                image
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: maxSide * 1.5, height: maxSide * 1.5)
                                    .rotationEffect(.degrees(angle))
                                    .blur(radius: 90)
                                    .saturation(1.5)
                                    .brightness(-0.38)
                                    .opacity(0.85)
                            }
                        }
                    }
                }
                if let palette = model.artworkPalette {
                    let first = palette.colors.first?.color ?? palette.primary.color
                    let second = palette.colors.dropFirst().first?.color ?? palette.secondary.color
                    RadialGradient(
                        colors: [first.opacity(0.38), Color.clear],
                        center: UnitPoint(x: 0.18, y: 0.22),
                        startRadius: 0,
                        endRadius: maxSide * 0.70
                    )
                    RadialGradient(
                        colors: [second.opacity(0.32), Color.clear],
                        center: UnitPoint(x: 0.85, y: 0.80),
                        startRadius: 0,
                        endRadius: maxSide * 0.65
                    )
                }
                if skin == .nothing {
                    DotGridBackground()
                }
                if skin == .vinyl {
                    Color(red: 70.0 / 255.0, green: 40.0 / 255.0, blue: 15.0 / 255.0)
                        .opacity(0.20)
                }
                if skin == .cassette {
                    RadialGradient(
                        colors: [Color(red: 70.0 / 255.0, green: 48.0 / 255.0, blue: 18.0 / 255.0).opacity(0.28), Color.black.opacity(0.9)],
                        center: .center,
                        startRadius: 40,
                        endRadius: maxSide * 0.7
                    )
                }
                if isKinetic {
                    if mood.backdropSepia > 0 {
                        Color(red: 0.48, green: 0.34, blue: 0.18)
                            .opacity(mood.backdropSepia * 0.6)
                            .blendMode(.softLight)
                    }
                    if mood.backdropBrightness < 1 {
                        Color.black.opacity((1 - mood.backdropBrightness) * 0.7)
                    }
                }
                RadialGradient(
                    colors: [Color.clear, Color.black.opacity(0.72)],
                    center: .center,
                    startRadius: 120,
                    endRadius: maxSide * 0.78
                )
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .saturation(isKinetic ? mood.backdropSaturation : 1)
            .contrast(isKinetic ? mood.backdropContrast : 1)
            .animation(.easeInOut(duration: 0.6), value: isKinetic)
            .animation(.easeInOut(duration: 0.6), value: mood)
        }
        .ignoresSafeArea()
    }
}

// MARK: - Clock helpers

enum ImmersiveClock {
    static func parts(_ date: Date) -> (hour: String, minute: String, date: String) {
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        let hour24 = components.hour ?? 0
        let minute = components.minute ?? 0
        let template = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current) ?? "H"
        let uses24 = template.contains("H")
        let hourValue = uses24 ? hour24 : (hour24 % 12 == 0 ? 12 : hour24 % 12)
        let hour = String(hourValue)
        let minuteString = String(format: "%02d", minute)
        let dateString = date.formatted(.dateTime.weekday(.wide).month(.wide).day())
        return (hour, minuteString, dateString)
    }
}

enum ImmersiveTime {
    static func format(_ time: TimeInterval) -> String {
        let total = Int(max(0, time.rounded(.down)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

enum ImmersiveTrackInfo {
    static func currentLyricLine(lyrics: Lyrics?, time: TimeInterval) -> String? {
        guard let lyrics, lyrics.isSynced else { return nil }
        let target = time + 0.15
        var active: LyricLine?
        for line in lyrics.synced where !line.isBackground {
            if line.time <= target {
                active = line
            } else {
                break
            }
        }
        return active?.text
    }

    static func nextTrack(tracks: [Track], currentIndex: Int?) -> Track? {
        guard let index = currentIndex, tracks.indices.contains(index + 1) else { return nil }
        return tracks[index + 1]
    }
}

private struct CornerClockView: View {
    let skin: PlayerSkin
    let ink: Color
    let minDim: CGFloat

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let parts = ImmersiveClock.parts(context.date)
            VStack(alignment: .trailing, spacing: max(2, minDim * 0.004)) {
                Text(parts.hour + ":" + parts.minute)
                    .font(clockFont)
                    .monospacedDigit()
                    .foregroundStyle(ink.opacity(0.9))
                Text(skin == .cassette ? parts.date.uppercased() : parts.date)
                    .font(dateFont)
                    .kerning(skin == .cassette ? minDim * 0.003 : 0)
                    .foregroundStyle(ink.opacity(0.55))
            }
            .shadow(color: skin == .cassette ? ink.opacity(0.4) : Color.black.opacity(0.45), radius: 10, y: 3)
        }
    }

    private var clockFont: Font {
        let size = max(24, minDim * 0.055)
        switch skin {
        case .nothing, .cassette:
            return .system(size: size, weight: .bold, design: .monospaced)
        case .vinyl:
            return .system(size: size, weight: .bold, design: .serif)
        default:
            return .system(size: size, weight: .bold, design: .rounded)
        }
    }

    private var dateFont: Font {
        let size = max(10, minDim * 0.016)
        switch skin {
        case .nothing, .cassette:
            return .system(size: size, weight: .semibold, design: .monospaced)
        default:
            return .system(size: size, weight: .semibold)
        }
    }
}

private struct PhosphorClockView: View {
    let fontSize: CGFloat
    let color: Color

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let parts = ImmersiveClock.parts(context.date)
            let timeText = parts.hour + ":" + parts.minute
            let unlit = timeText.map { character -> String in
                if character.isNumber { return "8" }
                return String(character)
            }.joined()
            let colonOn = Int(context.date.timeIntervalSince1970) % 2 == 0
            ZStack {
                Text(unlit)
                    .font(.system(size: fontSize, weight: .bold, design: .monospaced))
                    .foregroundStyle(color.opacity(0.07))
                HStack(spacing: 0) {
                    Text(parts.hour)
                    Text(":")
                        .opacity(colonOn ? 1 : 0.25)
                    Text(parts.minute)
                }
                .font(.system(size: fontSize, weight: .bold, design: .monospaced))
                .foregroundStyle(color)
                .shadow(color: color.opacity(0.55), radius: fontSize * 0.09)
                .shadow(color: color.opacity(0.22), radius: fontSize * 0.32)
            }
        }
    }
}

private struct ImmersiveProgressLine: View {
    let value: Double
    let accent: Color
    var trackColor: Color = Color.white.opacity(0.20)

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let progress = min(max(value, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(trackColor)
                Capsule()
                    .fill(accent)
                    .frame(width: max(width * CGFloat(progress), progress > 0 ? 3 : 0))
            }
        }
        .animation(.linear(duration: 0.25), value: value)
    }
}

private struct ImmersiveMiniNowPlaying: View {
    @Environment(AppModel.self) private var model
    let track: Track
    let ink: Color
    let minDim: CGFloat

    var body: some View {
        let artSize = max(34, minDim * 0.07)
        HStack(spacing: max(8, minDim * 0.018)) {
            ArtworkView(
                url: model.resolvedArtworkURL ?? track.thumbnailURL,
                size: artSize,
                cornerRadius: max(6, artSize * 0.16)
            )
            .shadow(color: .black.opacity(0.5), radius: 8, y: 4)
            VStack(alignment: .leading, spacing: 1) {
                Text(track.title)
                    .font(.system(size: max(13, minDim * 0.022), weight: .bold))
                    .foregroundStyle(ink)
                    .lineLimit(1)
                Text(track.artist)
                    .font(.system(size: max(11, minDim * 0.017), weight: .medium))
                    .foregroundStyle(ink.opacity(0.62))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, max(8, minDim * 0.012))
        .padding(.vertical, max(6, minDim * 0.010))
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(RoundedRectangle(cornerRadius: 14).fill(Color.black.opacity(0.28)))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8))
        )
        .frame(maxWidth: minDim * 0.6, alignment: .leading)
    }
}

// MARK: - Stage (Clock)

private struct ImmersiveStageView: View {
    @Environment(AppModel.self) private var model
    let track: Track
    let skin: PlayerSkin
    let ink: Color
    let accent: Color
    let reduceMotion: Bool

    private var duration: TimeInterval { max(model.player.duration, 0) }
    private var progress: Double {
        guard duration > 0 else { return 0 }
        return min(max(model.player.currentTime / duration, 0), 1)
    }

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let minDim = min(w, h)
            VStack(spacing: 0) {
                Spacer(minLength: h * 0.09)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let parts = ImmersiveClock.parts(context.date)
                    VStack(spacing: max(2, minDim * 0.003)) {
                        Text(skin == .cassette ? parts.date.uppercased() : parts.date)
                            .font(.system(size: max(12, minDim * 0.026), weight: .semibold))
                            .kerning(skin == .cassette ? minDim * 0.005 : 0)
                            .foregroundStyle(ink.opacity(0.82))
                        Text(parts.hour + ":" + parts.minute)
                            .font(clockFont(minDim: minDim, isPortrait: h > w))
                            .monospacedDigit()
                            .foregroundStyle(ink.opacity(0.94))
                            .shadow(color: .black.opacity(0.25), radius: 14, y: 8)
                    }
                }
                if let line = ImmersiveTrackInfo.currentLyricLine(lyrics: model.player.lyrics, time: model.player.currentTime) {
                    Text(line)
                        .font(.system(size: max(16, minDim * 0.038), weight: .semibold))
                        .foregroundStyle(ink.opacity(0.9))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .padding(.top, max(6, minDim * 0.006))
                        .padding(.horizontal, 40)
                        .transition(.opacity)
                        .animation(.easeInOut(duration: 0.35), value: line)
                }
                Spacer(minLength: h * 0.05)
                nowPlayingRow(minDim: minDim, w: w)
                    .padding(.horizontal, max(w * 0.06, 20))
                    .padding(.bottom, max(h * 0.07, 24))
            }
            .frame(width: w, height: h)
        }
    }

    private func clockFont(minDim: CGFloat, isPortrait: Bool) -> Font {
        let base: CGFloat = isPortrait ? (skin == .nothing || skin == .cassette ? 0.28 : 0.30) : (skin == .nothing || skin == .cassette ? 0.24 : 0.26)
        let size = minDim * base
        switch skin {
        case .nothing, .cassette:
            return .system(size: size, weight: .bold, design: .monospaced)
        case .vinyl:
            return .system(size: size, weight: .bold, design: .serif)
        default:
            return .system(size: size, weight: .bold, design: .rounded)
        }
    }

    private func titleFont(minDim: CGFloat) -> Font {
        let size = max(16, minDim * 0.033)
        switch skin {
        case .vinyl:
            return .system(size: size, weight: .regular, design: .serif)
        case .nothing:
            return .system(size: size, weight: .bold, design: .monospaced)
        default:
            return .system(size: size, weight: .bold)
        }
    }

    private func displayTitle() -> String {
        skin == .nothing ? track.title.uppercased() : track.title
    }

    private func timeFont(minDim: CGFloat) -> Font {
        let size = max(11, minDim * 0.018)
        switch skin {
        case .nothing:
            return .system(size: size, weight: .bold, design: .monospaced)
        default:
            return .system(size: size, weight: .semibold, design: .monospaced)
        }
    }

    private func nowPlayingRow(minDim: CGFloat, w: CGFloat) -> some View {
        let artSize = min(max(minDim * 0.15, 64), 120)
        return HStack(alignment: .center, spacing: max(12, minDim * 0.032)) {
            stageArtwork(size: artSize)
            VStack(alignment: .leading, spacing: max(2, minDim * 0.003)) {
                Text(displayTitle())
                    .font(titleFont(minDim: minDim))
                    .foregroundStyle(ink.opacity(0.96))
                    .lineLimit(1)
                Text(track.artist)
                    .font(.system(size: max(13, minDim * 0.023), weight: .medium))
                    .foregroundStyle(ink.opacity(0.62))
                    .lineLimit(1)
                ImmersiveProgressLine(value: progress, accent: accent, trackColor: ink.opacity(0.18))
                    .frame(height: max(3, minDim * 0.0045))
                    .padding(.top, max(4, minDim * 0.008))
                HStack {
                    Text(ImmersiveTime.format(model.player.currentTime))
                    Spacer()
                    Text(model.player.isPlaying ? "-" + ImmersiveTime.format(max(duration - model.player.currentTime, 0)) : "Paused")
                }
                .font(timeFont(minDim: minDim))
                .foregroundStyle(ink.opacity(0.62))
                if let next = ImmersiveTrackInfo.nextTrack(tracks: model.player.queue.tracks, currentIndex: model.player.queue.currentIndex) {
                    Text("UP NEXT  \(next.title)\(next.artist.isEmpty ? "" : " · \(next.artist)")")
                        .font(.system(size: max(10, minDim * 0.016), weight: .semibold))
                        .foregroundStyle(ink.opacity(0.5))
                        .lineLimit(1)
                        .padding(.top, max(4, minDim * 0.008))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: min(w * 0.80, 860), alignment: .leading)
    }

    @ViewBuilder
    private func stageArtwork(size: CGFloat) -> some View {
        let url = model.resolvedArtworkURL ?? track.thumbnailURL
        let playing = model.player.isPlaying
        Group {
            switch skin {
            case .vinyl:
                VinylPlayerRecordView(
                    track: track,
                    recordSize: size,
                    isPlaying: playing,
                    progress: progress,
                    reduceMotion: reduceMotion
                )
                .frame(width: size, height: size)
            case .nothing:
                DotMatrixArtwork(url: url, size: size)
            default:
                ArtworkView(url: url, size: size, cornerRadius: max(8, size * 0.10))
                    .shadow(color: .black.opacity(0.5), radius: 10, y: 5)
            }
        }
        .scaleEffect(playing ? 1 : 0.92)
        .saturation(playing ? 1 : 0.6)
        .brightness(playing ? 0 : -0.2)
        .animation(.easeInOut(duration: 0.8), value: playing)
    }
}

// MARK: - Cassette stage & artwork (amber phosphor display + tape)

private struct TapeStatusView: View {
    let progress: Double
    let current: TimeInterval
    let duration: TimeInterval
    let isPlaying: Bool
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(isPlaying ? "▶ PLAY" : "❚❚ PAUSE")
                    .foregroundStyle(color.opacity(isPlaying ? 1 : 0.6))
                Spacer()
                Text("\(ImmersiveTime.format(current)) / \(ImmersiveTime.format(duration))")
                    .foregroundStyle(color)
            }
            .font(.system(size: 12, weight: .semibold, design: .monospaced))
            .kerning(1.2)

            Canvas { context, size in
                let dash: CGFloat = 4
                let gap: CGFloat = 2.5
                let step = dash + gap
                let count = max(1, Int(size.width / step))
                let filled = size.width * CGFloat(min(max(progress, 0), 1))
                for index in 0..<count {
                    let x = CGFloat(index) * step
                    let rect = CGRect(x: x, y: 0, width: dash, height: size.height)
                    let isFilled = x < filled
                    context.fill(Path(rect), with: .color(color.opacity(isFilled ? 1 : 0.18)))
                }
            }
            .frame(height: 4)
            .shadow(color: color.opacity(0.5), radius: 4)
        }
        .shadow(color: color.opacity(0.35), radius: 6)
    }
}

private struct CassetteStageView: View {
    @Environment(AppModel.self) private var model
    let track: Track
    @AppStorage("reduceMotion") private var reduceMotion = false

    private let phos = Color(red: 1.0, green: 178.0 / 255.0, blue: 72.0 / 255.0)
    private let paper = Color(red: 241.0 / 255.0, green: 233.0 / 255.0, blue: 214.0 / 255.0)

    private var duration: TimeInterval { max(model.player.duration, 0) }
    private var progress: Double {
        guard duration > 0 else { return 0 }
        return min(max(model.player.currentTime / duration, 0), 1)
    }

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let minDim = min(w, h)
            let isPortrait = h > w
            VStack(spacing: 0) {
                Spacer(minLength: h * (isPortrait ? 0.07 : 0.09))
                displayBlock(minDim: minDim, w: w, h: h, isPortrait: isPortrait)
                Spacer(minLength: h * (isPortrait ? 0.035 : 0.05))
                if isPortrait {
                    VStack(spacing: minDim * 0.028) {
                        tapeView(width: min(w * 0.66, h * 0.42), minDim: minDim)
                        infoColumn(minDim: minDim)
                            .frame(width: min(w * 0.72, 460), alignment: .leading)
                    }
                    .padding(.horizontal, 24)
                } else {
                    HStack(alignment: .center, spacing: minDim * 0.05) {
                        tapeView(width: min(w * 0.46, h * 0.54), minDim: minDim)
                        infoColumn(minDim: minDim)
                            .frame(width: min(w * 0.40, 400), alignment: .leading)
                    }
                    .padding(.horizontal, 28)
                }
                Spacer(minLength: h * (isPortrait ? 0.06 : 0.09))
            }
            .frame(width: w, height: h)
        }
    }

    @ViewBuilder
    private func displayBlock(minDim: CGFloat, w: CGFloat, h: CGFloat, isPortrait: Bool) -> some View {
        VStack(spacing: max(6, minDim * 0.014)) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(ImmersiveClock.parts(context.date).date.uppercased())
                    .font(.system(size: max(12, minDim * 0.023), weight: .semibold, design: .monospaced))
                    .kerning(minDim * 0.007)
                    .foregroundStyle(phos.opacity(0.8))
            }
            PhosphorClockView(
                fontSize: isPortrait ? min(w * 0.26, h * 0.30) : min(w * 0.23, h * 0.33),
                color: phos
            )
            if let line = ImmersiveTrackInfo.currentLyricLine(lyrics: model.player.lyrics, time: model.player.currentTime) {
                Text(line)
                    .font(.system(size: max(14, minDim * 0.034), weight: .semibold, design: .monospaced))
                    .foregroundStyle(phos)
                    .shadow(color: phos.opacity(0.55), radius: minDim * 0.009)
                    .shadow(color: phos.opacity(0.22), radius: minDim * 0.032)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .padding(.horizontal, 40)
                    .padding(.top, minDim * 0.008)
            }
        }
    }

    private func tapeView(width: CGFloat, minDim: CGFloat) -> some View {
        let height = width * 0.64
        return CassetteTapeBody(
            track: track,
            artworkURL: model.resolvedArtworkURL ?? track.thumbnailURL,
            isPlaying: model.player.isPlaying,
            progress: progress,
            reduceMotion: reduceMotion,
            width: width,
            height: height
        )
        .scaleEffect(model.player.isPlaying ? 1 : 0.95)
        .brightness(model.player.isPlaying ? 0 : -0.22)
        .shadow(color: .black.opacity(0.6), radius: minDim * 0.03, y: minDim * 0.03)
        .animation(.easeInOut(duration: 1.2), value: model.player.isPlaying)
    }

    private func infoColumn(minDim: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: max(3, minDim * 0.008)) {
            Text(track.title)
                .font(.system(size: max(18, minDim * 0.042), weight: .semibold, design: .monospaced))
                .foregroundStyle(paper)
                .lineLimit(2)
            Text(track.artist)
                .font(.system(size: max(12, minDim * 0.024), weight: .medium, design: .monospaced))
                .foregroundStyle(paper.opacity(0.62))
                .lineLimit(1)
            TapeStatusView(
                progress: progress,
                current: model.player.currentTime,
                duration: duration,
                isPlaying: model.player.isPlaying,
                color: phos
            )
            .padding(.top, minDim * 0.018)
            if let next = ImmersiveTrackInfo.nextTrack(tracks: model.player.queue.tracks, currentIndex: model.player.queue.currentIndex) {
                (Text("NEXT ? ").foregroundColor(phos)
                    + Text("\(next.title)\(next.artist.isEmpty ? "" : " ? \(next.artist)")").foregroundColor(paper.opacity(0.6)))
                    .font(.system(size: max(10, minDim * 0.018), weight: .medium, design: .monospaced))
                    .lineLimit(1)
                    .padding(.top, minDim * 0.018)
            }
        }
    }
}

private struct CassetteArtView: View {
    @Environment(AppModel.self) private var model
    let track: Track
    @AppStorage("reduceMotion") private var reduceMotion = false

    private let phos = Color(red: 1.0, green: 178.0 / 255.0, blue: 72.0 / 255.0)
    private let paper = Color(red: 241.0 / 255.0, green: 233.0 / 255.0, blue: 214.0 / 255.0)

    private var duration: TimeInterval { max(model.player.duration, 0) }
    private var progress: Double {
        guard duration > 0 else { return 0 }
        return min(max(model.player.currentTime / duration, 0), 1)
    }

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let minDim = min(w, h)
            let tapeWidth = min(minDim * 0.80, w * 0.74)
            let tapeHeight = tapeWidth * 0.64
            ZStack(alignment: .topTrailing) {
                VStack(spacing: minDim * 0.045) {
                    Spacer(minLength: 70)
                    CassetteTapeBody(
                        track: track,
                        artworkURL: model.resolvedArtworkURL ?? track.thumbnailURL,
                        isPlaying: model.player.isPlaying,
                        progress: progress,
                        reduceMotion: reduceMotion,
                        width: tapeWidth,
                        height: tapeHeight
                    )
                    .scaleEffect(model.player.isPlaying ? 1 : 0.95)
                    .brightness(model.player.isPlaying ? 0 : -0.22)
                    .shadow(color: .black.opacity(0.6), radius: minDim * 0.03, y: minDim * 0.03)
                    .animation(.easeInOut(duration: 1.2), value: model.player.isPlaying)
                    VStack(spacing: 4) {
                        Text(track.title)
                            .font(.system(size: max(20, minDim * 0.042), weight: .semibold, design: .monospaced))
                            .foregroundStyle(paper)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                        Text(track.artist)
                            .font(.system(size: max(13, minDim * 0.024), weight: .medium, design: .monospaced))
                            .foregroundStyle(paper.opacity(0.62))
                            .lineLimit(1)
                        TapeStatusView(
                            progress: progress,
                            current: model.player.currentTime,
                            duration: duration,
                            isPlaying: model.player.isPlaying,
                            color: phos
                        )
                        .frame(width: min(w * 0.5, 420))
                        .padding(.top, minDim * 0.02)
                    }
                    Spacer(minLength: 60)
                }
                .frame(width: w, height: h)
                PhosphorClockView(fontSize: max(28, minDim * 0.055), color: phos)
                    .padding(.trailing, max(w * 0.05, 20))
                    .padding(.top, max(h * 0.09, 76))
            }
        }
    }
}

// MARK: - Lyrics screen

private struct ImmersiveLyricsScreen: View {
    @Environment(AppModel.self) private var model
    let track: Track
    let lyrics: Lyrics
    let skin: PlayerSkin
    let ink: Color
    let reduceMotion: Bool

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let minDim = min(w, h)
            let isPortrait = h > w
            ZStack(alignment: .topTrailing) {
                KaraokeLyricsView(
                    lyrics: lyrics,
                    romanized: model.player.romanizeLyrics ? model.player.romanizedLines : nil,
                    maxFontSize: min(w * 0.065, 64)
                )
                .padding(.horizontal, max(w * (isPortrait ? 0.055 : 0.08), 24))
                .padding(.top, 70)
                .padding(.bottom, 84)
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.02),
                            .init(color: .black, location: 0.16),
                            .init(color: .black, location: 0.74),
                            .init(color: .clear, location: 0.96)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .id("\(track.videoId)|\(lyrics.source ?? "")|\(lyrics.synced.count)")

                CornerClockView(skin: skin, ink: ink, minDim: minDim)
                    .padding(.trailing, max(w * 0.05, 20))
                    .padding(.top, max(h * 0.09, 76))

                VStack {
                    Spacer()
                    HStack {
                        ImmersiveMiniNowPlaying(track: track, ink: ink, minDim: minDim)
                        Spacer()
                    }
                    .padding(.horizontal, max(w * 0.05, 20))
                    .padding(.bottom, max(h * 0.06, 26))
                }
            }
        }
    }
}

private struct ImmersivePlainLyricsView: View {
    let track: Track
    let plain: String
    let ink: Color

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(track.title)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(ink)
                Text(track.artist)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(ink.opacity(0.62))
                Text(plain)
                    .font(.title3.weight(.medium))
                    .foregroundStyle(ink.opacity(0.9))
                    .lineSpacing(8)
                    .padding(.top, 12)
            }
            .frame(maxWidth: 760, alignment: .leading)
            .padding(.horizontal, 32)
            .padding(.top, 96)
            .padding(.bottom, 96)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Artwork screen

private struct ImmersiveArtScreen: View {
    @Environment(AppModel.self) private var model
    let track: Track
    let skin: PlayerSkin
    let ink: Color
    let accent: Color
    let reduceMotion: Bool

    private var duration: TimeInterval { max(model.player.duration, 0) }
    private var progress: Double {
        guard duration > 0 else { return 0 }
        return min(max(model.player.currentTime / duration, 0), 1)
    }

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let minDim = min(w, h)
            let isPortrait = h > w
            let artSize = isPortrait ? min(w * 0.72, h * 0.50) : min(w * 0.58, h * 0.60)
            ZStack(alignment: .topTrailing) {
                VStack(spacing: max(12, minDim * 0.045)) {
                    Spacer(minLength: 60)
                    centerpiece(artSize: artSize, w: w, h: h)
                    VStack(spacing: 4) {
                        Text(displayTitle())
                            .font(titleFont(minDim: minDim))
                            .foregroundStyle(ink)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .minimumScaleFactor(0.6)
                        Text(track.artist)
                            .font(.system(size: max(14, minDim * 0.023), weight: .medium))
                            .foregroundStyle(ink.opacity(0.62))
                            .lineLimit(1)
                        ImmersiveProgressLine(value: progress, accent: accent, trackColor: ink.opacity(0.18))
                            .frame(height: max(3, minDim * 0.0045))
                            .padding(.top, minDim * 0.02)
                        HStack {
                            Text(ImmersiveTime.format(model.player.currentTime))
                            Spacer()
                            Text(model.player.isPlaying ? "-" + ImmersiveTime.format(max(duration - model.player.currentTime, 0)) : "Paused")
                        }
                        .font(.system(size: max(11, minDim * 0.018), weight: .semibold, design: .monospaced))
                        .foregroundStyle(ink.opacity(0.62))
                        .padding(.top, 4)
                    }
                    .frame(width: min(w * 0.58, 620))
                    Spacer(minLength: 60)
                }
                .frame(width: w, height: h)

                CornerClockView(skin: skin, ink: ink, minDim: minDim)
                    .padding(.trailing, max(w * 0.05, 20))
                    .padding(.top, max(h * 0.09, 76))
            }
        }
    }

    private func displayTitle() -> String {
        skin == .nothing ? track.title.uppercased() : track.title
    }

    private func titleFont(minDim: CGFloat) -> Font {
        let size = max(20, minDim * 0.038)
        switch skin {
        case .vinyl:
            return .system(size: size, weight: .regular, design: .serif)
        case .nothing:
            return .system(size: size, weight: .bold, design: .monospaced)
        default:
            return .system(size: size, weight: .bold)
        }
    }

    @ViewBuilder
    private func centerpiece(artSize: CGFloat, w: CGFloat, h: CGFloat) -> some View {
        switch skin {
        case .vinyl:
            VinylPlayerRecordView(
                track: track,
                recordSize: artSize,
                isPlaying: model.player.isPlaying,
                progress: progress,
                reduceMotion: reduceMotion
            )
            .frame(width: artSize, height: artSize)
            .scaleEffect(model.player.isPlaying ? 1 : 0.95)
            .animation(.easeInOut(duration: 0.8), value: model.player.isPlaying)
        case .nothing:
            DotMatrixArtwork(url: model.resolvedArtworkURL ?? track.thumbnailURL, size: artSize)
                .scaleEffect(model.player.isPlaying ? 1 : 0.94)
                .saturation(model.player.isPlaying ? 1 : 0.6)
                .brightness(model.player.isPlaying ? 0 : -0.2)
                .animation(.easeInOut(duration: 0.8), value: model.player.isPlaying)
        case .flow:
            FlowFanArtwork(
                tracks: model.player.queue.tracks,
                currentIndex: model.player.queue.currentIndex ?? 0,
                isPlaying: model.player.isPlaying,
                size: CGSize(width: min(w * 0.86, 980), height: h * 0.56)
            )
            .frame(width: min(w * 0.86, 980), height: h * 0.56)
        default:
            ArtworkView(
                url: model.resolvedArtworkURL ?? track.thumbnailURL,
                size: artSize,
                cornerRadius: max(12, artSize * 0.05)
            )
            .scaleEffect(model.player.isPlaying ? 1 : 0.94)
            .saturation(model.player.isPlaying ? 1 : 0.6)
            .brightness(model.player.isPlaying ? 0 : -0.2)
            .shadow(color: .black.opacity(0.65), radius: artSize * 0.12, y: artSize * 0.06)
            .animation(.easeInOut(duration: 0.8), value: model.player.isPlaying)
        }
    }
}
