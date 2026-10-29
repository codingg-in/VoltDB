import SwiftUI

struct AppSettingsView: View {
    @Environment(ThemeState.self) private var themeState

    var body: some View {
        TabView {
            SettingsPage { GeneralSettingsView() }
                .tabItem { Label("General", systemImage: "gearshape") }
            SettingsPage { AppearanceSettingsView() }
                .tabItem { Label("Appearance", systemImage: "paintbrush") }
            SettingsPage { EditorSettingsView() }
                .tabItem { Label("Editor", systemImage: "doc.text") }
            SettingsPage { DataSettingsView() }
                .tabItem { Label("Data", systemImage: "tablecells") }
        }
        .font(.system(size: 12))
        .controlSize(.small)
        .frame(width: 650, height: 550)
        .background(AppTheme.backgroundPrimary)
        .background(SettingsWindowStyle(background: NSColor(AppTheme.backgroundPrimary), colorScheme: themeState.resolvedColorScheme))
        .toolbarBackground(AppTheme.backgroundPrimary, for: .windowToolbar)
        .toolbarBackground(.visible, for: .windowToolbar)
    }
}
