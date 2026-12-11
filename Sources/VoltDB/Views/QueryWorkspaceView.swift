import SwiftUI

struct QueryWorkspaceView: View {
    @Environment(AppState.self) private var appState
    @Environment(TabState.self) private var tabState
    @Environment(SchemaState.self) private var schemaState
    
    let tab: EditorTab
    
    @State private var queryText: String = ""
    @State private var showDestructiveConfirmation = false
    @State private var pendingDestructiveSQL: String = ""
    @State private var insertedRowIndices: Set<Int> = []
    @State private var primaryKeyColumns: [String] = []
    @State private var editorHeight: CGFloat? = nil
    @State private var dragStartHeight: CGFloat? = nil
    @State private var isDraggingSplitter: Bool = false
    @State private var isShowingCommitReviewSheet: Bool = false
    @State private var pendingCommitSQL: String = ""
    @State private var selectedPinnedResultId: UUID? = nil
    @State private var exportResult: QueryResult?
    @State private var fetchAllError: String?
    @State private var exportTableName: String?
    
    init(tab: EditorTab) {
        self.tab = tab
        // Restore the last focused output for this query tab immediately so the
        // matching grid (and its scroll offset) mounts on first paint.
        let remembered = tab.selectedOutputResultId
        if let remembered, tab.retainedResults.contains(where: { $0.id == remembered }) {
            _selectedPinnedResultId = State(initialValue: remembered)
        } else {
            _selectedPinnedResultId = State(initialValue: nil)
        }
    }

    private var workspaceTab: EditorTab {
        tabState.tabs.first(where: { $0.id == tab.id }) ?? tab
    }
    
    private var currentDB: String {
        if !workspaceTab.database.isEmpty { return workspaceTab.database }
        if !appState.currentDatabase.isEmpty { return appState.currentDatabase }
        return ""
    }
    
    var body: some View {
        let activeDB = currentDB
        let tables = schemaState.tablesByDatabase[activeDB]?.map { $0.name } ?? []
        let cols = schemaState.allColumnsByDatabase[activeDB] ?? []
        let dbs = schemaState.databases.map { $0.name }
        
        VStack(spacing: 0) {
            // Editor Toolbar with Run, Format, DB context, Explain, Clear
            EditorToolbarView(
                currentDatabase: currentDB,
                queryText: workspaceTab.queryText,
                isLoading: workspaceTab.isLoading,
                onExport: canExportResult ? openResultExport : nil,
                onClear: {
                    queryText = ""
                    tabState.updateQueryText(for: tab.id, text: "")
                },
                onExplain: { format in
                    explainActiveQuery(format: format)
                }
            )
            
            // Split Editor + Results (Robust against sidebar resize)
            GeometryReader { geo in
                let currentEditorHeight = editorHeight ?? max(120, geo.size.height - 300)
                
                VStack(spacing: 0) {
                    SQLEditorView(
                        text: Binding(
                            get: { workspaceTab.queryText },
                            set: { newText in
                                queryText = newText
                                tabState.updateQueryText(for: tab.id, text: newText)
                            }
                        ),
                        scrollIdentity: tab.id,
                        tableNames: tables,
                        columnNames: cols,
                        columnsByTable: schemaState.columnsByTable,
                        databaseNames: dbs
                    )
                    .frame(height: max(80, min(currentEditorHeight, geo.size.height - 100)))
                    
                    // Draggable Divider
                    ZStack {
                        Color.clear
                            .frame(height: 8)
                        
                        Rectangle()
                            .fill(isDraggingSplitter ? AppTheme.accent : AppTheme.border.opacity(0.35))
                            .frame(height: isDraggingSplitter ? 2 : 1)
                    }
                    .frame(height: 1)
                    .contentShape(Rectangle().inset(by: -3.5))
                    .gesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .onChanged { value in
                                if !isDraggingSplitter {
                                    isDraggingSplitter = true
                                    dragStartHeight = currentEditorHeight
                                    NSCursor.resizeUpDown.push()
                                }
                                let base = dragStartHeight ?? currentEditorHeight
                                editorHeight = max(80, min(base + value.translation.height, geo.size.height - 100))
                            }
                            .onEnded { _ in
                                isDraggingSplitter = false
                                dragStartHeight = nil
                                NSCursor.pop()
                            }
                    )
                    .onHover { hovering in
                        if hovering && !isDraggingSplitter {
                            NSCursor.resizeUpDown.push()
                        } else if !hovering && !isDraggingSplitter {
                            NSCursor.pop()
                        }
                    }
                    
                    outputTabs

                    ZStack {
                        ForEach(workspaceTab.retainedResults) { result in
                            ResultsPanelView(
                                result: result,
                                isLoading: false,
                                isEditable: false,
                                onRowSelect: { rowIndex in
                                    if tabState.activeTabId == tab.id, selectedPinnedResultId == result.id {
                                        tabState.selectedRowIndex = rowIndex
                                    }
                                },
                                tableName: workspaceTab.resultTitles[result.id] ?? workspaceTab.tableName
                            )
                            .zIndex(selectedPinnedResultId == result.id ? 1 : 0)
                            .opacity(selectedPinnedResultId == result.id ? 1 : 0)
                            .allowsHitTesting(selectedPinnedResultId == result.id)
                            .accessibilityHidden(selectedPinnedResultId != result.id)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }

                        ResultsPanelView(
                            result: workspaceTab.result,
                            isLoading: workspaceTab.isLoading && !workspaceTab.isFetchingAll,
                            isEditable: true,
                            stagedChanges: workspaceTab.stagedChanges.changes,
                            insertedRowIndices: insertedRowIndices,
                            onCellEdit: { row, col, newVal in
                                if let res = workspaceTab.result {
                                    handleCellEdit(row: row, col: col, newValue: newVal, res: res)
                                }
                            },
                            onRowSelect: { rowIndex in
                                if tabState.activeTabId == tab.id, selectedPinnedResultId == nil {
                                    tabState.selectedRowIndex = rowIndex
                                }
                            },
                            tableName: workspaceTab.tableName
                        )
                        .zIndex(selectedPinnedResultId == nil ? 1 : 0)
                        .opacity(selectedPinnedResultId == nil ? 1 : 0)
                        .allowsHitTesting(selectedPinnedResultId == nil)
                        .accessibilityHidden(selectedPinnedResultId != nil)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
        .alert("Fetch All Failed", isPresented: Binding(
            get: { fetchAllError != nil },
            set: { if !$0 { fetchAllError = nil } }
        )) {
            Button("OK", role: .cancel) { fetchAllError = nil }
        } message: {
            Text(fetchAllError ?? "")
        }
        .onAppear {
            queryText = workspaceTab.queryText
            if tabState.activeTabId == tab.id {
                tabState.selectedOutputResultId = selectedPinnedResultId
            }
            restoreSchemaIfNeeded()
        }
        .onChange(of: tabState.activeTabId) { _, newId in
            if newId == tab.id {
                tabState.selectedOutputResultId = selectedPinnedResultId
            }
        }
        .onChange(of: selectedPinnedResultId) { _, resultId in
            rememberSelectedOutput(resultId)
        }
        .onReceive(NotificationCenter.default.publisher(for: .fetchAllResult)) { notification in
            guard tabState.activeTab?.id == tab.id,
                  let resultId = notification.object as? UUID,
                  let result = visibleResult, result.id == resultId else { return }
            fetchAll(result)
        }
        .onReceive(NotificationCenter.default.publisher(for: .runQuery)) { notif in
            guard tabState.activeTab?.id == tab.id else { return }
            if let customSQL = notif.object as? String, !customSQL.isEmpty {
                runQuerySQL(customSQL)
            } else {
                runCurrentQuery()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .runCurrentQuery)) { notif in
            guard tabState.activeTab?.id == tab.id else { return }
            if let customSQL = notif.object as? String, !customSQL.isEmpty {
                runQuerySQL(customSQL)
            } else {
                runCurrentQuery()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .runAllQueries)) { _ in
            guard tabState.activeTab?.id == tab.id else { return }
            runAllQueriesInActiveTab()
        }
        .onReceive(NotificationCenter.default.publisher(for: .stopQuery)) { _ in
            guard tabState.activeTab?.id == tab.id else { return }
            stopCurrentQuery()
        }
        .onReceive(NotificationCenter.default.publisher(for: .explainQuery)) { _ in
            guard tabState.activeTab?.id == tab.id else { return }
            explainActiveQuery()
        }
        .onReceive(NotificationCenter.default.publisher(for: .addNewRow)) { _ in
            guard tabState.activeTab?.id == tab.id else { return }
            addNewRow()
        }
        .onReceive(NotificationCenter.default.publisher(for: .commitChanges)) { _ in
            guard tabState.activeTab?.id == tab.id else { return }
            commitStagedChanges()
        }
        .onReceive(NotificationCenter.default.publisher(for: .rollbackChanges)) { _ in
            guard tabState.activeTab?.id == tab.id else { return }
            rollbackStagedChanges()
        }
        .alert(
            "⚠️ Destructive Query on Production",
            isPresented: $showDestructiveConfirmation
        ) {
            Button("Cancel", role: .cancel) {
                pendingDestructiveSQL = ""
            }
            Button("Execute Anyway", role: .destructive) {
                let sql = pendingDestructiveSQL
                pendingDestructiveSQL = ""
                forceRunQuerySQL(sql)
            }
        } message: {
            Text("This query contains a potentially destructive statement (DROP, TRUNCATE, DELETE or UPDATE without WHERE). You are connected to a PRODUCTION database.\n\nAre you sure you want to execute this?")
        }
        .focusedSceneValue(\.exportQueryResults, canExportResult ? openResultExport : nil)
        .sheet(item: $exportResult) { result in
            ResultExportView(result: result, tableName: exportTableName)
        }
        .sheet(isPresented: $isShowingCommitReviewSheet) {
            let activeChanges = tabState.activeTab?.stagedChanges
            CommitReviewSheetView(
                initialSQL: pendingCommitSQL.isEmpty ? (activeChanges?.toSQL().joined(separator: "\n\n") ?? "") : pendingCommitSQL,
                database: currentDB,
                tableName: tabState.activeTab?.tableName,
                changeCount: activeChanges?.count ?? 0,
                onApply: { finalSQL in
                    try await applyFinalCommitSQL(finalSQL)
                },
                onCancel: {
                    isShowingCommitReviewSheet = false
                    pendingCommitSQL = ""
                }
            )
            .id(pendingCommitSQL + "_\(activeChanges?.count ?? 0)")
        }
    }

    private var visibleResult: QueryResult? {
        if let selectedPinnedResultId {
            return workspaceTab.retainedResults.first { $0.id == selectedPinnedResultId }
        }
        return workspaceTab.result
    }

    private var canExportResult: Bool {
        !workspaceTab.isLoading && visibleResult?.hasRows == true
    }

    private func openResultExport() {
        guard canExportResult, let result = visibleResult else { return }
        exportTableName = selectedPinnedResultId == nil ? workspaceTab.tableName : nil
        exportResult = result
    }

    private var outputTabs: some View {
        let currentTab = workspaceTab
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(Array(currentTab.retainedResults.enumerated()), id: \.element.id) { index, result in
                    OutputResultTab(
                        title: currentTab.resultTitles[result.id] ?? "Output \(index + 1)",
                        isSelected: selectedPinnedResultId == result.id,
                        isPinned: currentTab.pinnedResultIds.contains(result.id),
                        onSelect: { selectOutput(result.id) },
                        onClose: {
                            guard !currentTab.pinnedResultIds.contains(result.id) else { return }
                            if let tabIndex = tabState.tabs.firstIndex(where: { $0.id == currentTab.id }) {
                                tabState.tabs[tabIndex].retainedResults.removeAll { $0.id == result.id }
                                tabState.tabs[tabIndex].resultTitles.removeValue(forKey: result.id)
                                tabState.tabs[tabIndex].pinnedResultIds.remove(result.id)
                            }
                            if selectedPinnedResultId == result.id {
                                selectOutput(currentTab.result == nil ? currentTab.retainedResults.last(where: { $0.id != result.id })?.id : nil)
                            }
                        },
                        onPin: {
                            guard let tabIndex = tabState.tabs.firstIndex(where: { $0.id == currentTab.id }) else { return }
                            if tabState.tabs[tabIndex].pinnedResultIds.contains(result.id) {
                                tabState.tabs[tabIndex].pinnedResultIds.remove(result.id)
                            } else {
                                tabState.tabs[tabIndex].pinnedResultIds.insert(result.id)
                            }
                        },
                        onCloseOthers: { closeOtherOutputs(keeping: result.id) },
                        canCloseOthers: currentTab.retainedResults.contains { $0.id != result.id && !currentTab.pinnedResultIds.contains($0.id) } || (currentTab.result != nil && !currentTab.isLoading)

                    )
                }
                if let result = currentTab.result {
                    OutputResultTab(
                        title: currentTab.resultTitles[result.id] ?? currentTab.tableName ?? "Output",
                        isSelected: selectedPinnedResultId == nil,
                        isPinned: false,
                        onSelect: { selectOutput(nil) },
                        onClose: {
                            guard !currentTab.isLoading,
                                  let tabIndex = tabState.tabs.firstIndex(where: { $0.id == currentTab.id }) else { return }
                            tabState.tabs[tabIndex].result = nil
                            selectOutput(currentTab.retainedResults.last?.id)
                        },
                        onPin: {
                            guard !currentTab.isLoading,
                                  let tabIndex = tabState.tabs.firstIndex(where: { $0.id == currentTab.id }) else { return }
                            tabState.tabs[tabIndex].retainedResults.append(result)
                            tabState.tabs[tabIndex].pinnedResultIds.insert(result.id)
                            tabState.tabs[tabIndex].resultTitles[result.id] = currentTab.resultTitles[result.id] ?? currentTab.tableName ?? "Output"
                            tabState.tabs[tabIndex].result = nil
                            selectOutput(result.id)
                        },
                        canPin: !currentTab.isLoading,
                        onCloseOthers: { closeOtherOutputs(keeping: nil) },
                        canClose: !currentTab.isLoading,
                        canCloseOthers: currentTab.retainedResults.contains { !currentTab.pinnedResultIds.contains($0.id) }

                    )
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
        }
        .frame(height: 32, alignment: .top)
        .background(AppTheme.backgroundPrimary)
        .overlay(alignment: .bottom) {
            Rectangle().fill(AppTheme.border.opacity(0.45)).frame(height: 1)
        }
    }

    private func closeOtherOutputs(keeping resultId: UUID?) {
        guard let tabIndex = tabState.tabs.firstIndex(where: { $0.id == tab.id }) else { return }
        let pinnedIds = tabState.tabs[tabIndex].pinnedResultIds
        tabState.tabs[tabIndex].retainedResults.removeAll {
            $0.id != resultId && !pinnedIds.contains($0.id)
        }
        let retainedIds = Set(tabState.tabs[tabIndex].retainedResults.map(\.id))
        tabState.tabs[tabIndex].resultTitles = tabState.tabs[tabIndex].resultTitles.filter { retainedIds.contains($0.key) }
        if resultId != nil && !tabState.tabs[tabIndex].isLoading {
            tabState.tabs[tabIndex].result = nil
        }
        selectOutput(resultId)
    }

    private func selectOutput(_ id: UUID?) {
        selectedPinnedResultId = id
        tabState.selectedRowIndex = nil
        rememberSelectedOutput(id)
    }

    private func rememberSelectedOutput(_ id: UUID?) {
        if let idx = tabState.tabs.firstIndex(where: { $0.id == tab.id }) {
            tabState.tabs[idx].selectedOutputResultId = id
        }
        if tabState.activeTabId == tab.id {
            tabState.selectedOutputResultId = id
        }
    }

    private func restoreSchemaIfNeeded() {
        let initDB = currentDB
        guard !initDB.isEmpty else { return }
        Task {
            await schemaState.loadTables(for: initDB)
        }
    }
    
    private func findEditorTextView() -> NSTextView? {
        if let focused = NSApp.keyWindow?.firstResponder as? NSTextView {
            return focused
        }
        guard let window = NSApp.keyWindow else { return nil }
        return findTextView(in: window.contentView)
    }
    
    private func findTextView(in view: NSView?) -> NSTextView? {
        guard let view = view else { return nil }
        if let tv = view as? EditorNSTextView { return tv }
        if let tv = view as? NSTextView { return tv }
        for sub in view.subviews {
            if let found = findTextView(in: sub) {
                return found
            }
        }
        return nil
    }
    
    private func getCurrentStatementOrSelection() -> String {
        guard let activeTab = tabState.activeTab, activeTab.type == .query else { return "" }
        let currentText = activeTab.queryText
        
        var queryToRun = ""
        if let textView = findEditorTextView() {
            let range = textView.selectedRange()
            if range.length > 0 {
                let full = textView.string as NSString
                if range.location + range.length <= full.length {
                    queryToRun = full.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
                }
            } else {
                queryToRun = SQLStatementExtractor.extractCurrentStatement(from: textView.string, cursorPosition: range.location)
            }
        }
        
        if queryToRun.isEmpty {
            queryToRun = SQLStatementExtractor.extractCurrentStatement(from: currentText, cursorPosition: 0)
        }
        
        if queryToRun.isEmpty {
            queryToRun = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        
        return queryToRun
    }
    
    private func runCurrentQuery() {
        let queryToRun = getCurrentStatementOrSelection()
        guard !queryToRun.isEmpty else { return }
        runQuerySQL(queryToRun)
    }
    
    private func runAllQueriesInActiveTab() {
        guard let activeTab = tabState.activeTab, activeTab.type == .query else { return }
        let fullText = activeTab.queryText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !fullText.isEmpty else { return }
        runQuerySQL(fullText)
    }
    
    private func stopCurrentQuery() {
        guard let activeTab = tabState.activeTab else { return }
        // Cancel the Swift Task (cooperative cancellation)
        tabState.cancelRunningTask(for: activeTab.id)
        // Send KILL QUERY to MySQL server to abort the running SQL
        Task {
            await appState.dbManager.cancelRunningQuery()
        }
    }
    
    private func runQuerySQL(_ sql: String) {
        // Check for destructive statements on production connections
        if appState.activeConnection?.isProduction == true {
            let statements = SQLStatementExtractor.splitStatements(from: sql)
            let hasDestructive = statements.contains { stmt in
                isDestructiveStatement(SQLStatementExtractor.cleanSQLStatement(stmt))
            }
            if hasDestructive {
                pendingDestructiveSQL = sql
                showDestructiveConfirmation = true
                return
            }
        }
        forceRunQuerySQL(sql)
    }
    
    /// Bypasses the destructive query check — called after user confirms the alert.
    private func forceRunQuerySQL(_ sql: String) {
        let statements = SQLStatementExtractor.splitStatements(from: sql)
            .map { SQLStatementExtractor.cleanSQLStatement($0) }
            .filter { !$0.isEmpty }
        guard !statements.isEmpty,
              let activeTab = tabState.activeTab, activeTab.type == .query else { return }

        selectedPinnedResultId = nil
        tabState.selectedRowIndex = nil
        let targetDB = currentDB
        tabState.beginQueryOutputs(for: activeTab.id)

        let task = Task { @MainActor in
            let startTime = Date()
            var outputTitle = "Result 1"
            var outputTable: String? = nil
            defer {
                tabState.setLoading(for: activeTab.id, loading: false)
                tabState.clearRunningTask(for: activeTab.id)
            }
            do {
                for (index, statement) in statements.enumerated() {
                    outputTable = SQLStatementExtractor.extractTableName(from: statement)
                    outputTitle = outputTable ?? "Result \(index + 1)"
                    try Task.checkCancellation()
                    let result = try await appState.dbManager.executeQuery(statement, database: targetDB, rowLimit: QueryFetchLimit.configuredLimit)
                    tabState.appendQueryOutput(for: activeTab.id, result: result, title: outputTitle, tableName: outputTable)
                    self.insertedRowIndices.removeAll()
                    try Task.checkCancellation()
                    if result.isError { break }
                }
                if let table = outputTable,
                   let columns = try? await appState.dbManager.getColumns(database: targetDB, table: table) {
                    self.primaryKeyColumns = columns.filter { $0.isPrimaryKey }.map { $0.name }
                } else {
                    self.primaryKeyColumns = []
                }
            } catch {
                let errorResult = QueryResult(
                    columns: [],
                    rows: [],
                    affectedRows: 0,
                    executionTime: Date().timeIntervalSince(startTime),
                    error: Task.isCancelled ? "Query cancelled by user." : ErrorFormatter.format(error),
                    queryType: .other
                )
                tabState.appendQueryOutput(for: activeTab.id, result: errorResult, title: outputTitle, tableName: outputTable)
            }
        }
        tabState.setRunningTask(for: activeTab.id, task: task)
    }
    
    private func fetchAll(_ result: QueryResult) {
        guard let sql = result.sourceSQL, let activeTab = tabState.activeTab,
              !activeTab.isLoading else { return }
        guard activeTab.stagedChanges.count == 0 else {
            fetchAllError = "Commit or discard pending edits before fetching all rows."
            return
        }
        // Keep all outputs and pins intact while replacing just the selected result.
        if let index = tabState.tabs.firstIndex(where: { $0.id == activeTab.id }) {
            var updated = tabState.tabs[index]
            updated.isFetchingAll = true
            updated.isLoading = true
            tabState.tabs[index] = updated
        }
        let task = Task { @MainActor in
            defer {
                if let index = tabState.tabs.firstIndex(where: { $0.id == activeTab.id }) {
                    var updated = tabState.tabs[index]
                    updated.isFetchingAll = false
                    updated.isLoading = false
                    tabState.tabs[index] = updated
                }
                tabState.clearRunningTask(for: activeTab.id)
            }
            do {
                let full = try await appState.dbManager.executeQuery(sql, database: result.sourceDatabase)
                try Task.checkCancellation()
                if let error = full.error {
                    fetchAllError = error
                    return
                }
                tabState.replaceQueryOutput(for: activeTab.id, resultId: result.id, with: full)
                if selectedPinnedResultId == result.id { selectedPinnedResultId = full.id }
            } catch {
                if !Task.isCancelled { fetchAllError = ErrorFormatter.format(error) }
            }
        }
        tabState.setRunningTask(for: activeTab.id, task: task)
    }

    // MARK: - Grid Editing and Staging
    
    private func addNewRow() {
        guard selectedPinnedResultId == nil else { return }
        guard let res = tabState.activeTab?.result ?? tab.result, res.hasRows || !res.columns.isEmpty else { return }
        
        let targetTable = tabState.activeTab?.tableName ?? SQLStatementExtractor.extractTableName(from: tabState.activeTab?.queryText ?? queryText) ?? "result_table"
        
        var newRowValues: [QueryResult.CellValue] = []
        for col in res.columns {
            let colName = col.name.lowercased()
            let isPK = primaryKeyColumns.contains(where: { $0.lowercased() == colName })
            if colName == "id" || (isPK && (colName.hasSuffix("_id") || primaryKeyColumns.count == 1)) {
                newRowValues.append(.string("DEFAULT"))
            } else if colName.hasSuffix("_at") || colName.hasSuffix("_on") || colName.contains("time") {
                newRowValues.append(.string("DEFAULT"))
            } else {
                newRowValues.append(.null)
            }
        }
        
        let newRowIndex = res.rows.count
        var updatedRows = res.rows
        updatedRows.append(newRowValues)
        
        let updatedRes = QueryResult(
            columns: res.columns,
            rows: updatedRows,
            affectedRows: res.affectedRows,
            executionTime: res.executionTime,
            error: res.error,
            queryType: res.queryType,
            isTruncated: res.isTruncated,
            sourceSQL: res.sourceSQL,
            sourceDatabase: res.sourceDatabase
        )
        
        insertedRowIndices.insert(newRowIndex)
        
        var rowValuesDict: [String: QueryResult.CellValue] = [:]
        for (i, c) in res.columns.enumerated() {
            rowValuesDict[c.name] = newRowValues[i]
        }
        
        let change = CellChange(
            table: targetTable,
            database: currentDB,
            rowIndex: newRowIndex,
            column: "*",
            oldValue: .null,
            newValue: .null,
            changeType: .insert,
            primaryKeyValues: rowValuesDict,
            columnOrder: res.columns.map(\.name)
        )
        
        if let activeId = tabState.activeTabId,
           let idx = tabState.tabs.firstIndex(where: { $0.id == activeId }) {
            tabState.tabs[idx].stagedChanges.add(change)
            tabState.setResult(for: activeId, result: updatedRes)
        }
        
        tabState.selectedRowIndex = newRowIndex
    }
    
    private func handleCellEdit(row: Int, col: Int, newValue: QueryResult.CellValue, res: QueryResult) {
        guard row < res.rows.count && col < res.columns.count else { return }
        guard let activeId = tabState.activeTabId,
              let tabIdx = tabState.tabs.firstIndex(where: { $0.id == activeId }) else { return }
        
        let oldValue = res.rows[row][col]
        let colName = res.columns[col].name
        let targetTable = tabState.tabs[tabIdx].tableName ?? SQLStatementExtractor.extractTableName(from: tabState.activeTab?.queryText ?? queryText) ?? "result_table"
        
        var newRows = res.rows
        newRows[row][col] = newValue
        let updatedRes = QueryResult(
            columns: res.columns,
            rows: newRows,
            affectedRows: res.affectedRows,
            executionTime: res.executionTime,
            error: res.error,
            queryType: res.queryType,
            isTruncated: res.isTruncated,
            sourceSQL: res.sourceSQL,
            sourceDatabase: res.sourceDatabase
        )
        tabState.setResult(for: activeId, result: updatedRes)
        
        var currentStaged = tabState.tabs[tabIdx].stagedChanges
        
        if insertedRowIndices.contains(row) {
            if let existingIdx = currentStaged.changes.firstIndex(where: { $0.rowIndex == row && $0.changeType == .insert }) {
                var updatedPKs = currentStaged.changes[existingIdx].primaryKeyValues
                updatedPKs[colName] = newValue
                let updatedChange = CellChange(
                    table: targetTable,
                    database: currentDB,
                    rowIndex: row,
                    column: "*",
                    oldValue: .null,
                    newValue: .null,
                    changeType: .insert,
                    primaryKeyValues: updatedPKs,
                    columnOrder: res.columns.map(\.name)
                )
                currentStaged.changes[existingIdx] = updatedChange
            }
        } else {
            // Check if there is already an existing staged update for this cell
            if let existingIdx = currentStaged.changes.firstIndex(where: { $0.rowIndex == row && $0.column == colName && $0.changeType == .update }) {
                let existing = currentStaged.changes[existingIdx]
                if newValue == existing.newValue {
                    // Staged value is unchanged; preserve staged change!
                    return
                }
                if newValue == existing.oldValue || newValue.description == existing.oldValue.description {
                    // Reverted back to original database value: remove staged change
                    currentStaged.changes.remove(at: existingIdx)
                    tabState.tabs[tabIdx].stagedChanges = currentStaged
                    return
                }
                // Value changed to a different new value: preserve original oldValue!
                var updatedChange = existing
                updatedChange.newValue = newValue
                currentStaged.changes[existingIdx] = updatedChange
            } else {
                if oldValue == newValue || oldValue.description == newValue.description { return }
                
                var pkValues: [String: QueryResult.CellValue] = [:]
                for pk in primaryKeyColumns {
                    if let colIndex = res.columns.firstIndex(where: { $0.name == pk }), colIndex < res.rows[row].count {
                        pkValues[pk] = res.rows[row][colIndex]
                    }
                }
                if pkValues.isEmpty {
                    for (index, c) in res.columns.enumerated() {
                        if index < res.rows[row].count {
                            pkValues[c.name] = res.rows[row][index]
                        }
                    }
                }
                
                let change = CellChange(
                    table: targetTable,
                    database: currentDB,
                    rowIndex: row,
                    column: colName,
                    oldValue: oldValue,
                    newValue: newValue,
                    changeType: .update,
                    primaryKeyValues: pkValues,
                    columnOrder: res.columns.map(\.name)
                )
                currentStaged.add(change)
            }
        }
        
        tabState.tabs[tabIdx].stagedChanges = currentStaged
    }
    
    private func commitStagedChanges() {
        // End any active editing in NSTableView so the latest text is committed to stagedChanges
        (NSApp.keyWindow ?? NSApp.mainWindow)?.endEditing(for: nil)
        (NSApp.keyWindow ?? NSApp.mainWindow)?.makeFirstResponder(nil)
        
        DispatchQueue.main.async {
            guard let activeTab = self.tabState.activeTab, activeTab.stagedChanges.count > 0 else { return }
            let statements = activeTab.stagedChanges.toSQL()
            self.pendingCommitSQL = statements.joined(separator: "\n\n")
            self.isShowingCommitReviewSheet = true
        }
    }
    
    private func applyFinalCommitSQL(_ finalSQL: String) async throws {
        let statements = SQLStatementExtractor.splitStatements(from: finalSQL)
        let targetDB = currentDB.trimmingCharacters(in: .whitespacesAndNewlines)
        for stmt in statements {
            let clean = SQLStatementExtractor.cleanSQLStatement(stmt)
            if clean.isEmpty { continue }
            _ = try await appState.dbManager.executeQuery(clean, database: targetDB.isEmpty ? nil : targetDB)
        }
        
        await MainActor.run {
            if let activeId = tabState.activeTabId,
               let idx = tabState.tabs.firstIndex(where: { $0.id == activeId }) {
                tabState.tabs[idx].stagedChanges.clear()
            }
            self.insertedRowIndices.removeAll()
            self.isShowingCommitReviewSheet = false
            self.runCurrentQuery()
        }
    }
    
    private func rollbackStagedChanges() {
        guard tabState.activeTab != nil else { return }
        if let activeId = tabState.activeTabId,
           let idx = tabState.tabs.firstIndex(where: { $0.id == activeId }) {
            tabState.tabs[idx].stagedChanges.clear()
        }
        self.insertedRowIndices.removeAll()
        self.runCurrentQuery()
    }
    
    /// Detects SQL statements that could cause irreversible data loss.
    private func isDestructiveStatement(_ sql: String) -> Bool {
        let trimmed = sql.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        // DROP anything (DATABASE, TABLE, INDEX, etc.)
        if trimmed.hasPrefix("DROP ") { return true }
        // TRUNCATE TABLE
        if trimmed.hasPrefix("TRUNCATE ") { return true }
        // DELETE without WHERE
        if trimmed.hasPrefix("DELETE ") && !trimmed.contains("WHERE") { return true }
        // UPDATE without WHERE
        if trimmed.hasPrefix("UPDATE ") && !trimmed.contains("WHERE") { return true }
        return false
    }
    
    private func explainActiveQuery(format: String = "") {
        guard let activeTab = tabState.activeTab, activeTab.type == .query else { return }
        let targetSQL = getCurrentStatementOrSelection()
        let statements = SQLStatementExtractor.splitStatements(from: targetSQL)
        let rawStmt = statements.first ?? targetSQL
        let cleanStmt = SQLStatementExtractor.cleanSQLStatement(rawStmt)
        guard !cleanStmt.isEmpty else { return }
        
        let prefix = format.isEmpty ? "EXPLAIN" : "EXPLAIN \(format)"
        let explainSQL = "\(prefix) \(cleanStmt)"
        
        let targetDB = currentDB
        tabState.setLoading(for: activeTab.id, loading: true)
        
        Task {
            let startTime = Date()
            do {
                let result = try await appState.dbManager.executeQuery(explainSQL, database: targetDB)
                await MainActor.run {
                    tabState.setResult(for: activeTab.id, result: result)
                    tabState.setLoading(for: activeTab.id, loading: false)
                }
            } catch {
                let elapsed = Date().timeIntervalSince(startTime)
                let formattedErr = ErrorFormatter.format(error)
                let errorResult = QueryResult(
                    columns: [],
                    rows: [],
                    affectedRows: 0,
                    executionTime: elapsed,
                    error: formattedErr,
                    queryType: .other
                )
                await MainActor.run {
                    tabState.setResult(for: activeTab.id, result: errorResult)
                    tabState.setLoading(for: activeTab.id, loading: false)
                }
            }
        }
    }
}


private struct OutputResultTab: View {
    let title: String
    let isSelected: Bool
    let isPinned: Bool
    let onSelect: () -> Void
    var onClose: (() -> Void)? = nil
    var onPin: (() -> Void)? = nil
    var canPin: Bool = true
    var onCloseOthers: (() -> Void)? = nil
    var canClose: Bool = true
    var canCloseOthers: Bool = false

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 4) {
            if let onClose, !isPinned {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .medium))
                        .frame(width: 20, height: 24)
                        .contentShape(Rectangle())
                }
                .disabled(!canClose)
                .help("Close output")
                .accessibilityLabel("Close \(title)")
            }

            Button(action: onSelect) {
                Text(title)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                    .foregroundColor(isSelected ? AppTheme.textPrimary : AppTheme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(minWidth: 32, alignment: .leading)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(height: 24)
                    .contentShape(Rectangle())
            }
            .help(title)
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            if let onPin {
                Button(action: onPin) {
                    Image(systemName: isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 11))
                        .foregroundColor(isPinned ? AppTheme.accentLight : AppTheme.textSecondary)
                        .frame(width: 20, height: 24)
                        .contentShape(Rectangle())
                }
                .disabled(!canPin)
                .opacity(canPin ? 1 : 0.35)
                .help(isPinned ? "Unpin output" : "Pin output")
                .accessibilityLabel(isPinned ? "Unpin output" : "Pin output")
            }
        }
        .buttonStyle(.plain)
        .foregroundColor(AppTheme.textSecondary)
        .padding(.leading, isPinned || onClose == nil ? 10 : 3)
        .padding(.trailing, 5)
        .background {
            RoundedRectangle(cornerRadius: 7)
                .fill(isSelected ? AppTheme.accent.opacity(0.2) : (isHovered ? AppTheme.backgroundHover : Color.clear))
        }
        .onHover { isHovered = $0 }
        .contextMenu {
            if let onPin {
                Button(isPinned ? "Unpin Result" : "Pin Result", action: onPin)
                    .disabled(!canPin)
            }
            Divider()
            if let onClose {
                Button("Close", action: onClose)
                    .disabled(isPinned || !canClose)
            }
            if let onCloseOthers {
                Button("Close Others", action: onCloseOthers)
                    .disabled(!canCloseOthers)
            }
        }
    }
}
