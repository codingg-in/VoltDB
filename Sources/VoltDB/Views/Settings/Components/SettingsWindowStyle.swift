import SwiftUI
import AppKit

struct SettingsWindowStyle: NSViewRepresentable {
    var background: NSColor
    var colorScheme: ColorScheme

    func makeNSView(context: Context) -> SettingsWindowStyleView {
        SettingsWindowStyleView(background: background, colorScheme: colorScheme)
    }

    func updateNSView(_ view: SettingsWindowStyleView, context: Context) {
        view.background = background
        view.colorScheme = colorScheme
        view.applyStyle()
    }
}

final class SettingsWindowStyleView: NSView {
    var background: NSColor
    var colorScheme: ColorScheme

    init(background: NSColor, colorScheme: ColorScheme) {
        self.background = background
        self.colorScheme = colorScheme
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        applyStyle()
    }

    func applyStyle() {
        guard let window else { return }
        window.appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
        window.backgroundColor = background
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.contentView?.needsDisplay = true
    }
}
