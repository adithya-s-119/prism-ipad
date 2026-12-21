import MediaPlayer
import SwiftUI
import UIKit

/// The iPad's system output volume (the same level as the hardware buttons and Control Center)
/// rather than a second AVPlayer-only volume. `MPVolumeView` owns the slider and adjusts the
/// active audio session's output volume.
struct SystemVolumeSlider: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.setContentHuggingPriority(.defaultLow, for: .horizontal)
        container.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let volumeView = MPVolumeView()
        volumeView.translatesAutoresizingMaskIntoConstraints = false
        volumeView.showsRouteButton = false
        volumeView.showsVolumeSlider = true
        container.addSubview(volumeView)
        NSLayoutConstraint.activate([
            volumeView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            volumeView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            volumeView.topAnchor.constraint(equalTo: container.topAnchor),
            volumeView.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}
