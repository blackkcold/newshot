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

    static func columnWidth(
        header: String,
        unitSymbol: String?,
        cellTexts: [String]
    ) -> CGFloat {
        var widest = displayUnits(header) + (unitSymbol.map { displayUnits("· \($0)") + 6 } ?? 0)
        for text in cellTexts {
            widest = max(widest, displayUnits(text))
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
    /// for a missing cell).
    let displayText: String
    /// Raw editable text seeded into the field when editing begins.
    let editText: String
    let isMissing: Bool
    let isVerified: Bool
    let issue: TableCellIssue?
    let isConverted: Bool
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
                        isConverted: evidence.isConverted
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
                    if cell.isMissing || cell.issue != nil { subtotal += 1 }
                }
            }
        let displayColumns = columns.enumerated().map { index, column in
            let texts = rows.compactMap { row in
                index < row.cells.count ? row.cells[index].displayText : nil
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
}
