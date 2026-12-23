import SwiftUI
import PrismKit

/// Shared "Add to Playlist" submenu used by song rows and the Now Playing options menu.
/// Lists the local playlists on this iPad, the signed-in YouTube Music playlists, and always
/// offers creating a new playlist that receives the song.
struct AddToPlaylistMenu: View {
    @Environment(AppModel.self) private var model
    let track: Track
    let onNewPlaylist: () -> Void

    var body: some View {
        Menu {
            if !localPlaylists.isEmpty {
                Section("This iPad") {
                    ForEach(localPlaylists) { playlist in
                        Button(playlist.name) {
                            model.addTrack(track, toLocalPlaylist: playlist.id)
                        }
                    }
                }
            }
            if !remotePlaylists.isEmpty {
                Section("YouTube Music") {
                    ForEach(remotePlaylists) { playlist in
                        Button(playlist.title) {
                            Task { await model.addTrack(track, toRemotePlaylist: playlist.id) }
                        }
                    }
                }
            }
            if !localPlaylists.isEmpty || !remotePlaylists.isEmpty {
                Divider()
            }
            Button {
                onNewPlaylist()
            } label: {
                Label("New Playlist...", systemImage: "plus")
            }
        } label: {
            Label("Add to Playlist", systemImage: "text.badge.plus")
        }
    }

    private var localPlaylists: [LocalPlaylist] {
        _ = model.libraryRevision
        return model.library.snapshot.playlists
    }

    private var remotePlaylists: [PlaylistSummary] {
        model.remotePlaylists
    }
}
