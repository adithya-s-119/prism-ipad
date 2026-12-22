import AppIntents
import SwiftUI
import UIKit
import WidgetKit

/// Cassette widget: the current song as a Dot-Play style cassette tape (paper label with cover
/// band, twin reels that turn while playing, mouth/head), with progress and controls.
struct PrismCassetteWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PrismCassetteWidget", provider: PrismNowPlayingProvider()) { entry in
            PrismCassetteWidgetView(entry: entry)
        }
        .configurationDisplayName("Cassette")
        .description("Your song on a cassette tape with turning reels, cover label, progress and controls.")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .systemLarge,
            .systemExtraLarge
        ])
    }
}

// MARK: - Background

struct CassetteWidgetBackground: View {
    let snapshot: PrismNowPlayingSnapshot?

    var body: some View {
        GeometryReader { proxy in
            let maxSide = max(proxy.size.width, proxy.size.height)
            ZStack {
                Color(red: 0.050, green: 0.050, blue: 0.058)
                if let image = snapshot?.artworkImage {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width * 1.3, height: proxy.size.height * 1.3)
                        .blur(radius: 30)
                        .opacity(0.10)
                }
                RadialGradient(
                    colors: [
                        (snapshot?.primaryColor ?? Color(red: 0.49, green: 0.36, blue: 1.0)).opacity(0.20),
                        Color.clear
                    ],
                    center: .topLeading,
                    startRadius: 0,
                    endRadius: maxSide * 0.95
                )
                RadialGradient(
                    colors: [
                        (snapshot?.secondaryColor ?? Color(red: 0.91, green: 0.44, blue: 0.65)).opacity(0.12),
                        Color.clear
                    ],
                    center: .bottomTrailing,
                    startRadius: 0,
                    endRadius: maxSide * 0.85
                )
                LinearGradient(
                    colors: [Color.white.opacity(0.04), Color.clear, Color.black.opacity(0.34)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
    }
}

// MARK: - Cassette tape

struct WidgetCassetteTapeView: View {
    let snapshot: PrismNowPlayingSnapshot?
    let width: CGFloat
    let isPlaying: Bool
    let reduceMotion: Bool

    private var hasTrack: Bool { snapshot?.hasTrack == true }

    var body: some View {
        let u: CGFloat = max(width, 1) / 100
        let height: CGFloat = width * 0.64
        let title: String = hasTrack ? (snapshot?.title ?? "") : "Nothing playing"
        let artist: String = hasTrack ? (snapshot?.artist ?? "") : "Open Prism to play"
        let titleSize: CGFloat = max(4.6 * u, 8)
        let artistSize: CGFloat = max(2.8 * u, 6)
        let sideSize: CGFloat = max(5.0 * u, 8)
        let markSize: CGFloat = max(2.2 * u, 5)
        let progress: Double = snapshot?.progress ?? 0.35
        let screwSize: CGFloat = max(2.8 * u, 3.5)
        let centers: [CGPoint] = [
            CGPoint(x: 3.6, y: 3.6),
            CGPoint(x: 96.4, y: 3.6),
            CGPoint(x: 3.6, y: 60.4),
            CGPoint(x: 96.4, y: 60.4)
        ]
        ZStack(alignment: .topLeading) {
            shell(u: u, width: width, height: height)
            label(u: u, title: title, artist: artist, titleSize: titleSize, artistSize: artistSize, sideSize: sideSize, markSize: markSize)
            WidgetCassetteReelWindow(
                u: u,
                progress: progress,
                isPlaying: isPlaying && hasTrack,
                reduceMotion: reduceMotion
            )
            .frame(width: 54 * u, height: 18 * u)
            .offset(x: 23 * u, y: 21 * u)
            mouth(u: u)
            ForEach(centers.indices, id: \.self) { index in
                let center = centers[index]
                screw(size: screwSize)
                    .position(x: center.x * u, y: center.y * u)
            }
            sheen(u: u, width: width, height: height)
        }
        .frame(width: width, height: height)
    }

    private func shell(u: CGFloat, width: CGFloat, height: CGFloat) -> some View {
        CassetteShellBase(u: u, width: width, height: height)
            .overlay(
                RoundedRectangle(cornerRadius: 3.2 * u, style: .continuous)
                    .stroke(Color.white.opacity(0.12), lineWidth: max(0.6 * u, 0.5))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 3.2 * u, style: .continuous)
                    .stroke(Color.black.opacity(0.45), lineWidth: max(0.5 * u, 0.4))
                    .padding(max(0.5 * u, 0.4))
            )
            .shadow(color: Color.black.opacity(0.6), radius: max(6 * u, 4), x: 0, y: max(4 * u, 2))
    }

    private func label(
        u: CGFloat,
        title: String,
        artist: String,
        titleSize: CGFloat,
        artistSize: CGFloat,
        sideSize: CGFloat,
        markSize: CGFloat
    ) -> some View {
        let labelWidth: CGFloat = 90 * u
        let labelHeight: CGFloat = 41 * u
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 1.4 * u, style: .continuous)
                .fill(Color(red: 241.0 / 255.0, green: 233.0 / 255.0, blue: 214.0 / 255.0))
                .frame(width: labelWidth, height: labelHeight)
            labelWriting(u: u, title: title, artist: artist, titleSize: titleSize, artistSize: artistSize, sideSize: sideSize)
            artworkBand(u: u, width: labelWidth, height: 28 * u)
                .offset(y: 13 * u)
            labelMarks(u: u, size: markSize, labelWidth: labelWidth, labelHeight: labelHeight)
        }
        .frame(width: labelWidth, height: labelHeight, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: 1.4 * u, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 1.4 * u, style: .continuous)
                .stroke(Color.black.opacity(0.25), lineWidth: max(0.3 * u, 0.4))
        )
        .shadow(color: Color.black.opacity(0.35), radius: max(1.2 * u, 1), x: 0, y: max(0.6 * u, 0.5))
        .offset(x: 5 * u, y: 4 * u)
    }

    private func labelWriting(
        u: CGFloat,
        title: String,
        artist: String,
        titleSize: CGFloat,
        artistSize: CGFloat,
        sideSize: CGFloat
    ) -> some View {
        let ink = Color(red: 38.0 / 255.0, green: 32.0 / 255.0, blue: 44.0 / 255.0)
        return ZStack(alignment: .topLeading) {
            Text("A")
                .font(.system(size: sideSize, weight: .heavy))
                .foregroundStyle(Color(red: 236.0 / 255.0, green: 108.0 / 255.0, blue: 44.0 / 255.0))
                .offset(x: 2.4 * u, y: max(0.8 * u, 0.5))
            Text(title)
                .font(.system(size: titleSize, weight: .semibold, design: .serif))
                .italic()
                .foregroundStyle(ink)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(width: 76 * u, alignment: .leading)
                .offset(x: 9.4 * u, y: max(1.1 * u, 0.6))
            Text(artist)
                .font(.system(size: artistSize, weight: .medium, design: .serif))
                .foregroundStyle(ink.opacity(0.72))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: 78 * u, alignment: .leading)
                .offset(x: 9.4 * u, y: 7.6 * u)
        }
    }

    private func labelMarks(u: CGFloat, size: CGFloat, labelWidth: CGFloat, labelHeight: CGFloat) -> some View {
        HStack(spacing: 0) {
            mark("PRISM", size: size, u: u)
            Spacer(minLength: 0)
            mark("C60", size: size, u: u)
        }
        .padding(.horizontal, 2 * u)
        .padding(.bottom, max(1.4 * u, 1))
        .frame(width: labelWidth, height: labelHeight, alignment: .bottom)
    }

    @ViewBuilder
    private func artworkBand(u: CGFloat, width: CGFloat, height: CGFloat) -> some View {
        if let image = snapshot?.artworkImage {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: width, height: height)
                .clipped()
                .saturation(0.85)
                .overlay(Color(red: 0.55, green: 0.45, blue: 0.30).opacity(0.10))
        } else {
            LinearGradient(
                colors: [
                    snapshot?.primaryColor ?? Color(red: 0.49, green: 0.36, blue: 1.0),
                    snapshot?.secondaryColor ?? Color(red: 0.91, green: 0.44, blue: 0.65)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .frame(width: width, height: height)
            .overlay(
                Image(systemName: "music.note")
                    .font(.system(size: max(6 * u, 8), weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
            )
        }
    }

    private func mark(_ text: String, size: CGFloat, u: CGFloat) -> some View {
        Text(text)
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(Color(red: 241.0 / 255.0, green: 233.0 / 255.0, blue: 214.0 / 255.0))
            .padding(.horizontal, max(1.0 * u, 1.5))
            .padding(.vertical, max(0.3 * u, 0.5))
            .background(
                RoundedRectangle(cornerRadius: max(0.6 * u, 1), style: .continuous)
                    .fill(Color.black.opacity(0.45))
            )
    }

    private func mouth(u: CGFloat) -> some View {
        ZStack(alignment: .bottom) {
            WidgetCassetteMouthShape()
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.19), Color(white: 0.12)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            HStack(spacing: 0) {
                Circle()
                    .fill(Color(white: 0.03))
                    .frame(width: 4 * u, height: 4 * u)
                Spacer(minLength: 0)
                Capsule()
                    .fill(Color(red: 0.42, green: 0.28, blue: 0.18))
                    .frame(width: 14 * u, height: max(1.8 * u, 1.2))
                Spacer(minLength: 0)
                Circle()
                    .fill(Color(white: 0.03))
                    .frame(width: 4 * u, height: 4 * u)
            }
            .padding(.horizontal, 10 * u)
            .padding(.bottom, 2.4 * u)
        }
        .frame(width: 70 * u, height: 16 * u)
        .offset(x: 15 * u, y: 48 * u)
    }

    private func screw(size: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.62), Color(white: 0.36)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Rectangle()
                .fill(Color.black.opacity(0.55))
                .frame(width: size * 0.72, height: max(0.8, size * 0.12))
                .rotationEffect(.degrees(24))
            Rectangle()
                .fill(Color.black.opacity(0.55))
                .frame(width: size * 0.72, height: max(0.8, size * 0.12))
                .rotationEffect(.degrees(114))
        }
        .frame(width: size, height: size)
        .overlay(Circle().stroke(Color.black.opacity(0.30), lineWidth: 0.5))
    }

    private func sheen(u: CGFloat, width: CGFloat, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 3.2 * u, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [Color.white.opacity(0.10), Color.clear, Color.black.opacity(0.10)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .frame(width: width, height: height)
            .allowsHitTesting(false)
    }
}

private struct CassetteShellBase: View {
    let u: CGFloat
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: 3.2 * u, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [
                        Color(red: 0.20, green: 0.20, blue: 0.22),
                        Color(red: 0.145, green: 0.145, blue: 0.165),
                        Color(red: 0.115, green: 0.115, blue: 0.135)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .frame(width: width, height: height)
    }
}

// MARK: - Reel window

struct WidgetCassetteReelWindow: View {
    let u: CGFloat
    let progress: Double
    let isPlaying: Bool
    let reduceMotion: Bool

    var body: some View {
        let hubRadius: CGFloat = 4.6 * u
        let fullRadius: CGFloat = 17 * u
        let hubSize: CGFloat = 9.2 * u
        let p: Double = min(max(progress, 0), 1)
        let hubSq: CGFloat = hubRadius * hubRadius
        let fullSq: CGFloat = fullRadius * fullRadius
        let spread: CGFloat = fullSq - hubSq
        let leftRadius: CGFloat = sqrt(hubSq + spread * CGFloat(1 - p))
        let rightRadius: CGFloat = sqrt(hubSq + spread * CGFloat(p))
        return ZStack(alignment: .topLeading) {
            windowBackground
            pack(radius: leftRadius, x: 9 * u, y: 9 * u)
            pack(radius: rightRadius, x: 45 * u, y: 9 * u)
            spinningHub(size: hubSize, period: 2.2, x: 9 * u, y: 9 * u)
            spinningHub(size: hubSize, period: 2.6, x: 45 * u, y: 9 * u)
            windowGlass
        }
        .frame(width: 54 * u, height: 18 * u)
        .clipShape(RoundedRectangle(cornerRadius: 1.6 * u, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 1.6 * u, style: .continuous)
                .stroke(Color.black.opacity(0.65), lineWidth: max(0.8 * u, 0.6))
        )
    }

    private var windowBackground: some View {
        RoundedRectangle(cornerRadius: 1.6 * u, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [Color(red: 0.14, green: 0.12, blue: 0.11), Color(red: 0.07, green: 0.06, blue: 0.055)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .frame(width: 54 * u, height: 18 * u)
    }

    private var windowGlass: some View {
        RoundedRectangle(cornerRadius: 1.6 * u, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [Color.white.opacity(0.10), Color.clear, Color.black.opacity(0.18)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .frame(width: 54 * u, height: 18 * u)
            .allowsHitTesting(false)
    }

    private func pack(radius: CGFloat, x: CGFloat, y: CGFloat) -> some View {
        Circle()
            .fill(packGradient(u: u))
            .frame(width: radius * 2, height: radius * 2)
            .position(x: x, y: y)
    }

    private func spinningHub(size: CGFloat, period: TimeInterval, x: CGFloat, y: CGFloat) -> some View {
        hub(size: size)
            .frame(width: size, height: size)
            .prismVinylSpin(active: isPlaying && !reduceMotion, period: period)
            .position(x: x, y: y)
    }

    private func packGradient(u: CGFloat) -> RadialGradient {
        RadialGradient(
            colors: [
                Color(red: 0.32, green: 0.20, blue: 0.13),
                Color(red: 0.23, green: 0.14, blue: 0.09),
                Color(red: 0.16, green: 0.10, blue: 0.07)
            ],
            center: .center,
            startRadius: 0,
            endRadius: 17 * u
        )
    }

    private func hub(size: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(Color(red: 0.925, green: 0.92, blue: 0.90))
            ForEach(0..<6, id: \.self) { index in
                Capsule()
                    .fill(Color(red: 0.10, green: 0.09, blue: 0.10))
                    .frame(width: size * 0.13, height: size * 0.40)
                    .offset(y: -size * 0.24)
                    .rotationEffect(.degrees(Double(index) * 60))
            }
            Circle()
                .fill(Color(red: 0.10, green: 0.09, blue: 0.10))
                .frame(width: size * 0.30, height: size * 0.30)
        }
    }
}

struct WidgetCassetteMouthShape: Shape {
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

// MARK: - Widget view

struct PrismCassetteWidgetView: View {
    let entry: PrismNowPlayingEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var snapshot: PrismNowPlayingSnapshot? { entry.snapshot }
    private var hasTrack: Bool { snapshot?.hasTrack == true }
    private var isPlaying: Bool { snapshot?.showsPlaying == true }

    var body: some View {
        content
            .widgetURL(URL(string: "prism://player"))
            .containerBackground(for: .widget) {
                CassetteWidgetBackground(snapshot: snapshot)
            }
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .systemExtraLarge:
            extraLarge
        case .systemLarge:
            large
        case .systemMedium:
            medium
        default:
            small
        }
    }

    private func tape(width: CGFloat) -> some View {
        WidgetCassetteTapeView(
            snapshot: snapshot,
            width: width,
            isPlaying: isPlaying,
            reduceMotion: reduceMotion
        )
    }

    private func songLabel(titleFont: Font, artistFont: Font) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(hasTrack ? (snapshot?.title ?? "") : "Nothing playing")
                .font(titleFont)
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(hasTrack ? (snapshot?.artist ?? "") : "Open Prism to start listening")
                .font(artistFont)
                .foregroundStyle(.white.opacity(0.62))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
    }

    // MARK: Layouts

    private var small: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let pad: CGFloat = 10
            let tapeWidth = min(w - pad * 2, (h - 46) * 1.5625)
            VStack(spacing: 5) {
                Spacer(minLength: 0)
                tape(width: tapeWidth)
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    if let snapshot, snapshot.hasTrack {
                        WidgetProgressView(snapshot: snapshot, tint: .white.opacity(0.9))
                            .frame(height: 4)
                        VinylControlButton(
                            command: "playPause",
                            systemName: snapshot.showsPlaying ? "pause.fill" : "play.fill",
                            size: 12,
                            tint: .white,
                            enabled: true
                        )
                    } else {
                        Text("Open Prism to play")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
                .padding(.horizontal, 4)
            }
            .padding(.horizontal, pad)
            .padding(.vertical, 8)
            .frame(width: w, height: h)
        }
    }

    private var medium: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let pad: CGFloat = 10
            let tapeWidth = min((h - 18) * 1.5625, (w - pad * 2) * 0.62)
            HStack(alignment: .center, spacing: 10) {
                tape(width: tapeWidth)
                VStack(alignment: .leading, spacing: 4) {
                    songLabel(titleFont: .subheadline.weight(.semibold), artistFont: .caption2)
                    Spacer(minLength: 0)
                    if let snapshot, snapshot.hasTrack {
                        WidgetProgressWithTimes(snapshot: snapshot)
                        HStack(spacing: 4) {
                            Spacer(minLength: 0)
                            VinylControlsRow(snapshot: snapshot, playSize: 14, sideSize: 10, spacing: 2)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
            .padding(.horizontal, pad)
            .padding(.vertical, 9)
            .frame(width: w, height: h)
        }
    }

    private var large: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let pad: CGFloat = 12
            let tapeWidth = min(w - pad * 2, (h * 0.64) * 1.5625)
            VStack(spacing: 8) {
                Spacer(minLength: 0)
                tape(width: tapeWidth)
                Spacer(minLength: 0)
                if let snapshot, snapshot.hasTrack {
                    WidgetProgressWithTimes(snapshot: snapshot)
                    HStack(spacing: 8) {
                        Spacer(minLength: 0)
                        VinylControlsRow(snapshot: snapshot, playSize: 22, sideSize: 15, spacing: 8)
                        Spacer(minLength: 0)
                    }
                }
            }
            .padding(.horizontal, pad)
            .padding(.vertical, 12)
            .frame(width: w, height: h)
        }
    }

    private var extraLarge: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let tapeWidth = min((h - 28) * 1.5625, w * 0.62)
            HStack(alignment: .center, spacing: 16) {
                Spacer(minLength: 0)
                tape(width: tapeWidth)
                VStack(alignment: .leading, spacing: 8) {
                    songLabel(titleFont: .title.weight(.bold), artistFont: .headline)
                    Spacer(minLength: 0)
                    if let snapshot, snapshot.hasTrack {
                        WidgetProgressWithTimes(snapshot: snapshot)
                        HStack(spacing: 8) {
                            VinylControlsRow(snapshot: snapshot, playSize: 26, sideSize: 17, spacing: 10)
                            Spacer(minLength: 0)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(width: w, height: h)
        }
    }
}
