import SwiftUI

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

struct PrismBackground: View {
    @AppStorage("liquidGlassEnabled") private var liquidGlassEnabled = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            if liquidGlassEnabled {
                LinearGradient(
                    colors: colorScheme == .dark
                        ? [
                            Color(red: 0.20, green: 0.09, blue: 0.40),
                            Color(red: 0.08, green: 0.04, blue: 0.18),
                            Color.black
                        ]
                        : [
                            Color(red: 0.86, green: 0.80, blue: 0.98),
                            Color(red: 0.95, green: 0.90, blue: 0.99),
                            Color(red: 0.99, green: 0.95, blue: 0.97)
                        ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            } else if colorScheme == .dark {
                LinearGradient(
                    colors: [
                        Color(red: 0.10, green: 0.10, blue: 0.13),
                        Color(red: 0.05, green: 0.05, blue: 0.07)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            } else {
                LinearGradient(
                    colors: [
                        Color(red: 0.96, green: 0.96, blue: 0.98),
                        Color(red: 0.90, green: 0.91, blue: 0.95)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
        .ignoresSafeArea()
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("themeMode") private var themeMode = ThemeMode.dark.rawValue
    @AppStorage("accentColorName") private var accentColorName = "Purple"
    @State private var selection: SidebarSection? = .home
    @State private var showNowPlaying = false

    var body: some View {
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
            detailView
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(PrismBackground())
        }
        .navigationSplitViewStyle(.balanced)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if model.player.currentTrack != nil {
                MiniPlayerBar(showNowPlaying: $showNowPlaying)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
        }
        .background(PrismBackground())
        .fullScreenCover(isPresented: $showNowPlaying) {
            NowPlayingView()
        }
        .tint(AccentPalette.color(named: accentColorName))
        .preferredColorScheme(ThemeMode(rawValue: themeMode)?.colorScheme)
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
