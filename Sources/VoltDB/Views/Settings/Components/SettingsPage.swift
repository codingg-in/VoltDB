import SwiftUI

struct SettingsPage<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            SettingsDivider()
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(AppTheme.backgroundPrimary)
    }
}

struct SettingsDivider: View {
    var vertical = false

    var body: some View {
        Rectangle()
            .fill(AppTheme.border)
            .frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
    }
}
