import SwiftUI
import PrismKit

struct ShelfView: View {
    @Environment(AppModel.self) private var model
    let section: HomeSection

    private var tracks: [Track] {
        section.items.compactMap { item in
            if case .track(let track) = item { return track }
            return nil
        }
    }

    /// Quick picks start a song radio from the tapped song, as in Prism and YouTube Music.
    private var playsAsRadio: Bool {
        section.title.lowercased().contains("quick pick")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(section.title)
                .font(.title3.weight(.semibold))
                .padding(.horizontal, 20)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 16) {
                    ForEach(Array(section.items.enumerated()), id: \.offset) { _, item in
                        card(for: item)
                    }
                }
                .padding(.horizontal, 20)
            }
        }
    }

    @ViewBuilder
    private func card(for item: HomeItem) -> some View {
        switch item {
        case .track(let track):
            Button {
                Task {
                    if playsAsRadio {
                        await model.player.playRadio(for: track)
                    } else {
                        await model.play(track, in: tracks)
                    }
                }
            } label: {
                cardLabel(title: track.title, subtitle: track.artist, url: track.thumbnailURL)
            }
            .buttonStyle(.plain)
        case .album(let album):
            NavigationLink(value: CollectionRoute(browseId: album.browseId, title: album.title)) {
                cardLabel(title: album.title, subtitle: album.artist ?? "Album", url: album.thumbnailURL)
            }
            .buttonStyle(.plain)
        case .artist(let artist):
            NavigationLink(value: CollectionRoute(browseId: artist.browseId, title: artist.name)) {
                cardLabel(title: artist.name, subtitle: "Artist", url: artist.thumbnailURL)
            }
            .buttonStyle(.plain)
        case .playlist(let playlist):
            NavigationLink(
                value: CollectionRoute(browseId: playlist.id, title: playlist.title, params: playlist.params)
            ) {
                cardLabel(title: playlist.title, subtitle: playlist.author ?? "Playlist", url: playlist.thumbnailURL)
            }
            .buttonStyle(.plain)
        case .link(let title, let browseId, let params):
            NavigationLink(value: CollectionRoute(browseId: browseId, title: title, params: params)) {
                cardLabel(title: title, subtitle: "Browse", url: nil)
            }
            .buttonStyle(.plain)
        }
    }

    private func cardLabel(title: String, subtitle: String, url: URL?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ArtworkView(url: url, size: 160, cornerRadius: 14)
            Text(title)
                .font(.subheadline.weight(.medium))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(width: 160, alignment: .leading)
        .contentShape(Rectangle())
    }
}
