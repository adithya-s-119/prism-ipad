import SwiftUI
import PrismKit

struct LibraryView: View {
    @Environment(AppModel.self) private var model
    @State private var showNewPlaylist = false
    @State private var newPlaylistName = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if model.isSignedIn {
                        youTubeSection
                    } else {
                        signInHint
                    }
                    localPlaylistsSection
                    localQuickRows
                }
                .padding(.vertical, 14)
            }
            .navigationTitle("Library")
            .navigationDestination(for: CollectionRoute.self) { route in
                CollectionView(browseId: route.browseId, fallbackTitle: route.title, params: route.params)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if model.isSignedIn {
                        Button {
                            Task { await model.syncLibrary() }
                        } label: {
                            if model.isSyncingLibrary {
                                ProgressView()
                            } else {
                                Label("Sync", systemImage: "arrow.triangle.2.circlepath")
                            }
                        }
                        .disabled(model.isSyncingLibrary)
                        .accessibilityLabel("Sync YouTube Music Library")
                    }
                }
            }
            .refreshable {
                if model.isSignedIn {
                    await model.syncLibrary()
                }
            }
            .alert("New Playlist", isPresented: $showNewPlaylist) {
                TextField("Playlist name", text: $newPlaylistName)
                Button("Create") {
                    let name = newPlaylistName
                    newPlaylistName = ""
                    guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                    model.createLocalPlaylist(named: name)
                }
                Button("Cancel", role: .cancel) { newPlaylistName = "" }
            }
            .task(id: model.isSignedIn) {
                guard model.isSignedIn else { return }
                if model.lastLibrarySync == nil
                    || model.librarySyncError != nil
                    || Date().timeIntervalSince(model.lastLibrarySync ?? .distantPast) > 120 {
                    await model.syncLibrary()
                }
            }
            .prismNavigationBackgroundClear()
        }
    }

    // MARK: - Signed-in YouTube Music library

    @ViewBuilder
    private var youTubeSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                if let url = model.account?.avatarURL {
                    ArtworkView(url: url, size: 44, cornerRadius: 22)
                } else {
                    Image(systemName: "person.crop.circle.fill")
                        .font(.system(size: 38))
                        .foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.account?.name ?? "YouTube Music")
                        .font(.headline)
                        .lineLimit(1)
                    Text(model.account?.email ?? "Signed in to YouTube Music")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if model.isSyncingLibrary {
                    ProgressView()
                }
            }
            .padding(.horizontal, 20)

            if let error = model.librarySyncError {
                HStack(spacing: 8) {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Button("Retry") { Task { await model.syncLibrary() } }
                        .font(.caption.weight(.semibold))
                }
                .padding(.horizontal, 20)
            } else if let last = model.lastLibrarySync {
                Text("Your YouTube Music library · synced \(last.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 20)
            }

            NavigationLink(value: CollectionRoute(browseId: model.likedSongsBrowseId ?? "VLLM", title: "Liked Music")) {
                HStack(spacing: 12) {
                    Image(systemName: "heart.fill")
                        .foregroundStyle(.pink)
                        .frame(width: 44, height: 44)
                        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Liked Music")
                            .font(.body.weight(.medium))
                            .foregroundStyle(.primary)
                        Text("\(likedCount) songs · two-way synced with YouTube Music")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 20)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if !model.remotePlaylists.isEmpty {
                sectionHeader("YouTube Music Playlists", count: model.remotePlaylists.count)
                ForEach(model.remotePlaylists) { playlist in
                    NavigationLink(
                        value: CollectionRoute(browseId: playlist.id, title: playlist.title, params: playlist.params)
                    ) {
                        remotePlaylistRow(playlist)
                    }
                    .buttonStyle(.plain)
                }
            }

            if !model.remoteAlbums.isEmpty {
                sectionHeader("Saved Albums", count: model.remoteAlbums.count)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(model.remoteAlbums) { album in
                            NavigationLink(value: CollectionRoute(browseId: album.browseId, title: album.title)) {
                                libraryCard(
                                    title: album.title,
                                    subtitle: album.artist ?? "Album",
                                    url: album.thumbnailURL,
                                    size: 128,
                                    cornerRadius: 14
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }

            if !model.remoteArtists.isEmpty {
                sectionHeader("Artists", count: model.remoteArtists.count)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(model.remoteArtists) { artist in
                            NavigationLink(value: CollectionRoute(browseId: artist.browseId, title: artist.name)) {
                                libraryCard(
                                    title: artist.name,
                                    subtitle: "Artist",
                                    url: artist.thumbnailURL,
                                    size: 104,
                                    cornerRadius: 52
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }
        }
    }

    private var signInHint: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Your YouTube Music library")
                .font(.title3.weight(.semibold))
            Text("Sign in from Settings to see your Liked Music, playlists, albums and artists here and keep them in sync.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(cornerRadius: 20)
        .padding(.horizontal, 20)
    }

    private func remotePlaylistRow(_ playlist: PlaylistSummary) -> some View {
        HStack(spacing: 12) {
            ArtworkView(url: playlist.thumbnailURL, size: 52, cornerRadius: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(playlist.title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if let author = playlist.author, !author.isEmpty {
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

    private func libraryCard(
        title: String,
        subtitle: String,
        url: URL?,
        size: CGFloat,
        cornerRadius: CGFloat
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ArtworkView(url: url, size: size, cornerRadius: cornerRadius)
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(width: size, alignment: .leading)
        .contentShape(Rectangle())
    }

    // MARK: - Local library

    private var likedTracks: [Track] {
        _ = model.libraryRevision
        return model.library.snapshot.likedTracks
    }

    private var likedCount: Int {
        max(likedTracks.count, model.library.snapshot.youTubeLikedIds.count)
    }

    private var playlists: [LocalPlaylist] {
        _ = model.libraryRevision
        return model.library.snapshot.playlists
    }

    private var historyCount: Int {
        _ = model.libraryRevision
        return model.library.snapshot.history.count
    }

    @ViewBuilder
    private var localPlaylistsSection: some View {
        let localPlaylists = playlists
        HStack(spacing: 8) {
            Text("Your Playlists")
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

        if localPlaylists.isEmpty {
            emptyHint("Create a playlist to collect songs on this iPad. Signed in, new playlists are also created in your YouTube Music account.")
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
                        model.deleteLocalPlaylist(playlist.id)
                    } label: {
                        Label("Delete Playlist", systemImage: "trash")
                    }
                }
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
                Text("\(playlist.tracks.count) \(playlist.tracks.count == 1 ? "song" : "songs") · \(playlist.remoteId != nil ? "Synced to YouTube Music" : "On this iPad")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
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

    @ViewBuilder
    private var localQuickRows: some View {
        let liked = likedTracks
        let likedEmpty = liked.isEmpty
        VStack(spacing: 0) {
            NavigationLink {
                LikedSongsListView()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "heart.fill")
                        .foregroundStyle(.pink)
                        .frame(width: 44, height: 44)
                        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Liked Songs")
                            .font(.body.weight(.medium))
                            .foregroundStyle(.primary)
                        Text(likedEmpty ? "Songs you like are kept here on this iPad" : "\(liked.count) \(liked.count == 1 ? "song" : "songs") on this iPad")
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
            .buttonStyle(.plain)

            NavigationLink {
                HistoryListView()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "clock.arrow.circlepath")
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("History")
                            .font(.body.weight(.medium))
                            .foregroundStyle(.primary)
                        Text(historyCount == 0 ? "Nothing played yet" : "\(historyCount) recent \(historyCount == 1 ? "song" : "songs")")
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
            .buttonStyle(.plain)
        }
        .padding(.top, 4)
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
        .padding(.top, 4)
    }

    private func emptyHint(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 20)
    }
}

// MARK: - Local lists

struct LikedSongsListView: View {
    @Environment(AppModel.self) private var model

    private var liked: [Track] {
        _ = model.libraryRevision
        return model.library.snapshot.likedTracks
    }

    var body: some View {
        Group {
            let tracks = liked
            if tracks.isEmpty {
                ContentUnavailableView(
                    "No Liked Songs",
                    systemImage: "heart",
                    description: Text("Tap the heart on any song to keep it here.")
                )
            } else {
                List {
                    ForEach(tracks) { track in
                        TrackRow(track: track, tracks: tracks)
                            .listRowBackground(Color.clear)
                            .listRowSeparatorTint(.white.opacity(0.12))
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .navigationTitle("Liked Songs")
        .navigationBarTitleDisplayMode(.inline)
        .prismNavigationBackgroundClear()
    }
}

struct HistoryListView: View {
    @Environment(AppModel.self) private var model

    private var history: [Track] {
        _ = model.libraryRevision
        return model.library.snapshot.history
    }

    var body: some View {
        Group {
            let tracks = history
            if tracks.isEmpty {
                ContentUnavailableView(
                    "No History",
                    systemImage: "clock",
                    description: Text("Songs you play will show up here.")
                )
            } else {
                List {
                    ForEach(tracks) { track in
                        TrackRow(track: track, tracks: tracks)
                            .listRowBackground(Color.clear)
                            .listRowSeparatorTint(.white.opacity(0.12))
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .navigationTitle("History")
        .navigationBarTitleDisplayMode(.inline)
        .prismNavigationBackgroundClear()
    }
}
