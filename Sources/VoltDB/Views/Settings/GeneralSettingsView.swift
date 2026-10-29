import SwiftUI

struct GeneralSettingsView: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 16) {
                AppLogoView(size: 48)
                VStack(alignment: .leading, spacing: 4) {
                    Text("VoltDB").font(.system(size: 16, weight: .semibold))
                    Text("A native MySQL workspace for macOS")
                        .foregroundStyle(.secondary)
                    if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                        Text("Version \(version)").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            GroupBox("Workspace") {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Connection Manager").fontWeight(.medium)
                        Text("Manage connections and open a database workspace.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Open…") { openWindow(id: "launcher") }
                }
                .padding(12)
            }
            Spacer()
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(AppTheme.backgroundPrimary)
    }
}
