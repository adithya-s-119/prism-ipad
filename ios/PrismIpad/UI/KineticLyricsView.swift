import SwiftUI
import PrismKit
import UIKit

/// Word-by-word kinetic lyrics, ported from Dot-Play's Immersive mode. Seven styles
/// (Edit, Lens, Dust, Typewriter, Fade, Cascade — Auto picks by mood), song-mood
/// typography and motion, intro/break interludes, film grain and Reduce Motion support.
struct KineticLyricsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("lyricsOffsetMs") private var lyricsOffsetMs = 0.0
    let lyrics: Lyrics
    let track: Track
    let style: KineticStyle
    let mood: KineticMood
    let accent: Color
    let ink: Color
    let motionAmount: Double
    let reduceMotion: Bool

    private let words: [KineticWord]
    private let cards: [KineticCard]
    private let lines: [KineticLine]
    private let lineOnly: Bool

    init(
        lyrics: Lyrics,
        track: Track,
        style: KineticStyle,
        mood: KineticMood,
        accent: Color,
        ink: Color,
        motionAmount: Double,
        reduceMotion: Bool
    ) {
        self.lyrics = lyrics
        self.track = track
        self.style = style
        self.mood = mood
        self.accent = accent
        self.ink = ink
        self.motionAmount = motionAmount
        self.reduceMotion = reduceMotion
        let only = KineticTimeline.lineOnly(lyrics)
        self.lineOnly = only
        let built = KineticTimeline.buildWords(from: lyrics, lineOnly: only)
        self.words = built
        let builtCards = KineticTimeline.buildCards(words: built, mood: mood)
        self.cards = builtCards
        self.lines = KineticTimeline.buildLines(words: built, cards: builtCards)
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !model.player.isPlaying || reduceMotion)) { _ in
                let time = currentTime()
                content(size: size, time: time)
            }
            .frame(width: size.width, height: size.height)
        }
    }

    private func currentTime() -> TimeInterval {
        let raw = (model.player.isPlaying && !reduceMotion) ? model.player.livePosition : model.player.currentTime
        return raw - lyricsOffsetMs / 1000.0
    }

    @ViewBuilder
    private func content(size: CGSize, time: TimeInterval) -> some View {
        let interlude = KineticTimeline.interludeAt(words, time: time)
        let isIntro = interlude?.kind == .intro
        let breakFade: Double = interlude?.kind == .instrumental ? max(0, 1 - (interlude?.progress ?? 0)) : 1
        let active: Int = {
            switch style {
            case .edit, .fade, .cascade:
                return KineticTimeline.activeWordIndex(words, time: time + 0.08)
            default:
                return KineticTimeline.activeWordIndex(words, time: time + 0.03)
            }
        }()
        ZStack {
            if style == .dust {
                DustBackdropView(
                    time: time,
                    isPlaying: model.player.isPlaying,
                    reduceMotion: reduceMotion,
                    accent: accent,
                    ink: ink,
                    activeWord: active >= 0 && words.indices.contains(active) ? words[active] : nil
                )
            }
            Group {
                switch style {
                case .edit:
                    EditKineticStyleView(
                        words: words,
                        cards: cards,
                        active: active,
                        time: time,
                        mood: mood,
                        accent: accent,
                        ink: ink,
                        size: size,
                        motionAmount: motionAmount,
                        reduceMotion: reduceMotion,
                        breakFade: breakFade
                    )
                case .fade:
                    FadeKineticStyleView(
                        words: words,
                        cards: cards,
                        active: active,
                        time: time,
                        mood: mood,
                        accent: accent,
                        ink: ink,
                        size: size,
                        breakFade: breakFade
                    )
                case .lens:
                    LensKineticStyleView(
                        words: words,
                        active: active,
                        time: time,
                        mood: mood,
                        accent: accent,
                        ink: ink,
                        size: size,
                        motionAmount: motionAmount,
                        reduceMotion: reduceMotion,
                        breakFade: breakFade
                    )
                case .dust:
                    DustKineticStyleView(
                        words: words,
                        active: active,
                        time: time,
                        mood: mood,
                        accent: accent,
                        ink: ink,
                        size: size,
                        reduceMotion: reduceMotion,
                        breakFade: breakFade,
                        lineOnly: lineOnly
                    )
                case .typewriter:
                    TypewriterKineticStyleView(
                        words: words,
                        active: active,
                        time: time,
                        mood: mood,
                        accent: accent,
                        ink: ink,
                        size: size,
                        reduceMotion: reduceMotion,
                        breakFade: breakFade
                    )
                case .cascade:
                    CascadeKineticStyleView(
                        words: words,
                        lines: lines,
                        active: active,
                        time: time,
                        mood: mood,
                        accent: accent,
                        ink: ink,
                        size: size,
                        breakFade: breakFade
                    )
                }
            }
            .opacity(isIntro ? 0 : 1)
            .animation(.easeInOut(duration: 0.4), value: isIntro)

            if let interlude, interlude.kind == .intro {
                KineticIntroView(
                    track: track,
                    mood: mood,
                    ink: ink,
                    size: size,
                    progress: interlude.progress
                )
                .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .overlay(
            FilmGrainOverlay(intensity: mood.grain, reduceMotion: reduceMotion)
        )
    }
}

// MARK: - Intro interlude

private struct KineticIntroView: View {
    let track: Track
    let mood: KineticMood
    let ink: Color
    let size: CGSize
    let progress: Double

    var body: some View {
        let minDim = min(size.width, size.height)
        let fadeStart = 0.92
        let fadeIn: Double = min(1, progress * 10)
        let fadeOut: Double = progress <= fadeStart ? 1 : max(0, 1 - (progress - fadeStart) / (1 - fadeStart))
        let opacity: Double = fadeIn * fadeOut
        let titleSize = min(max(minDim * 0.09, 32), 120)
        VStack(spacing: max(minDim * 0.02, 10)) {
            Text(track.title)
                .font(mood.font(size: titleSize, heavy: true))
                .foregroundStyle(ink)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.5)
            Text(track.artist)
                .font(.system(size: min(max(minDim * 0.024, 14), 28), weight: .medium))
                .foregroundStyle(ink.opacity(0.6))
                .lineLimit(2)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, size.width * 0.10)
        .opacity(opacity)
        .offset(y: CGFloat(1 - fadeIn) * minDim * 0.02)
        .frame(width: size.width, height: size.height)
    }
}

// MARK: - Film grain

struct FilmGrainOverlay: View {
    let intensity: Double
    let reduceMotion: Bool

    private static let offsets: [(x: CGFloat, y: CGFloat)] = [
        (0, 0), (-10, 8), (8, -12), (-14, -6), (12, 10), (-6, 14), (14, -8), (-12, -14)
    ]

    var body: some View {
        GeometryReader { proxy in
            TimelineView(.periodic(from: .now, by: reduceMotion ? 10 : 0.125)) { context in
                let frame = reduceMotion
                    ? 0
                    : Int(context.date.timeIntervalSinceReferenceDate * 8) % Self.offsets.count
                let offset = Self.offsets[max(0, min(Self.offsets.count - 1, frame))]
                Image(uiImage: FilmGrainImage.shared)
                    .resizable(resizingMode: .tile)
                    .frame(width: proxy.size.width + 64, height: proxy.size.height + 64)
                    .offset(x: offset.x - 32, y: offset.y - 32)
                    .opacity(intensity * 2.4)
                    .blendMode(.overlay)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .clipped()
        .allowsHitTesting(false)
    }
}

enum FilmGrainImage {
    static let shared: UIImage = {
        let side = 160
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
        return renderer.image { context in
            let cg = context.cgContext
            var rng = KineticSeededGenerator(seed: 0x5EED_1234)
            for _ in 0..<4200 {
                let x = Int.random(in: 0..<side, using: &rng)
                let y = Int.random(in: 0..<side, using: &rng)
                let bright = Double.random(in: 0...1, using: &rng) > 0.5
                let alpha = CGFloat(Double.random(in: 0.12...0.55, using: &rng))
                let color = bright ? UIColor.white.withAlphaComponent(alpha) : UIColor.black.withAlphaComponent(alpha)
                cg.setFillColor(color.cgColor)
                cg.fill(CGRect(x: x, y: y, width: 1, height: 1))
            }
        }
    }()
}

// MARK: - Dust field background

private struct DustParticle {
    let x: Double
    let y: Double
    let radius: Double
    let phase: Double
    let period: Double
    let colorIndex: Int
    let alpha: Double
}

struct DustBackdropView: View {
    let time: TimeInterval
    let isPlaying: Bool
    let reduceMotion: Bool
    let accent: Color
    let ink: Color
    let activeWord: KineticWord?

    private let particles: [DustParticle]

    init(time: TimeInterval, isPlaying: Bool, reduceMotion: Bool, accent: Color, ink: Color, activeWord: KineticWord?) {
        self.time = time
        self.isPlaying = isPlaying
        self.reduceMotion = reduceMotion
        self.accent = accent
        self.ink = ink
        self.activeWord = activeWord
        var rng = KineticSeededGenerator(seed: 0x2F6E_2B1)
        var built: [DustParticle] = []
        for index in 0..<110 {
            built.append(DustParticle(
                x: Double.random(in: 0...1, using: &rng),
                y: Double.random(in: 0...1, using: &rng),
                radius: Double.random(in: 0.8...2.8, using: &rng),
                phase: Double.random(in: 0...(2 * .pi), using: &rng),
                period: Double.random(in: 6...16, using: &rng),
                colorIndex: index % 3,
                alpha: Double.random(in: 0.10...0.42, using: &rng)
            ))
        }
        self.particles = built
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: !isPlaying || reduceMotion)) { context in
            Canvas { canvas, size in
                let now = (isPlaying && !reduceMotion) ? context.date.timeIntervalSinceReferenceDate : 0
                for particle in particles {
                    let driftX = reduceMotion ? 0 : 0.012 * sin(now / particle.period + particle.phase)
                    let driftY = reduceMotion ? 0 : 0.012 * cos(now / (particle.period * 1.21) + particle.phase * 1.3)
                    let px = CGFloat(particle.x + driftX) * size.width
                    let py = CGFloat(particle.y + driftY) * size.height
                    let radius = CGFloat(particle.radius)
                    let color: Color
                    switch particle.colorIndex {
                    case 0: color = accent
                    case 1: color = ink
                    default: color = accent.kineticMix(with: ink, by: 0.5)
                    }
                    let rect = CGRect(x: px - radius, y: py - radius, width: radius * 2, height: radius * 2)
                    canvas.fill(Path(ellipseIn: rect), with: .color(color.opacity(particle.alpha)))
                }
                // Onset ripple rings from the active word.
                if let activeWord, !reduceMotion {
                    let dt = time - activeWord.start
                    if dt >= 0 && dt < 0.75 {
                        let progress = dt / 0.75
                        let baseRadius = min(size.width, size.height) * 0.12
                        let radius = baseRadius + CGFloat(progress) * min(size.width, size.height) * 0.34
                        let ring = CGRect(
                            x: size.width / 2 - radius,
                            y: size.height / 2 - radius,
                            width: radius * 2,
                            height: radius * 2
                        )
                        canvas.stroke(
                            Path(ellipseIn: ring),
                            with: .color(accent.opacity(0.20 * (1 - progress))),
                            lineWidth: 2
                        )
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
    }
}

// MARK: - Shared kinetic helpers

func kineticShown(_ text: String, mood: KineticMood, indic: Bool) -> String {
    mood.isUpper && !indic ? text.uppercased() : text
}

enum KineticIcons {
    private static let table: [(symbol: String, words: [String])] = [
        ("heart.fill", ["love", "heart", "dil", "pyar", "prem"]),
        ("flame.fill", ["fire", "flame", "burn", "aag", "blaze"]),
        ("star.fill", ["star", "shine", "bright", "sitara"]),
        ("moon.stars.fill", ["moon", "night", "raat", "dream", "stars"]),
        ("sun.max.fill", ["sun", "morning", "day", "light", "roshni"]),
        ("cloud.rain.fill", ["rain", "storm", "tears", "baarish", "cry"]),
        ("sparkles", ["magic", "wish", "spark", "angel"]),
        ("music.note", ["dance", "sing", "song", "music", "beat", "naach"]),
        ("clock.fill", ["time", "wait", "forever", "pal"]),
        ("bolt.fill", ["electric", "power", "energy", "voltage"])
    ]

    static func symbol(for text: String) -> String? {
        let clean = text.lowercased().trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard !clean.isEmpty else { return nil }
        for entry in table where entry.words.contains(clean) {
            return entry.symbol
        }
        return nil
    }
}

/// Text drawn as an outline by stacking offset copies (used for Cascade's hollow hero word
/// and Edit's faint ghost word).
struct OutlinedText: View {
    let text: String
    let font: Font
    let color: Color
    let lineWidth: CGFloat

    private static let directions: [(x: CGFloat, y: CGFloat)] = [
        (-1, -1), (0, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (0, 1), (1, 1)
    ]

    var body: some View {
        ZStack {
            ForEach(0..<8, id: \.self) { index in
                let direction = Self.directions[index]
                Text(text)
                    .font(font)
                    .foregroundStyle(color)
                    .offset(x: direction.x * lineWidth, y: direction.y * lineWidth)
            }
        }
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
    }
}

/// Halftone dot field used behind Rock's Edit cards (clear in the middle, dots at the edges).
struct HalftoneTextureView: View {
    let accent: Color

    var body: some View {
        GeometryReader { proxy in
            Canvas { context, size in
                let spacing: CGFloat = 22
                var y: CGFloat = spacing / 2
                while y < size.height {
                    var x: CGFloat = spacing / 2
                    while x < size.width {
                        let rect = CGRect(x: x - 1.6, y: y - 1.6, width: 3.2, height: 3.2)
                        context.fill(Path(ellipseIn: rect), with: .color(accent.opacity(0.9)))
                        x += spacing
                    }
                    y += spacing
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .mask(
                RadialGradient(
                    colors: [.clear, .black.opacity(0.55), .black],
                    center: .center,
                    startRadius: min(proxy.size.width, proxy.size.height) * 0.25,
                    endRadius: min(proxy.size.width, proxy.size.height) * 0.82
                )
            )
            .opacity(0.09)
        }
        .allowsHitTesting(false)
    }
}

extension Color {
    /// Simple RGB mix helper for Canvas colours.
    func kineticMix(with other: Color, by amount: Double) -> Color {
        let t = min(max(amount, 0), 1)
        let a = UIColor(self)
        let b = UIColor(other)
        var ar: CGFloat = 0, ag: CGFloat = 0, ab: CGFloat = 0, aa: CGFloat = 0
        var br: CGFloat = 0, bg: CGFloat = 0, bb: CGFloat = 0, ba: CGFloat = 0
        _ = a.getRed(&ar, green: &ag, blue: &ab, alpha: &aa)
        _ = b.getRed(&br, green: &bg, blue: &bb, alpha: &ba)
        return Color(
            red: Double(ar + (br - ar) * CGFloat(t)),
            green: Double(ag + (bg - ag) * CGFloat(t)),
            blue: Double(ab + (bb - ab) * CGFloat(t)),
            opacity: Double(aa + (ba - aa) * CGFloat(t))
        )
    }
}
