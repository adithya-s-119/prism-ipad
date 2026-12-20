import SwiftUI
import PrismKit

struct CollectionRoute: Hashable {
    let browseId: String
    let title: String
    let params: String?

    init(browseId: String, title: String, params: String? = nil) {
        self.browseId = browseId
        self.title = title
        self.params = params
    }
}

struct CollectionView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let browseId: String
    var fallbackTitle: String = ""
    var params: String? = nil

    @State private var page: CollectionPage?
    @State private var isLoading = false
    @State private var errorText: String?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                if let errorText {
                    VStack(spacing: 10) {
                        Text(errorText)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Button("Retry") { Task { await load(force: true) } }
                            .glassButtonStyle()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
                } else if let page {
                    if !page.tracks.isEmpty {
                        HStack(spacing: 12) {
                            Button {
                                Task { await model.player.play(tracks: page.tracks, startAt: 0) }
                            } label: {
                                Label("Play", systemImage: "play.fill")
                            }
                            .glassButtonStyle(prominent: true)
                            Button {
                                Task { await model.player.playShuffled(page.tracks) }
                            } label: {
                                Label("Shuffle", systemImage: "shuffle")
                            }
                            .glassButtonStyle()
                            Spacer()
                            Text("\(page.tracks.count) \(page.tracks.count == 1 ? "song" : "songs")")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 4)
                    }
                    if page.tracks.isEmpty && page.albums.isEmpty && page.playlists.isEmpty && !isLoading {
                        Text("Nothing to play here yet.")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                    }
                    ForEach(page.tracks) { track in
                        TrackRow(track: track, tracks: page.tracks)
                            .padding(.horizontal, 16)
                    }
                    if !page.albums.isEmpty {
                        gridSection(title: "Albums") {
                            ForEach(page.albums) { album in
                                NavigationLink(value: CollectionRoute(browseId: album.browseId, title: album.title)) {
                                    gridCard(title: album.title, subtitle: album.artist ?? "Album", url: album.thumbnailURL)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    if !page.playlists.isEmpty {
                        gridSection(title: "Playlists") {
                            ForEach(page.playlists) { playlist in
                                NavigationLink(
                                    value: CollectionRoute(
                                        browseId: playlist.id,
                                        title: playlist.title,
                                        params: playlist.params
                                    )
                                ) {
                                    gridCard(title: playlist.title, subtitle: playlist.author ?? "Playlist", url: playlist.thumbnailURL)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                if isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                }
            }
            .padding(.vertical, 12)
        }
        .navigationTitle(page?.title ?? (fallbackTitle.isEmpty ? "Collection" : fallbackTitle))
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
        }
        .task(id: browseId + "|" + (params ?? "")) { await load(force: false) }
        .prismNavigationBackgroundClear()
    }

    @ViewBuilder
    private func gridSection<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.title3.weight(.semibold))
                .padding(.horizontal, 16)
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 150), spacing: 16)],
                alignment: .leading,
                spacing: 16
            ) {
                content()
            }
            .padding(.horizontal, 16)
        }
        .padding(.top, 8)
    }

    private func gridCard(title: String, subtitle: String, url: URL?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ArtworkView(url: url, size: 150, cornerRadius: 14)
            Text(title)
                .font(.subheadline.weight(.medium))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func load(force: Bool) async {
        if !force, page != nil { return }
        isLoading = true
        errorText = nil
        do {
            page = try await model.client.browse(browseId: browseId, params: params)
        } catch {
            if page == nil {
                errorText = "Couldn't load this page. Check your connection and try again."
            }
        }
        isLoading = false
    }
}
