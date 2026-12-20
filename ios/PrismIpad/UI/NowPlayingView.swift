import SwiftUI

struct NowPlayingView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            PrismBackground()
            VStack(spacing: 16) {
                Text("Now Playing")
                    .font(.title)
                Button("Close") {
                    dismiss()
                }
                .glassButtonStyle()
            }
        }
    }
}
