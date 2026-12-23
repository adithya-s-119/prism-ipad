import SwiftUI
import PrismKit

/// Floating iOS-style mini player pill: frosted capsule, cover, title/artist, accent-tinted
/// transport controls and a thin progress bar along the bottom.
struct MiniPlayerBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.prismAccent) private var accent
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("glassStyle") private var glassStyle = GlassStyle.off.rawValue
    @Binding var showNowPlaying: Bool

    private var progress: Double {
        guard model.player.duration > 0 else { return 0 }
        return min(max(model.player.currentTime / model.player.duration, 0), 1)
    }

    var body: some View {
        if let track = model.player.currentTrack {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    ArtworkView(url: model.resolvedArtworkURL ?? track.thumbnailURL, size: 42, cornerRadius: 8)
                        .shadow(color: .black.opacity(colorScheme == .dark ? 0.35 : 0.14), radius: 5, y: 2)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(track.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        secondaryLine(track: track)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Button {
                        model.player.togglePlayPause()
                    } label: {
                        Group {
                            if model.player.isLoading {
                                ProgressView()
                                    .tint(accent)
                            } else {
                                Image(systemName: model.player.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 17, weight: .semibold))
                                    .contentTransition(.symbolEffect(.replace))
                            }
                        }
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06)))
                        .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(accent)
                    .accessibilityLabel(model.player.isPlaying ? "Pause" : "Play")

                    Button {
                        Task { await model.player.next() }
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(width: 38, height: 38)
                            .background(Circle().fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06)))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(accent)
                    .accessibilityLabel("Next")
                }
                .padding(.leading, 9)
                .padding(.trailing, 8)
                .frame(height: 56)

                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.10))
                        Capsule()
                            .fill(accent.opacity(0.95))
                            .frame(width: proxy.size.width * progress)
                    }
                }
                .frame(height: 2.5)
                .padding(.horizontal, 16)
                .padding(.bottom, 5)
                .animation(.linear(duration: 0.25), value: progress)
            }
            .background { pillBackground }
            .contentShape(Capsule())
            .onTapGesture { showNowPlaying = true }
        }
    }

    @ViewBuilder
    private func secondaryLine(track: Track) -> some View {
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
            HStack(spacing: 4) {
                Text(track.artist)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if model.player.incognitoMode {
                    Image(systemName: "eyeglasses")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(accent)
                        .accessibilityLabel("Incognito mode is on")
                }
            }
        }
    }

    @ViewBuilder
    private var pillBackground: some View {
        let isLiquid = (GlassStyle(rawValue: glassStyle) ?? .off).isLiquid
        if isLiquid, #available(iOS 26.0, *) {
            Capsule()
                .fill(Color.clear)
                .glassEffect(.regular, in: Capsule())
        } else {
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(
                    Capsule().fill(Color.black.opacity(colorScheme == .dark ? 0.18 : 0.0))
                )
                .overlay(
                    Capsule().strokeBorder(
                        Color.white.opacity(colorScheme == .dark ? 0.16 : 0.45),
                        lineWidth: 0.8
                    )
                )
                .shadow(
                    color: .black.opacity(colorScheme == .dark ? 0.35 : 0.12),
                    radius: 14,
                    y: 6
                )
        }
    }
}
