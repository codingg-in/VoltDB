import AppKit

/// Keeps live SQL editors registered so scroll can be committed before SwiftUI tears a tab down.
@MainActor
final class EditorScrollRegistry {
    static let shared = EditorScrollRegistry()

    private struct Entry {
        weak var scrollView: NSScrollView?
        let commit: () -> Void
    }

    private var entries: [UUID: Entry] = [:]

    private init() {}

    func register(tabId: UUID, scrollView: NSScrollView, commit: @escaping () -> Void) {
        entries[tabId] = Entry(scrollView: scrollView, commit: commit)
    }

    func unregister(tabId: UUID) {
        entries.removeValue(forKey: tabId)
    }

    /// Call when leaving a query tab — before the representable may be dismantled.
    func commit(for tabId: UUID) {
        entries[tabId]?.commit()
    }
}