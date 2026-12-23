import SwiftUI
import PrismKit

struct TrackRow: View {
    @Environment(AppModel.self) private var model
    let track: Track
    let tracks: [Track]
    var showArtwork: Bool = true
    @State private var showNewPlaylist = false
    @State private var newPlaylistName = ""

    var body: some View {
        HStack(spacing: 12) {
            Button {
                Task { await model.play(track, in: tracks) }
            } label: {
                HStack(spacing: 12) {
                    if showArtwork {
                        ArtworkView(url: track.thumbnailURL, size: 52, cornerRadius: 8)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(.body.weight(.medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(track.artist)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    if let duration = track.durationSeconds {
                        Text(Self.format(duration))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .buttonStyle(.plain)

            Button {
                model.toggleLike(track)
            } label: {
                Image(systemName: isLiked ? "heart.fill" : "heart")
                    .foregroundStyle(isLiked ? Color.pink : Color.secondary)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isLiked ? "Unlike" : "Like")
        }
        .padding(.vertical, 4)
        .contextMenu {
            Button {
                model.toggleLike(track)
            } label: {
                Label(isLiked ? "Unlike" : "Like", systemImage: isLiked ? "heart.slash" : "heart")
            }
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
            AddToPlaylistMenu(track: track) {
                newPlaylistName = ""
                showNewPlaylist = true
            }
            if let url = URL(string: "https://music.youtube.com/watch?v=\(track.videoId)") {
                ShareLink(item: url) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
            }
        }
        .alert("New Playlist", isPresented: $showNewPlaylist) {
            TextField("Playlist name", text: $newPlaylistName)
            Button("Create") {
                let name = newPlaylistName.trimmingCharacters(in: .whitespacesAndNewlines)
                newPlaylistName = ""
                guard !name.isEmpty else { return }
                model.createLocalPlaylist(named: name, adding: track)
            }
            Button("Cancel", role: .cancel) {
                newPlaylistName = ""
            }
        } message: {
            Text("Create a playlist with this song.")
        }
    }

    private var isLiked: Bool {
        _ = model.libraryRevision
        return model.library.isLiked(track.videoId)
    }

    static func format(_ seconds: Int) -> String {
        let minutes = seconds / 60
        let remainder = seconds % 60
        return String(format: "%d:%02d", minutes, remainder)
    }
}
