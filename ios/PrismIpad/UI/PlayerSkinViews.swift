import SwiftUI
import PrismKit

/// Player styles ported from Dot-Play's "Five moods. One player." skins.
enum PlayerSkin: String, CaseIterable, Identifiable {
    case flow
    case apple
    case nothing
    case vinyl
    case cassette

    var id: String { rawValue }

    var title: String {
        switch self {
        case .flow: return "Flow"
        case .apple: return "Apple"
        case .nothing: return "Nothing"
        case .vinyl: return "Vinyl"
        case .cassette: return "Cassette"
        }
    }
}

/// Nothing skin's dotted progress bar: played dots white, the current dot red, rest dim.
struct NothingProgressBar: View {
    let value: Double
    let onScrub: (Double) -> Void
    let onCommit: (Double) -> Void
    @State private var dragging = false

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let progress = min(max(value, 0), 1)
            let count = max(Int(width / 7), 24)
            let active = Int((progress * Double(count - 1)).rounded())
            HStack(spacing: 3) {
                ForEach(0..<count, id: \.self) { index in
                    Circle()
                        .fill(dotColor(index: index, active: active))
                        .frame(width: 4, height: 4)
                }
            }
            .frame(width: width, height: 14, alignment: .leading)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        dragging = true
                        onScrub(min(max(gesture.location.x / width, 0), 1))
                    }
                    .onEnded { gesture in
                        onCommit(min(max(gesture.location.x / width, 0), 1))
                        dragging = false
                    }
            )
        }
        .frame(height: 16)
        .accessibilityElement()
        .accessibilityLabel("Playback position")
        .accessibilityValue("\(Int((min(max(value, 0), 1) * 100).rounded())) percent")
    }

    private func dotColor(index: Int, active: Int) -> Color {
        if index < active { return Color.white }
        if index == active { return Color(red: 1.0, green: 0.18, blue: 0.18) }
        return Color.white.opacity(0.18)
    }
}

/// Vinyl skin's spinning record with cover label, fixed sheen and a tonearm that eases onto
/// the record while playing and moves inward with the song's progress.
struct VinylPlayerRecordView: View {
    let track: Track
    let recordSize: CGFloat
    let isPlaying: Bool
    let progress: Double
    let reduceMotion: Bool

    private var tonearmAngle: Double {
        guard isPlaying else { return -18 }
        return 22 + min(max(progress, 0), 1) * 16
    }

    var body: some View {
        let r = max(recordSize, 1)
        ZStack {
            record(r: r)
            VinylPlayerTonearm(recordSize: r, angle: tonearmAngle)
                .offset(x: r * 0.66, y: -r * 0.01)
        }
        .frame(width: r * 1.28, height: r, alignment: .center)
    }

    private func record(r: CGFloat) -> some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isPlaying || reduceMotion)) { context in
            let angle: Double = {
                guard isPlaying, !reduceMotion else { return 0 }
                return context.date.timeIntervalSinceReferenceDate
                    .truncatingRemainder(dividingBy: 5.0) / 5.0 * 360.0
            }()
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color(white: 0.17), Color(white: 0.06), Color(white: 0.11), Color(white: 0.035)],
                            center: .center,
                            startRadius: r * 0.15,
                            endRadius: r * 0.52
                        )
                    )
                ForEach(0..<10, id: \.self) { index in
                    let fraction = 0.40 + CGFloat(index) * 0.055
                    Circle()
                        .stroke(Color.white.opacity(index % 2 == 0 ? 0.07 : 0.04), lineWidth: max(r * 0.003, 0.6))
                        .frame(width: r * fraction, height: r * fraction)
                }
                ArtworkView(url: track.thumbnailURL, size: r * 0.38, cornerRadius: r * 0.19)
                    .overlay(Circle().stroke(Color.white.opacity(0.22), lineWidth: 1))
                Circle()
                    .fill(Color(white: 0.05))
                    .frame(width: max(r * 0.045, 3), height: max(r * 0.045, 3))
                    .overlay(Circle().stroke(Color.white.opacity(0.3), lineWidth: 0.6))
            }
            .frame(width: r, height: r)
            .rotationEffect(.degrees(angle))
        }
        .overlay(
            Circle()
                .fill(
                    AngularGradient(
                        gradient: Gradient(stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: Color.white.opacity(0.16), location: 0.09),
                            .init(color: .clear, location: 0.18),
                            .init(color: .clear, location: 0.52),
                            .init(color: Color.white.opacity(0.10), location: 0.60),
                            .init(color: .clear, location: 0.68),
                            .init(color: .clear, location: 1.0)
                        ]),
                        center: .center
                    )
                )
                .blendMode(.screen)
                .allowsHitTesting(false)
        )
        .overlay(Circle().stroke(Color.white.opacity(0.08), lineWidth: 1))
        .shadow(color: .black.opacity(0.55), radius: r * 0.07, y: r * 0.04)
    }
}

private struct VinylPlayerTonearm: View {
    let recordSize: CGFloat
    let angle: Double

    var body: some View {
        let r = max(recordSize, 1)
        let armLength = r * 0.58
        ZStack(alignment: .top) {
            Capsule()
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.90), Color(white: 0.55), Color(white: 0.34)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(width: max(r * 0.045, 2.6), height: armLength)
                .shadow(color: .black.opacity(0.35), radius: r * 0.012, x: r * 0.012, y: 0)
            VStack(spacing: 0) {
                RoundedRectangle(cornerRadius: r * 0.02, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(white: 0.28), Color(white: 0.10)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: r * 0.15, height: r * 0.10)
                    .overlay(
                        RoundedRectangle(cornerRadius: r * 0.02, style: .continuous)
                            .stroke(Color.white.opacity(0.25), lineWidth: 0.8)
                    )
                Capsule()
                    .fill(Color(white: 0.82))
                    .frame(width: max(r * 0.02, 1.6), height: r * 0.045)
            }
            .offset(y: armLength - r * 0.04)
            Circle()
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.62), Color(white: 0.26)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: r * 0.16, height: r * 0.16)
                .overlay(Circle().stroke(Color.white.opacity(0.3), lineWidth: 0.8))
                .overlay(Circle().fill(Color(white: 0.08)).frame(width: r * 0.06, height: r * 0.06))
                .offset(y: -r * 0.08)
        }
        .frame(width: r * 0.28, height: armLength + r * 0.12, alignment: .top)
        .rotationEffect(.degrees(angle), anchor: .top)
        .animation(.easeInOut(duration: 0.45), value: angle)
        .shadow(color: .black.opacity(0.45), radius: r * 0.02, x: 0, y: r * 0.01)
    }
}

/// Cassette skin: a hi-fi tape deck with the cover on a cassette behind a dark door, amber
/// phosphor display for song details/lyrics, volume fader, tape counter and piano keys.
struct CassettePlayerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    let track: Track
    let onDismiss: () -> Void
    let onShowQueue: () -> Void
    @AppStorage("reduceMotion") private var reduceMotion = false
    @State private var isEditingTime = false
    @State private var editingTime: TimeInterval = 0

    private var amber: Color { Color(red: 1.0, green: 0.68, blue: 0.26) }
    private var shownTime: TimeInterval { isEditingTime ? editingTime : model.player.currentTime }
    private var duration: TimeInterval { max(model.player.duration, 0) }
    private var progress: Double {
        guard duration > 0 else { return 0 }
        return min(max(shownTime / duration, 0), 1)
    }

    var body: some View {
        GeometryReader { proxy in
            let deckWidth = min(proxy.size.width - 28, 980)
            let innerWidth = max(deckWidth - 36, 300)
            let sideWidth = min(max(innerWidth * 0.38, 220), 330)
            VStack(spacing: 0) {
                Spacer(minLength: 2)
                VStack(spacing: 14) {
                    deckHeader
                    HStack(alignment: .center, spacing: 16) {
                        cassetteWindow
                            .frame(maxWidth: .infinity)
                            .frame(height: 232)
                        VStack(spacing: 10) {
                            lcdScreen
                                .frame(height: 150)
                            HStack(alignment: .center, spacing: 12) {
                                volumeFader
                                tapeCounter
                            }
                            .frame(height: 52)
                        }
                        .frame(width: sideWidth)
                    }
                    pianoKeys
                }
                .padding(18)
                .frame(width: deckWidth)
                .background(deckMetalBackground)
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .stroke(Color.white.opacity(0.35), lineWidth: 1)
                )
                .overlay(alignment: .bottom) {
                    Text("PRISM")
                        .font(.system(size: 7, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 3).fill(Color(white: 0.25)))
                        .offset(y: 10)
                }
                .shadow(color: .black.opacity(0.55), radius: 26, y: 14)
                Spacer(minLength: 8)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }

    // MARK: Deck chrome

    private var deckMetalBackground: some View {
        ZStack {
            LinearGradient(
                colors: [Color(white: 0.86), Color(white: 0.72), Color(white: 0.80)],
                startPoint: .top,
                endPoint: .bottom
            )
            Canvas { context, size in
                var y: CGFloat = 0
                while y < size.height {
                    context.fill(
                        Path(CGRect(x: 0, y: y, width: size.width, height: 1)),
                        with: .color(Color.white.opacity(0.10))
                    )
                    context.fill(
                        Path(CGRect(x: 0, y: y + 1, width: size.width, height: 1)),
                        with: .color(Color.black.opacity(0.05))
                    )
                    y += 3
                }
            }
        }
    }

    private var deckHeader: some View {
        HStack(spacing: 10) {
            Text("Prism")
                .font(.system(size: 21, weight: .heavy, design: .rounded))
                .foregroundStyle(Color(white: 0.12))
            Text("STEREO CASSETTE DECK")
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .tracking(1.4)
                .foregroundStyle(Color.black.opacity(0.55))
            Spacer(minLength: 8)
            HStack(spacing: 10) {
                cassetteLamp("NORMAL", on: true)
                cassetteLamp("CRO₂", on: false)
                cassetteLamp("METAL", on: false)
                cassetteLamp("POWER", on: true)
            }
            Button {
                model.player.setLyricsEnabled(!model.player.lyricsEnabled)
            } label: {
                Image(systemName: model.player.lyricsEnabled ? "quote.bubble.fill" : "quote.bubble")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.black.opacity(0.75))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color.white.opacity(0.55)))
                    .overlay(Circle().stroke(Color.black.opacity(0.12), lineWidth: 0.7))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.player.lyricsEnabled ? "Hide lyrics" : "Show lyrics")
            Button {
                onShowQueue()
            } label: {
                Image(systemName: "list.bullet")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.black.opacity(0.75))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color.white.opacity(0.55)))
                    .overlay(Circle().stroke(Color.black.opacity(0.12), lineWidth: 0.7))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Up Next")
        }
    }

    private func cassetteLamp(_ label: String, on: Bool) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(on ? Color(red: 1.0, green: 0.45, blue: 0.10) : Color.black.opacity(0.18))
                .frame(width: 6, height: 6)
            Text(label)
                .font(.system(size: 8, weight: .semibold, design: .monospaced))
                .foregroundStyle(Color.black.opacity(0.55))
        }
    }

    // MARK: Cassette window

    private var cassetteWindow: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let tapeWidth = min(w * 0.80, h * 1.56)
            let tapeHeight = tapeWidth / 1.56
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(white: 0.10), Color(white: 0.05)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                cassetteBody(width: tapeWidth, height: tapeHeight)
                let screws = [
                    CGPoint(x: 0.06, y: 0.08),
                    CGPoint(x: 0.94, y: 0.08),
                    CGPoint(x: 0.06, y: 0.92),
                    CGPoint(x: 0.94, y: 0.92)
                ]
                ForEach(Array(screws.enumerated()), id: \.offset) { _, point in
                    Circle()
                        .fill(Color.white.opacity(0.25))
                        .frame(width: 5, height: 5)
                        .position(x: w * point.x, y: h * point.y)
                }
            }
        }
    }

    private func cassetteBody(width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.24), Color(white: 0.12)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            VStack(spacing: 0) {
                ZStack(alignment: .leading) {
                    ArtworkView(url: model.resolvedArtworkURL ?? track.thumbnailURL, size: width, cornerRadius: 0)
                        .frame(width: width, height: height * 0.36)
                        .clipped()
                    LinearGradient(
                        colors: [Color.white.opacity(0.90), Color.white.opacity(0.60)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(width: width, height: height * 0.24)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(track.title)
                            .font(.system(size: max(width * 0.045, 8), weight: .semibold, design: .serif))
                            .foregroundStyle(.black.opacity(0.8))
                            .lineLimit(1)
                        Text(track.artist)
                            .font(.system(size: max(width * 0.032, 6)))
                            .foregroundStyle(.black.opacity(0.6))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 8)
                    .frame(width: width, height: height * 0.24, alignment: .leading)
                }
                .frame(width: width, height: height * 0.36)
                .clipped()
                HStack(spacing: width * 0.18) {
                    cassetteReel(size: height * 0.30)
                    cassetteReel(size: height * 0.30)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(white: 0.10).opacity(0.92))
                ZStack {
                    Color(white: 0.18)
                    HStack {
                        Text("PRISM")
                            .font(.system(size: max(height * 0.06, 5), weight: .bold, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.55))
                        Spacer()
                        Text("C60")
                            .font(.system(size: max(height * 0.06, 5), weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    .padding(.horizontal, 8)
                }
                .frame(height: height * 0.16)
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .frame(width: width, height: height)
        .shadow(color: .black.opacity(0.5), radius: 8, y: 4)
    }

    private func cassetteReel(size: CGFloat) -> some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !model.player.isPlaying || reduceMotion)) { context in
            let angle: Double = {
                guard model.player.isPlaying, !reduceMotion else { return 0 }
                return context.date.timeIntervalSinceReferenceDate
                    .truncatingRemainder(dividingBy: 2.0) / 2.0 * 360.0
            }()
            ZStack {
                Circle().fill(Color(white: 0.80))
                Circle().stroke(Color.black.opacity(0.25), lineWidth: 1)
                ForEach(0..<6, id: \.self) { index in
                    Capsule()
                        .fill(Color(white: 0.25))
                        .frame(width: size * 0.10, height: size * 0.26)
                        .offset(y: -size * 0.20)
                        .rotationEffect(.degrees(Double(index) * 60))
                }
                Circle().fill(Color(white: 0.12)).frame(width: size * 0.28, height: size * 0.28)
                Circle().fill(Color.white.opacity(0.8)).frame(width: size * 0.10, height: size * 0.10)
            }
            .frame(width: size, height: size)
            .rotationEffect(.degrees(angle))
        }
        .frame(width: size, height: size)
    }

    // MARK: LCD screen

    private var lcdScreen: some View {
        let lyric = activeLyricLine()
        return ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(red: 0.07, green: 0.055, blue: 0.03))
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.black.opacity(0.6), lineWidth: 2)
            VStack(alignment: .leading, spacing: 4) {
                Text(model.player.isPlaying ? "▸ PLAYING" : "❚❚ PAUSED")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .tracking(1.2)
                    .foregroundStyle(amber.opacity(0.65))
                Text(track.title)
                    .font(.system(size: 20, weight: .bold, design: .monospaced))
                    .foregroundStyle(amber)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(track.artist)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(amber.opacity(0.8))
                    .lineLimit(1)
                if let lyric, model.player.lyricsEnabled {
                    Text(lyric)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(amber)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
                GeometryReader { proxy in
                    let width = max(proxy.size.width, 1)
                    let count = max(Int(width / 8), 20)
                    let active = Int((progress * Double(count - 1)).rounded())
                    HStack(spacing: 2) {
                        ForEach(0..<count, id: \.self) { index in
                            Rectangle()
                                .fill(index <= active ? amber.opacity(index == active ? 1.0 : 0.85) : amber.opacity(0.18))
                                .frame(height: 4)
                        }
                    }
                    .frame(width: width, height: 6, alignment: .leading)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { gesture in
                                guard duration > 0 else { return }
                                isEditingTime = true
                                editingTime = min(max(gesture.location.x / width, 0), 1) * duration
                            }
                            .onEnded { gesture in
                                guard duration > 0 else {
                                    isEditingTime = false
                                    return
                                }
                                let target = min(max(gesture.location.x / width, 0), 1) * duration
                                editingTime = target
                                model.player.seek(to: target)
                                isEditingTime = false
                            }
                    )
                }
                .frame(height: 6)
                HStack {
                    Text(Self.formatTime(shownTime))
                    Spacer()
                    Text(Self.formatTime(duration))
                }
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(amber.opacity(0.85))
            }
            .padding(12)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color.white.opacity(0.03), Color.clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .allowsHitTesting(false)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            model.player.togglePlayPause()
        }
    }

    private func activeLyricLine() -> String? {
        guard let lyrics = model.player.lyrics, lyrics.isSynced, !lyrics.synced.isEmpty else { return nil }
        let time = model.player.currentTime + 0.15
        var active: LyricLine?
        for line in lyrics.synced where !line.isBackground {
            if line.time <= time { active = line } else { break }
        }
        return active?.text
    }

    // MARK: Controls

    private var volumeFader: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("VOLUME")
                .font(.system(size: 7, weight: .semibold, design: .monospaced))
                .tracking(1)
                .foregroundStyle(Color.black.opacity(0.5))
            SystemVolumeSlider()
                .frame(height: 26)
        }
        .frame(maxWidth: .infinity)
    }

    private var tapeCounter: some View {
        VStack(alignment: .trailing, spacing: 3) {
            Text("TAPE COUNTER · MIN SEC")
                .font(.system(size: 7, weight: .semibold, design: .monospaced))
                .tracking(0.8)
                .foregroundStyle(Color.black.opacity(0.5))
            Text(Self.formatTime(model.player.currentTime))
                .font(.system(size: 18, weight: .bold, design: .monospaced))
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 5).fill(Color(white: 0.08)))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.black.opacity(0.5), lineWidth: 1))
        }
        .fixedSize()
    }

    private var pianoKeys: some View {
        HStack(spacing: 8) {
            pianoKey(label: "REW", systemName: "backward.end.fill", active: false) {
                Task { await model.player.previous() }
            }
            pianoKey(label: "PLAY", systemName: "play.fill", active: model.player.isPlaying) {
                if !model.player.isPlaying { model.player.togglePlayPause() }
            }
            pianoKey(label: "PAUSE", systemName: "pause.fill", active: !model.player.isPlaying) {
                if model.player.isPlaying { model.player.togglePlayPause() }
            }
            pianoKey(label: "FF", systemName: "forward.end.fill", active: false) {
                Task { await model.player.next() }
            }
            pianoKey(label: "EJECT", systemName: "eject.fill", active: false) {
                onDismiss()
            }
        }
    }

    private func pianoKey(
        label: String,
        systemName: String,
        active: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: systemName)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(active ? Color(red: 1.0, green: 0.45, blue: 0.10) : Color.black.opacity(0.72))
                Text(label)
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                    .tracking(1)
                    .foregroundStyle(Color.black.opacity(0.55))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: active
                                ? [Color(white: 0.82), Color(white: 0.70)]
                                : [Color(white: 0.96), Color(white: 0.84)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            )
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.black.opacity(0.25), lineWidth: 1))
            .shadow(color: .black.opacity(0.35), radius: 2, y: active ? 1 : 3)
            .offset(y: active ? 1 : 0)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private static func formatTime(_ time: TimeInterval) -> String {
        let total = Int(max(0, time.rounded(.down)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
