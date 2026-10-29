import SwiftUI

struct AppearanceSettingsView: View {
    @Environment(ThemeState.self) private var themeState
    @Environment(\.colorScheme) private var colorScheme

    @State private var pendingDeletion: CustomTheme?

    private let themes: [ThemeMode] = [.system, .light, .dark, .bluish]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    Text("BUILT-IN")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.bottom, 4)
                    ForEach(themes) { mode in
                        Button { themeState.themeMode = mode } label: {
                            HStack(spacing: 9) {
                                ThemeThumbnail(mode: mode)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(mode.title).fontWeight(.medium)
                                    Text(mode == .system ? "Follows macOS" : "Built-in")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(6)
                            .background(themeState.themeMode == mode ? AppTheme.backgroundHover : .clear)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if !themeState.customThemes.isEmpty {
                        Text("CUSTOM")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.top, 16)
                            .padding(.bottom, 4)
                        ForEach(themeState.customThemes) { custom in
                            Button { themeState.selectCustomTheme(custom.id) } label: {
                                HStack(spacing: 9) {
                                    ThemeThumbnail(mode: custom.base)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(custom.name).fontWeight(.medium)
                                        Text("Custom").font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(6)
                                .background(themeState.themeMode == .custom && themeState.selectedCustomThemeId == custom.id ? AppTheme.backgroundHover : .clear)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Delete Theme…", role: .destructive) {
                                    pendingDeletion = custom
                                }
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(10)
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    VStack(spacing: 0) {
                        SettingsDivider()
                        HStack {
                            Button {
                                pendingDeletion = themeState.selectedCustomTheme
                            } label: {
                                Image(systemName: "minus")
                                    .frame(width: 22, height: 20)
                            }
                            .buttonStyle(.borderless)
                            .help("Delete selected custom theme")
                            .accessibilityLabel("Delete selected custom theme")
                            .disabled(themeState.themeMode != .custom || themeState.selectedCustomTheme == nil)
                            Spacer()
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                    }
                    .background(AppTheme.backgroundPrimary)
                }
                .frame(width: 190)
                .background(AppTheme.backgroundPrimary)
                SettingsDivider(vertical: true)
                ScrollView {
                    preview
                }
            }
        }
        .background(AppTheme.backgroundPrimary)
        .alert("Delete “\(pendingDeletion?.name ?? "Theme")”?", isPresented: Binding(
            get: { pendingDeletion != nil },
            set: { if !$0 { pendingDeletion = nil } }
        ), presenting: pendingDeletion) { custom in
            Button("Delete", role: .destructive) {
                themeState.deleteCustomTheme(custom.id)
                pendingDeletion = nil
            }
            Button("Cancel", role: .cancel) { pendingDeletion = nil }
        } message: { custom in
            if themeState.themeMode == .custom && themeState.selectedCustomThemeId == custom.id {
                Text("This theme will be removed. Your workspace will switch to \(custom.base.title) with its default fonts.")
            } else {
                Text("This custom theme will be removed from your saved themes.")
            }
        }
    }

    private var preview: some View {
        @Bindable var themeState = themeState
        let colors = SyntaxColors.colors(for: NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua))
        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(themeState.themeTitle).font(.system(size: 16, weight: .semibold))
                Text(description).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            FontSettingsSection(title: "Editor Font", family: $themeState.editorFontFamily, size: $themeState.editorFontSize)
            FontSettingsSection(title: "Output Font", family: $themeState.outputFontFamily, size: $themeState.outputFontSize)
            VStack(alignment: .leading, spacing: 7) {
                Text("Editor Preview").font(.system(size: 12, weight: .semibold))
                (
                    Text("SELECT ").foregroundColor(Color(nsColor: colors.keyword)) +
                    Text("* ").foregroundColor(Color(nsColor: colors.text)) +
                    Text("FROM ").foregroundColor(Color(nsColor: colors.keyword)) +
                    Text("users\n").foregroundColor(Color(nsColor: colors.table)) +
                    Text("WHERE ").foregroundColor(Color(nsColor: colors.keyword)) +
                    Text("id ").foregroundColor(Color(nsColor: colors.column)) +
                    Text("= ").foregroundColor(Color(nsColor: colors.text)) +
                    Text("42;").foregroundColor(Color(nsColor: colors.number))
                )
                .font(AppTheme.editorFont)
                .lineSpacing(5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(AppTheme.editorBackground)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            VStack(alignment: .leading, spacing: 7) {
                Text("Data Preview").font(.system(size: 12, weight: .semibold))
                VStack(spacing: 0) {
                    previewRow("id", "name", header: true)
                    SettingsDivider()
                    previewRow("42", "Alex", header: false)
                    SettingsDivider()
                    previewRow("43", "Sam", header: false)
                }
                .background(AppTheme.backgroundSecondary)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var description: String {
        switch themeState.themeMode {
        case .system: return "Automatically matches your Mac’s appearance."
        case .light: return "Bright surfaces with clear, dark text."
        case .dark: return "Neutral charcoal surfaces for a darker workspace."
        case .bluish: return "The blue-purple workspace palette."
        case .custom: return "Based on \(themeState.paletteMode.title). Your font choices are saved to this theme."
        }
    }

    private func previewRow(_ id: String, _ name: String, header: Bool) -> some View {
        HStack {
            Text(id).frame(width: 52, alignment: .leading)
            Text(name).frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(Font(header ? AppTheme.outputBoldNSFont : AppTheme.outputNSFont))
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(header ? AppTheme.backgroundTertiary : .clear)
    }
}
