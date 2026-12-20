import SwiftUI

enum SidebarSection: String, CaseIterable, Identifiable {
    case home
    case search
    case library
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "Home"
        case .search: return "Search"
        case .library: return "Library"
        case .settings: return "Settings"
        }
    }

    var systemImage: String {
        switch self {
        case .home: return "house"
        case .search: return "magnifyingglass"
        case .library: return "music.note.list"
        case .settings: return "gearshape"
        }
    }
}

struct PrismBackground: View {
    @AppStorage("liquidGlassEnabled") private var liquidGlassEnabled = false

    var body: some View {
        Group {
            if liquidGlassEnabled {
                LinearGradient(
                    colors: [
                        Color(red: 0.20, green: 0.09, blue: 0.40),
                        Color(red: 0.08, green: 0.04, blue: 0.18),
                        Color.black
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            } else {
                LinearGradient(
                    colors: [
                        Color(red: 0.10, green: 0.10, blue: 0.13),
                        Color(red: 0.05, green: 0.05, blue: 0.07)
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
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var detailView: some View {
        switch selection ?? .home {
        case .home:
            HomeView()
        case .search:
            SearchView()
        case .library:
            LibraryView()
        case .settings:
            SettingsView()
        }
    }
}
