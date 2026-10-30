import SwiftUI

struct DataSettingsView: View {
    @AppStorage("VoltDB.truncateQueryResults") private var truncateQueryResults = true
    @AppStorage("VoltDB.queryResultLimit") private var queryResultLimit = 10_000
    @State private var preferences = WorkspacePreferences.shared

    var body: some View {
        @Bindable var preferences = preferences
        GeometryReader { geometry in
            Form {
                Section {
                    Toggle("Truncate query results", isOn: $truncateQueryResults)
                        .toggleStyle(.switch)
                    if truncateQueryResults {
                        Picker("Fetch limit", selection: $queryResultLimit) {
                            ForEach([100, 500, 1000, 5000, 10000, 50000, 100000], id: \.self) { limit in
                                Text("\(limit.formatted()) \("rows")").tag(limit)
                            }
                        }
                    }
                } header: {
                    Text("Query Results")
                } footer: {
                    if truncateQueryResults {
                        Text("Queries with their own LIMIT are unchanged. Use Fetch All on a truncated result to run that query without the default limit.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(nil)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.leading, 10)
                            .frame(width: max(1, geometry.size.width - 40), alignment: .leading)
                    }
                }
                Section("Data Grid") {
                    Picker("Row height", selection: $preferences.data.rowHeight) {
                        Text("Compact").tag(24)
                        Text("Comfortable").tag(30)
                        Text("Spacious").tag(36)
                    }
                    TextField("NULL display", text: Binding(
                        get: { preferences.data.nullDisplay },
                        set: { preferences.data.nullDisplay = String($0.prefix(32)) }
                    ))
                    Toggle("Show alternate row backgrounds", isOn: $preferences.data.showAlternateRows)
                    Toggle("Show row numbers", isOn: $preferences.data.showRowNumbers)
                    Toggle("Show grid lines", isOn: $preferences.data.showGridLines)
                }
                Section {
                    Picker("Copy rows as", selection: $preferences.data.rowCopyFormat) {
                        ForEach(RowCopyFormat.allCases) { format in Text(format.rawValue).tag(format) }
                    }
                } header: {
                    Text("Copying")
                } footer: {
                    Text("Applies to selected rows. A single cell still copies its value; the grid’s context menu offers all formats.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(nil)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, 10)
                        .frame(width: max(1, geometry.size.width - 40), alignment: .leading)
                }
                Section {
                    Picker("Default page size", selection: $preferences.data.defaultPageSize) {
                        ForEach([50, 100, 250, 500, 1000, 5000, 10000], id: \.self) { size in
                            Text("\(size.formatted()) rows").tag(size)
                        }
                    }
                } header: {
                    Text("Pagination")
                } footer: {
                    Text("Used when opening a table. Each open table keeps its current page size.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(nil)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, 10)
                        .frame(width: max(1, geometry.size.width - 40), alignment: .leading)
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .background(AppTheme.backgroundPrimary)
        }
    }
}
