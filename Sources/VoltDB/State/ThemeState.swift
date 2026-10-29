import Foundation
import SwiftUI
import Observation

enum ThemeMode: String, CaseIterable, Identifiable, Codable {
    case system
    case dark
    case light
    case bluish
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        case .bluish: return "Bluish"
        case .custom: return "Custom"
        }
    }
}

struct CustomTheme: Identifiable, Codable {
    var id = UUID()
    var name: String
    var base: ThemeMode
    var editorFontFamily: String
    var editorFontSize: Double
    var outputFontFamily: String
    var outputFontSize: Double
}

@Observable
class ThemeState {
    static let shared = ThemeState()
    private let defaults: UserDefaults
    private var appearanceObservation: NSKeyValueObservation?
    private(set) var systemIsDark = false
    private var isApplyingTheme = false
    private(set) var customThemes: [CustomTheme]
    private(set) var selectedCustomThemeId: UUID?

    var themeMode: ThemeMode {
        didSet {
            defaults.set(themeMode.rawValue, forKey: "VoltDB.themeMode")
            if !isApplyingTheme { applySelection() }
        }
    }
    var editorFontFamily: String {
        didSet {
            defaults.set(editorFontFamily, forKey: "VoltDB.editorFontFamily")
            if editorFontFamily != oldValue { saveFontChange() }
        }
    }
    var editorFontSize: Double {
        didSet {
            defaults.set(editorFontSize, forKey: "VoltDB.editorFontSize")
            if editorFontSize != oldValue { saveFontChange() }
        }
    }
    var outputFontFamily: String {
        didSet {
            defaults.set(outputFontFamily, forKey: "VoltDB.outputFontFamily")
            if outputFontFamily != oldValue { saveFontChange() }
        }
    }
    var outputFontSize: Double {
        didSet {
            defaults.set(outputFontSize, forKey: "VoltDB.outputFontSize")
            if outputFontSize != oldValue { saveFontChange() }
        }
    }

    var selectedCustomTheme: CustomTheme? { customThemes.first { $0.id == selectedCustomThemeId } }
    var paletteMode: ThemeMode { themeMode == .custom ? (selectedCustomTheme?.base ?? .system) : themeMode }
    var themeTitle: String { themeMode == .custom ? (selectedCustomTheme?.name ?? "Custom") : themeMode.title }

    static let fontFamilies = ["System Mono"] + NSFontManager.shared.availableFontFamilies.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }

    static func font(family: String, size: Double) -> NSFont {
        let pointSize = CGFloat(min(32, max(8, size)))
        guard family != "System Mono" else {
            return .monospacedSystemFont(ofSize: pointSize, weight: .regular)
        }
        return NSFont(descriptor: NSFontDescriptor(fontAttributes: [.family: family]), size: pointSize)
            ?? .monospacedSystemFont(ofSize: pointSize, weight: .regular)
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        customThemes = defaults.data(forKey: "VoltDB.customThemes")
            .flatMap { try? JSONDecoder().decode([CustomTheme].self, from: $0) } ?? []
        selectedCustomThemeId = defaults.string(forKey: "VoltDB.selectedCustomThemeId").flatMap(UUID.init(uuidString:))
        editorFontFamily = defaults.string(forKey: "VoltDB.editorFontFamily") ?? "System Mono"
        outputFontFamily = defaults.string(forKey: "VoltDB.outputFontFamily") ?? "System Mono"
        let editorSize = defaults.double(forKey: "VoltDB.editorFontSize")
        let outputSize = defaults.double(forKey: "VoltDB.outputFontSize")
        editorFontSize = (8...32).contains(editorSize) ? editorSize : 13
        outputFontSize = (8...32).contains(outputSize) ? outputSize : 13
        themeMode = defaults.string(forKey: "VoltDB.themeMode").flatMap(ThemeMode.init(rawValue:)) ?? .system
        if themeMode == .custom {
            if selectedCustomTheme == nil { themeMode = .system }
            applySelection()
        } else if editorFontFamily == "System Mono" && outputFontFamily == "System Mono" && editorFontSize == 13 && outputFontSize == 12 {
            // Upgrade the previous built-in default without creating a custom theme.
            applySelection()
        } else if editorFontFamily != "System Mono" || outputFontFamily != "System Mono" || editorFontSize != 13 || outputFontSize != 13 {
            // Preserve font choices saved before custom themes were introduced.
            saveFontChange()
        }
        systemIsDark = NSApplication.shared.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        appearanceObservation = NSApplication.shared.observe(\.effectiveAppearance, options: [.new]) { [weak self] app, _ in
            self?.systemIsDark = app.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        }
    }

    func selectCustomTheme(_ id: UUID) {
        guard customThemes.contains(where: { $0.id == id }) else { return }
        selectedCustomThemeId = id
        defaults.set(id.uuidString, forKey: "VoltDB.selectedCustomThemeId")
        themeMode = .custom
    }

    func deleteCustomTheme(_ id: UUID) {
        guard let custom = customThemes.first(where: { $0.id == id }) else { return }
        if selectedCustomThemeId == id {
            if themeMode == .custom {
                themeMode = custom.base == .custom ? .system : custom.base
            }
            selectedCustomThemeId = nil
            defaults.removeObject(forKey: "VoltDB.selectedCustomThemeId")
        }
        customThemes.removeAll { $0.id == id }
        persistCustomThemes()
    }

    private func applySelection() {
        isApplyingTheme = true
        defer { isApplyingTheme = false }
        let custom = themeMode == .custom ? selectedCustomTheme : nil
        editorFontFamily = custom?.editorFontFamily ?? "System Mono"
        editorFontSize = custom?.editorFontSize ?? 13
        outputFontFamily = custom?.outputFontFamily ?? "System Mono"
        outputFontSize = custom?.outputFontSize ?? 13
    }

    private func saveFontChange() {
        guard !isApplyingTheme else { return }
        if themeMode != .custom || selectedCustomTheme == nil {
            let base = paletteMode
            let stem = "\(base.title) Custom"
            var name = stem
            var count = 2
            while customThemes.contains(where: { $0.name == name }) {
                name = "\(stem) \(count)"
                count += 1
            }
            let custom = CustomTheme(name: name, base: base, editorFontFamily: editorFontFamily,
                                     editorFontSize: editorFontSize, outputFontFamily: outputFontFamily,
                                     outputFontSize: outputFontSize)
            customThemes.append(custom)
            selectedCustomThemeId = custom.id
            isApplyingTheme = true
            themeMode = .custom
            isApplyingTheme = false
        }
        guard let index = customThemes.firstIndex(where: { $0.id == selectedCustomThemeId }) else { return }
        customThemes[index].editorFontFamily = editorFontFamily
        customThemes[index].editorFontSize = editorFontSize
        customThemes[index].outputFontFamily = outputFontFamily
        customThemes[index].outputFontSize = outputFontSize
        persistCustomThemes()
        defaults.set(selectedCustomThemeId?.uuidString, forKey: "VoltDB.selectedCustomThemeId")
    }

    private func persistCustomThemes() {
        if let data = try? JSONEncoder().encode(customThemes) {
            defaults.set(data, forKey: "VoltDB.customThemes")
        }
    }

    var effectivePaletteMode: ThemeMode {
        paletteMode == .system ? (systemIsDark ? .dark : .light) : paletteMode
    }

    var resolvedColorScheme: ColorScheme {
        switch effectivePaletteMode {
        case .system, .custom: return systemIsDark ? .dark : .light
        case .dark, .bluish: return .dark
        case .light: return .light
        }
    }

    func toggleTheme() {
        switch themeMode {
        case .system: themeMode = .dark
        case .dark: themeMode = .light
        case .light: themeMode = .bluish
        case .bluish, .custom: themeMode = .system
        }
    }

    var themeIcon: String {
        switch paletteMode {
        case .system, .custom: return "circle.lefthalf.filled"
        case .dark: return "moon.fill"
        case .bluish: return "moon.stars.fill"
        case .light: return "sun.max.fill"
        }
    }
}
