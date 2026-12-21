import SwiftUI
import PrismKit

enum SidebarSection: String, CaseIterable, Identifiable {
    case home
    case explore
    case search
    case library
    case replay
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "Home"
        case .explore: return "Explore"
        case .search: return "Search"
        case .library: return "Library"
        case .replay: return "Replay"
        case .settings: return "Settings"
        }
    }

    var systemImage: String {
        switch self {
        case .home: return "house"
        case .explore: return "square.grid.2x2"
        case .search: return "magnifyingglass"
        case .library: return "music.note.list"
        case .replay: return "chart.bar.xaxis"
        case .settings: return "gearshape"
        }
    }
}

/// Full-screen theme background: Ambient (blurred album art + cover colors), Classic,
/// or one of Prism's ready-made drifting color-field / blend designs. Falls back to the
/// selected spectrum preset's colors when nothing is playing.
struct PrismBackground: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("backdropStyle") private var backdropStyle = BackdropStyle.artwork.rawValue
    @AppStorage("themeMode") private var themeMode = ThemeMode.dark.rawValue
    @AppStorage("syncThemeWithArtwork") private var syncThemeWithArtwork = true
    @AppStorage("themeLightPreset") private var themeLightPreset = "PRISM"
    @AppStorage("accentColorName") private var accentColorName = "Purple"
    @AppStorage("reduceMotion") private var reduceMotion = false

    var body: some View {
        let style = BackdropStyle(rawValue: backdropStyle) ?? .artwork
        let dark = ThemeResolver.isDark(themeMode: themeMode, system: colorScheme)
        let pureBlack = ThemeResolver.isPureBlack(themeMode: themeMode)
        let palette = model.artworkPalette
        let resolution = ThemeResolver.resolve(
            syncArtwork: syncThemeWithArtwork,
            palette: palette,
            presetKey: themeLightPreset,
            accentName: accentColorName,
            dark: dark
        )
        GeometryReader { proxy in
            ZStack {
                switch style.kind {
                case .artwork:
                    artworkBackdrop(
                        stops: resolution.stops,
                        palette: palette,
                        dark: dark,
                        pureBlack: pureBlack,
                        size: proxy.size
                    )
                case .classic:
                    if pureBlack {
                        Color.black
                    } else {
                        LinearGradient(
                            colors: style.colors(dark: dark).map(\.color),
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                case .blend:
                    LinearGradient(
                        colors: style.colors(dark: dark).map(\.color),
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                case .fields:
                    let colors = style.colors(dark: dark)
                    FieldBackdropView(
                        base: colors.first ?? RGBColor(hex: 0x0E0E12),
                        fields: Array(colors.dropFirst()),
                        animate: !reduceMotion,
                        dark: dark
                    )
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .ignoresSafeArea()
    }

    @ViewBuilder
    private func artworkBackdrop(
        stops: [RGBColor],
        palette: ArtworkPalette?,
        dark: Bool,
        pureBlack: Bool,
        size: CGSize
    ) -> some View {
        if pureBlack {
            Color.black
        } else {
            ZStack {
                LinearGradient(
                    colors: backdropGradient(stops: stops, palette: palette, dark: dark),
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                if let url = model.resolvedArtworkURL ?? model.player.currentTrack?.thumbnailURL {
                    AsyncImage(url: url) { phase in
                        if case .success(let image) = phase {
                            image
                                .resizable()
                                .scaledToFill()
                                .frame(width: size.width, height: size.height)
                                .clipped()
                                .blur(radius: 70)
                                .opacity(dark ? 0.46 : 0.28)
                                .scaleEffect(1.16)
                        }
                    }
                    .frame(width: size.width, height: size.height)
                    .clipped()
                }
                LinearGradient(
                    colors: dark
                        ? [Color.black.opacity(0.22), Color.black.opacity(0.58)]
                        : [Color.white.opacity(0.28), Color.white.opacity(0.64)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
    }

    private func backdropGradient(stops: [RGBColor], palette: ArtworkPalette?, dark: Bool) -> [Color] {
        let base = dark ? RGBColor(hex: 0x0B0B10) : RGBColor(hex: 0xF7F6FA)
        let fieldColors = stops.isEmpty
            ? [RGBColor(hex: 0x7C5CFF), RGBColor(hex: 0x36B8FF)]
            : stops
        var colors: [Color] = []
        if let average = palette?.average {
            let tint = dark
                ? average.mixed(with: base, amount: 0.72)
                : average.mixed(with: RGBColor(hex: 0xFFFFFF), amount: 0.76)
            colors.append(tint.color)
        } else {
            colors.append(base.mixed(with: fieldColors[0], amount: dark ? 0.22 : 0.12).color)
        }
        for (index, field) in fieldColors.prefix(3).enumerated() {
            let blend: RGBColor
            if dark {
                blend = field.mixed(with: base, amount: 0.35 + Double(index) * 0.08)
            } else {
                blend = field.mixed(with: RGBColor(hex: 0xFFFFFF), amount: 0.58 + Double(index) * 0.06)
            }
            colors.append(blend.color)
        }
        colors.append(dark ? Color(red: 0.035, green: 0.035, blue: 0.05) : Color(red: 0.96, green: 0.95, blue: 0.98))
        return colors
    }
}

/// Slow-drifting color fields used by Prism's Spectrum / Aurora / Sunset / ... backdrops.
struct FieldBackdropView: View {
    let base: RGBColor
    let fields: [RGBColor]
    let animate: Bool
    let dark: Bool

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                base.color
                if animate {
                    TimelineView(.animation(minimumInterval: 1.0 / 12.0)) { context in
                        let t = context.date.timeIntervalSinceReferenceDate
                        fieldsView(size: size, time: t)
                    }
                } else {
                    fieldsView(size: size, time: 0)
                }
            }
            .frame(width: size.width, height: size.height)
        }
        .clipped()
    }

    private func fieldsView(size: CGSize, time: TimeInterval) -> some View {
        let minDim = max(min(size.width, size.height), 1)
        return Canvas { context, canvasSize in
            for (index, field) in fields.enumerated() {
                let phase = Double(index) * 2.1
                let speed = 0.045 + Double(index) * 0.015
                let cx = canvasSize.width * CGFloat(0.5 + 0.30 * sin(time * speed + phase))
                let cy = canvasSize.height * CGFloat(0.5 + 0.28 * cos(time * speed * 1.25 + phase * 0.7))
                let radius = minDim * CGFloat(0.62 + 0.10 * sin(time * 0.07 + phase))
                let opacity = dark ? 0.62 : 0.5
                context.fill(
                    Path(ellipseIn: CGRect(x: cx - radius, y: cy - radius, width: radius * 2, height: radius * 2)),
                    with: .radialGradient(
                        Gradient(colors: [
                            field.color.opacity(opacity),
                            field.color.opacity(opacity * 0.42),
                            field.color.opacity(0)
                        ]),
                        center: CGPoint(x: cx, y: cy),
                        startRadius: 0,
                        endRadius: radius
                    )
                )
            }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var systemColorScheme
    @AppStorage("themeMode") private var themeMode = ThemeMode.dark.rawValue
    @AppStorage("syncThemeWithArtwork") private var syncThemeWithArtwork = true
    @AppStorage("themeLightPreset") private var themeLightPreset = "PRISM"
    @AppStorage("accentColorName") private var accentColorName = "Purple"
    @AppStorage("navigationPosition") private var navigationPosition = "side"
    @State private var selection: SidebarSection? = .home
    @State private var showNowPlaying = false

    private var themeAccent: Color {
        let dark = ThemeResolver.isDark(themeMode: themeMode, system: systemColorScheme)
        return ThemeResolver.resolve(
            syncArtwork: syncThemeWithArtwork,
            palette: model.artworkPalette,
            presetKey: themeLightPreset,
            accentName: accentColorName,
            dark: dark
        ).accent.color
    }

    var body: some View {
        Group {
            if navigationPosition == "top" {
                topNavigationLayout
                    .transition(.opacity)
            } else {
                splitNavigationLayout
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.26), value: navigationPosition)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if model.player.currentTrack != nil {
                MiniPlayerBar(showNowPlaying: $showNowPlaying)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.42, dampingFraction: 0.86), value: model.player.currentTrack?.videoId != nil)
        .background(PrismBackground())
        .fullScreenCover(isPresented: $showNowPlaying) {
            NowPlayingView()
        }
        .tint(themeAccent)
        .environment(\.prismAccent, themeAccent)
        .preferredColorScheme(ThemeMode(rawValue: themeMode)?.colorScheme)
        .onChange(of: model.player.currentTrack) { _, track in
            model.loadArtworkAndPalette(for: track)
        }
        .onOpenURL { url in
            if url.scheme?.lowercased() == "prism", model.player.currentTrack != nil {
                showNowPlaying = true
            }
        }
    }

    private var splitNavigationLayout: some View {
        NavigationSplitView {
            List(selection: $selection) {
                ForEach(SidebarSection.allCases) { section in
                    Label(section.title, systemImage: section.systemImage)
                        .tag(section)
                }
            }
            .navigationTitle("Prism")
            .scrollContentBackground(.hidden)
            .background(PrismBackground())
        } detail: {
            detailContent
        }
        .navigationSplitViewStyle(.balanced)
    }

    private var topNavigationLayout: some View {
        ZStack {
            PrismBackground()
            VStack(spacing: 0) {
                topTabBar
                detailView
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var detailContent: some View {
        detailView
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(PrismBackground())
    }

    private var topTabBar: some View {
        GeometryReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(SidebarSection.allCases) { section in
                        let selected = (selection ?? .home).rawValue == section.rawValue
                        Button {
                            selection = section
                        } label: {
                            Label(section.title, systemImage: section.systemImage)
                                .font(.subheadline.weight(selected ? .semibold : .medium))
                                .foregroundStyle(selected ? themeAccent : Color.primary.opacity(0.82))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .background(
                                    Capsule().fill(selected ? themeAccent.opacity(0.18) : Color.primary.opacity(0.07))
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(section.title)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(minWidth: proxy.size.width, minHeight: proxy.size.height, alignment: .center)
                .animation(.spring(response: 0.32, dampingFraction: 0.82), value: selection)
            }
        }
        .frame(height: 56)
        .overlay(alignment: .bottom) {
            Divider().opacity(0.35)
        }
    }

    @ViewBuilder
    private var detailView: some View {
        switch selection ?? .home {
        case .home:
            HomeView()
        case .explore:
            ExploreView()
        case .search:
            SearchView()
        case .library:
            LibraryView()
        case .replay:
            ReplayView()
        case .settings:
            SettingsView()
        }
    }
}
