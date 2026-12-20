import SwiftUI
import PrismKit

private enum SearchFilter: String, CaseIterable, Identifiable {
    case all
    case songs
    case albums
    case artists
    case playlists

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "All"
        case .songs: return "Songs"
        case .albums: return "Albums"
        case .artists: return "Artists"
        case .playlists: return "Playlists"
        }
    }
}

struct SearchView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.prismAccent) private var accent
    @AppStorage("recentSearchQueries") private var recentSearchesJSON = "[]"
    @State private var query = ""
    @State private var results: SearchResults?
    @State private var isSearching = false
    @State private var errorText: String?
    @State private var searchTask: Task<Void, Never>?
    @State private var suggestionTask: Task<Void, Never>?
    @State private var suggestions: [String] = []
    @State private var filter: SearchFilter = .all

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    searchBar
                    if !suggestions.isEmpty {
                        suggestionChips
                    }
                    content
                }
                .padding(.vertical, 14)
            }
            .navigationTitle("Search")
            .navigationDestination(for: CollectionRoute.self) { route in
                CollectionView(browseId: route.browseId, fallbackTitle: route.title, params: route.params)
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
                .onSubmit {
                    recordRecent(query)
                    scheduleSearch(immediate: true)
                }
            if isSearching {
                ProgressView()
            } else if !query.isEmpty {
                Button {
                    resetSearch()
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
                suggestionTask?.cancel()
                results = nil
                errorText = nil
                isSearching = false
                suggestions = []
                filter = .all
            } else {
                scheduleSearch(immediate: false)
            }
        }
    }

    private var suggestionChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(suggestions, id: \.self) { suggestion in
                    Button {
                        recordRecent(suggestion)
                        suggestions = []
                        query = suggestion
                        filter = .all
                        scheduleSearch(immediate: true)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "magnifyingglass")
                                .font(.caption2)
                            Text(suggestion)
                                .font(.subheadline)
                                .lineLimit(1)
                        }
                    }
                    .glassButtonStyle()
                }
            }
            .padding(.horizontal, 20)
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
            filterBar
            let isEmpty = results.songs.isEmpty && results.albums.isEmpty && results.artists.isEmpty && results.playlists.isEmpty
            let showSongs = (filter == .all || filter == .songs) && !results.songs.isEmpty
            let showAlbums = (filter == .all || filter == .albums) && !results.albums.isEmpty
            let showArtists = (filter == .all || filter == .artists) && !results.artists.isEmpty
            let showPlaylists = (filter == .all || filter == .playlists) && !results.playlists.isEmpty
            if isEmpty && !isSearching {
                Text("No results for \"\(query)\"")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
            }
            if showSongs {
                sectionTitle("Songs")
                ForEach(results.songs) { track in
                    TrackRow(track: track, tracks: results.songs)
                        .padding(.horizontal, 20)
                }
            }
            if showAlbums {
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
            if showArtists {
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
            if showPlaylists {
                sectionTitle("Playlists")
                cardGrid {
                    ForEach(results.playlists) { playlist in
                        NavigationLink(
                            value: CollectionRoute(browseId: playlist.id, title: playlist.title, params: playlist.params)
                        ) {
                            SearchCard(title: playlist.title, subtitle: playlist.author ?? "Playlist", url: playlist.thumbnailURL)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        } else if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if recentSearches.isEmpty {
                Text("Search YouTube Music for songs, albums, artists and playlists.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 60)
                    .padding(.horizontal, 30)
            } else {
                HStack {
                    Text("Recent searches")
                        .font(.title3.weight(.semibold))
                    Spacer()
                    Button("Clear") { recentSearchesJSON = "[]" }
                        .font(.subheadline)
                }
                .padding(.horizontal, 20)
                ForEach(recentSearches, id: \.self) { recent in
                    Button {
                        suggestions = []
                        query = recent
                        filter = .all
                        scheduleSearch(immediate: true)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "clock")
                                .foregroundStyle(.secondary)
                            Text(recent)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Spacer()
                            Image(systemName: "arrow.up.left")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        } else if isSearching || results == nil {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.top, 40)
        }
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(SearchFilter.allCases) { option in
                    Button {
                        filter = option
                    } label: {
                        Text(option.title)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(filter == option ? Color.white : Color.primary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                filter == option ? accent : Color.primary.opacity(0.08),
                                in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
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

    private var recentSearches: [String] {
        guard let data = recentSearchesJSON.data(using: .utf8),
              let list = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return list
    }

    private func recordRecent(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var list = recentSearches.filter { $0.caseInsensitiveCompare(trimmed) != .orderedSame }
        list.insert(trimmed, at: 0)
        if list.count > 10 {
            list = Array(list.prefix(10))
        }
        if let data = try? JSONEncoder().encode(list), let json = String(data: data, encoding: .utf8) {
            recentSearchesJSON = json
        }
    }

    private func resetSearch() {
        searchTask?.cancel()
        suggestionTask?.cancel()
        query = ""
        results = nil
        errorText = nil
        isSearching = false
        suggestions = []
        filter = .all
    }

    private func scheduleSearch(immediate: Bool) {
        searchTask?.cancel()
        suggestionTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            results = nil
            isSearching = false
            suggestions = []
            errorText = nil
            return
        }
        if immediate {
            suggestions = []
        } else {
            suggestionTask = Task {
                try? await Task.sleep(for: .milliseconds(220))
                guard !Task.isCancelled else { return }
                let fetched = (try? await model.client.searchSuggestions(query: trimmed)) ?? []
                guard !Task.isCancelled else { return }
                suggestions = fetched
            }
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
