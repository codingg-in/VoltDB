import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Export settings for a single query result, followed by the native destination picker.
struct ResultExportView: View {
    let result: QueryResult
    let tableName: String?
    @Environment(\.dismiss) private var dismiss
    @AppStorage("resultExport.format") private var format = "csv"
    @AppStorage("resultExport.headers") private var headers = true
    @AppStorage("resultExport.emptyNulls") private var emptyNulls = true
    @AppStorage("resultExport.flattenLines") private var flattenLines = false
    @AppStorage("resultExport.delimiter") private var delimiter = ","
    @AppStorage("resultExport.quoteAll") private var quoteAll = false
    @AppStorage("resultExport.crlf") private var crlf = false
    @AppStorage("resultExport.bom") private var bom = false
    @AppStorage("resultExport.prettyJSON") private var prettyJSON = true
    @State private var targetTable = ""
    @State private var exportError: String?

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 12) {
                Text("Export Query Results").font(.headline)
                Picker("Format", selection: $format) {
                    Text("CSV").tag("csv")
                    Text("JSON").tag("json")
                    Text("SQL").tag("sql")
                }
                .labelsHidden()
                .frame(width: 200)
                Text(formatDescription).font(.subheadline).foregroundStyle(.secondary)
                Text("\(result.rows.count) loaded rows to export")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            .padding(16)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if format == "csv" {
                        Toggle("Convert NULL to EMPTY", isOn: $emptyNulls)
                        Toggle("Convert line break to space", isOn: $flattenLines)
                        Toggle("Put field names in the first row", isOn: $headers)
                        Divider()
                        LabeledContent("Encoding", value: "UTF-8")
                        Toggle("Include byte order mark", isOn: $bom)
                        Picker("Delimiter", selection: $delimiter) {
                            Text("Comma (,)").tag(",")
                            Text("Semicolon (;)").tag(";")
                            Text("Tab").tag("\t")
                            Text("Pipe (|)").tag("|")
                        }
                        Picker("Quote", selection: $quoteAll) {
                            Text("When needed").tag(false)
                            Text("Always").tag(true)
                        }
                        Picker("Line break", selection: $crlf) {
                            Text("LF").tag(false)
                            Text("CRLF").tag(true)
                        }
                    } else if format == "json" {
                        Toggle("Pretty print", isOn: $prettyJSON)
                        Text("Exports an array of objects using column names as keys. NULL values remain null.")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        TextField("Table name", text: $targetTable)
                        Text("Exports data as SQL INSERT statements. Table structure is not included.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    HStack {
                        Spacer()
                        Button("Reset to Defaults", action: resetOptions)
                            .buttonStyle(.borderless)
                    }
                }
                .toggleStyle(.checkbox)
                .font(.system(size: 13))
                .padding(16)
            }
            Divider()
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Export…", action: save)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(format == "sql" && targetTable.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(16)
        }
        .frame(width: 380, height: 470)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { targetTable = tableName ?? "result_table" }
        .alert("Export Failed", isPresented: Binding(
            get: { exportError != nil }, set: { if !$0 { exportError = nil } }
        )) {
            Button("OK", role: .cancel) { exportError = nil }
        } message: { Text(exportError ?? "Unable to save output.") }
    }

    private var formatDescription: String {
        switch format {
        case "json": return "JavaScript Object Notation"
        case "sql": return "SQL INSERT statements"
        default: return "Delimited text for spreadsheets and data tools"
        }
    }

    private func resetOptions() {
        switch format {
        case "csv":
            headers = true
            emptyNulls = true
            flattenLines = false
            delimiter = ","
            quoteAll = false
            crlf = false
            bom = false
        case "json": prettyJSON = true
        default: targetTable = tableName ?? "result_table"
        }
    }

    private func csvField(_ value: String) -> String {
        let text = flattenLines
            ? value.replacingOccurrences(of: "\r\n", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
                .replacingOccurrences(of: "\r", with: " ")
            : value
        if quoteAll || text.contains(delimiter) || text.contains("\"") || text.contains("\n") || text.contains("\r") {
            return "\"\(text.replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        return text
    }

    func outputData(tableNameOverride: String? = nil) throws -> Data {
        let columns = result.columns.map(\.name)
        switch format {
        case "json":
            // Use positional iteration to preserve native numeric and NULL types.
            let rows: [[String: Any]] = result.rows.map { row in
                var object: [String: Any] = [:]
                for (index, column) in columns.enumerated() where index < row.count {
                    switch row[index] {
                    case .string(let value): object[column] = value
                    case .int(let value): object[column] = value
                    case .double(let value): object[column] = value
                    case .data(let value): object[column] = value.base64EncodedString()
                    case .null: object[column] = NSNull()
                    }
                }
                return object
            }
            return try JSONSerialization.data(withJSONObject: rows, options: prettyJSON ? [.prettyPrinted, .sortedKeys] : [.sortedKeys])
        case "sql":
            let table = "`" + (tableNameOverride ?? targetTable).replacingOccurrences(of: "`", with: "``") + "`"
            let names = columns.map { "`" + $0.replacingOccurrences(of: "`", with: "``") + "`" }.joined(separator: ", ")
            let statements = result.rows.map { row in
                let values = row.map { value -> String in
                    if case .data(let bytes) = value {
                        return "X'" + bytes.map { String(format: "%02X", $0) }.joined() + "'"
                    }
                    return value.sqlLiteral
                }.joined(separator: ", ")
                return "INSERT INTO \(table) (\(names)) VALUES (\(values));"
            }
            return Data(statements.joined(separator: "\n").utf8)
        default:
            var lines: [String] = headers ? [columns.map(csvField).joined(separator: delimiter)] : []
            lines += result.rows.map { row in
                row.map { value in
                    switch value {
                    case .null: return csvField(emptyNulls ? "" : "NULL")
                    case .data(let data): return csvField(data.base64EncodedString())
                    default: return csvField(value.description)
                    }
                }.joined(separator: delimiter)
            }
            let text = (bom ? "\u{FEFF}" : "") + lines.joined(separator: crlf ? "\r\n" : "\n")
            return Data(text.utf8)
        }
    }

    private func save() {
        let panel = NSSavePanel()
        panel.title = "Export Query Results"
        panel.prompt = "Export"
        panel.nameFieldStringValue = "query_results.\(format)"
        panel.allowedContentTypes = [UTType(filenameExtension: format) ?? .plainText]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try outputData().write(to: url, options: .atomic)
            dismiss()
        } catch {
            exportError = error.localizedDescription
        }
    }
}
