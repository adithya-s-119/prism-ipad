import SwiftUI
import PrismKit

struct LibraryView: View {
    @Environment(AppModel.self) private var model
    @State private var youTubePlaylists: [PlaylistSummary] = []
    @State private var likedSongsBrowseId: String?
    @State private var isLoadingYouTube = false
    @State private var youTubeError: String?
    @State private var showNewPlaylist = false
    @State private var newPlaylistName = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    localSections
                    youTubeSection
                }
                .padding(.vertical, 14)
            }
            .navigationTitle("Library")
            .navigationDestination(for: CollectionRoute.self) { route in
                CollectionView(browseId: route.browseId, fallbackTitle: route.title)
            }
            .alert("New Playlist", isPresented: $showNewPlaylist) {
                TextField("Playlist name", text: $newPlaylistName)
                Button("Create") {
                    let name = newPlaylistName
                    newPlaylistName = ""
                    guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                    model.library.createPlaylist(named: name)
                    model.touchLibrary()
                }
                Button("Cancel", role: .cancel) { newPlaylistName = "" }
            }
            .task(id: model.isSignedIn) {
                await loadYouTubeLibrary()
            }
        }
    }

    // MARK: - Local library

    private var likedTracks: [Track] {
        _ = model.libraryRevision
        return model.library.snapshot.likedTracks
    }

    private var playlists: [LocalPlaylist] {
        _ = model.libraryRevision
        return model.library.snapshot.playlists
    }

    private var history: [Track] {
        _ = model.libraryRevision
        return Array(model.library.snapshot.history.prefix(50))
    }

    @ViewBuilder
    private var localSections: some View {
        let liked = likedTracks
        sectionHeader("Liked Songs", count: liked.count)
        if liked.isEmpty {
            emptyHint("Tap the heart on any song to keep it here.")
        } else {
            ForEach(liked) { track in
                TrackRow(track: track, tracks: liked)
                    .padding(.horizontal, 20)
            }
        }

        HStack {
            Text("Playlists")
                .font(.title3.weight(.semibold))
            Spacer()
            Button {
                showNewPlaylist = true
            } label: {
                Label("New Playlist", systemImage: "plus")
                    .font(.subheadline.weight(.medium))
            }
            .glassButtonStyle()
        }
        .padding(.horizontal, 20)
        .padding(.top, 6)

        let localPlaylists = playlists
        if localPlaylists.isEmpty {
            emptyHint("Create a playlist to collect songs on this iPad.")
        } else {
            ForEach(localPlaylists) { playlist in
                NavigationLink {
                    PlaylistDetailView(playlistID: playlist.id)
                } label: {
                    playlistRow(playlist)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button(role: .destructive) {
                        model.library.deletePlaylist(playlist.id)
                        model.touchLibrary()
                    } label: {
                        Label("Delete Playlist", systemImage: "trash")
                    }
                }
            }
        }

        let recent = history
        if !recent.isEmpty {
            sectionHeader("History", count: recent.count)
            ForEach(recent) { track in
                TrackRow(track: track, tracks: recent)
                    .padding(.horizontal, 20)
            }
        }
    }

    private func playlistRow(_ playlist: LocalPlaylist) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "music.note.list")
                .frame(width: 44, height: 44)
                .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(playlist.name)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text("\(playlist.tracks.count) \(playlist.tracks.count == 1 ? "song" : "songs")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }

    // MARK: - YouTube Music library (signed in)

    @ViewBuilder
    private var youTubeSection: some View {
        if model.isSignedIn {
            Divider()
                .padding(.horizontal, 20)
                .opacity(0.3)
            Text("From YouTube Music")
                .font(.title3.weight(.semibold))
                .padding(.horizontal, 20)
                .padding(.top, 6)
            if isLoadingYouTube {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            } else if let youTubeError {
                VStack(spacing: 8) {
                    Text(youTubeError)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Retry") { Task { await loadYouTubeLibrary(force: true) } }
                        .glassButtonStyle()
                }
                .frame(maxWidth: .infinity)
            } else {
                if let likedSongsBrowseId {
                    NavigationLink(value: CollectionRoute(browseId: likedSongsBrowseId, title: "Liked Music")) {
                        HStack(spacing: 12) {
                            Image(systemName: "heart.fill")
                                .foregroundStyle(.pink)
                                .frame(width: 44, height: 44)
                                .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            Text("Liked Music")
                                .font(.body.weight(.medium))
                                .foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 20)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if youTubePlaylists.isEmpty && likedSongsBrowseId == nil {
                    emptyHint("No YouTube Music playlists found for this account.")
                } else {
                    ForEach(youTubePlaylists) { playlist in
                        NavigationLink(value: CollectionRoute(browseId: playlist.id, title: playlist.title)) {
                            HStack(spacing: 12) {
                                ArtworkView(url: playlist.thumbnailURL, size: 44, cornerRadius: 10)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(playlist.title)
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    if let author = playlist.author {
                                        Text(author)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func loadYouTubeLibrary(force: Bool = false) async {
        guard model.isSignedIn else {
            youTubePlaylists = []
            likedSongsBrowseId = nil
            youTubeError = nil
            return
        }
        if !force, (!youTubePlaylists.isEmpty || likedSongsBrowseId != nil) { return }
        isLoadingYouTube = true
        youTubeError = nil
        do {
            let landing = try await model.client.library()
            youTubePlaylists = landing.playlists
            likedSongsBrowseId = landing.likedSongsBrowseId
        } catch {
            youTubeError = "Couldn't load your YouTube Music library."
        }
        isLoadingYouTube = false
    }

    // MARK: - Shared bits

    private func sectionHeader(_ title: String, count: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.title3.weight(.semibold))
            if count > 0 {
                Text("\(count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 20)
    }

    private func emptyHint(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 20)
    }
}
