import AppKit
import CoreGraphics
import Foundation

extension ReviewBoardModel {
    // MARK: - Read-only accessors

    var inspectedCell: TableCellEvidence? {
        guard let id = inspection?.cellID else { return nil }
        return cell(for: id)
    }

    var canConvertInspected: Bool {
        guard let cell = inspectedCell else { return false }
        return cell.convertedToColumnUnit() != nil
    }

    func image(at index: Int) -> CGImage? {
        images.indices.contains(index) ? images[index] : nil
    }

    func thumbnail(at index: Int) -> CGImage? {
        thumbnails.indices.contains(index) ? thumbnails[index] : nil
    }

    func column(at index: Int) -> TableColumn? {
        guard let columns = template?.columns, columns.indices.contains(index) else { return nil }
        return columns[index]
    }

    func cell(for id: UUID) -> TableCellEvidence? {
        guard let location = locate(id) else { return nil }
        return rows[location.row].cells[location.cell]
    }

    /// 需要手工补列的情形：只有一列。无表头的多列表格已有自动列名，不催促补列。
    var needsManualColumns: Bool {
        guard let template else { return false }
        return template.columns.count <= 1
    }

    // MARK: - Close

    func close() {
        onClose()
    }

    /// 结束本组：清后果由宿主执行，这里只转发用户的明确确认。
    func endGroup() {
        onEnd()
    }

    // MARK: - Derived state

    var doubts: [TableReviewDoubt] {
        var result: [TableReviewDoubt] = []
        for row in rows {
            for (index, cell) in row.cells.enumerated() {
                guard let column = column(at: index) else { continue }
                if cell.isMissing {
                    result.append(
                        TableReviewDoubt(
                            id: cell.id,
                            memberIndex: row.memberIndex,
                            rowID: row.id,
                            columnName: column.name,
                            issue: nil,
                            isMissing: true
                        )
                    )
                } else if let issue = cell.issue {
                    result.append(
                        TableReviewDoubt(
                            id: cell.id,
                            memberIndex: row.memberIndex,
                            rowID: row.id,
                            columnName: column.name,
                            issue: issue,
                            isMissing: false
                        )
                    )
                }
            }
        }
        return result
    }

    // MARK: - Delivery

    func makePayload() -> TableClipboardPayload? {
        guard authorize(notify: false) else { return nil }
        guard let template else { return nil }
        return TableTransfer.payload(
            columns: template.columns,
            rows: rows,
            strict: isStrict,
            includeSource: includeSource
        )
    }

    func makeTSV() -> TableTSV? {
        makePayload()?.tsv
    }

    /// 本机已核对的草稿，只给对照面板本地显示，不随图片上传。
    func verifiedSummary() -> String? {
        guard let tsv = makeTSV(), !tsv.isEmpty else { return nil }
        guard tsv.text.count > 1_200 else { return tsv.text }
        return String(tsv.text.prefix(1_200))
    }

    func copyToPasteboard() {
        guard authorize() else { return }
        guard let payload = makePayload(), !payload.tsv.isEmpty else {
            setNotice(.nothingToExport)
            return
        }
        guard TableTransfer.copy(payload) else {
            setNotice(.nothingToExport)
            return
        }
        setNotice(.copied(rows: payload.tsv.rowCount, empty: payload.tsv.emptyCells))
    }

    func saveFile() {
        guard authorize() else { return }
        guard let tsv = makeTSV(), !tsv.isEmpty else {
            setNotice(.nothingToExport)
            return
        }
        let outcome = TableTransfer.saveOutcome(tsv) { [weak self] in
            guard let self else { return false }
            self.syncAuthorization()
            return self.isAuthorized
        }
        syncAuthorization()
        if let notice = TableAutomationSaveDecision.notice(
            for: outcome,
            authorized: isAuthorized
        ) {
            setNotice(notice)
        }
    }

    func dragProvider() -> NSItemProvider? {
        guard authorize(notify: false) else { return nil }
        guard let tsv = makeTSV(), !tsv.isEmpty else { return nil }
        return TableTransfer.itemProvider(tsv)
    }

    // MARK: - Selection payload

    func makeSelectionPayload(
        rowRange initialRows: ClosedRange<Int>,
        columnRange initialColumns: ClosedRange<Int>
    ) -> TableClipboardPayload? {
        guard authorize(notify: false) else { return nil }
        guard let template,
            template.columns.indices.contains(initialColumns.lowerBound),
            template.columns.indices.contains(initialColumns.upperBound),
            rows.indices.contains(initialRows.lowerBound),
            rows.indices.contains(initialRows.upperBound)
        else { return nil }
        // A programmatic selection (CLI/test/menu) may pass only a covered
        // slot; grow it until it contains whole merged cells so emitted
        // rowspan/colspan can never exceed the payload's grid.
        var rowRange = initialRows
        var columnRange = initialColumns
        var changed = true
        while changed {
            changed = false
            for rowIndex in rowRange {
                let row = rows[rowIndex]
                for cellIndex in columnRange where row.cells.indices.contains(cellIndex) {
                    let cell = row.cells[cellIndex]
                    if cell.isCoveredByMerge, let anchorID = cell.anchorCellID,
                        let anchor = locate(anchorID)
                    {
                        if anchor.cell < columnRange.lowerBound {
                            columnRange = anchor.cell...columnRange.upperBound
                            changed = true
                        }
                        if anchor.cell > columnRange.upperBound {
                            columnRange = columnRange.lowerBound...anchor.cell
                            changed = true
                        }
                        if anchor.row < rowRange.lowerBound {
                            rowRange = anchor.row...rowRange.upperBound
                            changed = true
                        }
                        if anchor.row > rowRange.upperBound {
                            rowRange = rowRange.lowerBound...anchor.row
                            changed = true
                        }
                    }
                    let rowEnd = rowIndex + max(cell.rowSpan, 1) - 1
                    let columnEnd = cellIndex + max(cell.colSpan, 1) - 1
                    if rowEnd > rowRange.upperBound {
                        rowRange = rowRange.lowerBound...min(rowEnd, rows.count - 1)
                        changed = true
                    }
                    if columnEnd > columnRange.upperBound {
                        columnRange = columnRange.lowerBound...min(columnEnd, template.columns.count - 1)
                        changed = true
                    }
                }
            }
        }
        let columns = Array(template.columns[columnRange])
        let selectedRows = rowRange.map { rowIndex -> TableReviewRow in
            let row = rows[rowIndex]
            let cells = Array(row.cells[columnRange])
            return TableReviewRow(
                id: row.id,
                memberIndex: row.memberIndex,
                rowRect: row.rowRect,
                cells: cells
            )
        }
        return TableTransfer.payload(
            columns: columns,
            rows: selectedRows,
            strict: isStrict,
            includeSource: includeSource
        )
    }
}
