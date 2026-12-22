import AppIntents
import SwiftUI
import UIKit
import WidgetKit

/// Widget families shared by the Vinyl and Cassette music widgets so both can be added at the
/// same size and stacked together on the Home Screen.
let prismMusicWidgetFamilies: [WidgetFamily] = [
    .systemSmall,
    .systemMedium,
    .systemLarge,
    .systemExtraLarge
]

/// Turntable-style Now Playing widget: album cover on the left, a spinning vinyl record with
/// tonearm on the right, and song info + transport controls along the bottom.
struct PrismVinylWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PrismVinylWidget", provider: PrismNowPlayingProvider()) { entry in
            PrismVinylWidgetView(entry: entry)
        }
        .configurationDisplayName("Vinyl")
        .description("A spinning vinyl record with your cover, tonearm and playback controls.")
        .supportedFamilies(prismMusicWidgetFamilies)
    }
}

// MARK: - Background

struct VinylWidgetBackground: View {
    let snapshot: PrismNowPlayingSnapshot?

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color(red: 0.055, green: 0.055, blue: 0.062)
                if let image = snapshot?.artworkImage {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width * 1.35, height: proxy.size.height * 1.35)
                        .blur(radius: 28)
                        .opacity(0.32)
                }
                RadialGradient(
                    colors: [
                        (snapshot?.primaryColor ?? Color(red: 0.49, green: 0.36, blue: 1.0)).opacity(0.34),
                        Color.clear
                    ],
                    center: .topTrailing,
                    startRadius: 0,
                    endRadius: max(proxy.size.width, proxy.size.height) * 0.85
                )
                RadialGradient(
                    colors: [
                        (snapshot?.secondaryColor ?? Color(red: 0.91, green: 0.44, blue: 0.65)).opacity(0.18),
                        Color.clear
                    ],
                    center: .bottomLeading,
                    startRadius: 0,
                    endRadius: max(proxy.size.width, proxy.size.height) * 0.8
                )
                LinearGradient(
                    colors: [Color.black.opacity(0.12), Color.black.opacity(0.58)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
    }
}

// MARK: - Vinyl record

struct VinylRecordView: View {
    let snapshot: PrismNowPlayingSnapshot?
    let size: CGFloat
    let isSpinning: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color(white: 0.17),
                            Color(white: 0.07),
                            Color(white: 0.12),
                            Color(white: 0.045)
                        ],
                        center: .center,
                        startRadius: size * 0.15,
                        endRadius: size * 0.52
                    )
                )
            ForEach(0..<9, id: \.self) { index in
                let fraction = 0.42 + CGFloat(index) * 0.058
                Circle()
                    .stroke(
                        Color.white.opacity(index % 2 == 0 ? 0.08 : 0.045),
                        lineWidth: max(size * 0.004, 0.6)
                    )
                    .frame(width: size * fraction, height: size * fraction)
            }
            // Asymmetric light reflections so the spin reads even over a dark label.
            Circle()
                .fill(
                    AngularGradient(
                        gradient: Gradient(stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: Color.white.opacity(0.17), location: 0.08),
                            .init(color: .clear, location: 0.17),
                            .init(color: .clear, location: 0.50),
                            .init(color: Color.white.opacity(0.11), location: 0.58),
                            .init(color: .clear, location: 0.67),
                            .init(color: .clear, location: 1.0)
                        ]),
                        center: .center
                    )
                )
                .blendMode(.screen)
            label
                .frame(width: size * 0.40, height: size * 0.40)
                .clipShape(Circle())
                .overlay(Circle().stroke(Color.white.opacity(0.20), lineWidth: max(size * 0.008, 0.8)))
            Circle()
                .fill(Color(white: 0.055))
                .frame(width: max(size * 0.055, 3), height: max(size * 0.055, 3))
                .overlay(Circle().stroke(Color.white.opacity(0.28), lineWidth: 0.6))
        }
        .frame(width: size, height: size)
        .overlay(Circle().stroke(Color.white.opacity(0.09), lineWidth: 1))
        .shadow(color: .black.opacity(0.65), radius: size * 0.07, x: 0, y: size * 0.045)
        .prismVinylSpin(active: isSpinning)
    }

    @ViewBuilder
    private var label: some View {
        if let image = snapshot?.artworkImage {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
        } else {
            LinearGradient(
                colors: [
                    snapshot?.primaryColor ?? Color(red: 0.49, green: 0.36, blue: 1.0),
                    snapshot?.secondaryColor ?? Color(red: 0.91, green: 0.44, blue: 0.65)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .overlay(
                Image(systemName: "music.note")
                    .font(.system(size: max(size * 0.13, 8), weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
            )
        }
    }
}

// MARK: - Tonearm

struct VinylTonearmView: View {
    let recordSize: CGFloat
    let isPlaying: Bool

    var body: some View {
        let r = max(recordSize, 1)
        let armLength = r * 0.60
        let headWidth = r * 0.16
        let headHeight = r * 0.11
        let pivotDiameter = r * 0.16
        let stylusHeight = r * 0.05
        let frameWidth = r * 0.30
        let frameHeight = armLength + r * 0.12
        let corner = r * 0.022

        ZStack(alignment: .top) {
            // Counterweight behind the pivot
            RoundedRectangle(cornerRadius: r * 0.03, style: .continuous)
                .fill(Color(white: 0.18))
                .frame(width: r * 0.12, height: r * 0.07)
                .overlay(
                    RoundedRectangle(cornerRadius: r * 0.03, style: .continuous)
                        .stroke(Color.white.opacity(0.18), lineWidth: 0.7)
                )
                .offset(y: -r * 0.08)

            // Arm tube from the pivot down to the cartridge
            Capsule()
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.90), Color(white: 0.56), Color(white: 0.34)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(width: max(r * 0.045, 2.6), height: armLength)
                .shadow(color: .black.opacity(0.35), radius: r * 0.012, x: r * 0.012, y: 0)

            // Headshell / cartridge and stylus at the end of the arm
            VStack(spacing: 0) {
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(white: 0.28), Color(white: 0.10)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: headWidth, height: headHeight)
                    .overlay(
                        RoundedRectangle(cornerRadius: corner, style: .continuous)
                            .stroke(Color.white.opacity(0.28), lineWidth: 0.8)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: max(r * 0.008, 1), style: .continuous)
                            .fill(Color.white.opacity(0.16))
                            .frame(width: max(headWidth * 0.62, 3), height: max(headHeight * 0.20, 1.5))
                            .offset(y: -headHeight * 0.14)
                    )
                Capsule()
                    .fill(Color(white: 0.82))
                    .frame(width: max(r * 0.022, 1.6), height: stylusHeight)
            }
            .offset(y: armLength - r * 0.045)

            // Pivot bearing, centered on the frame's top edge (the rotation anchor)
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color(white: 0.62), Color(white: 0.26)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Circle()
                    .strokeBorder(Color.white.opacity(0.30), lineWidth: 0.8)
                Circle()
                    .fill(Color(white: 0.08))
                    .frame(width: pivotDiameter * 0.42, height: pivotDiameter * 0.42)
            }
            .frame(width: pivotDiameter, height: pivotDiameter)
            .offset(y: -pivotDiameter * 0.5)
            .shadow(color: .black.opacity(0.45), radius: r * 0.02, x: 0, y: r * 0.012)
        }
        .frame(width: frameWidth, height: frameHeight, alignment: .top)
        // Swings onto the record while playing and rests outside it when paused.
        .rotationEffect(.degrees(isPlaying ? 14 : -5), anchor: .top)
        .animation(.spring(response: 0.55, dampingFraction: 0.78), value: isPlaying)
    }
}

/// Record with the tonearm pivoting at its upper trailing edge.
struct VinylTurntableView: View {
    let snapshot: PrismNowPlayingSnapshot?
    let recordSize: CGFloat
    let isPlaying: Bool

    var body: some View {
        let r = max(recordSize, 1)
        let pivotX = r * 1.06
        let pivotY = r * 0.10
        let armWidth = r * 0.30
        ZStack(alignment: .topLeading) {
            VinylRecordView(snapshot: snapshot, size: r, isSpinning: isPlaying)
            VinylTonearmView(recordSize: r, isPlaying: isPlaying)
                .offset(x: pivotX - armWidth / 2, y: pivotY)
        }
        .frame(width: r * 1.28, height: r, alignment: .topLeading)
    }
}

// MARK: - Controls

struct VinylControlButton: View {
    let command: String
    let systemName: String
    let size: CGFloat
    let tint: Color
    let enabled: Bool

    var body: some View {
        Button(intent: PrismPlaybackIntent(command: command)) {
            Image(systemName: systemName)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: max(size + 16, 30), height: max(size + 16, 30))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
    }
}

struct VinylControlsRow: View {
    let snapshot: PrismNowPlayingSnapshot
    var playSize: CGFloat = 18
    var sideSize: CGFloat = 12
    var spacing: CGFloat = 4

    var body: some View {
        let enabled = snapshot.hasTrack
        HStack(spacing: spacing) {
            VinylControlButton(
                command: "previous",
                systemName: "backward.end.fill",
                size: sideSize,
                tint: .white.opacity(0.92),
                enabled: enabled
            )
            VinylControlButton(
                command: "playPause",
                systemName: snapshot.showsPlaying ? "pause.fill" : "play.fill",
                size: playSize,
                tint: .white,
                enabled: enabled
            )
            VinylControlButton(
                command: "next",
                systemName: "forward.end.fill",
                size: sideSize,
                tint: .white.opacity(0.92),
                enabled: enabled
            )
        }
    }
}

// MARK: - Widget view

struct PrismVinylWidgetView: View {
    let entry: PrismNowPlayingEntry
    @Environment(\.widgetFamily) private var family

    private var snapshot: PrismNowPlayingSnapshot? { entry.snapshot }
    private var hasTrack: Bool { snapshot?.hasTrack == true }
    private var isSpinning: Bool { snapshot?.showsPlaying == true }

    var body: some View {
        content
            .widgetURL(URL(string: "prism://player"))
            .containerBackground(for: .widget) {
                VinylWidgetBackground(snapshot: snapshot)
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

    // MARK: Layouts

    private var small: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let record = min(w * 0.72, h * 0.66)
            VStack(spacing: 2) {
                VinylTurntableView(snapshot: snapshot, recordSize: record, isPlaying: isSpinning)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .frame(height: record, alignment: .center)
                Spacer(minLength: 0)
                HStack(alignment: .center, spacing: 6) {
                    songLabel(titleFont: .caption.weight(.semibold), artistFont: .caption2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let snapshot, snapshot.hasTrack {
                        VinylControlButton(
                            command: "playPause",
                            systemName: snapshot.showsPlaying ? "pause.fill" : "play.fill",
                            size: 14,
                            tint: .white,
                            enabled: true
                        )
                    }
                }
            }
            .frame(width: w, height: h, alignment: .topLeading)
        }
    }

    private var medium: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let cover = min(h * 0.96, w * 0.40)
            // Match the reference turntable: the record is about 70% of the cover and sits
            // in the upper right, with title/artist and controls on one row underneath.
            let record = min(cover * 0.71, h * 0.68)
            HStack(alignment: .center, spacing: 12) {
                coverTile(size: cover)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        VinylTurntableView(snapshot: snapshot, recordSize: record, isPlaying: isSpinning)
                            .frame(height: record)
                        Spacer(minLength: 0)
                    }
                    Spacer(minLength: 0)
                    HStack(alignment: .center, spacing: 4) {
                        songLabel(titleFont: .subheadline.weight(.semibold), artistFont: .caption2)
                        Spacer(minLength: 0)
                        if let snapshot, snapshot.hasTrack {
                            VinylControlsRow(snapshot: snapshot, playSize: 15, sideSize: 10, spacing: 0)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
            .frame(width: w, height: h)
        }
    }

    private var large: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let cover = min(w * 0.44, h * 0.44)
            let record = min(w * 0.38, h * 0.38)
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 12) {
                    coverTile(size: cover, cornerRadius: 14)
                    Spacer(minLength: 0)
                    VinylTurntableView(snapshot: snapshot, recordSize: record, isPlaying: isSpinning)
                        .frame(height: record)
                }
                Spacer(minLength: 0)
                songLabel(titleFont: .title3.weight(.bold), artistFont: .subheadline)
                if let snapshot, snapshot.hasTrack {
                    WidgetProgressWithTimes(snapshot: snapshot)
                    HStack(spacing: 8) {
                        Spacer(minLength: 0)
                        VinylControlsRow(snapshot: snapshot, playSize: 24, sideSize: 16, spacing: 10)
                        Spacer(minLength: 0)
                    }
                }
            }
            .frame(width: w, height: h, alignment: .topLeading)
        }
    }

    private var extraLarge: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let cover = min(h * 0.94, w * 0.44)
            let record = min(cover * 0.71, h * 0.68)
            HStack(alignment: .center, spacing: 24) {
                coverTile(size: cover, cornerRadius: 18)
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        VinylTurntableView(snapshot: snapshot, recordSize: record, isPlaying: isSpinning)
                            .frame(height: record)
                    }
                    Spacer(minLength: 0)
                    HStack(alignment: .bottom, spacing: 12) {
                        songLabel(titleFont: .title.weight(.bold), artistFont: .headline)
                        Spacer(minLength: 0)
                        if let snapshot, snapshot.hasTrack {
                            VinylControlsRow(snapshot: snapshot, playSize: 28, sideSize: 18, spacing: 12)
                        }
                    }
                    if let snapshot, snapshot.hasTrack {
                        WidgetProgressView(snapshot: snapshot)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
            .frame(width: w, height: h)
        }
    }

    // MARK: Pieces

    @ViewBuilder
    private func coverTile(size: CGFloat, cornerRadius: CGFloat? = nil) -> some View {
        let radius = cornerRadius ?? max(size * 0.07, 8)
        if let image = snapshot?.artworkImage {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .stroke(Color.white.opacity(0.12), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.55), radius: 12, x: 0, y: 8)
        } else {
            ZStack {
                LinearGradient(
                    colors: [
                        snapshot?.primaryColor ?? Color(red: 0.49, green: 0.36, blue: 1.0),
                        snapshot?.secondaryColor ?? Color(red: 0.91, green: 0.44, blue: 0.65)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.34, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(Color.white.opacity(0.12), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.5), radius: 10, x: 0, y: 6)
        }
    }

    private func songLabel(titleFont: Font, artistFont: Font) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(hasTrack ? (snapshot?.title ?? "") : "Nothing playing")
                .font(titleFont)
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(hasTrack ? (snapshot?.artist ?? "") : "Open Prism to start listening")
                .font(artistFont)
                .foregroundStyle(.white.opacity(0.62))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }
}
