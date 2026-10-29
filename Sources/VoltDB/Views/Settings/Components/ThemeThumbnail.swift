import SwiftUI

struct ThemeThumbnail: View {
    let mode: ThemeMode
    @Environment(\.colorScheme) private var colorScheme

    private var isLight: Bool { mode == .light || (mode == .system && colorScheme == .light) }
    private var background: Color {
        isLight ? Color(hex: "#fafafa") : Color(hex: mode == .bluish ? "#1e1e2e" : "#1c1c1c")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 3) {
                Capsule().fill(Color(hex: "#60a5fa")).frame(width: 14)
                Capsule().fill(Color(hex: "#b991df")).frame(width: 22)
            }
            Capsule().fill(isLight ? Color.gray.opacity(0.6) : Color.white.opacity(0.5)).frame(width: 30)
            Capsule().fill(Color(hex: "#56b6a2")).frame(width: 22)
            Rectangle().fill(isLight ? Color.black.opacity(0.12) : Color.white.opacity(0.15)).frame(height: 1)
            Capsule().fill(isLight ? Color.gray.opacity(0.5) : Color.white.opacity(0.3)).frame(width: 32)
        }
        .frame(height: 25)
        .padding(5)
        .frame(width: 48, height: 36)
        .background(background)
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(AppTheme.border.opacity(0.6)))
    }
}
