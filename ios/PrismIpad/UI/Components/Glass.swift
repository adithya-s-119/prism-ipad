import SwiftUI

/// Prism's glass styles, stored in UserDefaults: off (classic solid surfaces), Frosted Glass,
/// or Liquid Glass (regular / clear, using iPadOS 26 glass materials when available).
extension View {
    /// Card/panel surface: glass when enabled, otherwise a solid surface (pure black in Black mode).
    func glassSurface(cornerRadius: CGFloat = 24) -> some View {
        modifier(SurfaceStyleModifier(cornerRadius: cornerRadius))
    }

    /// Control button style: Liquid Glass buttons when selected, bordered/tinted otherwise.
    func glassButtonStyle(prominent: Bool = false) -> some View {
        modifier(GlassButtonStyleModifier(prominent: prominent))
    }
}

private struct SurfaceStyleModifier: ViewModifier {
    @AppStorage("glassStyle") private var glassStyle = GlassStyle.off.rawValue
    @AppStorage("themeMode") private var themeMode = ThemeMode.dark.rawValue
    @Environment(\.colorScheme) private var colorScheme
    let cornerRadius: CGFloat

    private var style: GlassStyle { GlassStyle(rawValue: glassStyle) ?? .off }
    private var pureBlack: Bool {
        colorScheme == .dark && (ThemeMode(rawValue: themeMode) ?? .dark) == .black
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        switch style {
        case .liquid, .liquidClear:
            if #available(iOS 26.0, *) {
                content
                    .glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
                    .overlay(
                        shape.strokeBorder(
                            Color.white.opacity(style == .liquidClear ? 0.18 : 0.10),
                            lineWidth: 1
                        )
                    )
            } else {
                content
                    .background(.ultraThinMaterial, in: shape)
                    .overlay(shape.strokeBorder(.white.opacity(0.16), lineWidth: 1))
            }
        case .frosted:
            content
                .background(.ultraThinMaterial, in: shape)
                .overlay(
                    shape.strokeBorder(
                        Color.white.opacity(colorScheme == .dark ? 0.14 : 0.55),
                        lineWidth: 1
                    )
                )
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.25 : 0.08), radius: 16, y: 6)
        case .off:
            content
                .background(surfaceColor, in: shape)
                .overlay(shape.strokeBorder(borderColor, lineWidth: 1))
        }
    }

    private var surfaceColor: Color {
        if pureBlack { return Color.black.opacity(0.94) }
        if colorScheme == .dark { return Color(red: 0.13, green: 0.13, blue: 0.16) }
        return Color.white.opacity(0.94)
    }

    private var borderColor: Color {
        if colorScheme == .dark {
            return Color.white.opacity(pureBlack ? 0.10 : 0.07)
        }
        return Color.black.opacity(0.08)
    }
}

private struct GlassButtonStyleModifier: ViewModifier {
    @AppStorage("glassStyle") private var glassStyle = GlassStyle.off.rawValue
    let prominent: Bool

    private var style: GlassStyle { GlassStyle(rawValue: glassStyle) ?? .off }

    @ViewBuilder
    func body(content: Content) -> some View {
        if style.isLiquid {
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
    @AppStorage("glassStyle") private var glassStyle = GlassStyle.off.rawValue
    let spacing: CGFloat
    let content: () -> Content

    init(spacing: CGFloat = 16, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    @ViewBuilder
    var body: some View {
        if #available(iOS 26.0, *), (GlassStyle(rawValue: glassStyle) ?? .off).isLiquid {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}
