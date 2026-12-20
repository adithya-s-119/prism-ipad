import SwiftUI
import PrismKit

struct QueueView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.prismAccent) private var accent

    private var upcoming: [(offset: Int, element: Track)] {
        let queue = model.player.queue
        guard let current = queue.currentIndex else {
            return Array(queue.tracks.enumerated())
        }
        let start = min(current + 1, queue.tracks.count)
        return Array(queue.tracks.enumerated()).filter { $0.offset >= start }
    }

    var body: some View {
        let queue = model.player.queue
        let next = upcoming
        if next.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "list.bullet")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                Text("Nothing up next")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let current = queue.current {
                    Text("Playing: \(current.title)")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .padding(.horizontal, 20)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(20)
        } else {
            ScrollView {
                LazyVStack(spacing: 2) {
                    if let current = queue.current {
                        label("Now Playing")
                        queueRow(current, highlighted: true)
                    }
                    upNextHeader
                    ForEach(next, id: \.offset) { entry in
                        Button {
                            Task { await model.player.jump(to: entry.offset) }
                        } label: {
                            queueRow(entry.element, highlighted: false)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button(role: .destructive) {
                                model.player.removeFromQueue(at: entry.offset)
                            } label: {
                                Label("Remove from Queue", systemImage: "trash")
                            }
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 12)
            }
        }
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.top, 4)
    }

    private var upNextHeader: some View {
        HStack {
            Text("Up Next")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer()
            Button("Clear") {
                model.player.clearUpcoming()
            }
            .font(.caption.weight(.semibold))
        }
        .padding(.horizontal, 8)
        .padding(.top, 4)
    }

    private func queueRow(_ track: Track, highlighted: Bool) -> some View {
        HStack(spacing: 10) {
            ArtworkView(url: track.thumbnailURL, size: 40, cornerRadius: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.subheadline.weight(highlighted ? .bold : .medium))
                    .foregroundStyle(highlighted ? accent : Color.primary)
                    .lineLimit(1)
                Text(track.artist)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if highlighted {
                Image(systemName: "waveform")
                    .foregroundStyle(accent)
                    .font(.caption)
            } else if let duration = track.durationSeconds {
                Text(TrackRow.format(duration))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 6)
        .contentShape(Rectangle())
    }
}
