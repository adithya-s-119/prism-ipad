import SwiftUI
import PrismKit

/// A dot-matrix mask: a grid of round dots through which the cover shows (Nothing skin's
/// artwork as an LED-like matrix).
struct DotMatrixMask: View {
    var spacing: CGFloat = 8
    var dotRatio: CGFloat = 0.58

    var body: some View {
        Canvas { context, size in
            let radius = spacing * dotRatio / 2
            var y = spacing / 2
            while y < size.height {
                var x = spacing / 2
                while x < size.width {
                    let rect = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
                    context.fill(Path(ellipseIn: rect), with: .color(.white))
                    x += spacing
                }
                y += spacing
            }
        }
    }
}

struct DotMatrixArtwork: View {
    let url: URL?
    let size: CGFloat

    var body: some View {
        ZStack {
            Color.black
            FillArtwork(url: url)
                .frame(width: size, height: size)
                .clipped()
                .saturation(0.25)
                .contrast(1.25)
                .brightness(0.08)
                .mask(DotMatrixMask(spacing: max(5, size / 56)))
            RadialGradient(
                colors: [Color.clear, Color.black.opacity(0.5)],
                center: .center,
                startRadius: size * 0.28,
                endRadius: size * 0.72
            )
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .stroke(Color.white.opacity(0.10), lineWidth: 1)
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
    }
}

/// Flow skin's passive fan of tall 5:7 cover cards around the current track, used as the
/// centrepiece of Immersive mode's Artwork view.
struct FlowFanArtwork: View {
    let tracks: [Track]
    let currentIndex: Int
    let isPlaying: Bool
    let size: CGSize

    private let visible = 3

    var body: some View {
        let baseHeight = min(max(size.height * 0.62, 220), 620)
        let baseWidth = baseHeight * 0.715
        let span = baseWidth * (2 * (0.66 + CGFloat(visible - 1) * 0.5) + 0.9)
        let fit = min(1, size.width / max(span, 1), size.height / max(baseHeight * 1.06, 1))
        ZStack {
            ForEach(-visible...visible, id: \.self) { offset in
                let target = currentIndex + offset
                if tracks.indices.contains(target) {
                    let cardTrack = tracks[target]
                    let a = abs(offset)
                    let sign = offset == 0 ? 0.0 : (offset > 0 ? 1.0 : -1.0)
                    let x = offset == 0
                        ? CGFloat(0)
                        : CGFloat(sign * (0.66 + Double(a - 1) * 0.5)) * baseWidth
                    let rotate = offset == 0 ? 0.0 : -sign * (30.0 + Double(min(a - 1, 2)) * 4.0)
                    let scale = CGFloat(1.0 - Double(min(a, visible + 1)) * 0.075)
                    flowCard(cardTrack: cardTrack, cardWidth: baseWidth, cardHeight: baseHeight, isFront: offset == 0)
                        .rotation3DEffect(
                            .degrees(rotate),
                            axis: (x: 0, y: 1, z: 0),
                            anchor: .center,
                            perspective: 0.66
                        )
                        .scaleEffect(scale)
                        .offset(x: x, y: 0)
                        .zIndex(Double(20 - a))
                        .opacity(a > visible ? 0 : 1)
                        .overlay(
                            RoundedRectangle(cornerRadius: baseHeight * 0.052, style: .continuous)
                                .fill(Color.black.opacity(Double(min(a, visible)) * 0.10))
                        )
                }
            }
        }
        .scaleEffect(fit)
        .frame(width: size.width, height: size.height)
    }

    private func flowCard(cardTrack: Track, cardWidth: CGFloat, cardHeight: CGFloat, isFront: Bool) -> some View {
        let radius = cardHeight * 0.052
        let bezel = cardHeight * 0.007
        return ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 42.0 / 255.0, green: 43.0 / 255.0, blue: 48.0 / 255.0),
                            Color(red: 12.0 / 255.0, green: 12.0 / 255.0, blue: 15.0 / 255.0),
                            Color(red: 8.0 / 255.0, green: 8.0 / 255.0, blue: 10.0 / 255.0),
                            Color(red: 29.0 / 255.0, green: 30.0 / 255.0, blue: 34.0 / 255.0)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            ZStack(alignment: .bottomLeading) {
                FillArtwork(url: cardTrack.thumbnailURL)
                    .frame(width: cardWidth - bezel * 2, height: cardHeight - bezel * 2)
                    .clipped()
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.66),
                        .init(color: Color.black.opacity(0.22), location: 0.82),
                        .init(color: Color.black.opacity(0.50), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                if isFront {
                    VStack(alignment: .leading, spacing: max(cardHeight * 0.005, 1)) {
                        Text(cardTrack.title)
                            .font(.system(size: max(cardHeight * 0.058, 10), weight: .bold))
                            .foregroundStyle(Color.white.opacity(0.96))
                            .lineLimit(1)
                        Text(cardTrack.artist)
                            .font(.system(size: max(cardHeight * 0.046, 9), weight: .bold))
                            .foregroundStyle(Color.white.opacity(0.72))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, cardHeight * 0.04)
                    .padding(.bottom, cardHeight * 0.045)
                    .shadow(color: .black.opacity(0.55), radius: 4, y: 2)
                }
            }
            .frame(width: cardWidth - bezel * 2, height: cardHeight - bezel * 2)
            .clipShape(RoundedRectangle(cornerRadius: radius - bezel, style: .continuous))
            .padding(bezel)
            if isFront {
                VStack {
                    HStack {
                        Spacer()
                        FlowEqualizerBars(isPlaying: isPlaying)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(Color(red: 10.0 / 255.0, green: 10.0 / 255.0, blue: 12.0 / 255.0).opacity(0.62)))
                            .overlay(Capsule().stroke(Color.white.opacity(0.10), lineWidth: 0.8))
                    }
                    Spacer()
                }
                .padding(cardHeight * 0.04)
            }
        }
        .frame(width: cardWidth, height: cardHeight)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .stroke(Color.white.opacity(0.10), lineWidth: 1)
        )
        .shadow(color: .black.opacity(isFront ? 0.55 : 0.35), radius: isFront ? 20 : 12, y: isFront ? 14 : 8)
    }
}
