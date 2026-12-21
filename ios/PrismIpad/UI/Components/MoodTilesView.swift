import SwiftUI
import PrismKit

struct MoodRoute: Hashable {
    let tileId: String
}

/// Home's row of mood photo tiles (For you, Gym, Chill, Focus, Party, Romance, Sad, Sleep),
/// ported from Dot-Play. Each tile opens a ready-to-play mood mix.
struct MoodTilesRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let tiles = model.availableMoodTiles()
        if !tiles.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Moods")
                    .font(.title3.weight(.semibold))
                    .padding(.horizontal, 20)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(tiles) { tile in
                            NavigationLink(value: MoodRoute(tileId: tile.id)) {
                                MoodTileCard(tile: tile)
                            }
                            .buttonStyle(MoodTileButtonStyle())
                            .accessibilityLabel(tile.id == MoodTile.forYouId ? "For you mix" : "\(tile.label) mix")
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 4)
                }
            }
        }
    }
}

private struct MoodTileCard: View {
    let tile: MoodTile
    private let width: CGFloat = 190
    private let height: CGFloat = 127

    private var gradient: LinearGradient {
        let colors = tile.gradientHex.map { RGBColor(hex: $0).color }
        return LinearGradient(
            colors: colors.isEmpty ? [Color.gray, Color.black] : colors,
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            gradient
            Image(tile.photoName)
                .resizable()
                .scaledToFill()
                .frame(width: width, height: height)
                .clipped()
            LinearGradient(
                colors: [
                    Color.black.opacity(0),
                    Color.black.opacity(0.28),
                    Color.black.opacity(0.72)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            Text(tile.label)
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .padding(.bottom, 12)
                .shadow(color: .black.opacity(0.55), radius: 6, y: 1)
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.32), radius: 10, y: 6)
    }
}

private struct MoodTileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.76), value: configuration.isPressed)
    }
}
