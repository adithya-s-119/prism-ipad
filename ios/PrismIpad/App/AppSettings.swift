import SwiftUI

enum ThemeMode: String, CaseIterable, Identifiable {
    case dark
    case light
    case system

    var id: String { rawValue }

    var label: String {
        switch self {
        case .dark: return "Dark"
        case .light: return "Light"
        case .system: return "System"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .dark: return .dark
        case .light: return .light
        case .system: return nil
        }
    }
}

struct Option: Identifiable, Hashable {
    let code: String
    let name: String
    var id: String { code }
}

struct AccentOption: Identifiable, Hashable {
    let name: String
    let color: Color
    var id: String { name }
}

enum AccentPalette {
    static let options: [AccentOption] = [
        AccentOption(name: "Purple", color: .purple),
        AccentOption(name: "Pink", color: .pink),
        AccentOption(name: "Blue", color: .blue),
        AccentOption(name: "Teal", color: .teal),
        AccentOption(name: "Orange", color: .orange),
        AccentOption(name: "Red", color: .red),
        AccentOption(name: "Indigo", color: .indigo)
    ]

    static func color(named name: String) -> Color {
        options.first { $0.name == name }?.color ?? .purple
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
