import SwiftUI
import AppKit

extension Notification.Name {
    static let switchToTab = Notification.Name("VoltDB.switchToTab")
}

class KeyboardShortcutManager {
    private static func isWorkspaceKeyWindow(_ keyWindow: NSWindow?) -> Bool {
        guard let keyWindow else { return false }
        if keyWindow.title == "VoltDB Connection Manager" || keyWindow.title == "VoltDB" {
            return false
        }
        if !keyWindow.styleMask.contains(.resizable) && keyWindow.frame.width <= 850 {
            return false
        }
        return true
    }

    static func setupGlobalShortcuts() {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // Ctrl+Tab / Ctrl+Shift+Tab — cycle query tabs (workspace only)
            if event.keyCode == 48, event.modifierFlags.contains(.control), !event.modifierFlags.contains(.command) {
                let keyWindow = NSApp.keyWindow ?? NSApp.mainWindow
                if isWorkspaceKeyWindow(keyWindow) {
                    if event.modifierFlags.contains(.shift) {
                        NotificationCenter.default.post(name: .selectPreviousTab, object: nil)
                    } else {
                        NotificationCenter.default.post(name: .selectNextTab, object: nil)
                    }
                    return nil
                }
            }

            // Must have command key pressed
            if event.modifierFlags.contains(.command) {
                if let characters = event.charactersIgnoringModifiers?.lowercased() {
                    // Cmd+Shift+W -> Close window without a File menu item.
                    let closeWindowModifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
                    if characters == "w" && closeWindowModifiers == [.command, .shift] {
                        if let keyWindow = NSApp.keyWindow {
                            keyWindow.performClose(nil)
                            return nil
                        }
                    }
                    
                    // Cmd+W -> Close active tab in workspace (NEVER close workspace window)
                    if characters == "w" && !event.modifierFlags.contains(.shift) {
                        if let keyWindow = NSApp.keyWindow ?? NSApp.mainWindow {
                            if isWorkspaceKeyWindow(keyWindow) {
                                NotificationCenter.default.post(name: .closeActiveTab, object: nil)
                                return nil // Always consume event so AppKit NEVER closes the workspace window!
                            } else {
                                keyWindow.close()
                                return nil
                            }
                        }
                    }
                    
                    // Cmd+T -> New Tab in Workspace
                    if characters == "t" && !event.modifierFlags.contains(.shift) {
                        let keyWindow = NSApp.keyWindow ?? NSApp.mainWindow
                        if isWorkspaceKeyWindow(keyWindow) {
                            NotificationCenter.default.post(name: .newQueryTab, object: nil)
                            return nil
                        }
                    }

                    // Cmd+P -> Command Palette
                    if characters == "p" && !event.modifierFlags.contains(.shift) && !event.modifierFlags.contains(.option) {
                        NotificationCenter.default.post(name: .openCommandPalette, object: nil)
                        return nil // Consume event
                    }

                    // Cmd+K -> Database Picker Popover
                    if characters == "k" && !event.modifierFlags.contains(.shift) && !event.modifierFlags.contains(.option) {
                        NotificationCenter.default.post(name: .toggleDatabasePicker, object: nil)
                        return nil
                    }

                    // Ctrl+Cmd+C -> Switch Connection Popover
                    if characters == "c" && event.modifierFlags.contains(.control) {
                        NotificationCenter.default.post(name: .toggleConnectionsPicker, object: nil)
                        return nil
                    }

                    // Cmd+. -> Stop Query
                    if characters == "." {
                        NotificationCenter.default.post(name: .stopQuery, object: nil)
                        return nil
                    }

                    // Shift+Cmd+[ -> Previous Tab
                    if characters == "[" && event.modifierFlags.contains(.shift) {
                        NotificationCenter.default.post(name: .selectPreviousTab, object: nil)
                        return nil
                    }

                    // Shift+Cmd+] -> Next Tab
                    if characters == "]" && event.modifierFlags.contains(.shift) {
                        NotificationCenter.default.post(name: .selectNextTab, object: nil)
                        return nil
                    }
                    
                    // Cmd+1 to Cmd+9 -> Switch to Tab
                    if let number = Int(characters), number >= 1 && number <= 9 {
                        NotificationCenter.default.post(name: .switchToTab, object: number - 1)
                        return nil // Consume event
                    }
                }
            }
            
            return event
        }
    }
}

struct VoltDBShortcuts: ViewModifier {
    func body(content: Content) -> some View {
        content
            // Additional view-level shortcuts or handlers can be added here
            .onReceive(NotificationCenter.default.publisher(for: .openCommandPalette)) { _ in
                // Intercept logic for active views could go here
            }
    }
}

extension View {
    func voltDBShortcuts() -> some View {
        modifier(VoltDBShortcuts())
    }
}
