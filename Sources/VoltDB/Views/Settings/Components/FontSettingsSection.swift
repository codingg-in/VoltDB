import SwiftUI

struct FontSettingsSection: View {
    let title: String
    @Binding var family: String
    @Binding var size: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.system(size: 12, weight: .semibold))
            VStack(spacing: 0) {
                HStack {
                    Text("Family")
                    Spacer()
                    Picker("Font family", selection: $family) {
                        ForEach(ThemeState.fontFamilies, id: \.self) { name in
                            Text(name).tag(name)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 190)
                }
                .padding(10)
                SettingsDivider().padding(.horizontal, 10)
                HStack {
                    Text("Size")
                    Spacer()
                    Text("\(Int(size)) pt").monospacedDigit()
                    Stepper("Font size", value: $size, in: 8...32, step: 1)
                        .labelsHidden()
                        .fixedSize()
                }
                .padding(10)
            }
            .background(AppTheme.backgroundSecondary)
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }
}
