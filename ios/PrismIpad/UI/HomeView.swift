import SwiftUI
import PrismKit

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("showHomeHistory") private var showHomeHistory = true
    @State private var feed: HomeFeed?
    @State private var isLoading = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if isLoading && feed == nil {
                        ProgressView("Loading Home")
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
                    if let feed, !feed.sections.isEmpty {
                        ForEach(Array(feed.sections.enumerated()), id: \.element.id) { index, section in
                            ShelfView(section: section)
                            if index == 0 {
                                MoodTilesRow()
                            }
                        }
                    } else if feed != nil || (errorText == nil && !isLoading) {
                        MoodTilesRow()
                        signedOutFallback
                    }
                }
                .padding(.vertical, 16)
            }
            .navigationTitle("Home")
            .navigationDestination(for: CollectionRoute.self) { route in
                CollectionView(browseId: route.browseId, fallbackTitle: route.title, params: route.params)
            }
            .navigationDestination(for: MoodRoute.self) { route in
                MoodMixView(tileId: route.tileId)
            }
            .refreshable { await load(force: true) }
            .task { await load() }
            .prismNavigationBackgroundClear()
        }
    }

    @ViewBuilder
    private var signedOutFallback: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Search YouTube Music")
                    .font(.title2.weight(.semibold))
                Text("Sign in from Settings with Google to load your YouTube Music feed. Until then, search for anything or pick up from your history.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassSurface(cornerRadius: 22)

            let history = showHomeHistory ? historyTracks : []
            if !history.isEmpty {
                Text("Recently played")
                    .font(.title3.weight(.semibold))
                    .padding(.horizontal, 4)
                ForEach(history) { track in
                    TrackRow(track: track, tracks: history)
                }
            }
        }
        .padding(.horizontal, 20)
    }

    private var historyTracks: [Track] {
        _ = model.libraryRevision
        return Array(model.library.snapshot.history.prefix(20))
    }

    @MainActor
    private func load(force: Bool = false) async {
        isLoading = true
        errorText = nil
        let remoteTask = Task { try? await model.client.home() }
        let local = await model.localHomeSections(refresh: force)
        let remote = await remoteTask.value
        let sections = model.assembleHomeSections(local: local, remote: remote)
        if sections.isEmpty && remote == nil {
            if feed == nil {
                errorText = "Couldn't load Home. Check your connection and try again."
            }
        } else {
            feed = HomeFeed(sections: sections)
        }
        isLoading = false
    }
}
