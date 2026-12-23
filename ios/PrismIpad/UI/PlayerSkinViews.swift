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
            let w: CGFloat = proxy.size.width
            let h: CGFloat = proxy.size.height
            let ear: CGFloat = min(max(w * 0.020, 12), 32)
            let availW: CGFloat = max(w - ear * 2 - 12, 300)
            let availH: CGFloat = max(h - 24, 220)
            let moduleWidth: CGFloat = min(availW, availH * 16.0 / 9.0)
            let u: CGFloat = moduleWidth / 100.0
            ZStack {
                deckBackground(ear: ear, w: w, h: h)
                deckModule(u: u)
                    .frame(width: 100 * u, height: 56.25 * u, alignment: .topLeading)
            }
            .overlay(alignment: .top) {
                LinearGradient(
                    colors: [Color.black.opacity(0.36), Color.black.opacity(0.12), Color.clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 104)
                .frame(maxWidth: .infinity)
                .allowsHitTesting(false)
            }
            .frame(width: w, height: h)
        }
    }

    // MARK: Full-bleed brushed-aluminium deck

    private func deckBackground(ear: CGFloat, w: CGFloat, h: CGFloat) -> some View {
        ZStack {
            LinearGradient(
                colors: [Color(white: 0.87), Color(white: 0.78), Color(white: 0.70)],
                startPoint: .top,
                endPoint: .bottom
            )
            Canvas { context, size in
                var y: CGFloat = 0
                while y < size.height {
                    context.fill(
                        Path(CGRect(x: 0, y: y, width: size.width, height: 1)),
                        with: .color(Color.white.opacity(0.06))
                    )
                    context.fill(
                        Path(CGRect(x: 0, y: y + 1, width: size.width, height: 1)),
                        with: .color(Color.black.opacity(0.035))
                    )
                    y += 3
                }
            }
            LinearGradient(
                colors: [Color.white.opacity(0.18), Color.clear, Color.black.opacity(0.18)],
                startPoint: .top,
                endPoint: .bottom
            )
            HStack(spacing: 0) {
                rackEar(width: ear, height: h)
                Spacer(minLength: 0)
                rackEar(width: ear, height: h)
            }
        }
        .frame(width: w, height: h)
        .clipped()
    }

    private func rackEar(width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            LinearGradient(
                colors: [Color(white: 0.50), Color(white: 0.68), Color(white: 0.55)],
                startPoint: .leading,
                endPoint: .trailing
            )
            RoundedRectangle(cornerRadius: width * 0.18, style: .continuous)
                .fill(Color.black.opacity(0.55))
                .frame(width: width * 0.34, height: height * 0.56)
            VStack {
                screw(size: max(8, width * 0.28))
                Spacer(minLength: 0)
                screw(size: max(8, width * 0.28))
            }
            .padding(.vertical, height * 0.05)
        }
        .frame(width: width, height: height)
        .overlay(Rectangle().stroke(Color.black.opacity(0.28), lineWidth: 1))
    }

    private func screw(size: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.78), Color(white: 0.42)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Rectangle()
                .fill(Color.black.opacity(0.55))
                .frame(width: size * 0.62, height: max(1, size * 0.11))
                .rotationEffect(.degrees(28))
            Rectangle()
                .fill(Color.black.opacity(0.55))
                .frame(width: size * 0.62, height: max(1, size * 0.11))
                .rotationEffect(.degrees(118))
        }
        .frame(width: size, height: size)
    }

    // MARK: Module (100 x 56.25 units, 1u = 1% of module width)

    private func deckModule(u: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            deckHeader(u: u)
                .frame(width: 94 * u, height: 4.4 * u, alignment: .center)
                .offset(x: 3 * u, y: 1.4 * u)
            CassetteWellView(
                track: track,
                artworkURL: model.resolvedArtworkURL ?? track.thumbnailURL,
                isPlaying: model.player.isPlaying,
                progress: progress,
                reduceMotion: reduceMotion,
                u: u
            )
            .frame(width: 56 * u, height: 39 * u)
            .offset(x: 3 * u, y: 7.2 * u)
            VStack(spacing: 1.7 * u) {
                lcdScreen(u: u)
                    .frame(height: 20 * u)
                HStack(alignment: .center, spacing: 1.2 * u) {
                    volumeFader(u: u)
                    tapeCounter(u: u)
                }
                .frame(height: 8 * u)
            }
            .frame(width: 36 * u, alignment: .topLeading)
            .offset(x: 61 * u, y: 7.2 * u)
            pianoKeys(u: u)
                .frame(width: 94 * u, height: 8.3 * u)
                .offset(x: 3 * u, y: 47 * u)
        }
    }

    private func deckHeader(u: CGFloat) -> some View {
        HStack(spacing: 1.4 * u) {
            Text("Prism")
                .font(.system(size: 2.25 * u, weight: .heavy, design: .rounded))
                .foregroundStyle(Color(white: 0.12))
            Text("STEREO CASSETTE DECK")
                .font(.system(size: 0.95 * u, weight: .semibold, design: .monospaced))
                .tracking(0.14 * u)
                .foregroundStyle(Color.black.opacity(0.55))
            Spacer(minLength: 0.8 * u)
            HStack(spacing: 1.2 * u) {
                cassetteLamp("NORMAL", on: true, u: u)
                cassetteLamp("CrO?", on: false, u: u)
                cassetteLamp("METAL", on: false, u: u)
                cassetteLamp("POWER", on: true, u: u)
            }
            Button {
                model.player.setKaraokeEnabled(!model.player.karaokeEnabled)
            } label: {
                Image(systemName: "music.mic")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(model.player.karaokeEnabled ? Color.white : Color.black.opacity(0.75))
                    .frame(width: 28, height: 28)
                    .background(
                        Circle().fill(
                            model.player.karaokeEnabled
                                ? Color(red: 1.0, green: 0.45, blue: 0.10)
                                : Color.white.opacity(0.55)
                        )
                    )
                    .overlay(Circle().stroke(Color.black.opacity(0.12), lineWidth: 0.7))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.player.karaokeEnabled ? "Turn karaoke off" : "Karaoke (lower vocals)")
            Button {
                model.player.setVideoMode(!model.player.videoMode)
            } label: {
                Image(systemName: "play.rectangle")
                    .font(.system(size: 1.15 * u, weight: .semibold))
                    .foregroundStyle(Color.black.opacity(0.75))
                    .frame(width: 2.7 * u, height: 2.7 * u)
                    .background(Circle().fill(Color.white.opacity(0.55)))
                    .overlay(Circle().stroke(Color.black.opacity(0.12), lineWidth: 0.07 * u))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Music video")
            Button {
                model.player.setLyricsEnabled(!model.player.lyricsEnabled)
            } label: {
                Image(systemName: model.player.lyricsEnabled ? "quote.bubble.fill" : "quote.bubble")
                    .font(.system(size: 1.15 * u, weight: .semibold))
                    .foregroundStyle(Color.black.opacity(0.75))
                    .frame(width: 2.7 * u, height: 2.7 * u)
                    .background(Circle().fill(Color.white.opacity(0.55)))
                    .overlay(Circle().stroke(Color.black.opacity(0.12), lineWidth: 0.07 * u))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.player.lyricsEnabled ? "Hide lyrics" : "Show lyrics")
            Button {
                onShowQueue()
            } label: {
                Image(systemName: "list.bullet")
                    .font(.system(size: 1.15 * u, weight: .semibold))
                    .foregroundStyle(Color.black.opacity(0.75))
                    .frame(width: 2.7 * u, height: 2.7 * u)
                    .background(Circle().fill(Color.white.opacity(0.55)))
                    .overlay(Circle().stroke(Color.black.opacity(0.12), lineWidth: 0.07 * u))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Up Next")
        }
    }

    private func cassetteLamp(_ label: String, on: Bool, u: CGFloat) -> some View {
        HStack(spacing: 0.4 * u) {
            Circle()
                .fill(on ? Color(red: 1.0, green: 0.45, blue: 0.10) : Color.black.opacity(0.18))
                .frame(width: 0.65 * u, height: 0.65 * u)
            Text(label)
                .font(.system(size: 0.82 * u, weight: .semibold, design: .monospaced))
                .foregroundStyle(Color.black.opacity(0.55))
        }
    }

    // MARK: LCD screen

    private func lcdScreen(u: CGFloat) -> some View {
        let lyric = activeLyricLine()
        return ZStack {
            RoundedRectangle(cornerRadius: 1.2 * u, style: .continuous)
                .fill(
                    RadialGradient(
                        colors: [
                            Color(red: 0.11, green: 0.075, blue: 0.035),
                            Color(red: 0.035, green: 0.028, blue: 0.018)
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: 24 * u
                    )
                )
            VStack(alignment: .leading, spacing: 0.45 * u) {
                Text(model.player.isPlaying ? "? PLAYING" : "?? PAUSED")
                    .font(.system(size: 0.9 * u, weight: .semibold, design: .monospaced))
                    .tracking(0.12 * u)
                    .foregroundStyle(amber.opacity(0.65))
                Text(track.title)
                    .font(.system(size: 2.05 * u, weight: .bold, design: .monospaced))
                    .foregroundStyle(amber)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                Text(track.artist)
                    .font(.system(size: 1.2 * u, weight: .medium, design: .monospaced))
                    .foregroundStyle(amber.opacity(0.8))
                    .lineLimit(1)
                if let lyric, model.player.lyricsEnabled {
                    Text(lyric)
                        .font(.system(size: 1.35 * u, weight: .semibold, design: .monospaced))
                        .foregroundStyle(amber)
                        .lineLimit(2)
                        .minimumScaleFactor(0.75)
                        .shadow(color: amber.opacity(0.5), radius: 0.5 * u)
                }
                Spacer(minLength: 0)
                GeometryReader { proxy in
                    let width: CGFloat = max(proxy.size.width, 1)
                    let count: Int = max(Int(width / (0.72 * u)), 20)
                    let active: Int = Int((progress * Double(count - 1)).rounded())
                    HStack(spacing: 0.2 * u) {
                        ForEach(0..<count, id: \.self) { index in
                            Rectangle()
                                .fill(index <= active ? amber.opacity(index == active ? 1.0 : 0.85) : amber.opacity(0.18))
                        }
                    }
                    .frame(width: width, height: 0.45 * u, alignment: .leading)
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
                .frame(height: 0.7 * u)
                HStack {
                    Text(Self.formatTime(shownTime))
                    Spacer(minLength: 0)
                    Text(Self.formatTime(duration))
                }
                .font(.system(size: 1.05 * u, weight: .semibold, design: .monospaced))
                .foregroundStyle(amber.opacity(0.85))
            }
            .padding(1.4 * u)
            Canvas { context, size in
                var y: CGFloat = 0
                while y < size.height {
                    context.fill(
                        Path(CGRect(x: 0, y: y, width: size.width, height: 0.12 * u)),
                        with: .color(Color.black.opacity(0.22))
                    )
                    y += 0.32 * u
                }
            }
            .allowsHitTesting(false)
            RoundedRectangle(cornerRadius: 1.2 * u, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color.white.opacity(0.06), Color.clear],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .allowsHitTesting(false)
        }
        .clipShape(RoundedRectangle(cornerRadius: 1.2 * u, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 1.2 * u, style: .continuous)
                .stroke(Color.black.opacity(0.85), lineWidth: 0.9 * u)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 0.7 * u, style: .continuous)
                .stroke(Color.white.opacity(0.12), lineWidth: 0.12 * u)
                .padding(0.8 * u)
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

    private func volumeFader(u: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0.35 * u) {
            Text("VOLUME")
                .font(.system(size: 0.85 * u, weight: .semibold, design: .monospaced))
                .tracking(0.1 * u)
                .foregroundStyle(Color.black.opacity(0.5))
            CassetteVolumeFader(u: u)
                .frame(height: 3.4 * u)
        }
        .frame(maxWidth: .infinity)
    }

    private func tapeCounter(u: CGFloat) -> some View {
        VStack(alignment: .trailing, spacing: 0.35 * u) {
            Text("TAPE COUNTER ? MIN SEC")
                .font(.system(size: 0.82 * u, weight: .semibold, design: .monospaced))
                .tracking(0.08 * u)
                .foregroundStyle(Color.black.opacity(0.5))
            Text(Self.formatTime(model.player.currentTime))
                .font(.system(size: 1.9 * u, weight: .bold, design: .monospaced))
                .foregroundStyle(.white)
                .padding(.horizontal, 0.9 * u)
                .padding(.vertical, 0.45 * u)
                .background(
                    RoundedRectangle(cornerRadius: 0.5 * u, style: .continuous)
                        .fill(Color(white: 0.08))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 0.5 * u, style: .continuous)
                        .stroke(Color.black.opacity(0.5), lineWidth: 0.1 * u)
                )
        }
        .fixedSize()
    }

    private func pianoKeys(u: CGFloat) -> some View {
        HStack(spacing: 0.9 * u) {
            pianoKey(label: "REW", systemName: "backward.end.fill", active: false, u: u) {
                Task { await model.player.previous() }
            }
            pianoKey(label: "PLAY", systemName: "play.fill", active: model.player.isPlaying, u: u) {
                if !model.player.isPlaying { model.player.togglePlayPause() }
            }
            pianoKey(label: "PAUSE", systemName: "pause.fill", active: !model.player.isPlaying, u: u) {
                if model.player.isPlaying { model.player.togglePlayPause() }
            }
            pianoKey(label: "FF", systemName: "forward.end.fill", active: false, u: u) {
                Task { await model.player.next() }
            }
            pianoKey(label: "EJECT", systemName: "eject.fill", active: false, u: u) {
                onDismiss()
            }
        }
        .padding(0.7 * u)
        .background(
            RoundedRectangle(cornerRadius: 1.0 * u, style: .continuous)
                .fill(Color(white: 0.17))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 1.0 * u, style: .continuous)
                .stroke(Color.black.opacity(0.55), lineWidth: 0.12 * u)
        )
    }

    private func pianoKey(
        label: String,
        systemName: String,
        active: Bool,
        u: CGFloat,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 0.3 * u) {
                Image(systemName: systemName)
                    .font(.system(size: 1.75 * u, weight: .bold))
                    .foregroundStyle(active ? Color(red: 1.0, green: 0.45, blue: 0.10) : Color.black.opacity(0.72))
                Text(label)
                    .font(.system(size: 0.82 * u, weight: .bold, design: .monospaced))
                    .tracking(0.1 * u)
                    .foregroundStyle(Color.black.opacity(0.55))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 0.65 * u, style: .continuous)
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
            .overlay(
                RoundedRectangle(cornerRadius: 0.65 * u, style: .continuous)
                    .stroke(Color.black.opacity(0.25), lineWidth: 0.1 * u)
            )
            .shadow(color: .black.opacity(0.35), radius: 0.2 * u, y: active ? 0.1 * u : 0.35 * u)
            .offset(y: active ? 0.1 * u : 0)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private static func formatTime(_ time: TimeInterval) -> String {
        let total = Int(max(0, time.rounded(.down)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

private struct CassetteWellView: View {
    let track: Track
    let artworkURL: URL?
    let isPlaying: Bool
    let progress: Double
    let reduceMotion: Bool
    let u: CGFloat

    var body: some View {
        let tapeWidth: CGFloat = 50 * u
        let tapeHeight: CGFloat = tapeWidth * 0.64
        return ZStack {
            CassetteWellBackdrop(u: u)
            CassetteTapeBody(
                track: track,
                artworkURL: artworkURL,
                isPlaying: isPlaying,
                progress: progress,
                reduceMotion: reduceMotion,
                width: tapeWidth,
                height: tapeHeight
            )
            CassetteWellGlare(u: u)
            CassetteWellBorder(u: u)
        }
        .frame(width: 56 * u, height: 39 * u)
        .clipShape(RoundedRectangle(cornerRadius: 1.1 * u, style: .continuous))
        .shadow(color: Color.black.opacity(0.45), radius: 1.0 * u, y: 0.4 * u)
    }
}

private struct CassetteWellBackdrop: View {
    let u: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: 1.1 * u, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [Color(white: 0.075), Color(white: 0.12)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
    }
}

private struct CassetteWellGlare: View {
    let u: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: 1.1 * u, style: .continuous)
            .fill(
                LinearGradient(
                    stops: [
                        .init(color: Color.clear, location: 0.10),
                        .init(color: Color.white.opacity(0.10), location: 0.22),
                        .init(color: Color.clear, location: 0.34)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .allowsHitTesting(false)
    }
}

private struct CassetteWellBorder: View {
    let u: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 1.1 * u, style: .continuous)
                .stroke(Color.black.opacity(0.78), lineWidth: 1.2 * u)
            RoundedRectangle(cornerRadius: 0.55 * u, style: .continuous)
                .stroke(Color.white.opacity(0.10), lineWidth: 0.15 * u)
                .padding(1.2 * u)
        }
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
