import SwiftUI

struct ResultsPanelView: View {
    @Environment(AppState.self) private var appState

    var result: QueryResult?
    var isLoading: Bool
    var isEditable: Bool = true
    var stagedChanges: [CellChange] = []
    var insertedRowIndices: Set<Int> = []
    var onCellEdit: ((Int, Int, QueryResult.CellValue) -> Void)? = nil
    var onRowSelect: ((Int?) -> Void)? = nil
    var tableName: String? = nil

    @State private var showingExport = false
    @State private var isReconnecting = false

    var body: some View {
        ZStack {
            AppTheme.backgroundPrimary.edgesIgnoringSafeArea(.all)

            if isLoading {
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        ProgressView()
                            .scaleEffect(0.8)
                        Text("Executing query...")
                            .foregroundColor(AppTheme.textSecondary)
                    }

                    Button {
                        NotificationCenter.default.post(name: .stopQuery, object: nil)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "stop.fill")
                            Text("Stop Execution")
                        }
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Color(hex: "#dc2626"))
                        .foregroundColor(.white)
                        .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                }
            } else if let result = result {
                if result.isError && !result.hasRows {
                    VStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(AppTheme.error)
                            .font(.system(size: 28))
                        Text("Query Execution Failed")
                            .font(.headline)
                            .foregroundColor(AppTheme.textPrimary)
                        Text(result.error ?? "Unknown Error")
                            .font(.caption)
                            .foregroundColor(AppTheme.textSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                            .textSelection(.enabled)

                        if ErrorFormatter.isConnectionLost(result.error) {
                            connectionLostActions
                        } else {
                            Button {
                                NotificationCenter.default.post(name: .runQuery, object: nil)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "arrow.clockwise")
                                    Text("Retry Query (⌘↩)")
                                }
                                .font(.subheadline.bold())
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(AppTheme.accent)
                                .foregroundColor(.white)
                                .cornerRadius(6)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(24)
                } else if result.hasRows {
                    VStack(spacing: 0) {
                        if let error = result.error {
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 13))
                                    .foregroundColor(AppTheme.error)
                                Text(error)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundColor(AppTheme.textPrimary)
                                    .lineLimit(2)
                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(AppTheme.error.opacity(0.15))
                            .overlay(Rectangle().frame(height: 1).foregroundColor(AppTheme.error.opacity(0.3)), alignment: .bottom)
                        }

                        DataGridView(
                            columns: result.columns,
                            rows: result.rows,
                            isEditable: isEditable,
                            stagedChanges: stagedChanges,
                            insertedRowIndices: insertedRowIndices,
                            onCellEdit: onCellEdit,
                            onRowSelect: onRowSelect,
                            tableName: tableName,
                            resultId: result.id,
                            onExport: { showingExport = true }
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                } else if result.queryType == .select {
                    VStack(spacing: 12) {
                        Image(systemName: "tray")
                            .foregroundColor(AppTheme.textMuted)
                            .font(.system(size: 48))
                        Text("No rows returned")
                            .foregroundColor(AppTheme.textPrimary)
                            .font(.system(size: 24, weight: .bold))
                        Text(String(format: "Execution time: %.3fs", result.executionTime))
                            .foregroundColor(AppTheme.textSecondary)
                            .font(.system(size: 13))
                    }
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.green)
                            .font(.system(size: 24))
                        Text("Query executed successfully. \(result.affectedRows) row(s) affected.")
                            .foregroundColor(AppTheme.textPrimary)
                        Text(String(format: "Execution time: %.3fs", result.executionTime))
                            .foregroundColor(AppTheme.textSecondary)
                            .font(.caption)
                    }
                }
            } else {
                Text("Run a query to see results")
                    .foregroundColor(AppTheme.textMuted)
            }
        }
        .sheet(isPresented: $showingExport) {
            if let result {
                ResultExportView(result: result, tableName: tableName)
            }
        }
    }

    private var connectionLostActions: some View {
        HStack(spacing: 10) {
            Button {
                reconnect(retryQuery: false)
            } label: {
                HStack(spacing: 6) {
                    if isReconnecting {
                        ProgressView()
                            .controlSize(.small)
                            .scaleEffect(0.8)
                    } else {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }
                    Text(isReconnecting ? "Reconnecting…" : "Reconnect")
                }
                .font(.subheadline.bold())
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(AppTheme.accent)
                .foregroundColor(.white)
                .cornerRadius(6)
            }
            .buttonStyle(.plain)
            .disabled(isReconnecting || appState.activeConnection == nil)

            Button {
                reconnect(retryQuery: true)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.clockwise")
                    Text("Reconnect & Retry")
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(AppTheme.backgroundTertiary)
                .foregroundColor(AppTheme.textPrimary)
                .cornerRadius(6)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(AppTheme.border.opacity(0.5), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(isReconnecting || appState.activeConnection == nil)
        }
    }

    private func reconnect(retryQuery: Bool) {
        guard !isReconnecting else { return }
        isReconnecting = true
        Task {
            let ok = await appState.reconnect()
            await MainActor.run {
                isReconnecting = false
                if ok && retryQuery {
                    NotificationCenter.default.post(name: .runQuery, object: nil)
                }
            }
        }
    }
}
