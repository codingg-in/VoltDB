import SwiftUI

private struct ExportQueryResultsKey: FocusedValueKey {
    typealias Value = () -> Void
}

private struct ExportTablesKey: FocusedValueKey {
    typealias Value = () -> Void
}

extension FocusedValues {
    var exportTables: (() -> Void)? {
        get { self[ExportTablesKey.self] }
        set { self[ExportTablesKey.self] = newValue }
    }

    var exportQueryResults: (() -> Void)? {
        get { self[ExportQueryResultsKey.self] }
        set { self[ExportQueryResultsKey.self] = newValue }
    }
}

/// Resolve against the active workspace, including its selected output tab.
struct ResultExportMenuItems: View {
    @FocusedValue(\.exportQueryResults) private var exportResults

    @FocusedValue(\.exportTables) private var exportTables

    var body: some View {
        Group {
            Button("Export…") { exportTables?() }
                .disabled(exportTables == nil)
            Button("Export Results…") { exportResults?() }
                .disabled(exportResults == nil)
        }
    }
}
