import SwiftUI

struct ArtworkView: View {
    let url: URL?
    var size: CGFloat = 56
    var cornerRadius: CGFloat = 8

    var body: some View {
        Group {
            if let url {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    default:
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.45, green: 0.25, blue: 0.85),
                    Color(red: 0.85, green: 0.2, blue: 0.5)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: "music.note")
                .font(.system(size: max(14, size * 0.35)))
                .foregroundStyle(.white.opacity(0.85))
        }
    }
}

/// Square artwork that fills whatever width it is given (for grid cards). Pass `circular: true`
/// for round artist cards.
struct FlexibleArtwork: View {
    let url: URL?
    var cornerRadius: CGFloat = 14
    var circular: Bool = false

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ArtworkView(url: url, size: side, cornerRadius: circular ? side / 2 : cornerRadius)
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}
