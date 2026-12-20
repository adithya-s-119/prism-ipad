import SwiftUI
import PrismKit

struct PlaylistDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let playlistID: UUID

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
                        ForEach(playlist.tracks) { track in
                            TrackRow(track: track, tracks: playlist.tracks)
                                .listRowBackground(Color.clear)
                                .listRowSeparatorTint(.white.opacity(0.12))
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button(role: .destructive) {
                                        model.library.removeTrack(videoId: track.videoId, fromPlaylist: playlistID)
                                        model.touchLibrary()
                                    } label: {
                                        Label("Remove", systemImage: "trash")
                                    }
                                }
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
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    dismiss()
                } label: {
                    Label("Back", systemImage: "chevron.left")
                }
                .accessibilityLabel("Back")
            }
            if playlist != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .destructive) {
                        model.library.deletePlaylist(playlistID)
                        model.touchLibrary()
                        dismiss()
                    } label: {
                        Image(systemName: "trash")
                    }
                    .accessibilityLabel("Delete Playlist")
                }
            }
        }
    }

    private var playlist: LocalPlaylist? {
        _ = model.libraryRevision
        return model.library.snapshot.playlists.first { $0.id == playlistID }
    }
}
