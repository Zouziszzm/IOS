import SwiftUI

public enum TerminalTheme {
    public static let background = Color(hex: "#030406")
    public static let surface = Color.clear
    public static let border = Color(hex: "#2A2E35")
    public static let primaryText = Color(hex: "#FFFFFF")
    public static let dimText = Color(hex: "#9CA3AF")
    public static let accentOrange = Color(hex: "#FF7A1A")
    public static let accentGreen = accentOrange
    public static let accentAmber = accentOrange
    public static let accentCyan = accentOrange

    public static func mono(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }

    public static func serif(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }
}

public enum ReaderTheme: String, CaseIterable, Identifiable {
    case dark
    case sepia
    case amberOnBlack

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .dark: return "dark"
        case .sepia: return "sepia"
        case .amberOnBlack: return "amber"
        }
    }

    public var background: Color {
        switch self {
        case .dark: return Color(hex: "#030406")
        case .sepia: return Color(hex: "#F4ECD8")
        case .amberOnBlack: return Color(hex: "#030406")
        }
    }

    public var foreground: Color {
        switch self {
        case .dark: return Color(hex: "#FFFFFF")
        case .sepia: return Color(hex: "#3B2F23")
        case .amberOnBlack: return Color(hex: "#FF7A1A")
        }
    }
}

public extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (255, 255, 255)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: 1.0
        )
    }
}
