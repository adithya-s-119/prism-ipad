import AVFoundation
import MediaPlayer
import QuartzCore
import SwiftUI
import UIKit

/// Owns the hidden `MPVolumeView` used to change the iPad's system output volume, while the
/// cassette skin draws its own physical fader.
final class SystemVolumeController: ObservableObject {
    @Published var volume: Double = Double(AVAudioSession.sharedInstance().outputVolume)
    weak var slider: UISlider?
    var isDragging = false

    private var observation: NSKeyValueObservation?
    private var lastProgrammaticSet: CFTimeInterval = 0

    func attach(_ slider: UISlider) {
        guard self.slider !== slider else { return }
        self.slider = slider
        slider.isContinuous = true
        slider.setValue(Float(volume), animated: false)
        observation = slider.observe(\.value, options: [.new]) { [weak self] slider, _ in
            let value = Double(slider.value)
            DispatchQueue.main.async {
                guard let self, !self.isDragging else { return }
                if abs(self.volume - value) > 0.002 {
                    self.volume = value
                }
            }
        }
    }

    func refresh() {
        guard !isDragging else { return }
        let current = Double(AVAudioSession.sharedInstance().outputVolume)
        if current.isFinite, abs(current - volume) > 0.005 {
            volume = min(max(current, 0), 1)
        }
    }

    func refreshIfIdle() {
        guard !isDragging, CACurrentMediaTime() - lastProgrammaticSet > 0.4 else { return }
        let current = Double(AVAudioSession.sharedInstance().outputVolume)
        if current.isFinite, abs(current - volume) > 0.02 {
            volume = min(max(current, 0), 1)
        }
    }

    func setVolume(_ value: Double) {
        let clamped = min(max(value, 0), 1)
        volume = clamped
        lastProgrammaticSet = CACurrentMediaTime()
        guard let slider else { return }
        slider.setValue(Float(clamped), animated: false)
        slider.sendActions(for: .valueChanged)
    }
}

/// A tiny, effectively hidden MPVolumeView that gives us a system volume UISlider to drive.
struct VolumeViewBridge: UIViewRepresentable {
    let controller: SystemVolumeController

    func makeUIView(context: Context) -> VolumeHostView {
        let view = VolumeHostView()
        view.onSlider = { [weak controller] slider in
            controller?.attach(slider)
        }
        return view
    }

    func updateUIView(_ uiView: VolumeHostView, context: Context) {}
}

final class VolumeHostView: UIView {
    var onSlider: ((UISlider) -> Void)?

    private let volumeView = MPVolumeView()
    private var reported = false
    private var retryScheduled = false
    private var attempts = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        clipsToBounds = false
        volumeView.showsRouteButton = false
        volumeView.showsVolumeSlider = true
        volumeView.alpha = 0.01
        volumeView.isUserInteractionEnabled = false
        addSubview(volumeView)
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        volumeView.frame = bounds
        volumeView.layoutIfNeeded()
        reportSliderIfNeeded()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            setNeedsLayout()
            reportSliderIfNeeded()
        }
    }

    private func reportSliderIfNeeded() {
        guard !reported else { return }
        if let slider = Self.findSlider(in: volumeView) {
            reported = true
            onSlider?(slider)
            return
        }
        guard !retryScheduled, attempts < 20 else { return }
        attempts += 1
        retryScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            guard let self else { return }
            self.retryScheduled = false
            self.reportSliderIfNeeded()
        }
    }

    private static func findSlider(in view: UIView) -> UISlider? {
        if let slider = view as? UISlider { return slider }
        for subview in view.subviews {
            if let found = findSlider(in: subview) { return found }
        }
        return nil
    }
}

/// Physical-looking console volume fader for the cassette deck: a recessed dark slot with
/// printed tick marks, an amber level line and a brushed-metal fader cap that travels across it.
/// It still drives the iPad's real system output volume (through the hidden MPVolumeView).
struct CassetteVolumeFader: View {
    let u: CGFloat
    @StateObject private var controller = SystemVolumeController()
    @State private var dragging = false

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let pad = max(0.32 * u, 2.5)
            let capWidth = max(1.32 * u, 9)
            let capHeight = max(min(size.height * 0.86, 2.75 * u), 12)
            let start = pad + capWidth / 2
            let end = max(start + 1, size.width - pad - capWidth / 2)
            let travel = max(end - start, 1)
            let knobX = start + travel * CGFloat(min(max(controller.volume, 0), 1))
            let centerY = size.height * 0.60
            let slotHeight = max(min(size.height * 0.18, 0.62 * u), 3.5)
            let tickTop = max(0.16 * u, 1.5)
            let tickBottom = max(0.36 * u, 3.2)
            let majorHeight = max(0.62 * u, 5.5)
            let minorHeight = max(0.40 * u, 3.5)
            let plateRadius = max(min(0.48 * u, size.height * 0.24), 3)

            ZStack(alignment: .topLeading) {
                // Recessed mounting plate on the deck.
                RoundedRectangle(cornerRadius: plateRadius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(white: 0.33), Color(white: 0.24), Color(white: 0.16)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: plateRadius, style: .continuous)
                            .stroke(Color.black.opacity(0.62), lineWidth: max(0.6, 0.1 * u))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: plateRadius - 1, style: .continuous)
                            .stroke(Color.white.opacity(0.14), lineWidth: 0.6)
                            .padding(1)
                    )
                    .shadow(color: .black.opacity(0.38), radius: 0.28 * u, y: 0.16 * u)

                // Printed scale marks.
                ForEach(0..<11, id: \.self) { index in
                    let major = index == 0 || index == 5 || index == 10
                    let x = start + travel * CGFloat(index) / 10
                    Capsule()
                        .fill(Color(white: 0.82).opacity(major ? 0.78 : 0.42))
                        .frame(width: max(0.14 * u, 1), height: major ? majorHeight : minorHeight)
                        .position(x: x, y: tickTop + (major ? majorHeight : minorHeight) / 2)
                }

                // Recessed slot.
                RoundedRectangle(cornerRadius: slotHeight / 2, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(white: 0.05), Color(white: 0.13)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: slotHeight / 2, style: .continuous)
                            .stroke(Color.black.opacity(0.85), lineWidth: 0.8)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: slotHeight / 2, style: .continuous)
                            .stroke(Color.white.opacity(0.10), lineWidth: 0.5)
                            .padding(0.7)
                    )
                    .frame(width: max(size.width - pad * 2, 1), height: slotHeight)
                    .position(x: size.width / 2, y: centerY)

                // Amber level line inside the recessed slot.
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 1.0, green: 0.78, blue: 0.34),
                                Color(red: 1.0, green: 0.48, blue: 0.10)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(knobX - pad, 0), height: max(slotHeight * 0.34, 1.2))
                    .position(
                        x: pad + max(knobX - pad, 0) / 2,
                        y: centerY
                    )
                    .shadow(color: Color(red: 1.0, green: 0.5, blue: 0.1).opacity(0.55), radius: 2)

                // Brushed-metal fader cap.
                ZStack {
                    RoundedRectangle(cornerRadius: max(0.34 * u, 2.6), style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(white: 0.94),
                                    Color(white: 0.78),
                                    Color(white: 0.56)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    RoundedRectangle(cornerRadius: max(0.34 * u, 2.6), style: .continuous)
                        .stroke(Color.black.opacity(0.62), lineWidth: 0.8)
                    VStack(spacing: max(0.42 * u, 3)) {
                        Capsule()
                            .fill(Color.black.opacity(0.34))
                            .frame(width: capWidth * 0.62, height: max(0.10 * u, 0.8))
                        Capsule()
                            .fill(Color.black.opacity(0.34))
                            .frame(width: capWidth * 0.62, height: max(0.10 * u, 0.8))
                    }
                    Rectangle()
                        .fill(Color(red: 1.0, green: 0.52, blue: 0.12))
                        .frame(width: max(0.16 * u, 1.3), height: capHeight * 0.42)
                        .overlay(
                            Rectangle()
                                .stroke(Color.black.opacity(0.35), lineWidth: 0.4)
                        )
                }
                .frame(width: capWidth, height: capHeight)
                .overlay(
                    RoundedRectangle(cornerRadius: max(0.34 * u, 2.6), style: .continuous)
                        .stroke(Color.white.opacity(0.35), lineWidth: 0.6)
                        .padding(0.8)
                )
                .shadow(color: .black.opacity(0.55), radius: 0.3 * u, x: 0, y: 0.18 * u)
                .scaleEffect(dragging ? 1.04 : 1)
                .animation(.easeOut(duration: 0.12), value: dragging)
                .position(x: knobX, y: centerY)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !dragging {
                            dragging = true
                            controller.isDragging = true
                        }
                        let fraction = Double(min(max((value.location.x - start) / travel, 0), 1))
                        controller.setVolume(fraction)
                    }
                    .onEnded { value in
                        let fraction = Double(min(max((value.location.x - start) / travel, 0), 1))
                        controller.setVolume(fraction)
                        dragging = false
                        controller.isDragging = false
                    }
            )
            .accessibilityElement()
            .accessibilityLabel("Volume")
            .accessibilityValue("\(Int((controller.volume * 100).rounded()))%")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment:
                    controller.setVolume(controller.volume + 0.05)
                case .decrement:
                    controller.setVolume(controller.volume - 0.05)
                @unknown default:
                    break
                }
            }
        }
        .background(
            VolumeViewBridge(controller: controller)
                .frame(width: 2, height: 2)
                .opacity(0.01)
                .allowsHitTesting(false)
        )
        .onAppear { controller.refresh() }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                controller.refreshIfIdle()
            }
        }
    }
}
