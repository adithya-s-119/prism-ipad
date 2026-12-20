import SwiftUI
import PrismKit

/// Prism-style Replay: listening totals plus most played songs and artists from local history.
struct ReplayView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let snap = snapshot
        let songs = topTracks
        let artists = topArtists
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 150), spacing: 12)],
                        spacing: 12
                    ) {
                        statCard(value: "\(model.library.totalPlays)", label: "Total plays")
                        statCard(value: "\(snap.likedTracks.count)", label: "Liked songs")
                        statCard(value: "\(snap.playlists.count)", label: "Local playlists")
                        statCard(value: "\(artists.count)", label: "Artists played")
                    }
                    .padding(.horizontal, 20)

                    if songs.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "chart.bar.xaxis")
                                .font(.largeTitle)
                                .foregroundStyle(.secondary)
                            Text("Play some songs to build your Replay.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 50)
                    } else {
                        Text("Top songs")
                            .font(.title3.weight(.semibold))
                            .padding(.horizontal, 20)
                        ForEach(Array(songs.enumerated()), id: \.element.id) { index, entry in
                            HStack(spacing: 8) {
                                Text("\(index + 1)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 22, alignment: .trailing)
                                TrackRow(track: entry.track, tracks: songs.map(\.track))
                                Text("\(entry.count)×")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 20)
                        }
                        if !artists.isEmpty {
                            Text("Top artists")
                                .font(.title3.weight(.semibold))
                                .padding(.horizontal, 20)
                                .padding(.top, 6)
                            ForEach(Array(artists.enumerated()), id: \.element.id) { index, artist in
                                HStack(spacing: 10) {
                                    Text("\(index + 1)")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                        .frame(width: 22, alignment: .trailing)
                                    Image(systemName: "music.mic")
                                        .foregroundStyle(.secondary)
                                        .frame(width: 32, height: 32)
                                    Text(artist.name)
                                        .font(.body.weight(.medium))
                                        .lineLimit(1)
                                    Spacer()
                                    Text("\(artist.count) \(artist.count == 1 ? "play" : "plays")")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 20)
                                .padding(.vertical, 5)
                            }
                        }
                    }
                }
                .padding(.vertical, 16)
            }
            .navigationTitle("Replay")
            .prismNavigationBackgroundClear()
        }
    }

    private var snapshot: LibrarySnapshot {
        _ = model.libraryRevision
        return model.library.snapshot
    }

    private var topTracks: [TrackCount] {
        _ = model.libraryRevision
        return model.library.topTracks(limit: 10)
    }

    private var topArtists: [ArtistCount] {
        _ = model.libraryRevision
        return model.library.topArtists(limit: 10)
    }

    private func statCard(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value)
                .font(.title.weight(.bold))
                .monospacedDigit()
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(cornerRadius: 18)
    }
}
