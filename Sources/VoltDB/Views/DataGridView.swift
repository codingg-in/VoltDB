import SwiftUI
import AppKit

struct DataGridView: NSViewRepresentable {
    @Environment(ThemeState.self) private var themeState
    @Environment(\.colorScheme) private var colorScheme
    @State private var preferences = WorkspacePreferences.shared
    var columns: [QueryResult.ColumnHeader]
    var rows: [[QueryResult.CellValue]]
    var isEditable: Bool = false
    var stagedChanges: [CellChange] = []
    var insertedRowIndices: Set<Int> = []
    var onCellEdit: ((Int, Int, QueryResult.CellValue) -> Void)? = nil
    var onRowSelect: ((Int?) -> Void)? = nil
    var tableName: String? = nil
    var resultId: UUID? = nil
    var onExport: (() -> Void)? = nil
    
    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> GridContainerView {
        let container = GridContainerView(frame: NSRect(x: 0, y: 0, width: 640, height: 240))
        let scrollView = container.scrollView
        let tableView = container.tableView
        let headerView = container.headerView

        tableView.delegate = context.coordinator
        tableView.dataSource = context.coordinator
        tableView.rowHeight = max(CGFloat(preferences.data.rowHeight), ceil(AppTheme.outputNSFont.ascender - AppTheme.outputNSFont.descender) + 8)
        tableView.usesAlternatingRowBackgroundColors = false
        tableView.gridStyleMask = [.solidVerticalGridLineMask, .solidHorizontalGridLineMask]
        tableView.allowsMultipleSelection = true
        tableView.allowsColumnSelection = true
        tableView.allowsColumnReordering = true
        tableView.allowsColumnResizing = true
        tableView.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        tableView.intercellSpacing = NSSize(width: 0, height: 0)
        if #available(macOS 11.0, *) {
            tableView.style = .fullWidth
        }

        // Header lives OUTSIDE the scroll view — it can never cover row 1.
        tableView.headerView = nil
        headerView.tableView = tableView

        tableView.onBlankAreaClicked = { [weak coordinator = context.coordinator] in
            guard let coord = coordinator, coord.parent.isEditable else { return }
            NotificationCenter.default.post(name: .addNewRow, object: nil)
        }

        context.coordinator.tableView = tableView
        context.coordinator.scrollView = scrollView
        context.coordinator.container = container

        tableView.doubleAction = #selector(Coordinator.doubleClickedCell)
        tableView.target = context.coordinator

        NotificationCenter.default.addObserver(
            context.coordinator,
            selector: #selector(Coordinator.scrollViewDidScroll(_:)),
            name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Copy", action: #selector(Coordinator.copySelection), keyEquivalent: "c"))
        menu.addItem(NSMenuItem(title: "Copy Cell Value", action: #selector(Coordinator.copyCell), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Copy as JSON", action: #selector(Coordinator.copyRowJSON), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Copy as TSV", action: #selector(Coordinator.copyRowTSV), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Copy as CSV", action: #selector(Coordinator.copyRowCSV), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Copy as INSERT", action: #selector(Coordinator.copyRowInsert), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Select Entire Column", action: #selector(Coordinator.selectClickedColumn), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Select Entire Row", action: #selector(Coordinator.selectClickedRow), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "View in Details Panel", action: #selector(Coordinator.openDetailsPanel), keyEquivalent: "d"))
        menu.addItem(NSMenuItem.separator())

        let copyAllCSVItem = NSMenuItem(title: "Copy All as CSV (with Headers)", action: #selector(Coordinator.copyAllCSV), keyEquivalent: "c")
        copyAllCSVItem.keyEquivalentModifierMask = [.command, .option]
        menu.addItem(copyAllCSVItem)

        let copyAllJSONItem = NSMenuItem(title: "Copy All as JSON", action: #selector(Coordinator.copyAllJSON), keyEquivalent: "j")
        copyAllJSONItem.keyEquivalentModifierMask = [.command, .option]
        menu.addItem(copyAllJSONItem)

        menu.addItem(NSMenuItem(title: "Copy All as INSERT", action: #selector(Coordinator.copyAllInsert), keyEquivalent: ""))

        if onExport != nil {
            menu.addItem(.separator())
            menu.addItem(NSMenuItem(title: "Export Results…", action: #selector(Coordinator.exportResults), keyEquivalent: ""))
        }

        for item in menu.items {
            item.target = context.coordinator
        }
        tableView.menu = menu

        context.coordinator.lastResultId = resultId
        context.coordinator.lastColumns = columns
        context.coordinator.lastRowCount = rows.count
        context.coordinator.lastStagedCount = stagedChanges.count
        context.coordinator.lastInsertedCount = insertedRowIndices.count

        updateColumns(tableView, coordinator: context.coordinator)
        applyTheme(to: container)
        tableView.reloadData()
        tableView.deselectAll(nil)
        container.restoreScrollAnchor(for: resultId)
        context.coordinator.restoreSelection(for: resultId, in: tableView)
        return container
    }

    private func applyTheme(to container: GridContainerView) {
        let tableView = container.tableView
        let scrollView = container.scrollView
        let settings = preferences.data
        tableView.rowHeight = max(CGFloat(settings.rowHeight), ceil(AppTheme.outputNSFont.ascender - AppTheme.outputNSFont.descender) + 8)
        tableView.gridStyleMask = settings.showGridLines ? [.solidVerticalGridLineMask, .solidHorizontalGridLineMask] : []
        tableView.tableColumns.first?.isHidden = !settings.showRowNumbers
        let background = NSColor(AppTheme.backgroundPrimary)
        tableView.backgroundColor = background
        tableView.gridColor = NSColor(AppTheme.border).withAlphaComponent(0.45)
        scrollView.backgroundColor = background
        scrollView.contentView.backgroundColor = background
        scrollView.drawsBackground = true
        container.headerView.needsDisplay = true
        tableView.needsDisplay = true
        tableView.enumerateAvailableRowViews { rowView, _ in
            rowView.needsDisplay = true
        }
    }

    func updateNSView(_ container: GridContainerView, context: Context) {
        let scrollView = container.scrollView
        let tableView = container.tableView

        _ = themeState.themeMode
        _ = colorScheme
        let coordinator = context.coordinator
        let displayChanged = coordinator.lastDataPreferences != preferences.data
        coordinator.lastDataPreferences = preferences.data
        let font = ThemeState.font(family: themeState.outputFontFamily, size: themeState.outputFontSize)
        let fontChanged = coordinator.lastOutputFont != font
        coordinator.lastOutputFont = font
        coordinator.parent = self
        coordinator.tableView = tableView
        coordinator.scrollView = scrollView
        coordinator.container = container
        if tableView.delegate !== coordinator { tableView.delegate = coordinator }
        if tableView.dataSource !== coordinator { tableView.dataSource = coordinator }
        if tableView.target !== coordinator { tableView.target = coordinator }

        let isNewResult = resultId != nil && coordinator.lastResultId != resultId
        let columnsChanged = coordinator.lastColumns != columns
        let rowsCountChanged = coordinator.lastRowCount != rows.count
        let stagedChanged = coordinator.lastStagedCount != stagedChanges.count
        let insertedChanged = coordinator.lastInsertedCount != insertedRowIndices.count

        if isNewResult, let oldId = coordinator.lastResultId {
            coordinator.saveScrollPosition(forResultId: oldId, from: scrollView)
            coordinator.saveSelection(forResultId: oldId)
        }

        let shouldResetSelection = isNewResult || columnsChanged || rowsCountChanged

        if isNewResult || columnsChanged || rowsCountChanged || stagedChanged || insertedChanged {
            coordinator.lastResultId = resultId
            coordinator.lastColumns = columns
            coordinator.lastRowCount = rows.count
            coordinator.lastStagedCount = stagedChanges.count
            coordinator.lastInsertedCount = insertedRowIndices.count
            coordinator.sortedRows = rows
            if shouldResetSelection {
                coordinator.selectedCellRange = nil
                coordinator.dragAnchorCell = nil
                coordinator.selectionMode = .cell
            }

            updateColumns(tableView, coordinator: coordinator)
            tableView.reloadData()
            if shouldResetSelection {
                tableView.deselectAll(nil)
                tableView.selectColumnIndexes(IndexSet(), byExtendingSelection: false)
            }
            if isNewResult {
                container.restoreScrollAnchor(for: resultId)
            }
            if shouldResetSelection {
                coordinator.restoreSelection(for: resultId, in: tableView)
            } else {
                coordinator.updateVisibleCellSelections()
            }
        } else if displayChanged {
            tableView.reloadData()
            coordinator.updateVisibleCellSelections()
        }
        if fontChanged {
            tableView.rowHeight = max(24, ceil(font.ascender - font.descender) + 8)
            container.headerHeight = max(28, ceil(font.ascender - font.descender) + 10)
            container.headerView.needsDisplay = true
            if let numberColumn = tableView.tableColumns.first {
                let digits = String(max(99, rows.count)) as NSString
                let width = max(28, ceil(digits.size(withAttributes: [.font: font]).width) + 14)
                numberColumn.maxWidth = max(numberColumn.maxWidth, width)
                numberColumn.minWidth = width
                numberColumn.width = width
                numberColumn.maxWidth = width
            }
            tableView.enumerateAvailableRowViews { _, row in
                for column in 0..<tableView.numberOfColumns {
                    guard let cell = tableView.view(atColumn: column, row: row, makeIfNecessary: false) as? NSTableCellView,
                          let textField = cell.textField else { continue }
                    if column == 0 {
                        textField.font = font
                    } else if row < coordinator.sortedRows.count, column - 1 < coordinator.sortedRows[row].count {
                        let value = coordinator.sortedRows[row][column - 1]
                        textField.font = value.isNull ? AppTheme.outputItalicNSFont : (value.description.uppercased() == "DEFAULT" ? AppTheme.outputBoldNSFont : font)
                    }
                    textField.currentEditor()?.font = textField.font
                }
            }
        }
        applyTheme(to: container)
        container.needsLayout = true
    }

    static func dismantleNSView(_ container: GridContainerView, coordinator: Coordinator) {
        coordinator.saveScrollPosition(from: container.scrollView)
        coordinator.saveSelection()
        NotificationCenter.default.removeObserver(coordinator)
        container.tableView.window?.undoManager?.removeAllActions()
    }
    
    private func updateColumns(_ tableView: NSTableView, coordinator: Coordinator) {
        let existingCols = tableView.tableColumns
        let expectedCount = columns.count + 1
        let needsRebuild = existingCols.count != expectedCount || (existingCols.first?.identifier.rawValue != "_row_num_")
        
        guard needsRebuild else { return }
        
        for col in existingCols {
            tableView.removeTableColumn(col)
        }
        
        // 1. Row number column (#)
        let rowNumCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("_row_num_"))
        rowNumCol.title = "#"
        rowNumCol.isEditable = false
        let digits = max(String(rows.count).count, 2)
        let numWidth = CGFloat(max(digits * 7 + 14, 28))
        rowNumCol.width = numWidth
        rowNumCol.minWidth = numWidth
        rowNumCol.maxWidth = numWidth
        rowNumCol.resizingMask = []
        rowNumCol.headerCell.alignment = .center
        tableView.addTableColumn(rowNumCol)
        
        // 2. Data columns
        for (index, col) in columns.enumerated() {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(String(index)))
            column.title = col.name
            column.isEditable = isEditable
            
            let titleWidth = CGFloat(max(col.name.count * 9 + 28, 65))
            var maxContentLength = 0
            for row in rows.prefix(50) {
                if index < row.count {
                    let str = row[index].description
                    if str.count > maxContentLength { maxContentLength = str.count }
                }
            }
            let contentWidth = CGFloat(maxContentLength * 8 + 24)
            let idealWidth = min(max(titleWidth, contentWidth), 350)
            
            column.width = idealWidth
            column.minWidth = 45
            column.maxWidth = 600
            
            let sortDescriptor = NSSortDescriptor(key: String(index), ascending: true)
            column.sortDescriptorPrototype = sortDescriptor
            
            tableView.addTableColumn(column)
        }

        tableView.enclosingScrollView?.needsLayout = true
        if let container = tableView.enclosingScrollView?.superview as? GridContainerView {
            container.headerView.needsDisplay = true
            container.needsLayout = true
        }
    }
    
    enum SelectionMode {
        case cell
        case row
        case column
    }
    
    struct CellRange: Equatable {
        var minRow: Int
        var maxRow: Int
        var minCol: Int
        var maxCol: Int
        
        init(row1: Int, col1: Int, row2: Int, col2: Int) {
            self.minRow = min(row1, row2)
            self.maxRow = max(row1, row2)
            self.minCol = min(col1, col2)
            self.maxCol = max(col1, col2)
        }
        
        var isSingleCell: Bool {
            return minRow == maxRow && minCol == maxCol
        }
        
        var count: Int {
            return (maxRow - minRow + 1) * (maxCol - minCol + 1)
        }
        
        func contains(row: Int, col: Int) -> Bool {
            return row >= minRow && row <= maxRow && col >= minCol && col <= maxCol
        }
    }
    
    class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
        var parent: DataGridView
        var lastOutputFont: NSFont?
        var lastDataPreferences: DataPreferences?
        var sortedRows: [[QueryResult.CellValue]] = []
        weak var tableView: NSTableView?
        weak var scrollView: NSScrollView?
        weak var container: GridContainerView?
        var lastResultId: UUID? = nil
        var lastColumns: [QueryResult.ColumnHeader] = []
        var lastRowCount: Int = -1
        var lastStagedCount: Int = -1
        var lastInsertedCount: Int = -1
        private var isRestoringScroll = false
        
        // Selection tracking: supports 2D cell blocks across rows and columns
        var selectionMode: SelectionMode = .cell
        var selectedCellRange: CellRange? = nil
        var dragAnchorCell: (row: Int, column: Int)? = nil
        
        init(_ parent: DataGridView) {
            self.parent = parent
            self.sortedRows = parent.rows
        }

        func saveScrollPosition(from scrollView: NSScrollView? = nil) {
            saveScrollPosition(forResultId: parent.resultId ?? lastResultId, from: scrollView)
        }

        func saveScrollPosition(forResultId resultId: UUID?, from scrollView: NSScrollView? = nil) {
            guard let resultId, !isRestoringScroll else { return }
            let sv = scrollView ?? self.scrollView
            guard let sv, let tableView else { return }
            guard sv.bounds.width > 1, sv.bounds.height > 1, sv.contentSize.height > 1 else { return }

            let rowCount = tableView.numberOfRows
            let xOffset = max(0, sv.contentView.bounds.origin.x)
            let maxX = max(0, (sv.documentView?.frame.width ?? 0) - sv.contentSize.width)
            let pinnedToTrailing = maxX > 0 && xOffset >= maxX - 1.5

            guard rowCount > 0 else {
                WorkspaceScrollStore.shared.saveGrid(
                    WorkspaceScrollStore.GridAnchor(
                        firstVisibleRow: 0,
                        xOffset: pinnedToTrailing ? maxX : xOffset,
                        pinnedToBottom: false,
                        pinnedToTrailing: pinnedToTrailing
                    ),
                    for: WorkspaceScrollStore.gridKey(resultId)
                )
                return
            }

            let visible = tableView.rows(in: tableView.visibleRect)
            guard visible.location != NSNotFound, visible.length > 0 else { return }

            let firstRow = max(0, min(visible.location, rowCount - 1))
            let visibleEnd = visible.location + visible.length
            let originY = sv.contentView.bounds.origin.y
            let atTop = originY < max(1, tableView.rowHeight * 0.5)
            let pinnedToBottom = !atTop && visibleEnd >= rowCount

            WorkspaceScrollStore.shared.saveGrid(
                WorkspaceScrollStore.GridAnchor(
                    firstVisibleRow: atTop ? 0 : (pinnedToBottom ? max(0, rowCount - 1) : firstRow),
                    xOffset: pinnedToTrailing ? maxX : xOffset,
                    pinnedToBottom: pinnedToBottom,
                    pinnedToTrailing: pinnedToTrailing
                ),
                for: WorkspaceScrollStore.gridKey(resultId)
            )
        }

        @objc func scrollViewDidScroll(_ notification: Notification) {
            guard !isRestoringScroll else { return }
            container?.syncHeaderScroll()
            saveScrollPosition()
        }

        func saveSelection(forResultId resultId: UUID? = nil) {
            let id = resultId ?? parent.resultId ?? lastResultId
            guard let id, let tableView else { return }
            guard let captured = captureSelection(from: tableView) else { return }
            WorkspaceScrollStore.shared.saveGridSelection(
                captured,
                for: WorkspaceScrollStore.gridSelectionKey(id)
            )
        }

        func captureSelection(from tableView: NSTableView) -> WorkspaceScrollStore.GridSelection? {
            switch selectionMode {
            case .cell:
                guard let range = selectedCellRange else { return nil }
                return WorkspaceScrollStore.GridSelection(
                    mode: 0,
                    minRow: range.minRow,
                    maxRow: range.maxRow,
                    minCol: range.minCol,
                    maxCol: range.maxCol
                )
            case .row:
                let rows = tableView.selectedRowIndexes
                guard !rows.isEmpty else { return nil }
                let col = selectedCellRange?.minCol ?? 0
                return WorkspaceScrollStore.GridSelection(
                    mode: 1,
                    minRow: rows.min() ?? 0,
                    maxRow: rows.max() ?? 0,
                    minCol: col,
                    maxCol: col
                )
            case .column:
                let tableCols = tableView.selectedColumnIndexes
                guard !tableCols.isEmpty else { return nil }
                let dataCols = tableCols.compactMap { index -> Int? in
                    guard index < tableView.tableColumns.count else { return nil }
                    let raw = tableView.tableColumns[index].identifier.rawValue
                    guard raw != "_row_num_" else { return nil }
                    return Int(raw)
                }
                guard let minCol = dataCols.min(), let maxCol = dataCols.max() else { return nil }
                let lastRow = max(0, sortedRows.count - 1)
                return WorkspaceScrollStore.GridSelection(
                    mode: 2,
                    minRow: 0,
                    maxRow: lastRow,
                    minCol: minCol,
                    maxCol: maxCol
                )
            }
        }

        func restoreSelection(for resultId: UUID?, in tableView: NSTableView) {
            guard let resultId,
                  let saved = WorkspaceScrollStore.shared.loadGridSelection(
                    WorkspaceScrollStore.gridSelectionKey(resultId)
                  ) else { return }

            let rowCount = sortedRows.count
            let colCount = parent.columns.count
            guard rowCount > 0, colCount > 0 else { return }

            let minRow = min(max(saved.minRow, 0), rowCount - 1)
            let maxRow = min(max(saved.maxRow, minRow), rowCount - 1)
            let minCol = min(max(saved.minCol, 0), colCount - 1)
            let maxCol = min(max(saved.maxCol, minCol), colCount - 1)

            switch saved.mode {
            case 1:
                selectionMode = .row
                selectedCellRange = nil
                dragAnchorCell = nil
                tableView.selectRowIndexes(IndexSet(integersIn: minRow...maxRow), byExtendingSelection: false)
                tableView.selectColumnIndexes(IndexSet(), byExtendingSelection: false)
            case 2:
                selectionMode = .column
                selectedCellRange = nil
                dragAnchorCell = nil
                var tableCols = IndexSet()
                for dataCol in minCol...maxCol {
                    let idx = tableView.column(withIdentifier: NSUserInterfaceItemIdentifier(String(dataCol)))
                    if idx >= 0 { tableCols.insert(idx) }
                }
                tableView.selectColumnIndexes(tableCols, byExtendingSelection: false)
                tableView.selectRowIndexes(IndexSet(), byExtendingSelection: false)
            default:
                selectionMode = .cell
                selectedCellRange = CellRange(row1: minRow, col1: minCol, row2: maxRow, col2: maxCol)
                dragAnchorCell = (row: minRow, column: minCol)
                var rows = IndexSet()
                for row in minRow...maxRow { rows.insert(row) }
                tableView.selectRowIndexes(rows, byExtendingSelection: false)
                tableView.selectColumnIndexes(IndexSet(), byExtendingSelection: false)
            }
            updateVisibleCellSelections()
        }
        
        func numberOfRows(in tableView: NSTableView) -> Int {
            return sortedRows.count
        }
        
        @objc func doubleClickedCell(_ sender: NSTableView) {
            let row = sender.clickedRow
            let col = sender.clickedColumn
            guard row >= 0 && col >= 0, col < sender.tableColumns.count else { return }
            
            let colIdentifier = sender.tableColumns[col].identifier.rawValue
            guard colIdentifier != "_row_num_" else { return }
            
            (sender as? EditableDataGridView)?.editCell(row: row, column: col)
        }
        
        func tableView(_ tableView: NSTableView, shouldEdit tableColumn: NSTableColumn?, row: Int) -> Bool {
            guard parent.isEditable else { return false }
            guard let tableColumn = tableColumn, tableColumn.identifier.rawValue != "_row_num_" else { return false }
            return true
        }
        
        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard let tableColumn = tableColumn else { return nil }
            
            // 1. Row number cell (#)
            if tableColumn.identifier.rawValue == "_row_num_" {
                let cellId = NSUserInterfaceItemIdentifier("RowNumberCellView")
                var numView = tableView.makeView(withIdentifier: cellId, owner: self) as? RowNumberCellView
                if numView == nil {
                    numView = RowNumberCellView()
                    numView?.identifier = cellId
                }
                numView?.rowNumber = row + 1
                return numView
            }
            
            // 2. Data cell
            guard let colIndex = Int(tableColumn.identifier.rawValue),
                  colIndex < parent.columns.count,
                  row < sortedRows.count,
                  colIndex < sortedRows[row].count else { return nil }
            
            let cellValue = sortedRows[row][colIndex]
            let colName = parent.columns[colIndex].name
            
            let isModifiedCell = parent.stagedChanges.contains {
                $0.rowIndex == row && $0.column == colName
            }
            
            let tableColIdx = tableView.column(withIdentifier: tableColumn.identifier)
            let isColSelected = (selectionMode == .column && tableColIdx >= 0 && tableView.selectedColumnIndexes.contains(tableColIdx))
            let isCellSelected = (selectionMode == .cell && selectedCellRange?.contains(row: row, col: colIndex) == true)
            let isSingle = (selectedCellRange?.isSingleCell == true)
            
            let cellViewId = NSUserInterfaceItemIdentifier("CustomHighlightCellView")
            var containerView = tableView.makeView(withIdentifier: cellViewId, owner: self) as? CustomHighlightCellView
            var textField: NSTextField?
            
            if containerView == nil {
                containerView = CustomHighlightCellView()
                containerView?.clipsToBounds = true
                containerView?.identifier = cellViewId
                
                let tf = GridCellTextField()
                tf.isBordered = false
                tf.drawsBackground = false
                tf.backgroundColor = .clear
                tf.delegate = self
                tf.focusRingType = .none
                tf.cell?.wraps = false
                tf.cell?.isScrollable = true
                tf.translatesAutoresizingMaskIntoConstraints = false
                containerView?.addSubview(tf)
                containerView?.textField = tf
                
                NSLayoutConstraint.activate([
                    tf.leadingAnchor.constraint(equalTo: containerView!.leadingAnchor, constant: 4),
                    tf.trailingAnchor.constraint(equalTo: containerView!.trailingAnchor, constant: -4),
                    tf.centerYAnchor.constraint(equalTo: containerView!.centerYAnchor)
                ])
                textField = tf
            } else {
                textField = containerView?.textField
            }
            
            textField?.isEditable = parent.isEditable
            textField?.isSelectable = true
            
            containerView?.isModifiedCell = isModifiedCell
            containerView?.isColumnSelected = isColSelected
            containerView?.isCellSelected = isCellSelected
            containerView?.isSingleCell = isSingle
            
            let rawStr = cellValue.description
            if cellValue.isNull {
                textField?.stringValue = WorkspacePreferences.shared.data.nullDisplay
                textField?.textColor = .secondaryLabelColor
                textField?.font = AppTheme.outputItalicNSFont
            } else if rawStr.uppercased() == "DEFAULT" {
                textField?.stringValue = "DEFAULT"
                textField?.textColor = NSColor(red: 0.15, green: 0.65, blue: 1.0, alpha: 1.0)
                textField?.font = AppTheme.outputBoldNSFont
            } else {
                textField?.stringValue = rawStr
                textField?.textColor = .labelColor
                textField?.font = AppTheme.outputNSFont
            }
            
            textField?.tag = (row << 16) | colIndex
            
            return containerView
        }
        
        func updateVisibleCellSelections() {
            guard let tableView = tableView else { return }
            let selectedCols = tableView.selectedColumnIndexes
            let range = selectedCellRange
            let isCellMode = (selectionMode == .cell)
            let isColMode = (selectionMode == .column)
            let isSingle = (range?.isSingleCell == true)
            
            tableView.enumerateAvailableRowViews { rowView, row in
                if let customRow = rowView as? CustomHighlightRowView {
                    let rowInCellRange = (isCellMode && range != nil && row >= range!.minRow && row <= range!.maxRow)
                    if customRow.isCellSelectionMode != rowInCellRange {
                        customRow.isCellSelectionMode = rowInCellRange
                    }
                }
                for tableCol in 0..<tableView.numberOfColumns {
                    let colId = tableView.tableColumns[tableCol].identifier.rawValue
                    guard let dataCol = Int(colId) else { continue }
                    if let cellView = tableView.view(atColumn: tableCol, row: row, makeIfNecessary: false) as? CustomHighlightCellView {
                        let isCol = (isColMode && selectedCols.contains(tableCol))
                        let isCell = (isCellMode && range?.contains(row: row, col: dataCol) == true)
                        if cellView.isColumnSelected != isCol || cellView.isCellSelected != isCell || cellView.isSingleCell != isSingle {
                            cellView.isColumnSelected = isCol
                            cellView.isCellSelected = isCell
                            cellView.isSingleCell = isSingle
                        }
                    }
                }
            }
            
            container?.headerView.needsDisplay = true
        }
        
        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
            let identifier = NSUserInterfaceItemIdentifier("CustomRowView")
            var rowView = tableView.makeView(withIdentifier: identifier, owner: self) as? CustomHighlightRowView
            if rowView == nil {
                rowView = CustomHighlightRowView()
                rowView?.clipsToBounds = true
                rowView?.identifier = identifier
            }
            rowView?.isInsertedRow = parent.insertedRowIndices.contains(row)
            let inCellRange = (selectionMode == .cell && selectedCellRange != nil && row >= selectedCellRange!.minRow && row <= selectedCellRange!.maxRow)
            rowView?.isCellSelectionMode = inCellRange
            return rowView
        }
        
        var editingInitialString: String? = nil
        var editingRow: Int = -1
        var editingCol: Int = -1
        
        func controlTextDidBeginEditing(_ obj: Notification) {
            guard let textField = obj.object as? NSTextField else { return }
            editingInitialString = textField.stringValue
            editingRow = textField.tag >> 16
            editingCol = textField.tag & 0xFFFF
        }
        
        func controlTextDidEndEditing(_ obj: Notification) {
            guard let textField = obj.object as? NSTextField else { return }
            textField.undoManager?.removeAllActions()
            textField.window?.undoManager?.removeAllActions(withTarget: textField)
            if let editor = textField.currentEditor() {
                textField.window?.undoManager?.removeAllActions(withTarget: editor)
                editor.undoManager?.removeAllActions()
            }
            let row = textField.tag >> 16
            let colIndex = textField.tag & 0xFFFF
            let newValueStr = textField.stringValue
            
            textField.isEditable = parent.isEditable
            textField.isSelectable = true
            
            guard parent.isEditable else { return }
            
            let existingValue: QueryResult.CellValue?
            if row < sortedRows.count && colIndex < sortedRows[row].count {
                existingValue = sortedRows[row][colIndex]
            } else {
                existingValue = nil
            }
            
            let initial = editingInitialString
            let prevRow = editingRow
            let prevCol = editingCol
            editingInitialString = nil
            editingRow = -1
            editingCol = -1
            
            if let initial = initial, initial == newValueStr, row == prevRow, colIndex == prevCol {
                return
            }
            
            if let existing = existingValue {
                if existing.isNull && (newValueStr.uppercased() == "NULL" || newValueStr.isEmpty) {
                    return
                }
                if existing.description.uppercased() == "DEFAULT" && newValueStr.uppercased() == "DEFAULT" {
                    return
                }
                if !existing.isNull && existing.description == newValueStr {
                    return
                }
            }
            
            let newCellValue: QueryResult.CellValue
            if newValueStr.uppercased() == "NULL" {
                newCellValue = .null
            } else if let existing = existingValue {
                switch existing {
                case .int:
                    if let intVal = Int64(newValueStr) {
                        newCellValue = .int(intVal)
                    } else {
                        newCellValue = .string(newValueStr)
                    }
                case .double:
                    if let dblVal = Double(newValueStr) {
                        newCellValue = .double(dblVal)
                    } else {
                        newCellValue = .string(newValueStr)
                    }
                case .string:
                    newCellValue = .string(newValueStr)
                default:
                    if let intVal = Int64(newValueStr) {
                        newCellValue = .int(intVal)
                    } else if let dblVal = Double(newValueStr), newValueStr.contains(".") {
                        newCellValue = .double(dblVal)
                    } else {
                        newCellValue = .string(newValueStr)
                    }
                }
            } else if let intVal = Int64(newValueStr) {
                newCellValue = .int(intVal)
            } else if let dblVal = Double(newValueStr), newValueStr.contains(".") {
                newCellValue = .double(dblVal)
            } else {
                newCellValue = .string(newValueStr)
            }
            
            if let existing = existingValue, newCellValue == existing {
                return
            }
            
            if row < sortedRows.count && colIndex < sortedRows[row].count {
                sortedRows[row][colIndex] = newCellValue
            }
            
            parent.onCellEdit?(row, colIndex, newCellValue)
        }
        
        // MARK: - 3-State Column Sorting (Ascending -> Descending -> Remove Sorting)
        
        func cycleSort(for colIndex: Int) {
            guard let tableView = tableView, colIndex < parent.columns.count else { return }
            let key = String(colIndex)
            
            let currentDesc = tableView.sortDescriptors.first { $0.key == key }
            
            if let current = currentDesc {
                if current.ascending {
                    // State 1 (Ascending) -> State 2 (Descending)
                    let newDescriptor = NSSortDescriptor(key: key, ascending: false)
                    tableView.sortDescriptors = [newDescriptor]
                    sortRows(by: colIndex, ascending: false)
                } else {
                    // State 2 (Descending) -> State 3 (Remove Sorting, restore original order)
                    removeSorting()
                }
            } else {
                // State 0 (Unsorted) -> State 1 (Ascending)
                let newDescriptor = NSSortDescriptor(key: key, ascending: true)
                tableView.sortDescriptors = [newDescriptor]
                sortRows(by: colIndex, ascending: true)
            }
        }
        
        func sortRows(by colIndex: Int, ascending: Bool) {
            sortedRows.sort { row1, row2 in
                guard colIndex < row1.count && colIndex < row2.count else { return false }
                let val1 = row1[colIndex].description
                let val2 = row2[colIndex].description
                
                if let num1 = Double(val1), let num2 = Double(val2) {
                    return ascending ? num1 < num2 : num1 > num2
                }
                return ascending ? val1.localizedStandardCompare(val2) == .orderedAscending : val1.localizedStandardCompare(val2) == .orderedDescending
            }
            tableView?.reloadData()
            container?.headerView.needsDisplay = true
            updateVisibleCellSelections()
        }
        
        func removeSorting() {
            guard let tableView = tableView else { return }
            tableView.sortDescriptors = []
            sortedRows = parent.rows
            tableView.reloadData()
            container?.headerView.needsDisplay = true
            updateVisibleCellSelections()
        }
        
        func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
            if let descriptor = tableView.sortDescriptors.first,
               let key = descriptor.key,
               let colIndex = Int(key) {
                sortRows(by: colIndex, ascending: descriptor.ascending)
            } else {
                removeSorting()
            }
        }
        
        func tableViewSelectionDidChange(_ notification: Notification) {
            guard let tableView = tableView else { return }
            let selectedRow = tableView.selectedRow
            parent.onRowSelect?(selectedRow >= 0 ? selectedRow : nil)
            
            // Only update single cell location if user used Up/Down arrows in cell mode
            if selectionMode == .cell, let range = selectedCellRange, range.isSingleCell {
                if selectedRow >= 0 && selectedRow != range.minRow {
                    selectedCellRange = CellRange(row1: selectedRow, col1: range.minCol, row2: selectedRow, col2: range.minCol)
                }
            }
            updateVisibleCellSelections()
            saveSelection()
        }
        
        // MARK: - Selection Copy Helpers
        
        private struct SelectionCopyPayload {
            let columns: [String]
            let rows: [[QueryResult.CellValue]]
        }
        
        /// Columns/rows for the active selection. Cell ranges keep only the
        /// selected columns; row selections include every column.
        private func selectionCopyPayload() -> SelectionCopyPayload? {
            if selectionMode == .cell, let range = selectedCellRange {
                let colNames = (range.minCol...range.maxCol).compactMap { c in
                    c < parent.columns.count ? parent.columns[c].name : nil
                }
                guard !colNames.isEmpty else { return nil }
                var rowsData: [[QueryResult.CellValue]] = []
                for r in range.minRow...range.maxRow {
                    guard r < sortedRows.count else { continue }
                    var cellVals: [QueryResult.CellValue] = []
                    for c in range.minCol...range.maxCol {
                        cellVals.append(c < sortedRows[r].count ? sortedRows[r][c] : .null)
                    }
                    rowsData.append(cellVals)
                }
                return SelectionCopyPayload(columns: colNames, rows: rowsData)
            }
            
            if selectionMode == .column, let tableView = tableView {
                let colPairs = tableView.selectedColumnIndexes.compactMap { colIdx -> (title: String, dataIdx: Int)? in
                    guard colIdx < tableView.tableColumns.count else { return nil }
                    let col = tableView.tableColumns[colIdx]
                    guard let dataIdx = Int(col.identifier.rawValue), dataIdx < parent.columns.count else { return nil }
                    return (col.title, dataIdx)
                }
                if !colPairs.isEmpty {
                    let colNames = colPairs.map(\.title)
                    let sourceRows: [[QueryResult.CellValue]]
                    if !tableView.selectedRowIndexes.isEmpty && tableView.selectedRowIndexes.count < sortedRows.count {
                        sourceRows = tableView.selectedRowIndexes.compactMap { idx in
                            idx < sortedRows.count ? sortedRows[idx] : nil
                        }
                    } else {
                        sourceRows = sortedRows
                    }
                    let filtered = sourceRows.map { row in
                        colPairs.map { pair in
                            pair.dataIdx < row.count ? row[pair.dataIdx] : .null
                        }
                    }
                    return SelectionCopyPayload(columns: colNames, rows: filtered)
                }
            }
            
            let rows = getTargetRows()
            guard !rows.isEmpty else { return nil }
            return SelectionCopyPayload(columns: parent.columns.map(\.name), rows: rows)
        }
        
        private func getTargetRows() -> [[QueryResult.CellValue]] {
            guard let tableView = tableView else { return [] }
            let clicked = tableView.clickedRow
            
            if !tableView.selectedRowIndexes.isEmpty {
                return tableView.selectedRowIndexes.compactMap { idx in
                    idx < sortedRows.count ? sortedRows[idx] : nil
                }
            } else if clicked >= 0 && clicked < sortedRows.count {
                return [sortedRows[clicked]]
            } else if tableView.selectedRow >= 0 && tableView.selectedRow < sortedRows.count {
                return [sortedRows[tableView.selectedRow]]
            }
            return []
        }
        
        // MARK: - Actions
        
        @objc func openDetailsPanel() {
            guard let tableView = tableView else { return }
            let row = tableView.clickedRow >= 0 ? tableView.clickedRow : tableView.selectedRow
            if row >= 0 {
                parent.onRowSelect?(row)
                NotificationCenter.default.post(name: .toggleRightPanel, object: nil)
            }
        }
        
        // MARK: - Smart Copy & Selection
        
        @objc func copy(_ sender: Any?) {
            copySelection()
        }
        
        @objc func copySelection() {
            // Prefer the user's configured format for any multi-cell / row / column
            // selection; a single cell always copies its plain value.
            if selectionMode == .cell, let range = selectedCellRange, range.isSingleCell {
                let r = range.minRow
                let c = range.minCol
                if r < sortedRows.count && c < sortedRows[r].count {
                    let val = sortedRows[r][c]
                    let text = val.isNull ? "NULL" : val.description
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.setString(text, forType: .string)
                    return
                }
            }
            
            switch WorkspacePreferences.shared.data.rowCopyFormat {
            case .json: copyRowsJSON()
            case .csv: copyRowCSV()
            case .tsv: copyRowsTSV()
            case .sql: copyRowInsert()
            }
        }
        
        private func copyRowsTSV() {
            guard let payload = selectionCopyPayload(), !payload.rows.isEmpty else { return }
            
            let lines = payload.rows.map { row in
                row.map { $0.isNull ? "NULL" : $0.description }.joined(separator: "\t")
            }.joined(separator: "\n")
            
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(lines, forType: .string)
        }
        
        @objc func copyCell() {
            guard let tableView = tableView else { return }
            let row = selectedCellRange?.minRow ?? (tableView.clickedRow >= 0 ? tableView.clickedRow : tableView.selectedRow)
            let col = selectedCellRange?.minCol ?? (tableView.clickedColumn >= 0 ? tableView.clickedColumn : 0)
            guard row >= 0, row < sortedRows.count, col >= 0, col < sortedRows[row].count else { return }
            
            let val = sortedRows[row][col]
            let text = val.isNull ? "NULL" : val.description
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(text, forType: .string)
        }
        
        @objc func copySelectedColumns() {
            selectionMode = .column
            copySelection()
        }
        
        @objc func copyColumnName() {
            guard let tableView = tableView else { return }
            let clicked = tableView.clickedColumn
            guard clicked >= 0 && clicked < tableView.tableColumns.count else { return }
            let col = tableView.tableColumns[clicked]
            guard col.identifier.rawValue != "_row_num_" else { return }
            let name = col.title
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(name, forType: .string)
        }
        
        @objc func selectAllColumns() {
            guard let tableView = tableView else { return }
            var dataColIndexes = IndexSet()
            for (idx, col) in tableView.tableColumns.enumerated() {
                if col.identifier.rawValue != "_row_num_" {
                    dataColIndexes.insert(idx)
                }
            }
            selectionMode = .column
            selectedCellRange = nil
            dragAnchorCell = nil
            tableView.deselectAll(nil)
            tableView.selectColumnIndexes(dataColIndexes, byExtendingSelection: false)
            updateVisibleCellSelections()
        }
        
        @objc func selectClickedColumn() {
            guard let tableView = tableView else { return }
            let clicked = tableView.clickedColumn
            guard clicked >= 0 && clicked < tableView.tableColumns.count else { return }
            guard tableView.tableColumns[clicked].identifier.rawValue != "_row_num_" else { return }
            
            selectionMode = .column
            selectedCellRange = nil
            dragAnchorCell = nil
            tableView.deselectAll(nil)
            tableView.selectColumnIndexes(IndexSet(integer: clicked), byExtendingSelection: false)
            updateVisibleCellSelections()
        }
        
        @objc func selectClickedRow() {
            guard let tableView = tableView else { return }
            let row = tableView.clickedRow >= 0 ? tableView.clickedRow : (selectedCellRange?.minRow ?? tableView.selectedRow)
            guard row >= 0, row < sortedRows.count else { return }
            selectionMode = .row
            selectedCellRange = nil
            dragAnchorCell = nil
            tableView.selectColumnIndexes(IndexSet(), byExtendingSelection: false)
            tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            updateVisibleCellSelections()
        }
        
        @objc func sortColumnAscending() {
            guard let tableView = tableView else { return }
            let clicked = tableView.clickedColumn
            guard clicked >= 0 && clicked < tableView.tableColumns.count else { return }
            let col = tableView.tableColumns[clicked]
            guard let dataCol = Int(col.identifier.rawValue) else { return }
            
            let key = String(dataCol)
            tableView.sortDescriptors = [NSSortDescriptor(key: key, ascending: true)]
            sortRows(by: dataCol, ascending: true)
        }
        
        @objc func sortColumnDescending() {
            guard let tableView = tableView else { return }
            let clicked = tableView.clickedColumn
            guard clicked >= 0 && clicked < tableView.tableColumns.count else { return }
            let col = tableView.tableColumns[clicked]
            guard let dataCol = Int(col.identifier.rawValue) else { return }
            
            let key = String(dataCol)
            tableView.sortDescriptors = [NSSortDescriptor(key: key, ascending: false)]
            sortRows(by: dataCol, ascending: false)
        }
        
        @objc func removeSortMenuAction() {
            removeSorting()
        }
        
        @objc func copyRowTSV() {
            copyRowsTSV()
        }
        
        @objc func copyRowCSV() {
            guard let payload = selectionCopyPayload(), !payload.rows.isEmpty else { return }
            let csv = payload.rows.count == 1 && payload.columns.count == 1
                ? QueryGenerator.copyRowAsCSV(columns: payload.columns, row: payload.rows[0])
                : QueryGenerator.copyRowsAsCSV(columns: payload.columns, rows: payload.rows, includeHeader: true)
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(csv, forType: .string)
        }
        
        @objc func copyRowJSON() {
            copyRowsJSON()
        }
        
        private func copyRowsJSON() {
            guard let payload = selectionCopyPayload(), !payload.rows.isEmpty else { return }
            let json = payload.rows.count == 1
                ? QueryGenerator.copyRowAsJSON(columns: payload.columns, row: payload.rows[0])
                : QueryGenerator.copyRowsAsJSON(columns: payload.columns, rows: payload.rows)
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(json, forType: .string)
        }
        
        @objc func copyRowInsert() {
            guard let payload = selectionCopyPayload(), !payload.rows.isEmpty else { return }
            let table = parent.tableName ?? "result_table"
            let sql = payload.rows.count == 1
                ? QueryGenerator.copyRowAsInsert(table: table, database: "", columns: payload.columns, row: payload.rows[0])
                : QueryGenerator.copyRowsAsInsert(table: table, database: "", columns: payload.columns, rows: payload.rows)
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(sql, forType: .string)
        }
        
        @objc func exportResults() {
            parent.onExport?()
        }

        @objc func copyAllCSV() {
            guard !sortedRows.isEmpty else { return }
            let cols = parent.columns.map { $0.name }
            let csv = QueryGenerator.copyRowsAsCSV(columns: cols, rows: sortedRows, includeHeader: true)
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(csv, forType: .string)
        }
        
        @objc func copyAllJSON() {
            guard !sortedRows.isEmpty else { return }
            let cols = parent.columns.map { $0.name }
            let json = QueryGenerator.copyRowsAsJSON(columns: cols, rows: sortedRows)
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(json, forType: .string)
        }
        
        @objc func copyAllInsert() {
            guard !sortedRows.isEmpty else { return }
            let cols = parent.columns.map { $0.name }
            let table = parent.tableName ?? "result_table"
            let sql = QueryGenerator.copyRowsAsInsert(table: table, database: "", columns: cols, rows: sortedRows)
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(sql, forType: .string)
        }
    }
}

/// Hosts an external column header above a header-less table scroll view.
/// Row 1 can never sit under the header because they are separate views.
final class GridContainerView: NSView {
    let headerClip = NSClipView()
    let headerView = EditableTableHeaderView(frame: NSRect(x: 0, y: 0, width: 640, height: 28))
    let scrollView = GridScrollView(frame: .zero)
    let tableView = EditableDataGridView(frame: NSRect(x: 0, y: 0, width: 640, height: 240))
    var headerHeight: CGFloat = 28
    private var pendingAnchor: WorkspaceScrollStore.GridAnchor?

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true

        headerClip.drawsBackground = true
        headerClip.backgroundColor = NSColor(AppTheme.backgroundTertiary)
        headerClip.documentView = headerView
        addSubview(headerClip)

        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.autoresizingMask = [.width, .height]
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsets()
        scrollView.contentView.postsBoundsChangedNotifications = true
        scrollView.documentView = tableView
        scrollView.gridContainer = self
        addSubview(scrollView)

        tableView.clipsToBounds = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        let h = max(headerHeight, 28)
        headerClip.frame = NSRect(x: 0, y: 0, width: bounds.width, height: h)
        scrollView.frame = NSRect(x: 0, y: h, width: bounds.width, height: max(0, bounds.height - h))
        scrollView.layoutDocumentIfNeeded()
        syncHeaderWidth()
        applyPendingAnchor()
        syncHeaderScroll()
    }

    func syncHeaderWidth() {
        let width = max(tableView.frame.width, bounds.width, 1)
        if abs(headerView.frame.width - width) > 0.5 || abs(headerView.frame.height - headerHeight) > 0.5 {
            headerView.frame = NSRect(x: 0, y: 0, width: width, height: max(headerHeight, 28))
        }
        headerView.needsDisplay = true
    }

    func syncHeaderScroll() {
        let x = scrollView.contentView.bounds.origin.x
        let origin = NSPoint(x: x, y: 0)
        if abs(headerClip.bounds.origin.x - x) > 0.5 {
            headerClip.scroll(to: origin)
        }
    }

    func restoreScrollAnchor(for resultId: UUID?) {
        guard let resultId,
              let anchor = WorkspaceScrollStore.shared.loadGrid(WorkspaceScrollStore.gridKey(resultId)) else {
            pendingAnchor = .top
            needsLayout = true
            return
        }
        pendingAnchor = anchor
        needsLayout = true
    }

    private func applyPendingAnchor() {
        guard let anchor = pendingAnchor else { return }

        let rowCount = tableView.numberOfRows
        // Wait for document layout before consuming a mid-table restore.
        if rowCount > 0 && (tableView.frame.height <= 1 || scrollView.contentSize.height <= 1) {
            return
        }
        pendingAnchor = nil

        let maxX = max(0, tableView.frame.width - scrollView.contentSize.width)
        let maxY = max(0, tableView.frame.height - scrollView.contentSize.height)

        let x: CGFloat = anchor.pinnedToTrailing ? maxX : min(max(0, anchor.xOffset), maxX)
        let y: CGFloat
        if anchor.pinnedToBottom && rowCount > 0 {
            y = maxY
        } else if rowCount <= 0 || anchor.firstVisibleRow <= 0 {
            y = 0
        } else {
            let row = min(max(0, anchor.firstVisibleRow), rowCount - 1)
            y = min(max(0, tableView.rect(ofRow: row).minY), maxY)
        }

        scrollView.contentView.scroll(to: NSPoint(x: x, y: y))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        syncHeaderScroll()
    }
}

/// Sizes the table document to its columns/rows and fills leftover width.
final class GridScrollView: NSScrollView {
    weak var gridContainer: GridContainerView?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        hasVerticalScroller = true
        hasHorizontalScroller = true
        autohidesScrollers = true
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    override func layout() {
        super.layout()
        layoutDocumentIfNeeded()
        gridContainer?.syncHeaderScroll()
    }

    func layoutDocumentIfNeeded() {
        guard let table = documentView as? NSTableView else { return }
        let spacing = table.intercellSpacing
        let visibleColumns = table.tableColumns.filter { !$0.isHidden }

        var columnsWidth = visibleColumns.reduce(CGFloat.zero) { $0 + $1.width }
            + CGFloat(visibleColumns.count) * spacing.width
        let viewport = contentSize

        let widthSlack = viewport.width - columnsWidth
        if widthSlack > 0.5,
           let last = visibleColumns.last(where: { $0.identifier.rawValue != "_row_num_" }) {
            let target = last.width + widthSlack
            last.maxWidth = max(last.maxWidth, target)
            last.width = target
            columnsWidth = viewport.width
        }

        let rowsHeight = max(CGFloat(table.numberOfRows), 0) * (table.rowHeight + spacing.height)
        let documentSize = NSSize(
            width: max(viewport.width, ceil(columnsWidth)),
            height: max(ceil(rowsHeight), 1)
        )

        if abs(table.frame.width - documentSize.width) > 0.5
            || abs(table.frame.height - documentSize.height) > 0.5 {
            table.setFrameSize(documentSize)
        }
        gridContainer?.syncHeaderWidth()
        reflectScrolledClipView(contentView)
    }
}

// MARK: - Row Number Cell View (#)

final class RowNumberCellView: NSTableCellView {
    var rowNumber: Int = 0 {
        didSet {
            textField?.stringValue = "\(rowNumber)"
            needsDisplay = true
        }
    }
    
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }
    
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }
    
    private func setup() {
        let tf = NSTextField()
        tf.isBordered = false
        tf.drawsBackground = false
        tf.backgroundColor = .clear
        tf.isEditable = false
        tf.isSelectable = false
        tf.alignment = .right
        tf.font = AppTheme.outputNSFont
        tf.textColor = .secondaryLabelColor
        tf.translatesAutoresizingMaskIntoConstraints = false
        addSubview(tf)
        self.textField = tf
        
        NSLayoutConstraint.activate([
            tf.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -5),
            tf.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            tf.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }
    
    override func hitTest(_ point: NSPoint) -> NSView? {
        return self
    }
    
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard WorkspacePreferences.shared.data.showGridLines else { return }
        // Subtle vertical separator line between row numbers and data
        NSColor(AppTheme.border).withAlphaComponent(0.45).setStroke()
        let path = NSBezierPath()
        path.move(to: NSPoint(x: bounds.maxX - 0.5, y: bounds.minY))
        path.line(to: NSPoint(x: bounds.maxX - 0.5, y: bounds.maxY))
        path.lineWidth = 1.0
        path.stroke()
    }
}

// MARK: - Custom Highlight Views for Rows and Cells

final class CustomHighlightRowView: NSTableRowView {
    var isInsertedRow: Bool = false {
        didSet {
            wantsLayer = true
            if isInsertedRow {
                layer?.backgroundColor = NSColor(red: 0.12, green: 0.26, blue: 0.14, alpha: 0.9).cgColor
            } else {
                layer?.backgroundColor = nil
            }
            needsDisplay = true
        }
    }
    
    var isCellSelectionMode: Bool = false {
        didSet { needsDisplay = true }
    }
    
    override func drawSelection(in dirtyRect: NSRect) {
        if isCellSelectionMode {
            // Subtle guide tint when individual cell(s) are selected
            NSColor.controlAccentColor.withAlphaComponent(0.06).setFill()
            bounds.fill()
        } else {
            super.drawSelection(in: dirtyRect)
        }
    }
    
    override func drawBackground(in dirtyRect: NSRect) {
        if isInsertedRow {
            // Olive/Green row highlight for newly inserted rows
            NSColor(red: 0.12, green: 0.26, blue: 0.14, alpha: 0.9).setFill()
            bounds.fill()
        } else {
            let row = (superview as? NSTableView)?.row(for: self) ?? 0
            NSColor(!WorkspacePreferences.shared.data.showAlternateRows || row.isMultiple(of: 2) ? AppTheme.backgroundPrimary : AppTheme.backgroundSecondary).setFill()
            dirtyRect.intersection(bounds).fill()
        }
    }
}

final class GridCellTextField: NSTextField {
    private let customUndoManager = UndoManager()
    
    override var undoManager: UndoManager? {
        return customUndoManager
    }
    
    deinit {
        customUndoManager.removeAllActions()
        window?.undoManager?.removeAllActions(withTarget: self)
    }
}

final class CustomHighlightCellView: NSTableCellView {
    var isModifiedCell: Bool = false {
        didSet { needsDisplay = true }
    }
    var isColumnSelected: Bool = false {
        didSet { needsDisplay = true }
    }
    var isCellSelected: Bool = false {
        didSet { needsDisplay = true }
    }
    var isSingleCell: Bool = false {
        didSet { needsDisplay = true }
    }
    
    override func hitTest(_ point: NSPoint) -> NSView? {
        // If this text field is currently being edited (has active field editor), allow text interaction
        if let tf = textField, let editor = tf.currentEditor(), window?.firstResponder == editor {
            return super.hitTest(point)
        }
        return self
    }
    
    override func draw(_ dirtyRect: NSRect) {
        if isModifiedCell {
            NSColor(red: 0.42, green: 0.35, blue: 0.12, alpha: 0.95).setFill()
            bounds.fill()
        } else if isColumnSelected {
            NSColor.controlAccentColor.withAlphaComponent(0.18).setFill()
            bounds.fill()
        }
        
        super.draw(dirtyRect)
        
        if isCellSelected {
            // When editing, do not draw cell selection overlay over the active field editor
            let isEditing = textField?.currentEditor() != nil
            if !isEditing {
                NSColor.controlAccentColor.withAlphaComponent(0.20).setFill()
                bounds.fill()
                
                let borderRect = bounds.insetBy(dx: 0.5, dy: 0.5)
                let path = NSBezierPath(rect: borderRect)
                NSColor.controlAccentColor.setStroke()
                path.lineWidth = isSingleCell ? 2.0 : 1.0
                path.stroke()
            }
        }
    }
}

// MARK: - Editable Table Header View Supporting 3-State Sorting & Drag Selection

final class EditableTableHeaderView: NSTableHeaderView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor(AppTheme.backgroundTertiary).setFill()
        dirtyRect.intersection(bounds).fill()
        guard let tableView = tableView else { return }
        for (index, column) in tableView.tableColumns.enumerated() {
            let rect = headerRect(ofColumn: index)
            guard rect.intersects(dirtyRect) else { continue }
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byTruncatingTail
            paragraph.alignment = column.headerCell.alignment
            let isSorted = tableView.sortDescriptors.first?.key != nil && tableView.sortDescriptors.first?.key == column.sortDescriptorPrototype?.key
            let headerFont = AppTheme.outputBoldNSFont
            let textHeight = ceil(headerFont.ascender - headerFont.descender) + 2
            let titleRect = NSRect(x: rect.minX + 8, y: rect.midY - textHeight / 2, width: max(0, rect.width - (isSorted ? 26 : 16)), height: textHeight)
            (column.title as NSString).draw(in: titleRect, withAttributes: [
                .font: headerFont,
                .foregroundColor: NSColor(AppTheme.textPrimary),
                .paragraphStyle: paragraph
            ])
            if isSorted, let sort = tableView.sortDescriptors.first {
                // This header draws its own background and title, so draw the
                // sort chevron explicitly rather than relying on header-cell state.
                let centerX = rect.maxX - 12
                let upward: CGFloat = isFlipped ? -1 : 1
                let direction: CGFloat = sort.ascending ? upward : -upward
                let chevron = NSBezierPath()
                chevron.move(to: NSPoint(x: centerX - 3, y: rect.midY - direction * 1.5))
                chevron.line(to: NSPoint(x: centerX, y: rect.midY + direction * 1.5))
                chevron.line(to: NSPoint(x: centerX + 3, y: rect.midY - direction * 1.5))
                chevron.lineWidth = 1.5
                chevron.lineCapStyle = .round
                chevron.lineJoinStyle = .round
                NSColor(AppTheme.textPrimary).setStroke()
                chevron.stroke()
            }
            if WorkspacePreferences.shared.data.showGridLines {
                NSColor(AppTheme.border).withAlphaComponent(0.6).setFill()
                NSRect(x: rect.maxX - 1, y: rect.minY + 5, width: 1, height: max(0, rect.height - 10)).fill()
            }
        }
        NSColor(AppTheme.border).withAlphaComponent(0.6).setFill()
        NSRect(x: bounds.minX, y: bounds.maxY - 1, width: bounds.width, height: 1).fill()
        let selectedCols = tableView.selectedColumnIndexes
        guard !selectedCols.isEmpty else { return }
        
        for colIndex in selectedCols {
            guard colIndex < tableView.tableColumns.count,
                  tableView.tableColumns[colIndex].identifier.rawValue != "_row_num_" else { continue }
            let rect = headerRect(ofColumn: colIndex)
            if dirtyRect.intersects(rect) {
                NSColor.controlAccentColor.withAlphaComponent(0.25).setFill()
                rect.fill(using: .sourceOver)
                
                let indicatorRect = NSRect(x: rect.minX, y: rect.minY, width: rect.width, height: 2.5)
                NSColor.controlAccentColor.setFill()
                indicatorRect.fill()
            }
        }
    }
    
    override func mouseDown(with event: NSEvent) {
        guard let tableView = tableView as? EditableDataGridView else {
            super.mouseDown(with: event)
            return
        }
        
        window?.makeFirstResponder(tableView)
        
        let startPoint = convert(event.locationInWindow, from: nil)
        let colIndex = column(at: startPoint)
        guard colIndex >= 0, colIndex < tableView.tableColumns.count else {
            super.mouseDown(with: event)
            return
        }
        
        let col = tableView.tableColumns[colIndex]
        let coord = tableView.target as? DataGridView.Coordinator
        
        // 1. If clicked on "#" (row number column header): select all rows
        if col.identifier.rawValue == "_row_num_" {
            coord?.selectionMode = .row
            coord?.selectedCellRange = nil
            coord?.dragAnchorCell = nil
            tableView.selectColumnIndexes(IndexSet(), byExtendingSelection: false)
            tableView.selectAll(nil)
            coord?.updateVisibleCellSelections()
            return
        }
        
        // 2. Check if near divider for column resize
        let colRect = headerRect(ofColumn: colIndex)
        let isNearDivider = abs(startPoint.x - colRect.maxX) <= 4 || abs(startPoint.x - colRect.minX) <= 4
        if isNearDivider {
            super.mouseDown(with: event)
            return
        }
        
        let isShift = event.modifierFlags.contains(.shift)
        let isCmd = event.modifierFlags.contains(.command)
        
        var hasDragged = false
        var keepTracking = true
        
        while keepTracking {
            guard let nextEvent = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) else { break }
            let currentPoint = convert(nextEvent.locationInWindow, from: nil)
            
            switch nextEvent.type {
            case .leftMouseDragged:
                let dist = hypot(currentPoint.x - startPoint.x, currentPoint.y - startPoint.y)
                if dist > 4 {
                    hasDragged = true
                    coord?.selectionMode = .column
                    coord?.selectedCellRange = nil
                    coord?.dragAnchorCell = nil
                    tableView.deselectAll(nil)
                    
                    let clampedX = min(max(0, currentPoint.x), bounds.width - 1)
                    let currentCol = column(at: NSPoint(x: clampedX, y: bounds.midY))
                    if currentCol >= 0 {
                        let rawLower = min(colIndex, currentCol)
                        let rawUpper = max(colIndex, currentCol)
                        var range = IndexSet()
                        for c in rawLower...rawUpper {
                            if c < tableView.tableColumns.count && tableView.tableColumns[c].identifier.rawValue != "_row_num_" {
                                range.insert(c)
                            }
                        }
                        tableView.selectColumnIndexes(range, byExtendingSelection: false)
                        coord?.updateVisibleCellSelections()
                        autoscroll(with: nextEvent)
                    }
                }
                
            case .leftMouseUp:
                keepTracking = false
                break
                
            default:
                break
            }
        }
        
        // If clicked (not dragged): 3-state sorting!
        if !hasDragged {
            coord?.selectionMode = .column
            coord?.selectedCellRange = nil
            coord?.dragAnchorCell = nil
            tableView.deselectAll(nil)
            
            if isCmd {
                var current = tableView.selectedColumnIndexes
                if current.contains(colIndex) { current.remove(colIndex) } else { current.insert(colIndex) }
                tableView.selectColumnIndexes(current, byExtendingSelection: false)
            } else if isShift {
                let anchor = tableView.selectedColumnIndexes.first ?? colIndex
                let range = IndexSet(integersIn: min(anchor, colIndex)...max(anchor, colIndex))
                tableView.selectColumnIndexes(range, byExtendingSelection: false)
            } else {
                tableView.selectColumnIndexes(IndexSet(integer: colIndex), byExtendingSelection: false)
                
                // Trigger 3-state column sorting on data column
                if let dataCol = Int(col.identifier.rawValue) {
                    coord?.cycleSort(for: dataCol)
                }
            }
            
            coord?.updateVisibleCellSelections()
        }
    }
    
    override func menu(for event: NSEvent) -> NSMenu? {
        guard let tableView = tableView else { return super.menu(for: event) }
        window?.makeFirstResponder(tableView)
        
        let point = convert(event.locationInWindow, from: nil)
        let colIndex = column(at: point)
        guard colIndex >= 0, colIndex < tableView.tableColumns.count else {
            return super.menu(for: event)
        }
        
        let col = tableView.tableColumns[colIndex]
        guard col.identifier.rawValue != "_row_num_" else { return nil }
        
        let colTitle = col.title
        let coord = tableView.target as? DataGridView.Coordinator
        
        if !tableView.selectedColumnIndexes.contains(colIndex) {
            coord?.selectionMode = .column
            coord?.selectedCellRange = nil
            coord?.dragAnchorCell = nil
            tableView.deselectAll(nil)
            tableView.selectColumnIndexes(IndexSet(integer: colIndex), byExtendingSelection: false)
            coord?.updateVisibleCellSelections()
        }
        
        let menu = NSMenu(title: "Column Menu")
        
        let copyColItem = NSMenuItem(title: "Copy Column \"\(colTitle)\"", action: #selector(DataGridView.Coordinator.copySelectedColumns), keyEquivalent: "c")
        copyColItem.target = tableView.target
        menu.addItem(copyColItem)
        
        let copyColNameItem = NSMenuItem(title: "Copy Column Name", action: #selector(DataGridView.Coordinator.copyColumnName), keyEquivalent: "")
        copyColNameItem.target = tableView.target
        menu.addItem(copyColNameItem)
        
        menu.addItem(NSMenuItem.separator())
        
        let selectAllColsItem = NSMenuItem(title: "Select All Columns", action: #selector(DataGridView.Coordinator.selectAllColumns), keyEquivalent: "a")
        selectAllColsItem.keyEquivalentModifierMask = [.command, .option]
        selectAllColsItem.target = tableView.target
        menu.addItem(selectAllColsItem)
        
        menu.addItem(NSMenuItem.separator())
        
        let sortAscItem = NSMenuItem(title: "Sort Ascending (\(colTitle))", action: #selector(DataGridView.Coordinator.sortColumnAscending), keyEquivalent: "")
        sortAscItem.target = tableView.target
        menu.addItem(sortAscItem)
        
        let sortDescItem = NSMenuItem(title: "Sort Descending (\(colTitle))", action: #selector(DataGridView.Coordinator.sortColumnDescending), keyEquivalent: "")
        sortDescItem.target = tableView.target
        menu.addItem(sortDescItem)
        
        let removeSortItem = NSMenuItem(title: "Remove Sorting", action: #selector(DataGridView.Coordinator.removeSortMenuAction), keyEquivalent: "")
        removeSortItem.target = tableView.target
        menu.addItem(removeSortItem)
        
        return menu
    }
}

// MARK: - Editable Data Grid View

final class EditableDataGridView: NSTableView {
    override func drawBackground(inClipRect clipRect: NSRect) {
        NSColor(AppTheme.backgroundPrimary).setFill()
        clipRect.fill()
        guard WorkspacePreferences.shared.data.showAlternateRows else { return }
        let stride = rowHeight + intercellSpacing.height
        guard stride > 0 else { return }
        let first = max(0, Int(floor(clipRect.minY / stride)))
        let last = max(first, Int(ceil(clipRect.maxY / stride)))
        NSColor(AppTheme.backgroundSecondary).setFill()
        for row in first...last where !row.isMultiple(of: 2) {
            NSRect(x: clipRect.minX, y: CGFloat(row) * stride, width: clipRect.width, height: stride).intersection(clipRect).fill()
        }
    }

    var onBlankAreaClicked: (() -> Void)?
    
    var coordinator: DataGridView.Coordinator? {
        return (delegate as? DataGridView.Coordinator) ?? (target as? DataGridView.Coordinator)
    }
    
    override var acceptsFirstResponder: Bool {
        return true
    }
    
    override func becomeFirstResponder() -> Bool {
        _ = super.becomeFirstResponder()
        return true
    }
    
    func editCell(row: Int, column: Int) {
        guard let coord = coordinator, coord.parent.isEditable else { return }
        guard row >= 0 && row < numberOfRows else { return }
        guard column >= 0 && column < tableColumns.count else { return }
        let col = tableColumns[column]
        guard col.identifier.rawValue != "_row_num_" else { return }
        guard let dataCol = Int(col.identifier.rawValue) else { return }
        
        // Ensure row and cell selection is updated
        coord.selectionMode = .cell
        coord.selectedCellRange = DataGridView.CellRange(row1: row, col1: dataCol, row2: row, col2: dataCol)
        coord.dragAnchorCell = (row: row, column: dataCol)
        selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        selectColumnIndexes(IndexSet(), byExtendingSelection: false)
        coord.updateVisibleCellSelections()
        
        // Ensure column and cell textField allow editing
        col.isEditable = true
        if let cellView = view(atColumn: column, row: row, makeIfNecessary: true) as? CustomHighlightCellView,
           let tf = cellView.textField {
            tf.isEditable = true
            tf.isSelectable = true
        }
        
        // Launch standard AppKit cell editing session
        self.editColumn(column, row: row, with: nil, select: true)
    }
    
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // AppKit also offers key equivalents to views outside the responder chain.
        guard window?.firstResponder === self else { return false }

        let isCmd = event.modifierFlags.contains(.command)
        let isShift = event.modifierFlags.contains(.shift)
        let isOpt = event.modifierFlags.contains(.option)
        let isCtrl = event.modifierFlags.contains(.control)
        
        if (isCmd || isCtrl) && !isOpt {
            if let chars = event.charactersIgnoringModifiers?.lowercased() {
                if chars == "c" && !isShift && isCmd && !isCtrl {
                    coordinator?.copySelection()
                    return true
                }
                if chars == "a" && !isShift {
                    selectAllData()
                    return true
                }
                if chars == "z" && !isShift && isCmd && !isCtrl {
                    NotificationCenter.default.post(name: .rollbackChanges, object: nil)
                    return true
                }
            }
        }
        
        if isCmd && isOpt {
            if let chars = event.charactersIgnoringModifiers?.lowercased() {
                if chars == "c" {
                    coordinator?.copyAllCSV()
                    return true
                } else if chars == "j" {
                    coordinator?.copyAllJSON()
                    return true
                }
            }
        }
        
        return super.performKeyEquivalent(with: event)
    }

    @objc func copy(_ sender: Any?) {
        coordinator?.copySelection()
    }

    /// Select every data cell. Avoid NSTableView.selectAll(_:) — with column
    /// selection enabled it highlights headers and leaves an awkward state
    /// where the context menu / copy actions misbehave.
    @objc override func selectAll(_ sender: Any?) {
        selectAllData()
    }

    private func tableColumnIndex(forDataColumn dataCol: Int) -> Int? {
        let idx = column(withIdentifier: NSUserInterfaceItemIdentifier(String(dataCol)))
        return idx >= 0 ? idx : nil
    }

    /// Keeps arrow-key selection visible (vertical and horizontal) in the output grid.
    func scrollActiveSelectionIntoView() {
        guard let scrollView = enclosingScrollView else { return }

        let rowSpan: ClosedRange<Int>?
        let colSpan: ClosedRange<Int>?

        if let coord = coordinator, let range = coord.selectedCellRange {
            rowSpan = range.minRow...range.maxRow
            colSpan = range.minCol...range.maxCol
        } else if selectedRow >= 0, selectedRow < numberOfRows {
            rowSpan = selectedRow...selectedRow
            colSpan = nil
        } else {
            return
        }

        guard let rows = rowSpan else { return }

        let stride = rowHeight + intercellSpacing.height
        var target: NSRect?
        for row in rows where row >= 0 && row < numberOfRows {
            var rowRect = rect(ofRow: row)
            if rowRect.height < stride {
                rowRect.size.height = stride
            }
            if let cols = colSpan {
                for dataCol in cols {
                    guard let tableCol = tableColumnIndex(forDataColumn: dataCol) else { continue }
                    let colFrame = rect(ofColumn: tableCol)
                    let cellRect = NSRect(
                        x: colFrame.minX,
                        y: rowRect.minY,
                        width: tableColumns[tableCol].width + intercellSpacing.width,
                        height: rowRect.height
                    )
                    target = target.map { $0.union(cellRect) } ?? cellRect
                }
            } else {
                target = target.map { $0.union(rowRect) } ?? rowRect
            }
        }

        guard var visible = target else { return }
        visible = visible.insetBy(dx: -6, dy: -intercellSpacing.height)

        scrollView.contentView.scrollToVisible(visible)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        (scrollView as? GridScrollView)?.gridContainer?.syncHeaderScroll()
    }

    func selectAllData() {
        guard let coord = coordinator else { return }
        let rowCount = numberOfRows
        let colCount = coord.parent.columns.count

        // Never leave columns selected — that is what made only headers look active.
        selectColumnIndexes(IndexSet(), byExtendingSelection: false)

        guard rowCount > 0, colCount > 0 else {
            coord.selectionMode = .row
            coord.selectedCellRange = nil
            coord.dragAnchorCell = nil
            deselectAll(nil)
            coord.updateVisibleCellSelections()
            return
        }

        coord.selectionMode = .cell
        coord.dragAnchorCell = (row: 0, column: 0)
        coord.selectedCellRange = DataGridView.CellRange(
            row1: 0,
            col1: 0,
            row2: rowCount - 1,
            col2: colCount - 1
        )
        selectRowIndexes(IndexSet(integersIn: 0..<rowCount), byExtendingSelection: false)
        selectColumnIndexes(IndexSet(), byExtendingSelection: false)
        coord.updateVisibleCellSelections()
        window?.makeFirstResponder(self)
    }
    
    @objc func undo(_ sender: Any?) {
        NotificationCenter.default.post(name: .rollbackChanges, object: nil)
    }
    
    @objc func redo(_ sender: Any?) {
        // Redo is currently a no-op for grid
    }
    
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(undo(_:)) {
            return coordinator?.parent.stagedChanges.isEmpty == false
        }
        if menuItem.action == #selector(copy(_:)) {
            return true
        }
        return true
    }
    
    private var isDraggingDataCells = false
    private var isDraggingRowNumbers = false
    private var rowDragAnchor: Int? = nil
    
    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        
        let startPoint = convert(event.locationInWindow, from: nil)
        let clickedRowIndex = self.row(at: startPoint)
        let clickedColIndex = self.column(at: startPoint)
        let coord = coordinator
        
        // Double-click handling for inline editing
        if event.clickCount == 2 {
            if clickedRowIndex == -1 && startPoint.y >= 0 {
                onBlankAreaClicked?()
                return
            }
            if clickedRowIndex >= 0 && clickedColIndex >= 0 && clickedColIndex < tableColumns.count {
                let colId = tableColumns[clickedColIndex].identifier.rawValue
                if colId != "_row_num_" {
                    editCell(row: clickedRowIndex, column: clickedColIndex)
                    return
                }
            }
        }
        
        let isShift = event.modifierFlags.contains(.shift)
        let isCmd = event.modifierFlags.contains(.command)
        let colId = (clickedColIndex >= 0 && clickedColIndex < tableColumns.count) ? tableColumns[clickedColIndex].identifier.rawValue : ""
        
        // 1. Clicked on "#" (Row Number) -> SELECT ENTIRE ROW(S)
        if colId == "_row_num_" && clickedRowIndex >= 0 {
            isDraggingRowNumbers = true
            isDraggingDataCells = false
            coord?.selectionMode = .row
            coord?.selectedCellRange = nil
            coord?.dragAnchorCell = nil
            selectColumnIndexes(IndexSet(), byExtendingSelection: false)
            
            let anchorRow: Int
            if isShift {
                anchorRow = selectedRowIndexes.first ?? clickedRowIndex
                let lower = min(anchorRow, clickedRowIndex)
                let upper = max(anchorRow, clickedRowIndex)
                selectRowIndexes(IndexSet(integersIn: lower...upper), byExtendingSelection: false)
            } else if isCmd {
                anchorRow = clickedRowIndex
                var current = selectedRowIndexes
                if current.contains(clickedRowIndex) { current.remove(clickedRowIndex) } else { current.insert(clickedRowIndex) }
                selectRowIndexes(current, byExtendingSelection: false)
            } else {
                anchorRow = clickedRowIndex
                selectRowIndexes(IndexSet(integer: clickedRowIndex), byExtendingSelection: false)
            }
            rowDragAnchor = anchorRow
            coord?.updateVisibleCellSelections()
            return
        }
        
        // 2. Clicked on a Data Cell -> CELL SELECTION
        if clickedRowIndex >= 0, let dataColIndex = Int(colId) {
            isDraggingRowNumbers = false
            selectColumnIndexes(IndexSet(), byExtendingSelection: false)
            
            if isShift {
                // Extend the rectangular cell selection from the anchor cell.
                let anchor = coord?.dragAnchorCell
                    ?? coord?.selectedCellRange.map { (row: $0.minRow, column: $0.minCol) }
                    ?? (row: clickedRowIndex, column: dataColIndex)
                coord?.selectionMode = .cell
                if coord?.dragAnchorCell == nil {
                    coord?.dragAnchorCell = anchor
                }
                coord?.selectedCellRange = DataGridView.CellRange(
                    row1: anchor.row,
                    col1: anchor.column,
                    row2: clickedRowIndex,
                    col2: dataColIndex
                )
                let rowLower = min(anchor.row, clickedRowIndex)
                let rowUpper = max(anchor.row, clickedRowIndex)
                selectRowIndexes(IndexSet(integersIn: rowLower...rowUpper), byExtendingSelection: false)
                coord?.updateVisibleCellSelections()
                return
            }
            
            // Plain / Cmd click starts a new single-cell selection (drag to expand).
            isDraggingDataCells = true
            coord?.selectionMode = .cell
            coord?.dragAnchorCell = (row: clickedRowIndex, column: dataColIndex)
            coord?.selectedCellRange = DataGridView.CellRange(
                row1: clickedRowIndex,
                col1: dataColIndex,
                row2: clickedRowIndex,
                col2: dataColIndex
            )
            selectRowIndexes(IndexSet(integer: clickedRowIndex), byExtendingSelection: false)
            coord?.updateVisibleCellSelections()
            return
        }
        
        super.mouseDown(with: event)
        coord?.updateVisibleCellSelections()
    }
    
    override func mouseDragged(with event: NSEvent) {
        let currentPoint = convert(event.locationInWindow, from: nil)
        let coord = coordinator
        
        if isDraggingRowNumbers, let anchorRow = rowDragAnchor {
            let r = self.row(at: currentPoint)
            let clampedRow = r >= 0 ? r : (currentPoint.y < 0 ? 0 : numberOfRows - 1)
            let lower = min(anchorRow, clampedRow)
            let upper = max(anchorRow, clampedRow)
            selectRowIndexes(IndexSet(integersIn: lower...upper), byExtendingSelection: false)
            coord?.updateVisibleCellSelections()
            autoscroll(with: event)
            return
        }
        
        if isDraggingDataCells, let anchor = coord?.dragAnchorCell {
            let r = self.row(at: currentPoint)
            let c = self.column(at: currentPoint)
            
            let clampedRow = r >= 0 ? r : (currentPoint.y < 0 ? 0 : numberOfRows - 1)
            let clampedCol = c >= 0 ? c : (currentPoint.x < 0 ? 1 : numberOfColumns - 1)
            let dragColId = clampedCol < tableColumns.count ? tableColumns[clampedCol].identifier.rawValue : "0"
            let dragDataCol = Int(dragColId) ?? 0
            
            if clampedRow >= 0 {
                let newRange = DataGridView.CellRange(row1: anchor.row, col1: anchor.column, row2: clampedRow, col2: dragDataCol)
                if coord?.selectedCellRange != newRange {
                    coord?.selectedCellRange = newRange
                    let rowsIndexSet = IndexSet(integersIn: newRange.minRow...newRange.maxRow)
                    selectRowIndexes(rowsIndexSet, byExtendingSelection: false)
                    coord?.updateVisibleCellSelections()
                    autoscroll(with: event)
                }
            }
            return
        }
        
        super.mouseDragged(with: event)
    }
    
    override func mouseUp(with event: NSEvent) {
        isDraggingDataCells = false
        isDraggingRowNumbers = false
        rowDragAnchor = nil
        super.mouseUp(with: event)
    }
    
    override func menu(for event: NSEvent) -> NSMenu? {
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        let row = self.row(at: point)
        let col = self.column(at: point)

        // Always prefer the grid context menu (Copy as TSV/CSV/…).
        let gridMenu = self.menu
        
        guard row >= 0 && col >= 0 && col < tableColumns.count else {
            return gridMenu
        }
        
        let colId = tableColumns[col].identifier.rawValue
        guard let coord = coordinator else {
            return gridMenu
        }
        
        // 1. Right-clicked on row number column:
        if colId == "_row_num_" {
            if !selectedRowIndexes.contains(row) {
                coord.selectionMode = .row
                coord.selectedCellRange = nil
                selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
                selectColumnIndexes(IndexSet(), byExtendingSelection: false)
                coord.updateVisibleCellSelections()
            }
            return gridMenu
        }
        
        guard let dataCol = Int(colId) else { return gridMenu }
        
        // 2. Preserve active selections when right-clicking inside them
        if coord.selectionMode == .cell, let range = coord.selectedCellRange, range.contains(row: row, col: dataCol) {
            return gridMenu
        }
        
        if coord.selectionMode == .row && selectedRowIndexes.contains(row) {
            return gridMenu
        }
        
        if coord.selectionMode == .column && selectedColumnIndexes.contains(col) {
            return gridMenu
        }

        // Full-grid select-all can leave every row selected; keep it intact.
        if selectedRowIndexes.count == numberOfRows, numberOfRows > 0 {
            return gridMenu
        }
        
        // 3. Right-clicked outside current selection -> select this cell
        coord.selectionMode = .cell
        coord.dragAnchorCell = (row: row, column: dataCol)
        coord.selectedCellRange = DataGridView.CellRange(row1: row, col1: dataCol, row2: row, col2: dataCol)
        selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        selectColumnIndexes(IndexSet(), byExtendingSelection: false)
        coord.updateVisibleCellSelections()
        
        return gridMenu
    }

    override func keyDown(with event: NSEvent) {
        let coord = coordinator
        let isShift = event.modifierFlags.contains(.shift)
        let isCmd = event.modifierFlags.contains(.command)
        let isCtrl = event.modifierFlags.contains(.control)
        
        // Cmd + C -> Smart Copy
        if isCmd && !event.modifierFlags.contains(.option) && !isCtrl {
            if let chars = event.charactersIgnoringModifiers?.lowercased(), chars == "c" {
                coord?.copySelection()
                return
            }
        }
        
        // Cmd/Ctrl + A -> Select All data cells
        if (isCmd || isCtrl) && !isShift && !event.modifierFlags.contains(.option) {
            if let chars = event.charactersIgnoringModifiers?.lowercased(), chars == "a" {
                selectAllData()
                return
            }
        }
        
        // Cmd + Z -> Rollback staged changes
        if isCmd && !isShift && !event.modifierFlags.contains(.option) {
            if let chars = event.charactersIgnoringModifiers?.lowercased(), chars == "z" {
                NotificationCenter.default.post(name: .rollbackChanges, object: nil)
                return
            }
        }
        
        // Shift + Space -> Select Entire Row of active cell
        if event.keyCode == 49 && isShift {
            let activeRow = coord?.selectedCellRange?.minRow ?? (selectedRow >= 0 ? selectedRow : 0)
            if activeRow >= 0 && activeRow < numberOfRows {
                coord?.selectionMode = .row
                coord?.selectedCellRange = nil
                coord?.dragAnchorCell = nil
                selectColumnIndexes(IndexSet(), byExtendingSelection: false)
                selectRowIndexes(IndexSet(integer: activeRow), byExtendingSelection: false)
                coord?.updateVisibleCellSelections()
                return
            }
        }
        
        // Space -> Open Details Panel for selected row
        if event.keyCode == 49 && !isShift {
            if selectedRow >= 0 {
                coord?.openDetailsPanel()
                return
            }
        }
        
        // Return / Enter -> Edit selected cell if table is editable
        if event.keyCode == 36 { // Return
            if let coord = coord, coord.parent.isEditable, let range = coord.selectedCellRange {
                let cellRow = range.minRow
                let cellDataCol = range.minCol
                let tableCol = column(withIdentifier: NSUserInterfaceItemIdentifier(String(cellDataCol)))
                if tableCol >= 0 {
                    editCell(row: cellRow, column: tableCol)
                    return
                }
            }
        }
        
        let maxDataCols = (coord?.parent.columns.count ?? 1) - 1
        
        // Left Arrow
        if event.keyCode == 123 {
            if let coord = coord, let range = coord.selectedCellRange {
                if isShift {
                    let newMinCol = max(0, range.minCol - 1)
                    coord.selectedCellRange = DataGridView.CellRange(row1: range.minRow, col1: newMinCol, row2: range.maxRow, col2: range.maxCol)
                } else {
                    let nextCol = max(0, range.minCol - 1)
                    coord.selectedCellRange = DataGridView.CellRange(row1: range.minRow, col1: nextCol, row2: range.minRow, col2: nextCol)
                }
                coord.selectionMode = .cell
                coord.updateVisibleCellSelections()
                scrollActiveSelectionIntoView()
                return
            }
        }
        
        // Right Arrow
        if event.keyCode == 124 {
            if let coord = coord, let range = coord.selectedCellRange {
                if isShift {
                    let newMaxCol = min(maxDataCols, range.maxCol + 1)
                    coord.selectedCellRange = DataGridView.CellRange(row1: range.minRow, col1: range.minCol, row2: range.maxRow, col2: newMaxCol)
                } else {
                    let nextCol = min(maxDataCols, range.maxCol + 1)
                    coord.selectedCellRange = DataGridView.CellRange(row1: range.minRow, col1: nextCol, row2: range.minRow, col2: nextCol)
                }
                coord.selectionMode = .cell
                coord.updateVisibleCellSelections()
                scrollActiveSelectionIntoView()
                return
            }
        }
        
        // Esc -> Deselect all rows, columns, and cell range
        if event.keyCode == 53 { // Esc
            deselectAll(nil)
            selectColumnIndexes(IndexSet(), byExtendingSelection: false)
            coord?.selectedCellRange = nil
            coord?.dragAnchorCell = nil
            coord?.selectionMode = .cell
            coord?.updateVisibleCellSelections()
            return
        }
        
        // Cmd + Option shortcuts
        if isCmd && event.modifierFlags.contains(.option) {
            if let chars = event.charactersIgnoringModifiers?.lowercased() {
                if chars == "c" {
                    coord?.copyAllCSV()
                    return
                } else if chars == "j" {
                    coord?.copyAllJSON()
                    return
                }
            }
        }
        
        let isVerticalArrow = event.keyCode == 125 || event.keyCode == 126
        super.keyDown(with: event)
        
        // If Up/Down arrow was pressed in cell mode, update selectedCellRange
        if isVerticalArrow && coord?.selectionMode == .cell { // Down or Up
            if let coord = coord, let range = coord.selectedCellRange, selectedRow >= 0 {
                if isShift {
                    let anchor = coord.dragAnchorCell?.row ?? range.minRow
                    coord.selectedCellRange = DataGridView.CellRange(row1: anchor, col1: range.minCol, row2: selectedRow, col2: range.maxCol)
                } else {
                    coord.selectedCellRange = DataGridView.CellRange(row1: selectedRow, col1: range.minCol, row2: selectedRow, col2: range.minCol)
                    coord.dragAnchorCell = (row: selectedRow, column: range.minCol)
                }
                coord.updateVisibleCellSelections()
            }
        }

        if isVerticalArrow || event.keyCode == 123 || event.keyCode == 124 {
            scrollActiveSelectionIntoView()
        }
    }
}

private final class GridHeaderCornerView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor(AppTheme.backgroundTertiary).setFill()
        dirtyRect.intersection(bounds).fill()
    }
}
