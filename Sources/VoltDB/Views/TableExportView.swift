import SwiftUI
import AppKit

/// Table export reads selected tables independently of the editor's current results.
struct TableExportView: View {
    @Environment(AppState.self) private var appState
    @Environment(SchemaState.self) private var schemaState
    @Environment(\.dismiss) private var dismiss
    @State private var database = ""
    @State private var selectedTables: Set<String> = []
    @State private var tables: [TableInfo] = []
    @State private var loading = false
    @State private var exporting = false
    @State private var status = ""
    @State private var failure: String?
    @AppStorage("resultExport.format") private var format = "csv"
    @AppStorage("resultExport.headers") private var headers = true
    @AppStorage("resultExport.emptyNulls") private var emptyNulls = true
    @AppStorage("resultExport.prettyJSON") private var prettyJSON = true

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Items").font(.headline)
                    Picker("Database", selection: $database) {
                        ForEach(schemaState.databases, id: \.name) { db in
                            Text(db.name).tag(db.name)
                        }
                    }
                    .labelsHidden()
                    HStack {
                        Button("Select All") { selectedTables = Set(tables.map(\.name)) }
                        Button("Deselect All") { selectedTables.removeAll() }
                    }.font(.caption)
                    if loading {
                        ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        List(tables) { table in
                            Toggle(table.name, isOn: Binding(
                                get: { selectedTables.contains(table.name) },
                                set: { if $0 { selectedTables.insert(table.name) } else { selectedTables.remove(table.name) } }
                            ))
                            .toggleStyle(.checkbox)
                        }
                        .overlay {
                            if tables.isEmpty { Text("No tables found").foregroundStyle(.secondary) }
                        }
                    }
                }.padding(16).frame(width: 300)
                Divider()
                VStack(alignment: .leading, spacing: 16) {
                    Text("Export").font(.headline).frame(maxWidth: .infinity)
                    Picker("Format", selection: $format) {
                        Text("CSV").tag("csv")
                        Text("JSON").tag("json")
                        Text("SQL").tag("sql")
                    }
                    Text("\(selectedTables.count) tables to export")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                    Divider()
                    if format == "csv" {
                        Toggle("Put field names in the first row", isOn: $headers)
                        Toggle("Convert NULL to EMPTY", isOn: $emptyNulls)
                    } else if format == "json" {
                        Toggle("Pretty print", isOn: $prettyJSON)
                    } else {
                        Text("Data as SQL INSERT statements. Table structure is not included.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("Exports all rows from each selected table to a separate file in a new folder.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .toggleStyle(.checkbox)
                .padding(16).frame(width: 320)
            }
            .disabled(exporting)
            Divider()
            HStack {
                if exporting { ProgressView().controlSize(.small) }
                Text(status).font(.caption).lineLimit(1)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).disabled(exporting)
                Button("Export…", action: chooseDestination)
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                    .disabled(exporting || loading || selectedTables.isEmpty)
            }.padding(16)
        }
        .frame(width: 621, height: 450)
        .background(Color(nsColor: .windowBackgroundColor))
        .task {
            database = appState.currentDatabase.isEmpty ? (schemaState.databases.first?.name ?? "") : appState.currentDatabase
        }
        .task(id: database) {
            selectedTables.removeAll()
            tables = []
            guard !database.isEmpty else { return }
            loading = true
            defer { loading = false }
            do {
                let loaded = try await appState.dbManager.getTables(database: database)
                guard !Task.isCancelled else { return }
                tables = loaded
            } catch { failure = error.localizedDescription }
        }
        .alert("Export Failed", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) { failure = nil }
        } message: { Text(failure ?? "") }
    }

    private func chooseDestination() {
        let panel = NSOpenPanel()
        panel.title = "Choose Export Folder"
        panel.prompt = "Export"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        let names = selectedTables.sorted()
        let sourceDatabase = database
        let fileExtension = format
        exporting = true
        Task { @MainActor in
            // Use a fresh folder so an export never replaces existing files.
            let folder = destination.appendingPathComponent("VoltDB-export-\(UUID().uuidString)", isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
                for (index, name) in names.enumerated() {
                    status = "Exporting \(name) (\(index + 1)/\(names.count))"
                    let db = sourceDatabase.replacingOccurrences(of: "`", with: "``")
                    let table = name.replacingOccurrences(of: "`", with: "``")
                    let result = try await appState.dbManager.executeQuery("SELECT * FROM `\(db)`.`\(table)`")
                    if let error = result.error {
                        throw NSError(domain: "VoltDB.Export", code: 1, userInfo: [NSLocalizedDescriptionKey: error])
                    }
                    let data = try ResultExportView(result: result, tableName: name).outputData(tableNameOverride: name)
                    let safeName = name.replacingOccurrences(of: "/", with: "_")
                        .replacingOccurrences(of: ":", with: "_")
                        .replacingOccurrences(of: "\0", with: "_")
                    let filename = "\(index + 1)-\(String(safeName.prefix(80)))"
                    try data.write(to: folder.appendingPathComponent("\(filename).\(fileExtension)"), options: .atomic)
                }
                NSWorkspace.shared.activateFileViewerSelecting([folder])
                dismiss()
            } catch {
                failure = "\(error.localizedDescription)\nAny files already exported are in \(folder.path)."
            }
            exporting = false
            status = ""
        }
    }
}
