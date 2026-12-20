import AppIntents
import SwiftUI
import UIKit
import WidgetKit

@main
struct PrismWidgetBundle: WidgetBundle {
    var body: some Widget {
        PrismNowPlayingWidget()
    }
}

struct PrismNowPlayingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PrismNowPlayingWidget", provider: PrismNowPlayingProvider()) { entry in
            PrismNowPlayingWidgetView(entry: entry)
        }
        .configurationDisplayName("Now Playing")
        .description("What's playing in Prism with playback controls and colors from the cover.")
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .systemLarge,
            .systemExtraLarge,
            .accessoryRectangular,
            .accessoryCircular,
            .accessoryInline
        ])
    }
}

// MARK: - Timeline

struct PrismNowPlayingEntry: TimelineEntry {
    let date: Date
    let snapshot: PrismNowPlayingSnapshot?
}

struct PrismNowPlayingProvider: TimelineProvider {
    func placeholder(in context: Context) -> PrismNowPlayingEntry {
        PrismNowPlayingEntry(date: Date(), snapshot: .widgetSample)
    }

    func getSnapshot(in context: Context, completion: @escaping (PrismNowPlayingEntry) -> Void) {
        let stored = PrismWidgetStore.readSnapshot()
        let snapshot: PrismNowPlayingSnapshot?
        if context.isPreview {
            snapshot = stored ?? .widgetSample
        } else {
            snapshot = stored
        }
        completion(PrismNowPlayingEntry(date: Date(), snapshot: snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PrismNowPlayingEntry>) -> Void) {
        let snapshot = PrismWidgetStore.readSnapshot()
        let entry = PrismNowPlayingEntry(date: Date(), snapshot: snapshot)
        let policy: TimelineReloadPolicy
        if let interval = snapshot?.playingInterval {
            // Re-read at the end of the track in case the app went away meanwhile.
            policy = .after(interval.upperBound)
        } else {
            policy = .never
        }
        completion(Timeline(entries: [entry], policy: policy))
    }
}

// MARK: - Snapshot helpers

extension PrismNowPlayingSnapshot {
    static var widgetSample: PrismNowPlayingSnapshot {
        PrismNowPlayingSnapshot(
            trackId: "sample",
            title: "Chasing Cars",
            artist: "Snow Patrol",
            album: "Eyes Open",
            isPlaying: true,
            position: 42,
            duration: 268,
            updatedAt: Date().timeIntervalSince1970,
            canGoPrevious: true,
            canGoNext: true,
            isLiked: false,
            artworkFile: nil,
            palettePrimaryARGB: 0xFF7C5CFF,
            paletteSecondaryARGB: 0xFFE86FA6,
            paletteAverageARGB: 0xFF2A2438
        )
    }

    var artworkImage: UIImage? {
        guard let url = PrismWidgetStore.artworkURL(fileName: artworkFile) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }

    var primaryColor: Color {
        palettePrimaryARGB.map { Color(argb: $0) } ?? Color(red: 0.49, green: 0.36, blue: 1.0)
    }

    var secondaryColor: Color {
        paletteSecondaryARGB.map { Color(argb: $0) } ?? Color(red: 0.91, green: 0.44, blue: 0.65)
    }

    var averageColor: Color {
        paletteAverageARGB.map { Color(argb: $0) } ?? Color(red: 0.16, green: 0.14, blue: 0.22)
    }
}

extension Color {
    init(argb: UInt32) {
        self.init(
            .sRGB,
            red: Double((argb >> 16) & 0xFF) / 255.0,
            green: Double((argb >> 8) & 0xFF) / 255.0,
            blue: Double(argb & 0xFF) / 255.0,
            opacity: 1.0
        )
    }
}

private extension WidgetFamily {
    var isAccessory: Bool {
        self == .accessoryCircular || self == .accessoryRectangular || self == .accessoryInline
    }
}

// MARK: - Dynamic background

struct WidgetDynamicBackground: View {
    let snapshot: PrismNowPlayingSnapshot?

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                LinearGradient(
                    colors: dynamicGradient,
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                if let image = snapshot?.artworkImage {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width * 1.25, height: proxy.size.height * 1.25)
                        .blur(radius: 20)
                        .opacity(0.72)
                } else {
                    Circle()
                        .fill((snapshot?.primaryColor ?? Color(red: 0.49, green: 0.36, blue: 1.0)).opacity(0.55))
                        .frame(width: proxy.size.width * 0.8, height: proxy.size.width * 0.8)
                        .blur(radius: 30)
                        .offset(x: -proxy.size.width * 0.2, y: -proxy.size.height * 0.22)
                    Circle()
                        .fill((snapshot?.secondaryColor ?? Color(red: 0.91, green: 0.44, blue: 0.65)).opacity(0.5))
                        .frame(width: proxy.size.width * 0.75, height: proxy.size.width * 0.75)
                        .blur(radius: 30)
                        .offset(x: proxy.size.width * 0.24, y: proxy.size.height * 0.24)
                }
                LinearGradient(
                    colors: [Color.black.opacity(0.20), Color.black.opacity(0.66)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
    }

    private var dynamicGradient: [Color] {
        let primary = snapshot?.primaryColor ?? Color(red: 0.49, green: 0.36, blue: 1.0)
        let secondary = snapshot?.secondaryColor ?? Color(red: 0.91, green: 0.44, blue: 0.65)
        let average = snapshot?.averageColor ?? Color(red: 0.16, green: 0.14, blue: 0.22)
        return [primary, secondary, average]
    }
}

// MARK: - Controls

struct WidgetControlButton: View {
    let command: String
    let systemName: String
    let size: CGFloat
    let tint: Color
    var prominent = false
    let enabled: Bool

    var body: some View {
        Button(intent: PrismPlaybackIntent(command: command)) {
            Image(systemName: systemName)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: max(size + 24, 40), height: max(size + 24, 40))
                .background(Circle().fill(Color.white.opacity(prominent ? 0.24 : 0.13)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
    }
}

struct WidgetControlsRow: View {
    let snapshot: PrismNowPlayingSnapshot
    var playSize: CGFloat = 18
    var sideSize: CGFloat = 13
    var showLike = false
    var spacing: CGFloat = 8

    var body: some View {
        let enabled = snapshot.hasTrack
        HStack(spacing: spacing) {
            WidgetControlButton(
                command: "previous",
                systemName: "backward.fill",
                size: sideSize,
                tint: .white,
                enabled: enabled
            )
            WidgetControlButton(
                command: "playPause",
                systemName: snapshot.showsPlaying ? "pause.fill" : "play.fill",
                size: playSize,
                tint: .white,
                prominent: true,
                enabled: enabled
            )
            WidgetControlButton(
                command: "next",
                systemName: "forward.fill",
                size: sideSize,
                tint: .white,
                enabled: enabled
            )
            if showLike {
                WidgetControlButton(
                    command: "toggleLike",
                    systemName: snapshot.isLiked ? "heart.fill" : "heart",
                    size: sideSize,
                    tint: snapshot.isLiked ? Color(red: 1.0, green: 0.42, blue: 0.62) : .white,
                    enabled: enabled
                )
            }
        }
    }
}

// MARK: - Progress

struct WidgetProgressView: View {
    let snapshot: PrismNowPlayingSnapshot
    var tint: Color = .white

    var body: some View {
        Group {
            if let interval = snapshot.playingInterval {
                ProgressView(
                    timerInterval: interval,
                    countsDown: false,
                    label: { EmptyView() },
                    currentValueLabel: { EmptyView() }
                )
            } else {
                ProgressView(value: snapshot.progress)
            }
        }
        .progressViewStyle(.linear)
        .tint(tint)
    }
}

struct WidgetProgressWithTimes: View {
    let snapshot: PrismNowPlayingSnapshot

    var body: some View {
        VStack(spacing: 2) {
            WidgetProgressView(snapshot: snapshot)
            HStack {
                if let interval = snapshot.playingInterval {
                    Text(timerInterval: interval, countsDown: false)
                } else {
                    Text(Self.formatTime(snapshot.clampedPosition))
                }
                Spacer(minLength: 4)
                Text(Self.formatTime(snapshot.duration))
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.white.opacity(0.72))
        }
    }

    static func formatTime(_ seconds: Double) -> String {
        let total = max(Int(seconds.rounded(.down)), 0)
        if total >= 3600 {
            return String(format: "%d:%02d:%02d", total / 3600, (total / 60) % 60, total % 60)
        }
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

// MARK: - Views

struct PrismNowPlayingWidgetView: View {
    let entry: PrismNowPlayingEntry
    @Environment(\.widgetFamily) private var family

    private var snapshot: PrismNowPlayingSnapshot? { entry.snapshot }
    private var hasTrack: Bool { snapshot?.hasTrack == true }

    var body: some View {
        content
            .widgetURL(URL(string: "prism://player"))
            .containerBackground(for: .widget) {
                if family.isAccessory {
                    Color.clear
                } else {
                    WidgetDynamicBackground(snapshot: snapshot)
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryCircular:
            accessoryCircular
        case .accessoryRectangular:
            accessoryRectangular
        case .accessoryInline:
            accessoryInline
        case .systemExtraLarge:
            extraLarge
        case .systemMedium:
            medium
        case .systemLarge:
            large
        default:
            small
        }
    }

    // MARK: Home Screen widgets

    private var small: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .top, spacing: 8) {
                if let image = snapshot?.artworkImage {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 42, height: 42)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(hasTrack ? (snapshot?.title ?? "") : "Nothing playing")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(hasTrack ? (snapshot?.artist ?? "") : "Tap to open Prism")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Spacer(minLength: 0)
            if let snapshot, snapshot.hasTrack {
                WidgetProgressView(snapshot: snapshot)
                WidgetControlsRow(snapshot: snapshot, playSize: 16, sideSize: 11, spacing: 6)
            } else {
                Text("Open Prism to start listening.")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.78))
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var medium: some View {
        HStack(alignment: .center, spacing: 10) {
            cover(size: 108, cornerRadius: 16)
            VStack(alignment: .leading, spacing: 6) {
                songTitleBlock(alignment: .leading)
                Spacer(minLength: 0)
                if let snapshot, snapshot.hasTrack {
                    WidgetProgressWithTimes(snapshot: snapshot)
                    WidgetControlsRow(snapshot: snapshot, playSize: 17, sideSize: 12, showLike: true, spacing: 4)
                } else {
                    Text("Open Prism to start listening.")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.78))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 16) {
                cover(size: 156, cornerRadius: 20)
                songTitleBlock(alignment: .leading, titleFont: .title2, subtitleFont: .headline)
            }
            if let snapshot, snapshot.hasTrack {
                WidgetProgressWithTimes(snapshot: snapshot)
                Spacer(minLength: 0)
                HStack {
                    Spacer()
                    WidgetControlsRow(snapshot: snapshot, playSize: 28, sideSize: 19, showLike: true, spacing: 12)
                    Spacer()
                }
            } else {
                Spacer(minLength: 0)
                Text("Open Prism to start listening.")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.78))
                    .frame(maxWidth: .infinity, alignment: .center)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var extraLarge: some View {
        HStack(alignment: .center, spacing: 24) {
            cover(size: 220, cornerRadius: 24)
            VStack(alignment: .leading, spacing: 12) {
                songTitleBlock(alignment: .leading, titleFont: .title, subtitleFont: .headline)
                Spacer(minLength: 0)
                if let snapshot, snapshot.hasTrack {
                    WidgetProgressWithTimes(snapshot: snapshot)
                    WidgetControlsRow(snapshot: snapshot, playSize: 34, sideSize: 23, showLike: true, spacing: 14)
                } else {
                    Text("Open Prism to start listening.")
                        .font(.headline)
                        .foregroundStyle(.white.opacity(0.78))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func cover(size: CGFloat, cornerRadius: CGFloat) -> some View {
        if let image = snapshot?.artworkImage {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .shadow(color: .black.opacity(0.45), radius: 10, y: 5)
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
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
        }
    }

    private func songTitleBlock(
        alignment: HorizontalAlignment,
        titleFont: Font = .headline,
        subtitleFont: Font = .subheadline
    ) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(hasTrack ? (snapshot?.title ?? "") : "Nothing playing")
                .font(titleFont.weight(.bold))
                .foregroundStyle(.white)
                .lineLimit(2)
            Text(hasTrack ? subtitleLine : "Tap to open Prism")
                .font(subtitleFont)
                .foregroundStyle(.white.opacity(0.80))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: alignment == .leading ? .leading : .center)
    }

    private var subtitleLine: String {
        guard let snapshot else { return "" }
        if let album = snapshot.album, !album.isEmpty {
            return "\(snapshot.artist) — \(album)"
        }
        return snapshot.artist
    }

    // MARK: Lock Screen widgets

    private var accessoryCircular: some View {
        ZStack {
            AccessoryWidgetBackground()
            if let snapshot, snapshot.hasTrack {
                Button(intent: PrismPlaybackIntent(command: "playPause")) {
                    Image(systemName: snapshot.showsPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .widgetAccentable()
                }
                .buttonStyle(.plain)
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: 18, weight: .semibold))
                    .widgetAccentable()
            }
        }
    }

    private var accessoryRectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(hasTrack ? (snapshot?.title ?? "") : "Prism")
                .font(.headline)
                .lineLimit(1)
                .widgetAccentable()
            if hasTrack, let snapshot {
                Text(snapshot.artist)
                    .font(.caption)
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
                WidgetProgressView(snapshot: snapshot, tint: .primary)
            } else {
                Text("Nothing playing")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var accessoryInline: some View {
        Label {
            Text(hasTrack ? (snapshot?.title ?? "Prism") : "Prism · Nothing playing")
        } icon: {
            Image(systemName: snapshot?.showsPlaying == true ? "play.fill" : "music.note")
        }
    }
}
