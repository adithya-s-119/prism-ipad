import SwiftUI
import PrismKit

struct SearchView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var results: SearchResults?
    @State private var isSearching = false
    @State private var errorText: String?
    @State private var searchTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    searchBar
                    content
                }
                .padding(.vertical, 14)
            }
            .navigationTitle("Search")
            .navigationDestination(for: CollectionRoute.self) { route in
                CollectionView(browseId: route.browseId, fallbackTitle: route.title)
            }
        }
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Songs, albums, artists, playlists", text: $query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit { scheduleSearch(immediate: true) }
            if isSearching {
                ProgressView()
            } else if !query.isEmpty {
                Button {
                    searchTask?.cancel()
                    query = ""
                    results = nil
                    errorText = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 48)
        .glassSurface(cornerRadius: 18)
        .padding(.horizontal, 20)
        .onChange(of: query) { _, newValue in
            if newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                searchTask?.cancel()
                results = nil
                errorText = nil
                isSearching = false
            } else {
                scheduleSearch(immediate: false)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let errorText {
            VStack(spacing: 8) {
                Text(errorText)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("Retry") { scheduleSearch(immediate: true) }
                    .glassButtonStyle()
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 40)
            .padding(.horizontal, 24)
        } else if let results {
            if results.songs.isEmpty && results.albums.isEmpty && results.artists.isEmpty && results.playlists.isEmpty && !isSearching {
                Text("No results for \"\(query)\"")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
            }
            if !results.songs.isEmpty {
                sectionTitle("Songs")
                ForEach(results.songs) { track in
                    TrackRow(track: track, tracks: results.songs)
                        .padding(.horizontal, 20)
                }
            }
            if !results.albums.isEmpty {
                sectionTitle("Albums")
                cardGrid {
                    ForEach(results.albums) { album in
                        NavigationLink(value: CollectionRoute(browseId: album.browseId, title: album.title)) {
                            SearchCard(title: album.title, subtitle: album.artist ?? "Album", url: album.thumbnailURL)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if !results.artists.isEmpty {
                sectionTitle("Artists")
                cardGrid {
                    ForEach(results.artists) { artist in
                        NavigationLink(value: CollectionRoute(browseId: artist.browseId, title: artist.name)) {
                            SearchCard(title: artist.name, subtitle: "Artist", url: artist.thumbnailURL)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if !results.playlists.isEmpty {
                sectionTitle("Playlists")
                cardGrid {
                    ForEach(results.playlists) { playlist in
                        NavigationLink(value: CollectionRoute(browseId: playlist.id, title: playlist.title)) {
                            SearchCard(title: playlist.title, subtitle: playlist.author ?? "Playlist", url: playlist.thumbnailURL)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        } else if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text("Search YouTube Music for songs, albums, artists and playlists.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.top, 60)
                .padding(.horizontal, 30)
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.title3.weight(.semibold))
            .padding(.horizontal, 20)
            .padding(.top, 4)
    }

    private func cardGrid<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 150), spacing: 16)],
            alignment: .leading,
            spacing: 16
        ) {
            content()
        }
        .padding(.horizontal, 20)
    }

    private func scheduleSearch(immediate: Bool) {
        searchTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            results = nil
            isSearching = false
            return
        }
        isSearching = true
        errorText = nil
        searchTask = Task {
            if !immediate {
                try? await Task.sleep(for: .milliseconds(400))
            }
            guard !Task.isCancelled else { return }
            do {
                let fetched = try await model.client.search(query: trimmed)
                guard !Task.isCancelled else { return }
                results = fetched
                errorText = nil
            } catch {
                guard !Task.isCancelled else { return }
                errorText = "Search failed. Check your connection and try again."
            }
            if !Task.isCancelled {
                isSearching = false
            }
        }
    }
}

private struct SearchCard: View {
    let title: String
    let subtitle: String
    let url: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ArtworkView(url: url, size: 150, cornerRadius: 14)
            Text(title)
                .font(.subheadline.weight(.medium))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}
