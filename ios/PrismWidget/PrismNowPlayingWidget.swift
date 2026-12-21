import AppIntents
import SwiftUI
import UIKit
import WidgetKit

@main
struct PrismWidgetBundle: WidgetBundle {
    var body: some Widget {
        PrismNowPlayingWidget()
        PrismVinylWidget()
        PrismCassetteWidget()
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

extension PrismWidgetShape {
    func artworkShape(size: CGFloat) -> AnyShape {
        switch self {
        case .rounded:
            return AnyShape(RoundedRectangle(cornerRadius: max(size * 0.16, 8), style: .continuous))
        case .circle:
            return AnyShape(Circle())
        case .square:
            return AnyShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        case .pill:
            return AnyShape(RoundedRectangle(cornerRadius: size * 0.32, style: .continuous))
        }
    }

    func controlShape() -> AnyShape {
        switch self {
        case .circle, .rounded:
            return AnyShape(Circle())
        case .square:
            return AnyShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        case .pill:
            return AnyShape(Capsule())
        }
    }

    func controlSize(for iconSize: CGFloat) -> CGSize {
        if self == .pill {
            return CGSize(width: max(iconSize + 26, 42), height: max(iconSize + 16, 34))
        }
        let side = max(iconSize + 24, 40)
        return CGSize(width: side, height: side)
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

struct WidgetArtworkBackground: View {
    let snapshot: PrismNowPlayingSnapshot?

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                if let image = snapshot?.artworkImage {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                } else {
                    LinearGradient(
                        colors: [
                            snapshot?.primaryColor ?? Color(red: 0.49, green: 0.36, blue: 1.0),
                            snapshot?.secondaryColor ?? Color(red: 0.91, green: 0.44, blue: 0.65)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
                LinearGradient(
                    colors: [
                        Color.black.opacity(0.16),
                        Color.black.opacity(0.42),
                        Color.black.opacity(0.82)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
    }
}

// MARK: - Controls

struct WidgetControlButton: View {
    let command: String
    let systemName: String
    let size: CGFloat
    let tint: Color
    var prominent = false
    var shape: PrismWidgetShape = .rounded
    let enabled: Bool

    var body: some View {
        let controlShape = shape.controlShape()
        let frame = shape.controlSize(for: size)
        Button(intent: PrismPlaybackIntent(command: command)) {
            Image(systemName: systemName)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: frame.width, height: frame.height)
                .background(controlShape.fill(Color.white.opacity(prominent ? 0.24 : 0.13)))
                .contentShape(controlShape)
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
    var shape: PrismWidgetShape = .rounded

    var body: some View {
        let enabled = snapshot.hasTrack
        HStack(spacing: spacing) {
            WidgetControlButton(
                command: "previous",
                systemName: "backward.fill",
                size: sideSize,
                tint: .white,
                shape: shape,
                enabled: enabled
            )
            WidgetControlButton(
                command: "playPause",
                systemName: snapshot.showsPlaying ? "pause.fill" : "play.fill",
                size: playSize,
                tint: .white,
                prominent: true,
                shape: shape,
                enabled: enabled
            )
            WidgetControlButton(
                command: "next",
                systemName: "forward.fill",
                size: sideSize,
                tint: .white,
                shape: shape,
                enabled: enabled
            )
            if showLike {
                WidgetControlButton(
                    command: "toggleLike",
                    systemName: snapshot.isLiked ? "heart.fill" : "heart",
                    size: sideSize,
                    tint: snapshot.isLiked ? Color(red: 1.0, green: 0.42, blue: 0.62) : .white,
                    shape: shape,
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
    private var layout: PrismWidgetLayout { snapshot?.resolvedWidgetLayout ?? .full }
    private var shape: PrismWidgetShape { snapshot?.resolvedWidgetShape ?? .rounded }

    var body: some View {
        content
            .widgetURL(URL(string: "prism://player"))
            .containerBackground(for: .widget) {
                if family.isAccessory {
                    Color.clear
                } else if layout == .artwork {
                    WidgetArtworkBackground(snapshot: snapshot)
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
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let compact = layout == .compact
            let artwork = layout == .artwork
            let coverSize = min(max(min(w, h) * (compact ? 0.38 : 0.32), 38), compact ? 58 : 50)
            let play = min(max(w * (compact ? 0.125 : 0.105), 16), compact ? 24 : 20)
            let side = min(max(w * (compact ? 0.09 : 0.078), 11), compact ? 17 : 15)
            VStack(alignment: .leading, spacing: compact ? 4 : 5) {
                if !artwork {
                    HStack(alignment: .top, spacing: 8) {
                        cover(size: coverSize)
                        VStack(alignment: .leading, spacing: 1) {
                            titleText(font: .subheadline.weight(.bold))
                            if !compact {
                                subtitleText(font: .caption2)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                Spacer(minLength: 0)
                if let snapshot, snapshot.hasTrack {
                    if artwork {
                        VStack(alignment: .leading, spacing: 1) {
                            titleText(font: compact ? .subheadline.weight(.bold) : .headline.weight(.bold))
                            if !compact {
                                subtitleText(font: .caption2)
                            }
                        }
                    }
                    WidgetProgressView(snapshot: snapshot)
                    WidgetControlsRow(
                        snapshot: snapshot,
                        playSize: play,
                        sideSize: side,
                        spacing: compact ? 4 : 6,
                        shape: shape
                    )
                } else {
                    Text("Open Prism to start listening.")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(2)
                }
            }
            .frame(width: w, height: h, alignment: .topLeading)
        }
    }

    private var medium: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let compact = layout == .compact
            let artwork = layout == .artwork
            let coverSize = min(max(min(h * 0.88, w * 0.34), 84), 120)
            let play = min(max(w * (compact ? 0.075 : 0.06), 17), compact ? 24 : 21)
            let side = min(max(w * (compact ? 0.052 : 0.045), 12), compact ? 17 : 15)
            HStack(alignment: .center, spacing: artwork ? 0 : (compact ? 12 : 10)) {
                if !artwork {
                    cover(size: coverSize)
                }
                VStack(alignment: .leading, spacing: compact ? 4 : 6) {
                    songTitleBlock(
                        alignment: .leading,
                        showSubtitle: !compact,
                        titleFont: compact ? .title3 : .headline,
                        subtitleFont: .subheadline
                    )
                    Spacer(minLength: 0)
                    if let snapshot, snapshot.hasTrack {
                        if compact {
                            WidgetProgressView(snapshot: snapshot)
                        } else {
                            WidgetProgressWithTimes(snapshot: snapshot)
                        }
                        WidgetControlsRow(
                            snapshot: snapshot,
                            playSize: play,
                            sideSize: side,
                            showLike: true,
                            spacing: compact ? 6 : 4,
                            shape: shape
                        )
                    } else {
                        Text("Open Prism to start listening.")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.78))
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
            let compact = layout == .compact
            let artwork = layout == .artwork
            let coverSize = min(max(min(w * 0.56, h * 0.50), 110), 188)
            let play = min(max(w * (compact ? 0.11 : 0.095), 26), compact ? 38 : 34)
            let side = min(max(w * (compact ? 0.075 : 0.065), 18), compact ? 27 : 24)
            VStack(alignment: .leading, spacing: compact ? 8 : 12) {
                if artwork {
                    Spacer(minLength: 0)
                    songTitleBlock(
                        alignment: .leading,
                        showSubtitle: true,
                        titleFont: .title2,
                        subtitleFont: .headline
                    )
                } else {
                    HStack(alignment: .center, spacing: 16) {
                        cover(size: coverSize)
                        songTitleBlock(
                            alignment: .leading,
                            showSubtitle: !compact,
                            titleFont: .title2,
                            subtitleFont: .headline
                        )
                    }
                }
                if let snapshot, snapshot.hasTrack {
                    if compact {
                        WidgetProgressView(snapshot: snapshot)
                    } else {
                        WidgetProgressWithTimes(snapshot: snapshot)
                    }
                    Spacer(minLength: 0)
                    HStack {
                        Spacer()
                        WidgetControlsRow(
                            snapshot: snapshot,
                            playSize: play,
                            sideSize: side,
                            showLike: true,
                            spacing: compact ? 14 : 12,
                            shape: shape
                        )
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
            .frame(width: w, height: h, alignment: .topLeading)
        }
    }

    private var extraLarge: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let compact = layout == .compact
            let artwork = layout == .artwork
            let coverSize = min(max(min(w * 0.36, h * 0.78), 160), 250)
            let play = min(max(w * 0.055, 32), compact ? 46 : 42)
            let side = min(max(w * 0.04, 23), compact ? 34 : 30)
            HStack(alignment: .center, spacing: artwork ? 0 : 24) {
                if !artwork {
                    cover(size: coverSize)
                }
                VStack(alignment: .leading, spacing: compact ? 10 : 12) {
                    songTitleBlock(
                        alignment: .leading,
                        showSubtitle: !compact || artwork,
                        titleFont: artwork ? .largeTitle : .title,
                        subtitleFont: .headline
                    )
                    Spacer(minLength: 0)
                    if let snapshot, snapshot.hasTrack {
                        if compact {
                            WidgetProgressView(snapshot: snapshot)
                        } else {
                            WidgetProgressWithTimes(snapshot: snapshot)
                        }
                        WidgetControlsRow(
                            snapshot: snapshot,
                            playSize: play,
                            sideSize: side,
                            showLike: true,
                            spacing: compact ? 16 : 14,
                            shape: shape
                        )
                    } else {
                        Text("Open Prism to start listening.")
                            .font(.headline)
                            .foregroundStyle(.white.opacity(0.78))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
            .frame(width: w, height: h)
        }
    }

    @ViewBuilder
    private func cover(size: CGFloat) -> some View {
        let clipShape = shape.artworkShape(size: size)
        if let image = snapshot?.artworkImage {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(clipShape)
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
            .clipShape(clipShape)
            .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
        }
    }

    private func titleText(font: Font) -> some View {
        Text(hasTrack ? (snapshot?.title ?? "") : "Nothing playing")
            .font(font)
            .foregroundStyle(.white)
            .lineLimit(2)
            .minimumScaleFactor(0.82)
    }

    private func subtitleText(font: Font) -> some View {
        Text(hasTrack ? subtitleLine : "Tap to open Prism")
            .font(font)
            .foregroundStyle(.white.opacity(0.80))
            .lineLimit(1)
    }

    private func songTitleBlock(
        alignment: HorizontalAlignment,
        showSubtitle: Bool = true,
        titleFont: Font = .headline,
        subtitleFont: Font = .subheadline
    ) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            titleText(font: titleFont.weight(.bold))
            if showSubtitle {
                subtitleText(font: subtitleFont)
            }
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
