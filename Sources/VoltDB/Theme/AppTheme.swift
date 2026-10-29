import SwiftUI

enum AppTheme {
    private static func color(light: String, dark: String, bluish: String) -> Color {
        let mode = ThemeState.shared.effectivePaletteMode
        switch mode {
        case .light: return Color(hex: light)
        case .dark: return Color(hex: dark)
        case .bluish: return Color(hex: bluish)
        case .system, .custom: return Color(hex: ThemeState.shared.systemIsDark ? dark : light)
        }
    }

    static var backgroundPrimary: Color { color(light: "#ffffff", dark: "#1c1c1c", bluish: "#1e1e2e") }
    static var backgroundSecondary: Color { color(light: "#f3f3f3", dark: "#222222", bluish: "#252535") }
    static var backgroundTertiary: Color { color(light: "#e9e9e9", dark: "#292929", bluish: "#2a2a3c") }
    static var backgroundHover: Color { color(light: "#dedede", dark: "#333333", bluish: "#32324a") }
    static var editorBackground: Color { color(light: "#ffffff", dark: "#181818", bluish: "#181825") }

    static let accent = Color(hex: "#3b82f6")
    static let accentLight = Color(hex: "#60a5fa")

    static var textPrimary: Color { color(light: "#202020", dark: "#e2e2e2", bluish: "#e2e2e2") }
    static var textSecondary: Color { color(light: "#595959", dark: "#9ca3af", bluish: "#9ca3af") }
    static var textMuted: Color { color(light: "#737373", dark: "#858585", bluish: "#6b7280") }
    static var border: Color { color(light: "#d3d3d3", dark: "#3b3b3b", bluish: "#3f3f5a") }

    // Status Colors
    static let success = Color(hex: "#22c55e")
    static let error = Color(hex: "#ef4444")
    static let warning = Color(hex: "#f59e0b")
    static let info = Color(hex: "#3b82f6")
    
    // Staged Changes
    static let stagedChange = Color(hex: "#fbbf24").opacity(0.2)
    static let stagedInsert = Color(hex: "#22c55e").opacity(0.2)
    static let stagedDelete = Color(hex: "#ef4444").opacity(0.2)
    
    // Adaptive
    static func adaptiveBackground(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? backgroundPrimary : .white
    }
    
    static func adaptiveText(for colorScheme: ColorScheme) -> Color {
        colorScheme == .dark ? textPrimary : .black
    }
    
    // Fonts
    static var editorFont: Font { Font(editorNSFont) }
    static var editorNSFont: NSFont {
        ThemeState.font(family: ThemeState.shared.editorFontFamily, size: ThemeState.shared.editorFontSize)
    }
    static var outputNSFont: NSFont {
        ThemeState.font(family: ThemeState.shared.outputFontFamily, size: ThemeState.shared.outputFontSize)
    }
    static var outputBoldNSFont: NSFont { NSFontManager.shared.convert(outputNSFont, toHaveTrait: .boldFontMask) }
    static var outputItalicNSFont: NSFont { NSFontManager.shared.convert(outputNSFont, toHaveTrait: .italicFontMask) }
    
    // Dimensions
    static let sidebarMinWidth: CGFloat = 200
    static let sidebarIdealWidth: CGFloat = 250
    static let sidebarMaxWidth: CGFloat = 400
    
    static let statusBarHeight: CGFloat = 28
    static let tabBarHeight: CGFloat = 36
}
