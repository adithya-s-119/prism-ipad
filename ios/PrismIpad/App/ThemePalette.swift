import SwiftUI
import UIKit

// MARK: - RGB color helper

struct RGBColor: Equatable, Hashable, Sendable {
    let r: Double
    let g: Double
    let b: Double

    init(r: Double, g: Double, b: Double) {
        self.r = min(max(r, 0), 1)
        self.g = min(max(g, 0), 1)
        self.b = min(max(b, 0), 1)
    }

    init(hex: UInt32) {
        self.init(
            r: Double((hex >> 16) & 0xFF) / 255.0,
            g: Double((hex >> 8) & 0xFF) / 255.0,
            b: Double(hex & 0xFF) / 255.0
        )
    }

    init(hue: Double, saturation: Double, brightness: Double) {
        let h = ((hue.truncatingRemainder(dividingBy: 360)) + 360).truncatingRemainder(dividingBy: 360)
        let s = min(max(saturation, 0), 1)
        let v = min(max(brightness, 0), 1)
        let c = v * s
        let x = c * (1 - abs((h / 60).truncatingRemainder(dividingBy: 2) - 1))
        let m = v - c
        var rr = 0.0
        var gg = 0.0
        var bb = 0.0
        switch h {
        case 0..<60:
            rr = c; gg = x; bb = 0
        case 60..<120:
            rr = x; gg = c; bb = 0
        case 120..<180:
            rr = 0; gg = c; bb = x
        case 180..<240:
            rr = 0; gg = x; bb = c
        case 240..<300:
            rr = x; gg = 0; bb = c
        default:
            rr = c; gg = 0; bb = x
        }
        self.init(r: rr + m, g: gg + m, b: bb + m)
    }

    var color: Color { Color(red: r, green: g, blue: b) }
    var uiColor: UIColor { UIColor(red: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: 1) }
    /// 0xAARRGGBB value for sharing colors with the widget extension.
    var argb: UInt32 {
        let rr = UInt32((min(max(r, 0), 1) * 255).rounded()) & 0xFF
        let gg = UInt32((min(max(g, 0), 1) * 255).rounded()) & 0xFF
        let bb = UInt32((min(max(b, 0), 1) * 255).rounded()) & 0xFF
        return 0xFF00_0000 | (rr << 16) | (gg << 8) | bb
    }

    func mixed(with other: RGBColor, amount: Double) -> RGBColor {
        let t = min(max(amount, 0), 1)
        return RGBColor(
            r: r + (other.r - r) * t,
            g: g + (other.g - g) * t,
            b: b + (other.b - b) * t
        )
    }

    func lightened(_ amount: Double) -> RGBColor { mixed(with: RGBColor(r: 1, g: 1, b: 1), amount: amount) }
    func darkened(_ amount: Double) -> RGBColor { mixed(with: RGBColor(r: 0.02, g: 0.02, b: 0.035), amount: amount) }

    var luminance: Double { 0.2126 * r + 0.7152 * g + 0.0722 * b }

    var hsb: (h: Double, s: Double, b: Double) {
        let maxV = max(r, g, b)
        let minV = min(r, g, b)
        let delta = maxV - minV
        var h: Double = 0
        if delta > 0.00001 {
            if maxV == r {
                h = ((g - b) / delta).truncatingRemainder(dividingBy: 6)
            } else if maxV == g {
                h = (b - r) / delta + 2
            } else {
                h = (r - g) / delta + 4
            }
            h *= 60
            if h < 0 { h += 360 }
        }
        let s = maxV <= 0.00001 ? 0 : delta / maxV
        return (h, s, maxV)
    }
}

// MARK: - Palette extracted from the current cover

struct ArtworkPalette: Equatable, Sendable {
    let primary: RGBColor
    let secondary: RGBColor
    /// 2...4 vivid colors from the cover, sorted by hue (used for gradients and light effects).
    let colors: [RGBColor]
    /// Average color of the whole cover.
    let average: RGBColor

    /// Extracts a usable accent/theme palette from an image by downscaling it and picking the
    /// most vibrant, hue-separated clusters. Monochrome covers fall back to a soft neutral
    /// accent while the cover's average color still tints backgrounds.
    static func extract(from image: UIImage) -> ArtworkPalette? {
        let target = 32
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: target, height: target), format: format)
        let small = renderer.image { _ in
            image.draw(in: CGRect(x: 0, y: 0, width: target, height: target))
        }
        guard let cgImage = small.cgImage else { return nil }

        let byteCount = target * target * 4
        var pixels = [UInt8](repeating: 0, count: byteCount)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: target,
                height: target,
                bitsPerComponent: 8,
                bytesPerRow: target * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                return false
            }
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: target, height: target))
            return true
        }
        guard drawn else { return nil }

        let binCount = 24
        var binWeight = [Double](repeating: 0, count: binCount)
        var binR = [Double](repeating: 0, count: binCount)
        var binG = [Double](repeating: 0, count: binCount)
        var binB = [Double](repeating: 0, count: binCount)
        var totalR = 0.0
        var totalG = 0.0
        var totalB = 0.0
        var totalWeight = 0.0

        var index = 0
        while index + 3 < pixels.count {
            let alpha = Double(pixels[index + 3]) / 255.0
            if alpha > 0.2 {
                let r = Double(pixels[index]) / 255.0
                let g = Double(pixels[index + 1]) / 255.0
                let b = Double(pixels[index + 2]) / 255.0
                let color = RGBColor(r: r, g: g, b: b)
                let hsb = color.hsb
                let avgWeight = 0.25 + hsb.b * 0.75
                totalR += r * avgWeight
                totalG += g * avgWeight
                totalB += b * avgWeight
                totalWeight += avgWeight
                if hsb.s > 0.16, hsb.b > 0.10, hsb.b < 0.96 {
                    let bin = min(binCount - 1, max(0, Int(hsb.h / 15.0)))
                    let weight = hsb.s * (0.35 + hsb.b * 0.65)
                    binWeight[bin] += weight
                    binR[bin] += r * weight
                    binG[bin] += g * weight
                    binB[bin] += b * weight
                }
            }
            index += 4
        }
        guard totalWeight > 0 else { return nil }
        let average = RGBColor(r: totalR / totalWeight, g: totalG / totalWeight, b: totalB / totalWeight)

        let ranked = binWeight.enumerated()
            .filter { $0.element > 0.15 }
            .sorted { $0.element > $1.element }
        let topWeight = ranked.first?.element ?? 0
        var picked: [RGBColor] = []
        for (bin, weight) in ranked {
            if picked.count >= 4 { break }
            if weight < topWeight * 0.06 { break }
            guard binWeight[bin] > 0 else { continue }
            let raw = RGBColor(
                r: binR[bin] / binWeight[bin],
                g: binG[bin] / binWeight[bin],
                b: binB[bin] / binWeight[bin]
            )
            let rawHSB = raw.hsb
            let tooClose = picked.contains { existing in
                let existingHSB = existing.hsb
                let diff = abs(((existingHSB.h - rawHSB.h + 540).truncatingRemainder(dividingBy: 360)) - 180)
                return diff < 24 && abs(existingHSB.b - rawHSB.b) < 0.28
            }
            if tooClose { continue }
            let boosted = RGBColor(
                hue: rawHSB.h,
                saturation: min(0.95, max(0.35, rawHSB.s * 1.2 + 0.10)),
                brightness: min(0.92, max(0.55, rawHSB.b * 1.05 + 0.06))
            )
            picked.append(boosted)
        }

        let primary: RGBColor
        let secondary: RGBColor
        if picked.isEmpty {
            let brightness = average.luminance < 0.5 ? 0.72 : 0.62
            primary = RGBColor(hue: 265, saturation: 0.55, brightness: brightness)
            secondary = RGBColor(hue: 300, saturation: 0.5, brightness: max(0.55, brightness - 0.08))
        } else {
            primary = picked[0]
            if picked.count > 1 {
                secondary = picked[1]
            } else {
                let p = primary.hsb
                secondary = RGBColor(
                    hue: p.h + 30,
                    saturation: min(0.9, p.s * 0.9),
                    brightness: min(0.92, max(0.55, p.b + 0.05))
                )
            }
        }
        var colors = picked.isEmpty ? [primary, secondary] : picked
        if colors.count == 1 { colors.append(secondary) }
        colors.sort { $0.hsb.h < $1.hsb.h }
        if colors.count < 2 { colors = [primary, secondary] }
        return ArtworkPalette(primary: primary, secondary: secondary, colors: colors, average: average)
    }
}

// MARK: - Spectrum presets (Prism's "split light")

enum SpectrumPreset: String, CaseIterable, Identifiable {
    case prism = "PRISM"
    case sunset = "SUNSET"
    case ocean = "OCEAN"
    case aurora = "AURORA"
    case forest = "FOREST"
    case ember = "EMBER"
    case candy = "CANDY"
    case neon = "NEON"
    case ice = "ICE"
    case gold = "GOLD"
    case silver = "SILVER"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .prism: return "Prism"
        case .sunset: return "Sunset"
        case .ocean: return "Ocean"
        case .aurora: return "Aurora"
        case .forest: return "Forest"
        case .ember: return "Ember"
        case .candy: return "Candy"
        case .neon: return "Neon"
        case .ice: return "Ice"
        case .gold: return "Gold"
        case .silver: return "Silver"
        }
    }

    var colors: [RGBColor] {
        switch self {
        case .prism: return [RGBColor(hex: 0xFF4D5E), RGBColor(hex: 0xFFD84D), RGBColor(hex: 0x3DDC97), RGBColor(hex: 0x36B8FF), RGBColor(hex: 0x7C5CFF)]
        case .sunset: return [RGBColor(hex: 0xD4418E), RGBColor(hex: 0xFF5F6D), RGBColor(hex: 0xFF9966), RGBColor(hex: 0xFFC371)]
        case .ocean: return [RGBColor(hex: 0x2B59FF), RGBColor(hex: 0x2FA8FF), RGBColor(hex: 0x2BD9E8), RGBColor(hex: 0x7CF5C8)]
        case .aurora: return [RGBColor(hex: 0x3DDC97), RGBColor(hex: 0x36E2D2), RGBColor(hex: 0x5A8BFF), RGBColor(hex: 0xB15CFF)]
        case .forest: return [RGBColor(hex: 0xB8E986), RGBColor(hex: 0x5FD38D), RGBColor(hex: 0x2BB673), RGBColor(hex: 0x1D9A8A)]
        case .ember: return [RGBColor(hex: 0xFF3D3D), RGBColor(hex: 0xFF6D00), RGBColor(hex: 0xFFAB00), RGBColor(hex: 0xFFD54F)]
        case .candy: return [RGBColor(hex: 0xFF7EB3), RGBColor(hex: 0xFFB86B), RGBColor(hex: 0x7CE0FF), RGBColor(hex: 0xB79CFF)]
        case .neon: return [RGBColor(hex: 0xFF2E93), RGBColor(hex: 0xFFE600), RGBColor(hex: 0x00FFA3), RGBColor(hex: 0x00D1FF), RGBColor(hex: 0xB026FF)]
        case .ice: return [RGBColor(hex: 0xE0F7FF), RGBColor(hex: 0x9BE3FF), RGBColor(hex: 0x5AB8FF), RGBColor(hex: 0x8C9EFF)]
        case .gold: return [RGBColor(hex: 0xFFE29F), RGBColor(hex: 0xFFC75F), RGBColor(hex: 0xE8A33D), RGBColor(hex: 0xFFD98E)]
        case .silver: return [RGBColor(hex: 0xF5F5F7), RGBColor(hex: 0xB8B8C0), RGBColor(hex: 0x8E8E96), RGBColor(hex: 0xD6D6DC)]
        }
    }

    var accent: RGBColor {
        switch self {
        case .prism: return RGBColor(hex: 0x7C5CFF)
        case .sunset: return RGBColor(hex: 0xFF5F6D)
        case .ocean: return RGBColor(hex: 0x2FA8FF)
        case .aurora: return RGBColor(hex: 0x36E2D2)
        case .forest: return RGBColor(hex: 0x2BB673)
        case .ember: return RGBColor(hex: 0xFF6D00)
        case .candy: return RGBColor(hex: 0xFF7EB3)
        case .neon: return RGBColor(hex: 0xFF2E93)
        case .ice: return RGBColor(hex: 0x5AB8FF)
        case .gold: return RGBColor(hex: 0xE8A33D)
        case .silver: return RGBColor(hex: 0xB8B8C0)
        }
    }
}

// MARK: - Backdrop styles (Prism's ready-made backgrounds)

enum BackdropStyle: String, CaseIterable, Identifiable {
    case artwork = "artwork"
    case classic = "classic"
    case spectrum = "SPECTRUM"
    case aurora = "AURORA"
    case prism = "PRISM"
    case sunset = "SUNSET"
    case ocean = "OCEAN"
    case forest = "FOREST"
    case neon = "NEON"
    case midnight = "MIDNIGHT"
    case graphite = "GRAPHITE"
    case rose = "ROSE"
    case ember = "EMBER"
    case dusk = "DUSK"
    case sand = "SAND"
    case mist = "MIST"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .artwork: return "Album Art"
        case .classic: return "Classic"
        case .spectrum: return "Spectrum"
        case .aurora: return "Aurora"
        case .prism: return "Prism"
        case .sunset: return "Sunset"
        case .ocean: return "Ocean"
        case .forest: return "Forest"
        case .neon: return "Neon"
        case .midnight: return "Midnight"
        case .graphite: return "Graphite"
        case .rose: return "Rose"
        case .ember: return "Ember"
        case .dusk: return "Dusk"
        case .sand: return "Sand"
        case .mist: return "Mist"
        }
    }

    enum Kind {
        case artwork
        case classic
        case fields
        case blend
    }

    var kind: Kind {
        switch self {
        case .artwork: return .artwork
        case .classic: return .classic
        case .dusk, .sand, .mist: return .blend
        default: return .fields
        }
    }

    /// For fields: `[base, field1, field2, field3]`. For blends: `[top, bottom]`.
    func colors(dark: Bool) -> [RGBColor] {
        switch self {
        case .artwork:
            return []
        case .classic:
            return dark
                ? [RGBColor(hex: 0x1A1A22), RGBColor(hex: 0x0C0C10)]
                : [RGBColor(hex: 0xF5F5FA), RGBColor(hex: 0xE6E8F0)]
        case .spectrum:
            return dark
                ? [RGBColor(hex: 0x0B0910), RGBColor(hex: 0xFF4D5E), RGBColor(hex: 0x3DDC97), RGBColor(hex: 0x7C5CFF)]
                : [RGBColor(hex: 0xF8F5F9), RGBColor(hex: 0xFF9AA6), RGBColor(hex: 0x8FE5C0), RGBColor(hex: 0xBBA9FF)]
        case .aurora:
            return dark
                ? [RGBColor(hex: 0x07122A), RGBColor(hex: 0x2EE59D), RGBColor(hex: 0x7C5CFF), RGBColor(hex: 0x00C2FF)]
                : [RGBColor(hex: 0xEEF6F5), RGBColor(hex: 0x7FE6BE), RGBColor(hex: 0xB3A3FF), RGBColor(hex: 0x8ADDFF)]
        case .prism:
            return dark
                ? [RGBColor(hex: 0x0E0E12), RGBColor(hex: 0xFF7A9C), RGBColor(hex: 0xFFD36B), RGBColor(hex: 0x6BE3FF)]
                : [RGBColor(hex: 0xFBF8F4), RGBColor(hex: 0xFFA9BE), RGBColor(hex: 0xFFDE94), RGBColor(hex: 0x9AE8FF)]
        case .sunset:
            return dark
                ? [RGBColor(hex: 0x2A0E1A), RGBColor(hex: 0xFF6B3D), RGBColor(hex: 0xFF3B7F), RGBColor(hex: 0xFFC145)]
                : [RGBColor(hex: 0xFFF4EE), RGBColor(hex: 0xFFA57D), RGBColor(hex: 0xFF8FB3), RGBColor(hex: 0xFFD685)]
        case .ocean:
            return dark
                ? [RGBColor(hex: 0x031827), RGBColor(hex: 0x0077B6), RGBColor(hex: 0x00B4D8), RGBColor(hex: 0x48CAE4)]
                : [RGBColor(hex: 0xEEF7FC), RGBColor(hex: 0x6DBDEA), RGBColor(hex: 0x7ADBEE), RGBColor(hex: 0xAAE7F3)]
        case .forest:
            return dark
                ? [RGBColor(hex: 0x07150E), RGBColor(hex: 0x2D6A4F), RGBColor(hex: 0x52B788), RGBColor(hex: 0xB7E4C7)]
                : [RGBColor(hex: 0xF2F7F1), RGBColor(hex: 0x8EC3A4), RGBColor(hex: 0xA8D9B9), RGBColor(hex: 0xDDF0DA)]
        case .neon:
            return dark
                ? [RGBColor(hex: 0x0A0014), RGBColor(hex: 0xFF00E5), RGBColor(hex: 0x00F0FF), RGBColor(hex: 0x7B2FFF)]
                : [RGBColor(hex: 0xF8F3FF), RGBColor(hex: 0xFF8CF2), RGBColor(hex: 0x7FF3FF), RGBColor(hex: 0xB394FF)]
        case .midnight:
            return dark
                ? [RGBColor(hex: 0x04040A), RGBColor(hex: 0x1B1F3B), RGBColor(hex: 0x3A2E6E), RGBColor(hex: 0x0F3460)]
                : [RGBColor(hex: 0xEFF1F8), RGBColor(hex: 0xB4BDE6), RGBColor(hex: 0xC2B5EC), RGBColor(hex: 0xA8C2E0)]
        case .graphite:
            return dark
                ? [RGBColor(hex: 0x111113), RGBColor(hex: 0x2C2C31), RGBColor(hex: 0x44444C), RGBColor(hex: 0x1C1C20)]
                : [RGBColor(hex: 0xF5F5F7), RGBColor(hex: 0xDDDDE3), RGBColor(hex: 0xD2D2D9), RGBColor(hex: 0xE8E8EC)]
        case .rose:
            return dark
                ? [RGBColor(hex: 0x1C0B12), RGBColor(hex: 0xF4A3B4), RGBColor(hex: 0xE76F8A), RGBColor(hex: 0xFFD6A5)]
                : [RGBColor(hex: 0xFFF5F6), RGBColor(hex: 0xF8BECB), RGBColor(hex: 0xF0A3B6), RGBColor(hex: 0xFFE1C0)]
        case .ember:
            return dark
                ? [RGBColor(hex: 0x140604), RGBColor(hex: 0xB5361B), RGBColor(hex: 0xFF7B00), RGBColor(hex: 0x5A0F0F)]
                : [RGBColor(hex: 0xFFF5EF), RGBColor(hex: 0xEE9A80), RGBColor(hex: 0xFFBC7A), RGBColor(hex: 0xE3A0A0)]
        case .dusk:
            return dark
                ? [RGBColor(hex: 0x221338), RGBColor(hex: 0x0B1B2E)]
                : [RGBColor(hex: 0xFCE8F1), RGBColor(hex: 0xE2ECFF)]
        case .sand:
            return dark
                ? [RGBColor(hex: 0x221D18), RGBColor(hex: 0x141210)]
                : [RGBColor(hex: 0xF7F0E6), RGBColor(hex: 0xEDE3D3)]
        case .mist:
            return dark
                ? [RGBColor(hex: 0x0F1E22), RGBColor(hex: 0x0D1218)]
                : [RGBColor(hex: 0xEAF5F3), RGBColor(hex: 0xE6ECF4)]
        }
    }
}

// MARK: - Resolution helpers

struct ThemeResolution {
    let accent: RGBColor
    let stops: [RGBColor]
}

enum ThemeResolver {
    /// Resolves the active accent and gradient stops from the current cover (when synced), a
    /// spectrum preset, or the custom accent swatch.
    static func resolve(
        syncArtwork: Bool,
        palette: ArtworkPalette?,
        presetKey: String,
        accentName: String,
        dark: Bool
    ) -> ThemeResolution {
        if syncArtwork, let palette {
            let accent = adaptAccent(palette.primary, dark: dark)
            let stops = palette.colors.map { adaptStop($0, dark: dark) }
            return ThemeResolution(accent: accent, stops: stops)
        }
        if let preset = SpectrumPreset(rawValue: presetKey) {
            return ThemeResolution(
                accent: adaptAccent(preset.accent, dark: dark),
                stops: preset.colors.map { adaptStop($0, dark: dark) }
            )
        }
        let base = AccentPalette.rgb(named: accentName)
        let hsb = base.hsb
        let secondary = RGBColor(
            hue: hsb.h + 38,
            saturation: min(0.9, max(0.4, hsb.s * 0.85)),
            brightness: min(0.9, max(0.55, hsb.b + 0.05))
        )
        return ThemeResolution(
            accent: adaptAccent(base, dark: dark),
            stops: [adaptStop(base, dark: dark), adaptStop(secondary, dark: dark)]
        )
    }

    static func adaptAccent(_ color: RGBColor, dark: Bool) -> RGBColor {
        let hsb = color.hsb
        if dark {
            return RGBColor(
                hue: hsb.h,
                saturation: min(0.95, max(0.45, hsb.s)),
                brightness: min(0.95, max(0.62, hsb.b))
            )
        }
        return RGBColor(
            hue: hsb.h,
            saturation: min(0.95, max(0.5, hsb.s)),
            brightness: min(0.70, max(0.38, hsb.b * 0.82))
        )
    }

    static func adaptStop(_ color: RGBColor, dark: Bool) -> RGBColor {
        let hsb = color.hsb
        if dark {
            return RGBColor(
                hue: hsb.h,
                saturation: min(0.92, max(0.35, hsb.s)),
                brightness: min(0.88, max(0.48, hsb.b))
            )
        }
        return RGBColor(
            hue: hsb.h,
            saturation: min(0.85, max(0.3, hsb.s * 0.9)),
            brightness: min(0.88, max(0.55, hsb.b * 0.92 + 0.08))
        )
    }

    static func isDark(themeMode: String, system: ColorScheme) -> Bool {
        switch ThemeMode(rawValue: themeMode) ?? .dark {
        case .dark, .black: return true
        case .light: return false
        case .system: return system == .dark
        }
    }

    static func isPureBlack(themeMode: String) -> Bool {
        (ThemeMode(rawValue: themeMode) ?? .dark) == .black
    }
}

// MARK: - Accent environment value

private struct PrismAccentKey: EnvironmentKey {
    static let defaultValue: Color = Color(red: 0.55, green: 0.36, blue: 0.96)
}

extension EnvironmentValues {
    var prismAccent: Color {
        get { self[PrismAccentKey.self] }
        set { self[PrismAccentKey.self] = newValue }
    }
}
