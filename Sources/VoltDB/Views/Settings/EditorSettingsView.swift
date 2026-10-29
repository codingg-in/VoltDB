import SwiftUI

struct EditorSettingsView: View {
    @State private var preferences = WorkspacePreferences.shared

    var body: some View {
        @Bindable var preferences = preferences
        Form {
            Section("Display") {
                Toggle("Show line numbers", isOn: $preferences.editor.showLineNumbers)
                Toggle("Highlight current line", isOn: $preferences.editor.highlightCurrentLine)
                Toggle("Show invisible characters", isOn: $preferences.editor.showInvisibleCharacters)
                Toggle("Word wrap", isOn: $preferences.editor.wordWrap)
            }
            Section("Editing") {
                Picker("Tab width", selection: $preferences.editor.tabWidth) {
                    Text("2 spaces").tag(2)
                    Text("4 spaces").tag(4)
                    Text("8 spaces").tag(8)
                }
                Toggle(isOn: $preferences.editor.automaticCompletion) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("SQL autocomplete")
                        Text("Suggest SQL keywords, table names, and column names as you type.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(AppTheme.backgroundPrimary)
    }
}
