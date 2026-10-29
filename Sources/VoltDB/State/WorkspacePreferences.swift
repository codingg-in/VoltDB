import Foundation
import Observation

struct EditorPreferences: Codable, Equatable {
    var showLineNumbers = true
    var highlightCurrentLine = true
    var showInvisibleCharacters = false
    var wordWrap = true
    var tabWidth = 2
    var automaticCompletion = true
}

enum RowCopyFormat: String, CaseIterable, Codable, Identifiable {
    case json = "JSON"
    case csv = "CSV"
    case tsv = "TSV"
    case sql = "SQL INSERT"
    var id: String { rawValue }
}

struct DataPreferences: Codable, Equatable {
    var rowHeight = 24
    var nullDisplay = "NULL"
    var showAlternateRows = true
    var showRowNumbers = true
    var showGridLines = true
    var rowCopyFormat = RowCopyFormat.json
    var defaultPageSize = 100
}

@Observable
final class WorkspacePreferences {
    static let shared = WorkspacePreferences()
    private let defaults: UserDefaults
    var editor: EditorPreferences {
        didSet { save(editor, key: "VoltDB.editorPreferences") }
    }
    var data: DataPreferences {
        didSet { save(data, key: "VoltDB.dataPreferences") }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        editor = defaults.data(forKey: "VoltDB.editorPreferences")
            .flatMap { try? JSONDecoder().decode(EditorPreferences.self, from: $0) } ?? EditorPreferences()
        data = defaults.data(forKey: "VoltDB.dataPreferences")
            .flatMap { try? JSONDecoder().decode(DataPreferences.self, from: $0) } ?? DataPreferences()
        if ![2, 4, 8].contains(editor.tabWidth) { editor.tabWidth = 2 }
        if ![24, 30, 36].contains(data.rowHeight) { data.rowHeight = 24 }
        if ![50, 100, 250, 500, 1000, 5000, 10000].contains(data.defaultPageSize) { data.defaultPageSize = 100 }
        data.nullDisplay = String(data.nullDisplay.prefix(32))
    }

    private func save<T: Encodable>(_ value: T, key: String) {
        if let encoded = try? JSONEncoder().encode(value) { defaults.set(encoded, forKey: key) }
    }
}
