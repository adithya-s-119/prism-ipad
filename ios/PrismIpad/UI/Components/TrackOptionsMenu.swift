import SwiftUI
import PrismKit

/// The player's overflow ("...") menu. Kept as an Equatable view so the player's periodic
/// playback-clock updates do not rebuild the open UIMenu and make it flicker.
struct TrackOptionsMenu: View, Equatable {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("lyricsOffsetMs") private var lyricsOffsetMs = 0.0

    let track: Track
    let isLiked: Bool
    let videoMode: Bool
    let videoLoading: Bool
    let videoUnavailable: Bool
    let canRomanize: Bool
    let romanizeLyrics: Bool
    let incognito: Bool
    let onNewPlaylist: (Track) -> Void
    let onShowImmersive: () -> Void
    let onShowLyricsSearch: () -> Void

    static func == (lhs: TrackOptionsMenu, rhs: TrackOptionsMenu) -> Bool {
        lhs.track == rhs.track &&
        lhs.isLiked == rhs.isLiked &&
        lhs.videoMode == rhs.videoMode &&
        lhs.videoLoading == rhs.videoLoading &&
        lhs.videoUnavailable == rhs.videoUnavailable &&
        lhs.canRomanize == rhs.canRomanize &&
        lhs.romanizeLyrics == rhs.romanizeLyrics &&
        lhs.incognito == rhs.incognito
    }

    var body: some View {
        Menu {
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
                onNewPlaylist(track)
            }
            if let shareURL = URL(string: "https://music.youtube.com/watch?v=\(track.videoId)") {
                ShareLink(item: shareURL) {
                    Label("Share Song", systemImage: "square.and.arrow.up")
                }
            }
            Button {
                model.player.setVideoMode(!model.player.videoMode)
            } label: {
                Label(
                    videoMode ? "Back to the Song" : (videoUnavailable ? "No Music Video" : "Music Video"),
                    systemImage: videoMode ? "music.note" : "play.rectangle"
                )
            }
            .disabled(videoLoading || (videoUnavailable && !videoMode))
            Button {
                model.setIncognitoMode(!model.player.incognitoMode)
            } label: {
                Label(
                    incognito ? "Turn Incognito Off" : "Incognito Mode",
                    systemImage: "eyeglasses"
                )
            }
            Menu {
                Button("Off") { model.player.cancelSleepTimer() }
                Button("15 Minutes") { model.player.startSleepTimer(minutes: 15) }
                Button("30 Minutes") { model.player.startSleepTimer(minutes: 30) }
                Button("60 Minutes") { model.player.startSleepTimer(minutes: 60) }
                Button("End of Track") { model.player.sleepAfterCurrentTrack() }
            } label: {
                Label("Sleep Timer", systemImage: "moon.zzz")
            }
            Menu {
                Button("Earlier by 0.25 s") { lyricsOffsetMs -= 250 }
                Button("Earlier by 0.5 s") { lyricsOffsetMs -= 500 }
                Button("Later by 0.25 s") { lyricsOffsetMs += 250 }
                Button("Later by 0.5 s") { lyricsOffsetMs += 500 }
                Button("Reset Sync") { lyricsOffsetMs = 0 }
            } label: {
                Label("Lyrics Sync", systemImage: "waveform")
            }
            if canRomanize {
                Button {
                    model.player.setRomanizeLyrics(!model.player.romanizeLyrics)
                } label: {
                    Label(
                        romanizeLyrics ? "Hide Romanization" : "Romanize Lyrics",
                        systemImage: "textformat.abc"
                    )
                }
            }
            Button {
                onShowImmersive()
            } label: {
                Label("Immersive Mode", systemImage: "arrow.up.left.and.arrow.down.right")
            }
            Button {
                onShowLyricsSearch()
            } label: {
                Label("Search Lyrics", systemImage: "magnifyingglass")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.primary.opacity(0.85))
                .frame(width: 36, height: 36)
                .background(Circle().fill(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08)))
        }
        .accessibilityLabel("Track options")
    }
}
