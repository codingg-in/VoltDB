import Foundation
import AppKit

/// Scroll anchors for editors and result grids. Grids store a stable row-based
/// anchor so first/last rows remain reachable after tab toggles and layout changes.
final class WorkspaceScrollStore {
    static let shared = WorkspaceScrollStore()

    struct GridAnchor: Equatable {
        var firstVisibleRow: Int
        var xOffset: CGFloat
        /// True when the viewport was pinned to the bottom (last row visible).
        var pinnedToBottom: Bool
        /// True when the viewport was pinned to the trailing edge (last columns visible).
        /// Absolute x drifts when scroller chrome changes contentSize on remount.
        var pinnedToTrailing: Bool

        static let top = GridAnchor(
            firstVisibleRow: 0,
            xOffset: 0,
            pinnedToBottom: false,
            pinnedToTrailing: false
        )
    }

    /// Persistent grid highlight state: 0 = cell, 1 = row, 2 = column. Column indices are data columns.
    struct GridSelection: Equatable {
        var mode: Int
        var minRow: Int
        var maxRow: Int
        var minCol: Int
        var maxCol: Int
    }

    private var gridAnchors: [String: GridAnchor] = [:]
    private var gridSelections: [String: GridSelection] = [:]
    private var editorOrigins: [String: NSPoint] = [:]
    private let lock = NSLock()

    private init() {}

    static func editorKey(_ tabId: UUID) -> String { "editor:\(tabId.uuidString)" }
    static func gridKey(_ resultId: UUID) -> String { "grid:\(resultId.uuidString)" }
    static func gridSelectionKey(_ resultId: UUID) -> String { "gridSel:\(resultId.uuidString)" }

    func saveGrid(_ anchor: GridAnchor, for key: String) {
        lock.lock()
        gridAnchors[key] = anchor
        lock.unlock()
    }

    func loadGrid(_ key: String) -> GridAnchor? {
        lock.lock()
        defer { lock.unlock() }
        return gridAnchors[key]
    }

    func saveGridSelection(_ selection: GridSelection, for key: String) {
        lock.lock()
        gridSelections[key] = selection
        lock.unlock()
    }

    func loadGridSelection(_ key: String) -> GridSelection? {
        lock.lock()
        defer { lock.unlock() }
        return gridSelections[key]
    }

    func saveEditor(_ point: NSPoint, for key: String) {
        lock.lock()
        editorOrigins[key] = point
        lock.unlock()
    }

    func loadEditor(_ key: String) -> NSPoint? {
        lock.lock()
        defer { lock.unlock() }
        return editorOrigins[key]
    }

    func remove(_ key: String) {
        lock.lock()
        gridAnchors.removeValue(forKey: key)
        editorOrigins.removeValue(forKey: key)
        lock.unlock()
    }

    func removeGridState(for resultId: UUID) {
        lock.lock()
        gridAnchors.removeValue(forKey: Self.gridKey(resultId))
        gridSelections.removeValue(forKey: Self.gridSelectionKey(resultId))
        lock.unlock()
    }
}
