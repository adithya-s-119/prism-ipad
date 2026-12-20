import SwiftUI
import PrismKit

/// Explore: YouTube Music's New releases, charts, trending shelves and Moods & genres grids.
struct ExploreView: View {
    @Environment(AppModel.self) private var model
    @State private var feed: HomeFeed?
    @State private var isLoading = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if isLoading && feed == nil {
                        ProgressView("Loading Explore")
                            .frame(maxWidth: .infinity)
                            .padding(.top, 60)
                    }
                    if let errorText, feed == nil {
                        VStack(spacing: 10) {
                            Text(errorText)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                            Button("Retry") { Task { await load(force: true) } }
                                .glassButtonStyle()
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                        .padding(.horizontal, 24)
                    }
                    if let feed {
                        if feed.sections.isEmpty {
                            Text("Nothing to explore right now.")
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 60)
                        } else {
                            ForEach(feed.sections) { section in
                                ShelfView(section: section)
                            }
                        }
                    }
                }
                .padding(.vertical, 16)
            }
            .navigationTitle("Explore")
            .navigationDestination(for: CollectionRoute.self) { route in
                CollectionView(browseId: route.browseId, fallbackTitle: route.title, params: route.params)
            }
            .refreshable { await load(force: true) }
            .task { await load(force: false) }
            .prismNavigationBackgroundClear()
        }
    }

    private func load(force: Bool) async {
        if !force, feed != nil { return }
        isLoading = true
        errorText = nil
        do {
            async let exploreTask = model.client.explore()
            async let moodsTask = model.client.moodsAndGenres()
            let explore = try await exploreTask
            let moods = try await moodsTask
            var sections = explore.sections.filter { $0.title.lowercased() != "moods & genres" }
            let existing = Set(sections.map(\.title))
            for section in moods.sections where !existing.contains(section.title) {
                sections.append(section)
            }
            feed = HomeFeed(sections: sections)
        } catch {
            if feed == nil {
                errorText = "Couldn't load Explore. Check your connection and try again."
            }
        }
        isLoading = false
    }
}
