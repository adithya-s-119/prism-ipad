import SwiftUI

/// Appearance toggle stored in UserDefaults: Liquid Glass materials on iPadOS 26+ when on,
/// classic Prism-style solid dark surface cards when off (the default).
extension View {
    /// Card/panel surface: Liquid Glass when enabled, otherwise a solid dark surface.
    func glassSurface(cornerRadius: CGFloat = 24) -> some View {
        modifier(SurfaceStyleModifier(cornerRadius: cornerRadius))
    }

    /// Control button style: Liquid Glass buttons when enabled, bordered/tinted otherwise.
    func glassButtonStyle(prominent: Bool = false) -> some View {
        modifier(GlassButtonStyleModifier(prominent: prominent))
    }
}

private struct SurfaceStyleModifier: ViewModifier {
    @AppStorage("liquidGlassEnabled") private var liquidGlassEnabled = false
    @Environment(\.colorScheme) private var colorScheme
    let cornerRadius: CGFloat

    @ViewBuilder
    func body(content: Content) -> some View {
        if liquidGlassEnabled {
            if #available(iOS 26.0, *) {
                content.glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
            } else {
                content
                    .background(
                        .ultraThinMaterial,
                        in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(.white.opacity(0.14), lineWidth: 1)
                    )
            }
        } else {
            content
                .background(
                    colorScheme == .dark
                        ? Color(red: 0.13, green: 0.13, blue: 0.16)
                        : Color.white.opacity(0.94),
                    in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(
                            colorScheme == .dark ? Color.white.opacity(0.07) : Color.black.opacity(0.08),
                            lineWidth: 1
                        )
                )
        }
    }
}

private struct GlassButtonStyleModifier: ViewModifier {
    @AppStorage("liquidGlassEnabled") private var liquidGlassEnabled = false
    let prominent: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if liquidGlassEnabled {
            if #available(iOS 26.0, *) {
                if prominent {
                    content.buttonStyle(.glassProminent)
                } else {
                    content.buttonStyle(.glass)
                }
            } else if prominent {
                content.buttonStyle(.borderedProminent)
            } else {
                content.buttonStyle(.bordered)
            }
        } else if prominent {
            content.buttonStyle(.borderedProminent)
        } else {
            content.buttonStyle(.bordered)
        }
    }
}

/// Groups nearby Liquid Glass controls on iPadOS 26+ when Liquid Glass is enabled.
struct GlassContainer<Content: View>: View {
    @AppStorage("liquidGlassEnabled") private var liquidGlassEnabled = false
    let spacing: CGFloat
    let content: () -> Content

    init(spacing: CGFloat = 16, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    @ViewBuilder
    var body: some View {
        if #available(iOS 26.0, *), liquidGlassEnabled {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}
