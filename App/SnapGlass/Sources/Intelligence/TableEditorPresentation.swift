// swiftlint:disable identifier_name
import CoreGraphics
import Foundation

/// Computes stable column widths and row metrics for the editable table.
/// Header and data cells share the same column width, so tests can assert
/// exact alignment without rendering a window.
enum TableGridLayout {
    static let sourceColumnWidth: CGFloat = 44
    static let minimumColumnWidth: CGFloat = 88
    static let maximumColumnWidth: CGFloat = 220
    static let headerHeight: CGFloat = 30
    static let rowHeight: CGFloat = 30
    static let horizontalPadding: CGFloat = 16
    static let statusDotAllowance: CGFloat = 10
    static let lineHeight: CGFloat = 17
    static let verticalPadding: CGFloat = 8
    static let maximumVisibleLines = 4

    static func columnWidth(
        header: String,
        unitSymbol: String?,
        cellTexts: [String]
    ) -> CGFloat {
        var widest = displayUnits(header) + (unitSymbol.map { displayUnits("· \($0)") + 6 } ?? 0)
        for text in cellTexts {
            for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
                widest = max(widest, displayUnits(String(line)))
            }
        }
        let raw = CGFloat(widest) * 7.2 + horizontalPadding + statusDotAllowance
        return min(max(ceil(raw), minimumColumnWidth), maximumColumnWidth)
    }

    /// Approximate rendered width in "Latin character" units; CJK glyphs count
    /// as two. Deterministic and independent of system fonts.
    static func displayUnits(_ text: String) -> Int {
        text.reduce(into: 0) { count, scalar in
            count += scalar.unicodeScalars.contains { $0.value >= 0x2E80 } ? 2 : 1
        }
    }

    /// Estimates a row height for multi-line cell text, capped at a small
    /// number of visible lines so a wrapped URL cannot blow up the panel.
    static func rowHeight(for texts: [String], columnWidth: CGFloat) -> CGFloat {
        var maxLines = 1
        for text in texts {
            maxLines = max(maxLines, visibleLineCount(for: text, columnWidth: columnWidth))
        }
        let height = CGFloat(maxLines) * lineHeight + verticalPadding
        return max(rowHeight, height)
    }

    static func visibleLineCount(for text: String, columnWidth: CGFloat) -> Int {
        let usable = max(columnWidth - horizontalPadding, 20)
        let unitsPerLine = max(1, Int(floor(usable / 7.2)))
        var lines = 0
        for segment in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let units = displayUnits(String(segment))
            lines += max(1, Int(ceil(Double(max(1, units)) / Double(unitsPerLine))))
        }
        return min(max(1, lines), maximumVisibleLines)
    }
}

struct TableEditorColumn: Identifiable, Equatable {
    let id: UUID
    let name: String
    let unitSymbol: String?
    let width: CGFloat
}

struct TableEditorCell: Identifiable, Equatable {
    let id: UUID
    /// Read-only display text (formatted number, conversion expression, dash
    /// for a missing cell, empty for a real empty/covered slot).
    let displayText: String
    /// Raw editable text seeded into the field when editing begins.
    let editText: String
    let isMissing: Bool
    let isVerified: Bool
    let issue: TableCellIssue?
    let isConverted: Bool
    let rowSpan: Int
    let colSpan: Int
    let isCovered: Bool
    let isExplicitlyEmpty: Bool

    init(
        id: UUID,
        displayText: String,
        editText: String,
        isMissing: Bool,
        isVerified: Bool,
        issue: TableCellIssue?,
        isConverted: Bool,
        rowSpan: Int = 1,
        colSpan: Int = 1,
        isCovered: Bool = false,
        isExplicitlyEmpty: Bool = false
    ) {
        self.id = id
        self.displayText = displayText
        self.editText = editText
        self.isMissing = isMissing
        self.isVerified = isVerified
        self.issue = issue
        self.isConverted = isConverted
        self.rowSpan = rowSpan
        self.colSpan = colSpan
        self.isCovered = isCovered
        self.isExplicitlyEmpty = isExplicitlyEmpty
    }
}

struct TableEditorRow: Identifiable, Equatable {
    let id: UUID
    /// 1-based source image number, matching `TableTransfer`'s Source column.
    let sourceNumber: Int
    let memberIndex: Int
    let cells: [TableEditorCell]
}

struct TableEditorSnapshot: Equatable {
    let columns: [TableEditorColumn]
    let rows: [TableEditorRow]
    let unresolvedCount: Int
    let isStrict: Bool
    let includeSource: Bool

    var rowCount: Int { rows.count }
    var columnCount: Int { columns.count }

    func cell(atRow rowIndex: Int, column columnIndex: Int) -> TableEditorCell? {
        guard rows.indices.contains(rowIndex), rows[rowIndex].cells.indices.contains(columnIndex)
        else { return nil }
        return rows[rowIndex].cells[columnIndex]
    }
}

/// Pure projection from model data to display cells. Both the inline table
/// card and the full review board read from this same definition.
enum TableEditorProjection {
    static func snapshot(
        columns: [TableColumn],
        rows: [TableReviewRow],
        unresolvedCount: Int? = nil,
        isStrict: Bool,
        includeSource: Bool
    ) -> TableEditorSnapshot? {
        guard !columns.isEmpty else { return nil }
        let displayRows: [TableEditorRow] = rows.map { row in
            let sourceNumber = row.memberIndex + 1
            let cells = columns.indices.map { columnIndex in
                if columnIndex < row.cells.count {
                    let evidence = row.cells[columnIndex]
                    return TableEditorCell(
                        id: evidence.id,
                        displayText: evidence.displayText,
                        editText: evidence.effectiveText,
                        isMissing: evidence.isMissing,
                        isVerified: evidence.isVerified,
                        issue: evidence.issue,
                        isConverted: evidence.isConverted,
                        rowSpan: evidence.rowSpan,
                        colSpan: evidence.colSpan,
                        isCovered: evidence.isCoveredByMerge,
                        isExplicitlyEmpty: evidence.isExplicitlyEmpty
                    )
                }
                return TableEditorCell(
                    id: row.id,
                    displayText: "—",
                    editText: "",
                    isMissing: true,
                    isVerified: false,
                    issue: nil,
                    isConverted: false
                )
            }
            return TableEditorRow(
                id: row.id,
                sourceNumber: sourceNumber,
                memberIndex: row.memberIndex,
                cells: cells
            )
        }
        let unresolved =
            unresolvedCount
            ?? rows.reduce(into: 0) { total, row in
                total += columns.enumerated().reduce(into: 0) { subtotal, element in
                    guard element.offset < row.cells.count else { return }
                    let cell = row.cells[element.offset]
                    guard !cell.isCoveredByMerge, !cell.isExplicitlyEmpty else { return }
                    if cell.isMissing || cell.issue != nil { subtotal += 1 }
                }
            }
        let displayColumns = columns.enumerated().map { index, column in
            let texts = rows.compactMap { row -> String? in
                guard index < row.cells.count else { return nil }
                let cell = row.cells[index]
                guard !cell.isCoveredByMerge, !cell.isExplicitlyEmpty else { return nil }
                return cell.displayText
            }
            return TableEditorColumn(
                id: column.id,
                name: column.name,
                unitSymbol: column.kind.unitSymbol,
                width: TableGridLayout.columnWidth(
                    header: column.name,
                    unitSymbol: column.kind.unitSymbol,
                    cellTexts: texts
                )
            )
        }
        return TableEditorSnapshot(
            columns: displayColumns,
            rows: displayRows,
            unresolvedCount: unresolved,
            isStrict: isStrict,
            includeSource: includeSource
        )
    }

    @MainActor
    static func snapshot(model: ReviewBoardModel) -> TableEditorSnapshot? {
        guard let columns = model.template?.columns else { return nil }
        return snapshot(
            columns: columns,
            rows: model.rows,
            unresolvedCount: model.doubts.count,
            isStrict: model.isStrict,
            includeSource: model.includeSource
        )
    }
}

/// One rendered logical cell frame, including its span and absolute position.
struct TableGridCellFrame: Identifiable, Equatable {
    let cellID: UUID
    let row: Int
    let column: Int
    let rowSpan: Int
    let colSpan: Int
    let x: CGFloat
    let y: CGFloat
    let width: CGFloat
    let height: CGFloat

    var id: UUID { cellID }
}

/// Pure frame layout for both the read-only review grid and the editable
/// inline grid. Covered cells are skipped; merged anchors use the union frame.
struct TableGridFrame: Equatable {
    let sourceColumnWidth: CGFloat
    let totalWidth: CGFloat
    let columnWidths: [CGFloat]
    let columnOffsets: [CGFloat]
    let rowHeights: [CGFloat]
    let rowOffsets: [CGFloat]
    let dataHeight: CGFloat
    let cells: [TableGridCellFrame]
}

enum TableGridLayoutEngine {
    // swiftlint:disable:next function_body_length
    static func frame(for snapshot: TableEditorSnapshot) -> TableGridFrame {
        let sourceWidth = TableGridLayout.sourceColumnWidth
        let columnWidths = snapshot.columns.map(\.width)
        let rowCount = snapshot.rows.count
        let columnCount = snapshot.columns.count
        var columnOffsets: [CGFloat] = []
        var x = sourceWidth
        for width in columnWidths {
            columnOffsets.append(x)
            x += width
        }
        let totalWidth = x

        var rowHeights = [CGFloat](repeating: TableGridLayout.rowHeight, count: rowCount)
        func widthFor(row: TableEditorRow, column: Int, span: Int) -> CGFloat {
            guard column < columnWidths.count else { return TableGridLayout.minimumColumnWidth }
            let upper = min(columnWidths.count, column + max(1, span))
            return columnWidths[column..<upper].reduce(0, +)
        }
        func heightFor(lines: Int, minimum: CGFloat) -> CGFloat {
            max(minimum, CGFloat(lines) * TableGridLayout.lineHeight + TableGridLayout.verticalPadding)
        }
        for (rowIndex, row) in snapshot.rows.enumerated() {
            for (columnIndex, cell) in row.cells.enumerated()
            where !cell.isCovered && cell.rowSpan <= 1 && columnIndex < columnCount {
                let width = widthFor(row: row, column: columnIndex, span: cell.colSpan)
                let lines = TableGridLayout.visibleLineCount(
                    for: cell.displayText,
                    columnWidth: width
                )
                rowHeights[rowIndex] = max(
                    rowHeights[rowIndex],
                    heightFor(lines: lines, minimum: TableGridLayout.rowHeight)
                )
            }
        }

        struct MultiRowRequest {
            let row: Int
            let column: Int
            let rowSpan: Int
            let colSpan: Int
            let lines: Int
        }
        var multiRequests: [MultiRowRequest] = []
        for (rowIndex, row) in snapshot.rows.enumerated() {
            for (columnIndex, cell) in row.cells.enumerated()
            where !cell.isCovered && cell.rowSpan > 1 && columnIndex < columnCount {
                let width = widthFor(row: row, column: columnIndex, span: cell.colSpan)
                let lines = TableGridLayout.visibleLineCount(
                    for: cell.displayText,
                    columnWidth: width
                )
                multiRequests.append(
                    MultiRowRequest(
                        row: rowIndex,
                        column: columnIndex,
                        rowSpan: cell.rowSpan,
                        colSpan: cell.colSpan,
                        lines: lines
                    )
                )
            }
        }
        for request in multiRequests {
            let upper = min(rowCount, request.row + request.rowSpan)
            guard upper > request.row else { continue }
            let count = upper - request.row
            let available = rowHeights[request.row..<upper].reduce(0, +)
            let desired = heightFor(lines: request.lines, minimum: TableGridLayout.rowHeight)
            if desired > available {
                let share = (desired - available) / CGFloat(count)
                for rowIndex in request.row..<upper {
                    rowHeights[rowIndex] += share
                }
            }
        }

        var rowOffsets: [CGFloat] = []
        var y: CGFloat = 0
        for height in rowHeights {
            rowOffsets.append(y)
            y += height
        }
        let dataHeight = y

        var frames: [TableGridCellFrame] = []
        for (rowIndex, row) in snapshot.rows.enumerated() {
            for (columnIndex, cell) in row.cells.enumerated()
            where !cell.isCovered && columnIndex < columnCount {
                let colSpan = max(1, min(cell.colSpan, columnCount - columnIndex))
                let rowSpan = max(1, min(cell.rowSpan, rowCount - rowIndex))
                let x = columnOffsets[columnIndex]
                let width = columnWidths[columnIndex..<(columnIndex + colSpan)].reduce(0, +)
                let height = rowHeights[rowIndex..<(rowIndex + rowSpan)].reduce(0, +)
                frames.append(
                    TableGridCellFrame(
                        cellID: cell.id,
                        row: rowIndex,
                        column: columnIndex,
                        rowSpan: rowSpan,
                        colSpan: colSpan,
                        x: x,
                        y: rowOffsets[rowIndex],
                        width: width,
                        height: height
                    )
                )
            }
        }
        return TableGridFrame(
            sourceColumnWidth: sourceWidth,
            totalWidth: totalWidth,
            columnWidths: columnWidths,
            columnOffsets: columnOffsets,
            rowHeights: rowHeights,
            rowOffsets: rowOffsets,
            dataHeight: dataHeight,
            cells: frames
        )
    }
}

/// Pure selection math for the 2D table grid. Ranges are inclusive and
/// clamped to the currently available rows/columns.
struct TableEditorSelection: Equatable {
    var anchorRow: Int
    var anchorColumn: Int
    var focusRow: Int
    var focusColumn: Int

    // swiftlint:disable:next function_parameter_count
    static func clampedRange(
        anchorRow: Int,
        anchorColumn: Int,
        focusRow: Int,
        focusColumn: Int,
        rowCount: Int,
        columnCount: Int
    ) -> (rows: ClosedRange<Int>, columns: ClosedRange<Int>)? {
        guard rowCount > 0, columnCount > 0 else { return nil }
        let minRow = min(max(0, min(anchorRow, focusRow)), rowCount - 1)
        let maxRow = min(max(0, max(anchorRow, focusRow)), rowCount - 1)
        let minColumn = min(max(0, min(anchorColumn, focusColumn)), columnCount - 1)
        let maxColumn = min(max(0, max(anchorColumn, focusColumn)), columnCount - 1)
        guard minRow <= maxRow, minColumn <= maxColumn else { return nil }
        return (minRow...maxRow, minColumn...maxColumn)
    }

    static func slice(
        columns: [TableColumn],
        rows: [[TableCellEvidence]],
        rowRange: ClosedRange<Int>,
        columnRange: ClosedRange<Int>
    ) -> (columns: [TableColumn], rows: [[TableCellEvidence]]) {
        let selectedColumns = Array(columns[columnRange])
        let selectedRows: [[TableCellEvidence]] = rowRange.compactMap { rowIndex in
            guard rows.indices.contains(rowIndex) else { return nil }
            let cells = rows[rowIndex]
            guard cells.indices.contains(columnRange.lowerBound) else { return [] }
            let upper = min(columnRange.upperBound, cells.count - 1)
            guard upper >= columnRange.lowerBound else { return [] }
            return Array(cells[columnRange.lowerBound...upper])
        }
        return (selectedColumns, selectedRows)
    }

    /// Expands a rectangular selection so every merged cell touching it is
    /// included whole, matching spreadsheet selection semantics.
    static func expandedRange(
        anchorRow: Int,
        anchorColumn: Int,
        focusRow: Int,
        focusColumn: Int,
        snapshot: TableEditorSnapshot
    ) -> (rows: ClosedRange<Int>, columns: ClosedRange<Int>)? {
        guard
            let initial = clampedRange(
                anchorRow: anchorRow,
                anchorColumn: anchorColumn,
                focusRow: focusRow,
                focusColumn: focusColumn,
                rowCount: snapshot.rowCount,
                columnCount: snapshot.columnCount
            )
        else { return nil }
        var rows = initial.rows
        var columns = initial.columns
        var changed = true
        while changed {
            changed = false
            for (rowIndex, row) in snapshot.rows.enumerated() {
                for (columnIndex, cell) in row.cells.enumerated() where !cell.isCovered {
                    let cellRows =
                        rowIndex...(min(snapshot.rowCount - 1, rowIndex + max(1, cell.rowSpan) - 1))
                    let cellColumns =
                        columnIndex...(min(snapshot.columnCount - 1, columnIndex + max(1, cell.colSpan) - 1))
                    if cellRows.overlaps(rows) && cellColumns.overlaps(columns) {
                        let newRowsLower = min(rows.lowerBound, cellRows.lowerBound)
                        let newRowsUpper = max(rows.upperBound, cellRows.upperBound)
                        let newColumnsLower = min(columns.lowerBound, cellColumns.lowerBound)
                        let newColumnsUpper = max(columns.upperBound, cellColumns.upperBound)
                        let newRows = newRowsLower...newRowsUpper
                        let newColumns = newColumnsLower...newColumnsUpper
                        if newRows != rows || newColumns != columns {
                            rows = newRows
                            columns = newColumns
                            changed = true
                        }
                    }
                }
            }
        }
        return (rows, columns)
    }
}
// swiftlint:enable identifier_name
