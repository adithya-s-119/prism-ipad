import SwiftUI

enum ThemeMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark
    case black

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        case .black: return "Black"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark, .black: return .dark
        }
    }
}

/// Glass styles from Prism: off (solid surfaces), frosted glass, or Liquid Glass (regular/clear).
enum GlassStyle: String, CaseIterable, Identifiable {
    case off
    case frosted
    case liquid
    case liquidClear

    var id: String { rawValue }

    var label: String {
        switch self {
        case .off: return "Off"
        case .frosted: return "Frosted Glass"
        case .liquid: return "Liquid Glass · Regular"
        case .liquidClear: return "Liquid Glass · Clear"
        }
    }

    var isLiquid: Bool { self == .liquid || self == .liquidClear }
    var isOn: Bool { self != .off }
}

struct Option: Identifiable, Hashable {
    let code: String
    let name: String
    var id: String { code }
}

struct AccentOption: Identifiable, Hashable {
    let name: String
    let rgb: RGBColor
    var id: String { name }
    var color: Color { rgb.color }
}

enum AccentPalette {
    static let options: [AccentOption] = [
        AccentOption(name: "Purple", rgb: RGBColor(hex: 0x8B5CF6)),
        AccentOption(name: "Pink", rgb: RGBColor(hex: 0xEC4899)),
        AccentOption(name: "Blue", rgb: RGBColor(hex: 0x3B82F6)),
        AccentOption(name: "Teal", rgb: RGBColor(hex: 0x14B8A6)),
        AccentOption(name: "Orange", rgb: RGBColor(hex: 0xF97316)),
        AccentOption(name: "Red", rgb: RGBColor(hex: 0xEF4444)),
        AccentOption(name: "Indigo", rgb: RGBColor(hex: 0x6366F1))
    ]

    static func rgb(named name: String) -> RGBColor {
        options.first { $0.name == name }?.rgb ?? RGBColor(hex: 0x8B5CF6)
    }

    static func color(named name: String) -> Color {
        rgb(named: name).color
    }
}

enum SettingsCatalog {
    static let languages: [Option] = [
        Option(code: "en", name: "English"),
        Option(code: "hi", name: "Hindi"),
        Option(code: "es", name: "Spanish"),
        Option(code: "pt", name: "Portuguese"),
        Option(code: "fr", name: "French"),
        Option(code: "de", name: "German"),
        Option(code: "ja", name: "Japanese"),
        Option(code: "ko", name: "Korean"),
        Option(code: "id", name: "Indonesian"),
        Option(code: "ar", name: "Arabic"),
        Option(code: "ru", name: "Russian"),
        Option(code: "zh-CN", name: "Chinese (Simplified)")
    ]

    static let regions: [Option] = [
        Option(code: "US", name: "United States"),
        Option(code: "IN", name: "India"),
        Option(code: "GB", name: "United Kingdom"),
        Option(code: "CA", name: "Canada"),
        Option(code: "AU", name: "Australia"),
        Option(code: "DE", name: "Germany"),
        Option(code: "FR", name: "France"),
        Option(code: "JP", name: "Japan"),
        Option(code: "KR", name: "South Korea"),
        Option(code: "BR", name: "Brazil"),
        Option(code: "ID", name: "Indonesia"),
        Option(code: "MX", name: "Mexico"),
        Option(code: "AE", name: "United Arab Emirates"),
        Option(code: "SG", name: "Singapore")
    ]
}
