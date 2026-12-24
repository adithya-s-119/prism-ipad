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
            .prismNavigationBackgroundClear()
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
            let songList: [Track] = {
                var list = results.songs
                if let top = results.topResult, !list.contains(where: { $0.videoId == top.videoId }) {
                    list.insert(top, at: 0)
                }
                return list
            }()
            let isEmpty = results.topResult == nil && results.songs.isEmpty && results.albums.isEmpty
                && results.artists.isEmpty && results.playlists.isEmpty
            let showTop = (filter == .all || filter == .songs) && results.topResult != nil
            let showSongs = filter == .all && !results.songs.isEmpty
            let showAlbums = (filter == .all || filter == .albums) && !results.albums.isEmpty
            let showArtists = (filter == .all || filter == .artists) && !results.artists.isEmpty
            let showPlaylists = (filter == .all || filter == .playlists) && !results.playlists.isEmpty
            if isEmpty && !isSearching {
                Text("No results for \"\(query)\"")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
            }
            if showTop, let top = results.topResult {
                sectionTitle("Top result")
                TopResultCard(track: top, queue: songList)
                    .padding(.horizontal, 20)
            }
            if showSongs {
                sectionTitle("Songs")
                ForEach(results.songs) { track in
                    TrackRow(track: track, tracks: results.songs)
                        .padding(.horizontal, 20)
                }
            } else if filter == .songs && !songList.isEmpty {
                sectionTitle("Songs")
                ForEach(songList) { track in
                    TrackRow(track: track, tracks: songList)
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
            if model.player.incognitoMode {
                VStack(spacing: 8) {
                    Image(systemName: "eyeglasses")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    Text("Search history is off in Incognito mode.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 50)
                .padding(.horizontal, 30)
            } else if recentSearches.isEmpty {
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
        guard !model.player.incognitoMode else { return }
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
        let allowAuthenticatedFallback = !model.player.incognitoMode
        searchTask = Task {
            if !immediate {
                try? await Task.sleep(for: .milliseconds(400))
            }
            guard !Task.isCancelled else { return }
            do {
                let fetched = try await model.client.search(
                    query: trimmed,
                    allowAuthenticatedFallback: allowAuthenticatedFallback
                )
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

private struct TopResultCard: View {
    @Environment(AppModel.self) private var model
    let track: Track
    let queue: [Track]

    private var isCurrent: Bool {
        model.player.currentTrack?.videoId == track.videoId
    }

    var body: some View {
        Button {
            Task {
                if isCurrent {
                    model.player.togglePlayPause()
                } else {
                    await model.play(track, in: queue.isEmpty ? [track] : queue)
                }
            }
        } label: {
            HStack(spacing: 14) {
                ArtworkView(url: track.thumbnailURL, size: 92, cornerRadius: 16)
                VStack(alignment: .leading, spacing: 4) {
                    Text(track.title)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(track.artist)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Text("Song")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: isCurrent && model.player.isActivelyPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 42))
                    .foregroundStyle(.primary)
                    .padding(.trailing, 4)
            }
            .padding(14)
            .glassSurface(cornerRadius: 22)
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                Task { await model.player.playRadio(for: track) }
            } label: {
                Label("Start Radio", systemImage: "dot.radiowaves.left.and.right")
            }
            Button {
                model.player.playNext(track)
            } label: {
                Label("Play Next", systemImage: "arrow.uturn.forward")
            }
            Button {
                model.player.enqueue(track)
            } label: {
                Label("Add to Queue", systemImage: "plus.circle")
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
