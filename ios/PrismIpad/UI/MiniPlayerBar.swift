import SwiftUI

struct MiniPlayerBar: View {
    @Environment(AppModel.self) private var model
    @Binding var showNowPlaying: Bool

    var body: some View {
        if let track = model.player.currentTrack {
            HStack(spacing: 12) {
                ArtworkView(url: model.resolvedArtworkURL ?? track.thumbnailURL, size: 44, cornerRadius: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    if model.player.errorMessage != nil {
                        Text("Playback failed — tap for details")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .lineLimit(1)
                    } else if model.player.isLoading {
                        Text("Loading…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else {
                        Text(track.artist)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                Button {
                    model.player.togglePlayPause()
                } label: {
                    if model.player.isLoading {
                        ProgressView()
                            .frame(width: 40, height: 40)
                    } else {
                        Image(systemName: model.player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title3)
                            .frame(width: 40, height: 40)
                    }
                }
                .glassButtonStyle()
                .accessibilityLabel(model.player.isPlaying ? "Pause" : "Play")

                Button {
                    Task { await model.player.next() }
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.body)
                        .frame(width: 40, height: 40)
                }
                .glassButtonStyle()
                .accessibilityLabel("Next")
            }
            .padding(.horizontal, 12)
            .frame(height: 64)
            .glassSurface(cornerRadius: 22)
            .contentShape(Rectangle())
            .onTapGesture { showNowPlaying = true }
        }
    }
}
