import SwiftUI
import PrismKit

struct LyricsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.prismAccent) private var accent
    @Binding var showSearch: Bool
    @AppStorage("lyricsOffsetMs") private var lyricsOffsetMs = 0.0
    @State private var userScrolledRecently = false
    @State private var scrollResetTask: Task<Void, Never>?

    var body: some View {
        Group {
            if let lyrics = model.player.lyrics {
                if lyrics.isSynced {
                    syncedView(lyrics.synced)
                } else if let plain = lyrics.plain, !plain.isEmpty {
                    ScrollView {
                        Text(plain)
                            .font(.body)
                            .multilineTextAlignment(.center)
                            .lineSpacing(6)
                            .frame(maxWidth: .infinity)
                            .padding(18)
                    }
                } else {
                    emptyView
                }
            } else {
                emptyView
            }
        }
    }

    private func currentLineIndex(in lines: [LyricLine], time: TimeInterval) -> Int? {
        let offset = lyricsOffsetMs / 1000.0
        var result: Int?
        for (index, line) in lines.enumerated() {
            if line.time <= time + 0.15 - offset {
                result = index
            } else {
                break
            }
        }
        return result
    }

    private func syncedView(_ lines: [LyricLine]) -> some View {
        let activeIndex = currentLineIndex(in: lines, time: model.player.currentTime)
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                        Button {
                            model.player.seek(to: line.time)
                        } label: {
                            Text(line.text)
                                .font(index == activeIndex ? .title3.weight(.bold) : .body)
                                .foregroundStyle(
                                    index == activeIndex ? accent : Color.primary.opacity(0.7)
                                )
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 2)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .id(index)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .onAppear {
                if let activeIndex {
                    proxy.scrollTo(activeIndex, anchor: .center)
                }
            }
            .onChange(of: activeIndex) { _, newValue in
                guard let newValue, !userScrolledRecently else { return }
                withAnimation(.easeInOut(duration: 0.35)) {
                    proxy.scrollTo(newValue, anchor: .center)
                }
            }
            .simultaneousGesture(
                DragGesture()
                    .onChanged { _ in
                        userScrolledRecently = true
                        scrollResetTask?.cancel()
                    }
                    .onEnded { _ in
                        scrollResetTask?.cancel()
                        scrollResetTask = Task {
                            try? await Task.sleep(for: .seconds(4))
                            guard !Task.isCancelled else { return }
                            userScrolledRecently = false
                        }
                    }
            )
        }
    }

    private var emptyView: some View {
        VStack(spacing: 12) {
            if model.player.isLoadingLyrics && model.player.lyricsEnabled {
                ProgressView()
                Text("Looking for lyrics…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Image(systemName: "text.quote")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text(model.player.lyricsEnabled ? "No lyrics found" : "Lyrics are turned off in Settings")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if model.player.lyricsEnabled {
                    Button {
                        showSearch = true
                    } label: {
                        Label("Search lyrics", systemImage: "magnifyingglass")
                    }
                    .glassButtonStyle()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(20)
    }
}

struct LyricsSearchSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var artist = ""
    @State private var results: [LyricsSearchResult] = []
    @State private var isSearching = false
    @State private var didSearch = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("Song title", text: $query)
                    TextField("Artist", text: $artist)
                    Button {
                        Task { await search() }
                    } label: {
                        if isSearching {
                            ProgressView()
                        } else {
                            Text("Search")
                        }
                    }
                    .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSearching)
                }
                if didSearch {
                    Section("Results") {
                        if results.isEmpty {
                            Text("No matching lyrics.")
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(results) { result in
                                Button {
                                    model.player.chooseLyrics(result)
                                    dismiss()
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(result.trackName)
                                                .font(.body.weight(.medium))
                                                .foregroundStyle(.primary)
                                            Text(result.artistName)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Text(result.synced.isSynced ? "Synced" : "Plain")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.secondary)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Search Lyrics")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                if query.isEmpty {
                    query = TrackQuery.cleanTitle(model.player.currentTrack?.title ?? "")
                    artist = model.player.currentTrack?.artist ?? ""
                }
            }
        }
    }

    private func search() async {
        isSearching = true
        didSearch = false
        results = await model.player.searchLyrics(
            query: query.trimmingCharacters(in: .whitespacesAndNewlines),
            artist: artist.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        isSearching = false
        didSearch = true
    }
}
