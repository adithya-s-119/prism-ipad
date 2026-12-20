import SwiftUI
import PrismKit

struct PlaylistDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let playlistID: UUID

    @State private var showRename = false
    @State private var renameText = ""

    var body: some View {
        Group {
            if let playlist {
                if playlist.tracks.isEmpty {
                    ContentUnavailableView(
                        "No Songs",
                        systemImage: "music.note",
                        description: Text("Add songs from any track's menu.")
                    )
                } else {
                    List {
                        Section {
                            ForEach(playlist.tracks) { track in
                                TrackRow(track: track, tracks: playlist.tracks)
                                    .listRowBackground(Color.clear)
                                    .listRowSeparatorTint(.white.opacity(0.12))
                                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                        Button(role: .destructive) {
                                            model.removeTrack(videoId: track.videoId, fromLocalPlaylist: playlistID)
                                        } label: {
                                            Label("Remove", systemImage: "trash")
                                        }
                                    }
                            }
                        } footer: {
                            Text(playlist.remoteId != nil ? "Synced to YouTube Music" : "Saved on this iPad")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            } else {
                ContentUnavailableView("Playlist Deleted", systemImage: "trash")
            }
        }
        .navigationTitle(playlist?.name ?? "Playlist")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .prismNavigationBackgroundClear()
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    dismiss()
                } label: {
                    Label("Back", systemImage: "chevron.left")
                }
                .accessibilityLabel("Back")
            }
            if let playlist {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        renameText = playlist.name
                        showRename = true
                    } label: {
                        Image(systemName: "pencil")
                    }
                    .accessibilityLabel("Rename Playlist")
                    Button(role: .destructive) {
                        model.deleteLocalPlaylist(playlistID)
                        dismiss()
                    } label: {
                        Image(systemName: "trash")
                    }
                    .accessibilityLabel("Delete Playlist")
                }
            }
        }
        .alert("Rename Playlist", isPresented: $showRename) {
            TextField("Playlist name", text: $renameText)
            Button("Save") {
                model.renameLocalPlaylist(playlistID, name: renameText)
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var playlist: LocalPlaylist? {
        _ = model.libraryRevision
        return model.library.snapshot.playlists.first { $0.id == playlistID }
    }
}
