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

/// Fills any frame with a cover image (scaled to fill and cropped), used by the Flow fan's
/// tall 5:7 cards and the cassette's printed label band.
struct FillArtwork: View {
    let url: URL?

    var body: some View {
        if let url {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFill()
                default:
                    placeholder
                }
            }
        } else {
            placeholder
        }
    }

    private var placeholder: some View {
        LinearGradient(
            colors: [
                Color(red: 0.45, green: 0.25, blue: 0.85),
                Color(red: 0.85, green: 0.2, blue: 0.5)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .overlay(
            Image(systemName: "music.note")
                .font(.title)
                .foregroundStyle(.white.opacity(0.85))
        )
    }
}

/// Three small bars on Flow's current card, moving while the song plays.
struct FlowEqualizerBars: View {
    let isPlaying: Bool
    @AppStorage("reduceMotion") private var reduceMotion = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: !isPlaying || reduceMotion)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(0..<3, id: \.self) { index in
                    let phase = time * 4.6 + Double(index) * 1.9
                    let height: CGFloat = isPlaying && !reduceMotion
                        ? CGFloat(0.30 + 0.70 * abs(sin(phase)))
                        : 0.40
                    Capsule()
                        .fill(Color.white)
                        .frame(width: 3, height: 14 * height)
                }
            }
            .frame(height: 14, alignment: .bottom)
        }
    }
}

/// Nothing skin's faint dot grid over pure black.
struct DotGridBackground: View {
    var body: some View {
        Canvas { context, size in
            let spacing: CGFloat = 18
            var y: CGFloat = spacing / 2
            while y < size.height {
                var x: CGFloat = spacing / 2
                while x < size.width {
                    let rect = CGRect(x: x - 1, y: y - 1, width: 2, height: 2)
                    context.fill(Path(ellipseIn: rect), with: .color(Color.white.opacity(0.09)))
                    x += spacing
                }
                y += spacing
            }
        }
        .ignoresSafeArea()
    }
}

extension View {
    /// Liquid-glass bar look used by the Flow bar and Vinyl dock (always frosted, like
    /// Dot-Play's player skins, regardless of the app's card glass setting).
    func playerGlassSurface(cornerRadius: CGFloat, tint: Color = .clear) -> some View {
        self.background {
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            ZStack {
                shape.fill(.ultraThinMaterial)
                if tint != .clear {
                    shape.fill(tint)
                }
                shape.fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.16),
                            Color.white.opacity(0.07),
                            Color.white.opacity(0.10)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                shape.strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.45), Color.white.opacity(0.12)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
            }
            .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
        }
    }
}

/// Nothing skin's dotted progress bar: played dots white, rest dim, with a glowing red knob
/// at the playhead (as in Dot-Play's Nothing stylesheet).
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
            ZStack(alignment: .leading) {
                HStack(spacing: 3) {
                    ForEach(0..<count, id: \.self) { index in
                        Circle()
                            .fill(index < active ? Color.white : Color.white.opacity(0.22))
                            .frame(width: 4, height: 4)
                    }
                }
                .frame(width: width, height: 14, alignment: .leading)
                Circle()
                    .fill(Color(red: 1.0, green: 0.18, blue: 0.18))
                    .frame(width: 10, height: 10)
                    .shadow(color: Color(red: 1.0, green: 0.18, blue: 0.18).opacity(0.7), radius: 5)
                    .offset(x: min(max(width * progress - 5, 0), width - 10))
            }
            .frame(width: width, height: 16)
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
}

/// Vinyl skin's spinning record with cover label, fixed sheen and a tonearm that eases onto
/// the record while playing and moves inward with the song's progress.
struct VinylPlayerRecordView: View {
    let track: Track
    let recordSize: CGFloat
    let isPlaying: Bool
    let progress: Double
    let reduceMotion: Bool

    /// Dot-Play's tonearm angles (degrees about the pivot at 82%,16%): rest -32° off the
    /// record, start -18° near the outer rim, easing to +4° near the label as the song plays.
    private var tonearmAngle: Double {
        guard isPlaying else { return -32 }
        return -18 + min(max(progress, 0), 1) * 22
    }

    var body: some View {
        let r = max(recordSize, 1)
        ZStack {
            record(r: r)
            VinylTonearmCanvas(recordSize: r)
                .rotationEffect(.degrees(tonearmAngle), anchor: UnitPoint(x: 0.82, y: 0.16))
                .animation(.easeInOut(duration: 0.55), value: isPlaying)
        }
        .frame(width: r, height: r, alignment: .center)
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
                            colors: [
                                Color(red: 0.106, green: 0.090, blue: 0.075),
                                Color(red: 0.082, green: 0.071, blue: 0.059),
                                Color(red: 0.063, green: 0.051, blue: 0.043)
                            ],
                            center: .center,
                            startRadius: r * 0.19,
                            endRadius: r * 0.50
                        )
                    )
                ForEach(0..<16, id: \.self) { index in
                    let fraction = 0.40 + CGFloat(index) * 0.036
                    Circle()
                        .stroke(Color(red: 1.0, green: 0.973, blue: 0.922).opacity(0.035), lineWidth: max(r * 0.004, 0.6))
                        .frame(width: r * fraction, height: r * fraction)
                }
                Circle()
                    .stroke(Color.black.opacity(0.35), lineWidth: max(r * 0.008, 0.8))
                    .frame(width: r * 0.88, height: r * 0.88)
                ArtworkView(url: track.thumbnailURL, size: r * 0.38, cornerRadius: r * 0.19)
                    .overlay(Circle().stroke(Color.black.opacity(0.5), lineWidth: 1))
                    .overlay(Circle().stroke(Color(red: 0.937, green: 0.890, blue: 0.796).opacity(0.12), lineWidth: 2.5).padding(-1))
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color(red: 0.957, green: 0.925, blue: 0.875),
                                Color(red: 0.659, green: 0.612, blue: 0.541),
                                Color(red: 0.353, green: 0.318, blue: 0.282)
                            ],
                            center: UnitPoint(x: 0.4, y: 0.35),
                            startRadius: 0,
                            endRadius: r * 0.02
                        )
                    )
                    .frame(width: max(r * 0.032, 2.5), height: max(r * 0.032, 2.5))
                    .shadow(color: .black.opacity(0.35), radius: 0.5)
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
                            .init(color: Color(red: 1.0, green: 0.941, blue: 0.863).opacity(0.065), location: 0.11),
                            .init(color: .clear, location: 0.24),
                            .init(color: .clear, location: 0.51),
                            .init(color: Color(red: 1.0, green: 0.941, blue: 0.863).opacity(0.04), location: 0.625),
                            .init(color: .clear, location: 0.74),
                            .init(color: .clear, location: 1.0)
                        ]),
                        center: .center
                    )
                )
                .padding(r * 0.04)
                .allowsHitTesting(false)
        )
        .overlay(Circle().stroke(Color(red: 1.0, green: 0.961, blue: 0.902).opacity(0.06), lineWidth: 1))
        .shadow(color: .black.opacity(0.65), radius: r * 0.07, y: r * 0.05)
    }
}

/// The tonearm from Dot-Play's `TonearmParts.tsx`, drawn in its 100×100 box (pivot at 82,16;
/// warm brushed aluminium tube, dark base, counterweight and parallelogram headshell).
private struct VinylTonearmCanvas: View {
    let recordSize: CGFloat

    var body: some View {
        Canvas { context, _ in
            let s = max(recordSize, 1) / 100
            var ctx = context
            ctx.scaleBy(x: s, y: s)

            var shadow = Path()
            shadow.move(to: CGPoint(x: 84, y: 18))
            shadow.addLine(to: CGPoint(x: 71, y: 65))
            shadow.addLine(to: CGPoint(x: 68, y: 72))
            ctx.stroke(
                shadow,
                with: .color(Color.black.opacity(0.28)),
                style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round)
            )

            var weight = Path()
            weight.move(to: CGPoint(x: 82, y: 16))
            weight.addLine(to: CGPoint(x: 89, y: 5))
            ctx.stroke(
                weight,
                with: .color(Color(red: 59 / 255, green: 53 / 255, blue: 47 / 255)),
                style: StrokeStyle(lineWidth: 5, lineCap: .round)
            )

            let baseRect = CGRect(x: 82 - 6.5, y: 16 - 6.5, width: 13, height: 13)
            ctx.fill(Path(ellipseIn: baseRect), with: .color(Color(red: 36 / 255, green: 32 / 255, blue: 28 / 255)))
            ctx.stroke(
                Path(ellipseIn: baseRect),
                with: .color(Color(red: 74 / 255, green: 67 / 255, blue: 59 / 255)),
                lineWidth: 0.8
            )

            var tube = Path()
            tube.move(to: CGPoint(x: 82, y: 16))
            tube.addLine(to: CGPoint(x: 69, y: 63))
            tube.addLine(to: CGPoint(x: 66, y: 70))
            ctx.stroke(
                tube,
                with: .color(Color(red: 217 / 255, green: 208 / 255, blue: 194 / 255)),
                style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
            )

            var head = Path()
            head.move(to: CGPoint(x: 63.2, y: 67.6))
            head.addLine(to: CGPoint(x: 69.4, y: 69.9))
            head.addLine(to: CGPoint(x: 67.4, y: 76.2))
            head.addLine(to: CGPoint(x: 61.2, y: 73.9))
            head.closeSubpath()
            ctx.fill(head, with: .color(Color(red: 143 / 255, green: 134 / 255, blue: 120 / 255)))
            ctx.stroke(
                head,
                with: .color(Color(red: 95 / 255, green: 87 / 255, blue: 77 / 255)),
                lineWidth: 0.4
            )

            let capRect = CGRect(x: 82 - 2.6, y: 16 - 2.6, width: 5.2, height: 5.2)
            ctx.fill(
                Path(ellipseIn: capRect),
                with: .color(Color(red: 207 / 255, green: 197 / 255, blue: 182 / 255))
            )
        }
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
                CassetteTapeBody(
                    track: track,
                    artworkURL: model.resolvedArtworkURL ?? track.thumbnailURL,
                    isPlaying: model.player.isPlaying,
                    progress: progress,
                    reduceMotion: reduceMotion,
                    width: tapeWidth,
                    height: tapeHeight
                )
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

/// Dot-Play's cassette tape drawn in its 100 ? 64 units: smoked shell, paper label with the
/// cover printed as a faded band, window with tape packs and turning hubs, and the head mouth.
struct CassetteTapeBody: View {
    let track: Track
    let artworkURL: URL?
    let isPlaying: Bool
    let progress: Double
    let reduceMotion: Bool
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        let u = max(width, 1) / 100
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 3.2 * u, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.20), Color(white: 0.145), Color(white: 0.11)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: width, height: height)
                .overlay(
                    RoundedRectangle(cornerRadius: 3.2 * u, style: .continuous)
                        .stroke(Color.white.opacity(0.12), lineWidth: 0.6)
                )
                .shadow(color: .black.opacity(0.55), radius: 8 * u, y: 4 * u)

            // Paper label: ruled title line, handwritten-style artist, then the cover band.
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 1.4 * u, style: .continuous)
                    .fill(Color(red: 241 / 255, green: 233 / 255, blue: 214 / 255))
                Text("A")
                    .font(.system(size: 5 * u, weight: .heavy))
                    .foregroundStyle(Color(red: 236 / 255, green: 108 / 255, blue: 44 / 255))
                    .offset(x: 2.4 * u, y: 1.0 * u)
                Text(track.title)
                    .font(.system(size: 4.6 * u, weight: .semibold, design: .serif))
                    .italic()
                    .foregroundStyle(Color(red: 38 / 255, green: 32 / 255, blue: 44 / 255))
                    .lineLimit(1)
                    .frame(width: 74 * u, alignment: .leading)
                    .offset(x: 9.4 * u, y: 1.2 * u)
                Text(track.artist)
                    .font(.system(size: 2.8 * u, weight: .medium, design: .serif))
                    .foregroundStyle(Color(red: 38 / 255, green: 32 / 255, blue: 44 / 255).opacity(0.72))
                    .lineLimit(1)
                    .frame(width: 80 * u, alignment: .leading)
                    .offset(x: 9.4 * u, y: 8.0 * u)
                FillArtwork(url: artworkURL)
                    .frame(width: 90 * u, height: 28 * u)
                    .clipped()
                    .saturation(0.85)
                    .overlay(Color(red: 0.55, green: 0.45, blue: 0.30).opacity(0.10))
                    .offset(x: 0, y: 13 * u)
                Text("PRISM")
                    .font(.system(size: 2.2 * u, weight: .bold))
                    .foregroundStyle(Color(red: 241 / 255, green: 233 / 255, blue: 214 / 255))
                    .padding(.horizontal, 1 * u)
                    .padding(.vertical, 0.3 * u)
                    .background(RoundedRectangle(cornerRadius: 0.6 * u).fill(Color.black.opacity(0.45)))
                    .offset(x: 2 * u, y: 37.4 * u)
                Text("C60")
                    .font(.system(size: 2.2 * u, weight: .bold))
                    .foregroundStyle(Color(red: 241 / 255, green: 233 / 255, blue: 214 / 255))
                    .padding(.horizontal, 1 * u)
                    .padding(.vertical, 0.3 * u)
                    .background(RoundedRectangle(cornerRadius: 0.6 * u).fill(Color.black.opacity(0.45)))
                    .offset(x: 81.4 * u, y: 37.4 * u)
            }
            .frame(width: 90 * u, height: 41 * u)
            .clipShape(RoundedRectangle(cornerRadius: 1.4 * u, style: .continuous))
            .offset(x: 5 * u, y: 4 * u)

            CassetteReelWindow(
                width: 54 * u,
                height: 18 * u,
                u: u,
                isPlaying: isPlaying,
                progress: progress,
                reduceMotion: reduceMotion
            )
            .offset(x: 23 * u, y: 21 * u)

            CassetteMouthShape()
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.19), Color(white: 0.12)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 70 * u, height: 16 * u)
                .offset(x: 15 * u, y: 48 * u)
                .overlay(
                    HStack(spacing: 0) {
                        Circle().fill(Color(white: 0.03)).frame(width: 4 * u, height: 4 * u)
                        Spacer()
                        Capsule().fill(Color(red: 0.35, green: 0.23, blue: 0.14)).frame(width: 14 * u, height: 1.6 * u)
                        Spacer()
                        Circle().fill(Color(white: 0.03)).frame(width: 4 * u, height: 4 * u)
                    }
                    .padding(.horizontal, 9 * u)
                    .padding(.top, 8 * u)
                    .frame(width: 70 * u, height: 16 * u, alignment: .top)
                    .offset(x: 15 * u, y: 48 * u)
                )

            ForEach(Array([(2.0, 2.0), (95.4, 2.0), (2.0, 59.4), (95.4, 59.4)].enumerated()), id: \.offset) { _, point in
                Circle()
                    .fill(Color(white: 0.55))
                    .frame(width: 2.6 * u, height: 2.6 * u)
                    .offset(x: CGFloat(point.0) * u, y: CGFloat(point.1) * u)
            }

            RoundedRectangle(cornerRadius: 3.2 * u, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color.white.opacity(0.08), Color.clear, Color.black.opacity(0.10)],
                        startPoint: .topLeading,
                        endPoint: .bottom
                    )
                )
                .frame(width: width, height: height)
                .allowsHitTesting(false)
        }
        .frame(width: width, height: height)
    }
}

private struct CassetteReelWindow: View {
    let width: CGFloat
    let height: CGFloat
    let u: CGFloat
    let isPlaying: Bool
    let progress: Double
    let reduceMotion: Bool

    var body: some View {
        let hubRadius: CGFloat = 4.6 * u
        let fullRadius: CGFloat = 17 * u
        let p: Double = min(max(progress, 0), 1)
        let hubSq: CGFloat = hubRadius * hubRadius
        let fullSq: CGFloat = fullRadius * fullRadius
        let spread: CGFloat = fullSq - hubSq
        let leftShare: CGFloat = CGFloat(1 - p)
        let rightShare: CGFloat = CGFloat(p)
        let leftRadius: CGFloat = sqrt(hubSq + spread * leftShare)
        let rightRadius: CGFloat = sqrt(hubSq + spread * rightShare)
        let hubSize: CGFloat = 9.2 * u
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isPlaying || reduceMotion)) { context in
            let angle: Double = {
                guard isPlaying, !reduceMotion else { return 0 }
                return context.date.timeIntervalSinceReferenceDate
                    .truncatingRemainder(dividingBy: 2.2) / 2.2 * 360.0
            }()
            ZStack {
                RoundedRectangle(cornerRadius: 1.6 * u, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.14, green: 0.12, blue: 0.11), Color(red: 0.07, green: 0.06, blue: 0.055)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                Circle()
                    .fill(Color(red: 0.23, green: 0.15, blue: 0.10))
                    .frame(width: leftRadius * 2, height: leftRadius * 2)
                    .offset(x: -18 * u)
                Circle()
                    .fill(Color(red: 0.23, green: 0.15, blue: 0.10))
                    .frame(width: rightRadius * 2, height: rightRadius * 2)
                    .offset(x: 18 * u)
                reelHub(size: hubSize, angle: angle)
                    .offset(x: -18 * u)
                reelHub(size: hubSize, angle: angle * 1.08)
                    .offset(x: 18 * u)
                RoundedRectangle(cornerRadius: 1.6 * u, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.10), Color.clear, Color.black.opacity(0.18)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 1.6 * u, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 1.6 * u, style: .continuous)
                    .stroke(Color.black.opacity(0.6), lineWidth: 0.8)
            )
        }
    }

    private func reelHub(size: CGFloat, angle: Double) -> some View {
        ZStack {
            Circle().fill(Color(red: 0.925, green: 0.92, blue: 0.90))
            ForEach(0..<6, id: \.self) { index in
                Capsule()
                    .fill(Color(red: 0.13, green: 0.12, blue: 0.12))
                    .frame(width: size * 0.14, height: size * 0.34)
                    .offset(y: -size * 0.27)
                    .rotationEffect(.degrees(Double(index) * 60))
            }
            Circle()
                .fill(Color(red: 0.10, green: 0.09, blue: 0.09))
                .frame(width: size * 0.34, height: size * 0.34)
        }
        .frame(width: size, height: size)
        .rotationEffect(.degrees(angle))
    }
}

private struct CassetteMouthShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + rect.width * 0.08, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - rect.width * 0.08, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
