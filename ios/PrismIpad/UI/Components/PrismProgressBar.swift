import Foundation
import SwiftUI

/// Progress-bar looks modelled on Prism's scrubber styles: a thin hairline, a bold bar, a
/// bar with a round thumb, a waveform of the track, and animated ribbons rising off the
/// played part.
enum PrismProgressStyle: String, CaseIterable, Identifiable {
    case hairline
    case bold
    case thumb
    case wave
    case ribbons

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hairline: return "Hairline"
        case .bold: return "Bold"
        case .thumb: return "Thumb"
        case .wave: return "Wave"
        case .ribbons: return "Ribbons"
        }
    }
}

/// Interactive progress bar with drag-to-seek. `value` is 0...1.
struct PrismProgressBar: View {
    let value: Double
    let style: PrismProgressStyle
    let isPlaying: Bool
    let accent: Color
    let seed: String
    let reduceMotion: Bool
    var height: CGFloat = 30
    let onScrub: (Double) -> Void
    let onCommit: (Double) -> Void

    @State private var isDragging = false

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let height = max(proxy.size.height, 1)
            let progress = min(max(value, 0), 1)
            ZStack(alignment: .leading) {
                switch style {
                case .hairline:
                    solidBar(width: width, height: height, progress: progress, barHeight: isDragging ? 6 : 3, knobSize: 0)
                case .bold:
                    solidBar(width: width, height: height, progress: progress, barHeight: isDragging ? 11 : 8, knobSize: isDragging ? 14 : 11)
                case .thumb:
                    solidBar(width: width, height: height, progress: progress, barHeight: isDragging ? 8 : 5, knobSize: 14)
                case .wave:
                    WaveformProgressBar(
                        width: width,
                        height: height,
                        progress: progress,
                        accent: accent,
                        seed: seed,
                        isPlaying: isPlaying && !reduceMotion,
                        reduceMotion: reduceMotion
                    )
                case .ribbons:
                    RibbonsProgressBar(
                        width: width,
                        height: height,
                        progress: progress,
                        accent: accent,
                        isPlaying: isPlaying,
                        reduceMotion: reduceMotion,
                        isDragging: isDragging
                    )
                }
            }
            .frame(width: width, height: height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        isDragging = true
                        let fraction = min(max(gesture.location.x / width, 0), 1)
                        onScrub(fraction)
                    }
                    .onEnded { gesture in
                        let fraction = min(max(gesture.location.x / width, 0), 1)
                        onCommit(fraction)
                        isDragging = false
                    }
            )
        }
        .frame(height: height)
        .animation(.spring(response: 0.28, dampingFraction: 0.76), value: isDragging)
        .accessibilityElement()
        .accessibilityLabel("Playback position")
        .accessibilityValue("\(Int((min(max(value, 0), 1) * 100).rounded())) percent")
    }

    private func solidBar(
        width: CGFloat,
        height: CGFloat,
        progress: Double,
        barHeight: CGFloat,
        knobSize: CGFloat
    ) -> some View {
        let filled = progress > 0 ? max(width * progress, barHeight) : 0
        return ZStack(alignment: .leading) {
            Capsule()
                .fill(Color.primary.opacity(0.18))
                .frame(width: width, height: barHeight)
            if filled > 0 {
                ProgressPulseGlow(
                    width: filled,
                    height: barHeight,
                    accent: accent,
                    active: (isPlaying || isDragging) && !reduceMotion
                )
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [accent, Color.white.opacity(0.9)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: filled, height: barHeight)
                    .shadow(color: accent.opacity(0.45), radius: 3, y: 1)
            }
            if knobSize > 0 {
                Circle()
                    .fill(Color.white)
                    .frame(width: knobSize, height: knobSize)
                    .shadow(color: .black.opacity(0.30), radius: 3, y: 1)
                    .offset(x: min(max(width * progress - knobSize / 2, 0), width - knobSize))
            }
        }
        .frame(width: width, height: height, alignment: .leading)
        .animation(isDragging ? nil : .linear(duration: 0.25), value: progress)
    }
}

/// Soft breathing glow behind the played part of the bar.
private struct ProgressPulseGlow: View {
    let width: CGFloat
    let height: CGFloat
    let accent: Color
    let active: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: !active)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let pulse = active ? 0.50 + 0.25 * sin(t * 2.4) : 0.22
            Capsule()
                .fill(accent.opacity(pulse))
                .frame(width: max(width, 0), height: height + 6)
                .blur(radius: 6)
        }
        .allowsHitTesting(false)
    }
}

/// Waveform-style bar: deterministic bars shaped from the track id, the played part in the
/// accent color, gently breathing while music plays.
private struct WaveformProgressBar: View {
    let width: CGFloat
    let height: CGFloat
    let progress: Double
    let accent: Color
    let seed: String
    let isPlaying: Bool
    let reduceMotion: Bool

    private var amplitudes: [Double] {
        let count = max(min(Int(width / 5), 72), 24)
        var state: UInt64 = 1469598103934665603
        for scalar in seed.unicodeScalars {
            state ^= UInt64(scalar.value)
            state = state &* 1099511628211
        }
        state = state == 0 ? 1 : state
        var out: [Double] = []
        out.reserveCapacity(count)
        for index in 0..<count {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            let random = Double((state >> 33) & 0xFFFF) / 65535.0
            let wave = abs(sin(Double(index) * 0.42 + random * 1.6))
            let envelope = 0.72 + 0.28 * sin(Double(index) / Double(max(count - 1, 1)) * Double.pi * 4)
            let value = 0.20 + 0.80 * wave * envelope
            out.append(min(max(value, 0.18), 1.0))
        }
        return out
    }

    var body: some View {
        let bars = amplitudes
        TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: !isPlaying || reduceMotion)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            Canvas { canvas, size in
                let count = max(bars.count, 1)
                let step = size.width / CGFloat(count)
                let barWidth = max(step * 0.56, 1.2)
                let playedEdge = size.width * CGFloat(progress)
                let centerY = size.height / 2
                let maxBarHeight = max(size.height - 6, 6)
                for index in 0..<count {
                    let base = bars[index]
                    let breathe = isPlaying && !reduceMotion
                        ? 0.90 + 0.10 * sin(time * 3.0 + Double(index) * 0.45)
                        : 1.0
                    let barHeight = max(4, CGFloat(base * breathe) * maxBarHeight)
                    let x = step * CGFloat(index) + (step - barWidth) / 2
                    let rect = CGRect(x: x, y: centerY - barHeight / 2, width: barWidth, height: barHeight)
                    let path = Path(roundedRect: rect, cornerRadius: barWidth / 2)
                    if x + barWidth / 2 <= playedEdge {
                        canvas.fill(path, with: .color(accent.opacity(0.95)))
                    } else {
                        canvas.fill(path, with: .color(Color.primary.opacity(0.22)))
                    }
                }
            }
        }
        .frame(width: width, height: height)
        .animation(.linear(duration: 0.25), value: progress)
        .allowsHitTesting(false)
    }
}

/// Ribbons style (from Prism): a filled bar with thin strands rising off and settling onto the
/// played part, each with its own wavelength, drift speed and strength.
private struct RibbonsProgressBar: View {
    let width: CGFloat
    let height: CGFloat
    let progress: Double
    let accent: Color
    let isPlaying: Bool
    let reduceMotion: Bool
    let isDragging: Bool

    private struct Strand {
        let wave: Double
        let speed: Double
        let alpha: Double
        let shift: Double
    }

    private static let strands: [Strand] = [
        Strand(wave: 0.21, speed: 0.32, alpha: 0.70, shift: 0),
        Strand(wave: 0.30, speed: -0.22, alpha: 0.50, shift: 1.7),
        Strand(wave: 0.43, speed: 0.45, alpha: 0.36, shift: 3.9)
    ]

    var body: some View {
        let barHeight: CGFloat = isDragging ? 9 : 6
        let filled = progress > 0 ? max(width * progress, barHeight) : 0
        let strands = Self.strands
        ZStack(alignment: .leading) {
            Capsule()
                .fill(Color.primary.opacity(0.20))
                .frame(width: width, height: barHeight)
            if filled > 0 {
                ProgressPulseGlow(
                    width: filled,
                    height: barHeight,
                    accent: accent,
                    active: (isPlaying || isDragging) && !reduceMotion
                )
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [accent, Color.white.opacity(0.9)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: filled, height: barHeight)
                if filled > 3 {
                    TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isPlaying || reduceMotion)) { context in
                        let time = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate
                        Canvas { canvas, size in
                            let centerY = size.height / 2
                            let span = max(size.width, 1)
                            let steps = max(Int(span / 2), 12)
                            for (index, strand) in strands.enumerated() {
                                var path = Path()
                                let lambda = max(Double(width) * strand.wave, 1)
                                let amplitudeBase = Double(barHeight) * (1.55 + 0.45 * Double(index))
                                for step in 0...steps {
                                    let ratio = Double(step) / Double(steps)
                                    let x = span * CGFloat(ratio)
                                    let envelope = sin(Double.pi * ratio)
                                    let phase = time * strand.speed * 2 * Double.pi
                                        + strand.shift
                                        + Double(x) / lambda * 2 * Double.pi
                                    let y = centerY + CGFloat(sin(phase) * amplitudeBase * envelope)
                                    if step == 0 {
                                        path.move(to: CGPoint(x: x, y: y))
                                    } else {
                                        path.addLine(to: CGPoint(x: x, y: y))
                                    }
                                }
                                canvas.stroke(
                                    path,
                                    with: .color(accent.opacity(strand.alpha)),
                                    style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round)
                                )
                            }
                        }
                    }
                    .frame(width: filled, height: height, alignment: .leading)
                    .allowsHitTesting(false)
                }
                Circle()
                    .fill(Color.white)
                    .frame(width: 10, height: 10)
                    .shadow(color: .black.opacity(0.30), radius: 3, y: 1)
                    .offset(x: min(max(filled - 5, 0), width - 10))
            }
        }
        .frame(width: width, height: height, alignment: .leading)
        .animation(isDragging ? nil : .linear(duration: 0.25), value: progress)
    }
}
