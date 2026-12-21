import SwiftUI
import PrismKit

/// A ready-to-play mood mix (For you, Gym, Chill, ...) opened from a Home mood tile.
struct MoodMixView: View {
    @Environment(AppModel.self) private var model
    let tileId: String

    @State private var mix: MoodMixResult?
    @State private var isLoading = true
    @State private var errorText: String?

    private var tile: MoodTile? {
        MoodTile.all.first { $0.id == tileId }
    }

    private var title: String {
        guard let tile else { return "Mix" }
        return tile.id == MoodTile.forYouId ? "For you" : "\(tile.label) mix"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let mix {
                    content(mix)
                } else if isLoading {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("Building \(title)…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 60)
                } else if let errorText {
                    VStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text(errorText)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button("Try Again") {
                            Task { await load(force: true) }
                        }
                        .glassButtonStyle()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 50)
                    .padding(.horizontal, 24)
                }
            }
            .padding(.vertical, 14)
        }
        .background(PrismBackground())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .prismNavigationBackgroundClear()
        .task(id: tileId) { await load(force: false) }
    }

    @ViewBuilder
    private func content(_ mix: MoodMixResult) -> some View {
        let tile = mix.tile
        let description = tile.id == MoodTile.forYouId
            ? "New songs close to what you play. Refreshed every day."
            : "The songs YouTube Music's \(tile.label) playlists agree on, ordered for your taste. Refreshed every day."
        HStack(alignment: .center, spacing: 14) {
            ArtworkView(url: mix.tracks.first?.thumbnailURL, size: 128, cornerRadius: 16)
                .shadow(color: .black.opacity(0.35), radius: 12, y: 6)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.title2.weight(.bold))
                    .lineLimit(2)
                Text("Made for you · \(mix.tracks.count) songs")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Text(description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                HStack(spacing: 8) {
                    Button {
                        Task { await model.player.play(tracks: mix.tracks, startAt: 0) }
                    } label: {
                        Label("Play", systemImage: "play.fill")
                    }
                    .glassButtonStyle(prominent: true)
                    Button {
                        Task { await model.player.playShuffled(mix.tracks) }
                    } label: {
                        Label("Shuffle", systemImage: "shuffle")
                    }
                    .glassButtonStyle()
                }
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 20)

        ForEach(mix.tracks) { track in
            TrackRow(track: track, tracks: mix.tracks)
                .padding(.horizontal, 20)
        }

        if !mix.sources.isEmpty {
            Text("More \(tile.label) playlists")
                .font(.title3.weight(.semibold))
                .padding(.horizontal, 20)
                .padding(.top, 8)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(mix.sources) { playlist in
                        NavigationLink(
                            value: CollectionRoute(
                                browseId: playlist.id,
                                title: playlist.title,
                                params: playlist.params
                            )
                        ) {
                            VStack(alignment: .leading, spacing: 6) {
                                ArtworkView(url: playlist.thumbnailURL, size: 150, cornerRadius: 14)
                                Text(playlist.title)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                Text(playlist.author ?? "Playlist")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .frame(width: 150, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
            }
        }
    }

    private func load(force: Bool) async {
        guard let tile else {
            errorText = "Unknown mood."
            isLoading = false
            return
        }
        if mix != nil && !force { return }
        isLoading = true
        errorText = nil
        do {
            mix = try await model.loadMoodMix(tile, force: force)
        } catch {
            errorText = error.localizedDescription
        }
        isLoading = false
    }
}
