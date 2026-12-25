// swiftlint:disable cyclomatic_complexity function_body_length
import CoreGraphics
import Foundation

/// Neutral snapshot of a table parsed from Apple Vision's macOS 26 document
/// observations. Kept independent of Vision types so reconciliation can be
/// unit tested without launching a Vision request.
struct DocumentTableCellSnapshot: Sendable, Equatable {
    let row: Int
    let column: Int
    let rowSpan: Int
    let colSpan: Int
    let rect: CGRect
    let lines: [TableStructureLine]
    let transcript: String

    init(
        row: Int,
        column: Int,
        rowSpan: Int = 1,
        colSpan: Int = 1,
        rect: CGRect,
        lines: [TableStructureLine],
        transcript: String
    ) {
        self.row = row
        self.column = column
        self.rowSpan = rowSpan
        self.colSpan = colSpan
        self.rect = rect
        self.lines = lines
        self.transcript = transcript
    }
}

/// Document table snapshot before converting to logical table structure.
struct DocumentTableSnapshot: Sendable, Equatable {
    let rowCount: Int
    let columnCount: Int
    let cells: [DocumentTableCellSnapshot]
    let tableRect: CGRect?

    init(
        rowCount: Int,
        columnCount: Int,
        cells: [DocumentTableCellSnapshot],
        tableRect: CGRect? = nil
    ) {
        self.rowCount = rowCount
        self.columnCount = columnCount
        self.cells = cells
        self.tableRect = tableRect
    }
}

/// Build result including whether every inked grid cell received text.
struct DocumentTableBuildResult: Sendable, Equatable {
    let structure: TableStructure
    let isComplete: Bool
}

/// Converts Apple document table snapshots into logical cells, reconciling
/// row/column spans with the ruled pixel grid whenever one is available.
enum DocumentTableStructureBuilder {
    static func build(
        snapshot: DocumentTableSnapshot,
        geometry: RuledGridGeometry?,
        engine: TableStructureEngineDescriptor = .macDocument,
        preserveLineBreaks: Bool = false
    ) -> DocumentTableBuildResult? {
        if let geometry {
            return reconcile(
                snapshot: snapshot, geometry: geometry, engine: engine,
                preserveLineBreaks: preserveLineBreaks)
        }
        return direct(
            snapshot: snapshot, engine: engine,
            preserveLineBreaks: preserveLineBreaks)
    }

    // MARK: - Ruled-grid reconciliation

    private static func reconcile(
        snapshot: DocumentTableSnapshot,
        geometry: RuledGridGeometry,
        engine: TableStructureEngineDescriptor,
        preserveLineBreaks: Bool = false
    ) -> DocumentTableBuildResult? {
        guard snapshot.rowCount == geometry.rowCount,
            snapshot.columnCount == geometry.columnCount
        else { return nil }

        var collected = [[DocumentTableCellSnapshot]](
            repeating: [],
            count: geometry.cells.count
        )
        for cell in snapshot.cells {
            guard
                let index = geometry.cells.firstIndex(where: {
                    $0.covers(row: cell.row, column: cell.column)
                })
            else { return nil }
            collected[index].append(cell)
        }

        var tableCells: [TableStructureCell] = []
        tableCells.reserveCapacity(geometry.cells.count)
        var isComplete = true
        var hasLowConfidence = false
        for (index, gridCell) in geometry.cells.enumerated() {
            let mapped = collected[index]
            var lines = mapped.flatMap(snapshotLines).sorted { left, right in
                if abs(left.rect.minY - right.rect.minY) > 0.004 {
                    return left.rect.minY < right.rect.minY
                }
                return left.rect.minX < right.rect.minX
            }
            if lines.isEmpty {
                let transcripts = mapped.compactMap { cell -> String? in
                    let text = cell.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
                    return text.isEmpty ? nil : text
                }
                if !transcripts.isEmpty {
                    lines = [
                        TableStructureLine(
                            text: transcripts.joined(separator: "\n"),
                            rect: gridCell.rect,
                            confidence: 80
                        )
                    ]
                }
            }
            let text =
                lines.isEmpty
                ? ""
                : TableCellTextAssembler.assemble(
                    lines, preserveLineBreaks: preserveLineBreaks)
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let explicitEmpty = trimmed.isEmpty && !gridCell.hasInk
            if gridCell.hasInk, trimmed.isEmpty {
                isComplete = false
            }
            let confidence: Int
            if explicitEmpty {
                confidence = 100
            } else if lines.isEmpty {
                confidence = 0
            } else {
                let total = lines.reduce(0) { $0 + $1.confidence }
                confidence = Int((Double(total) / Double(lines.count)).rounded())
            }
            if !explicitEmpty, confidence < 40 { hasLowConfidence = true }
            tableCells.append(
                TableStructureCell(
                    row: gridCell.row,
                    column: gridCell.column,
                    rowSpan: gridCell.rowSpan,
                    colSpan: gridCell.colSpan,
                    rect: gridCell.rect,
                    text: text,
                    lines: lines,
                    confidence: confidence,
                    isExplicitlyEmpty: explicitEmpty
                )
            )
        }

        var warnings = geometry.warnings
        if !isComplete || hasLowConfidence { warnings.append(.lowConfidence) }
        var structure = TableStructure(
            rowCount: geometry.rowCount,
            columnCount: geometry.columnCount,
            cells: tableCells,
            headerRowIndex: nil,
            columnEdges: geometry.columnEdges,
            rowEdges: geometry.rowEdges,
            engine: engine,
            warnings: warnings,
            tableRect: snapshot.tableRect
        )
        structure.headerRowIndex = TableStructureHeuristics.inferHeaderRowIndex(in: structure)
        guard structure.isValid else { return nil }
        return DocumentTableBuildResult(structure: structure, isComplete: isComplete)
    }

    // MARK: - Direct document structure

    private static func direct(
        snapshot: DocumentTableSnapshot,
        engine: TableStructureEngineDescriptor,
        preserveLineBreaks: Bool = false
    ) -> DocumentTableBuildResult? {
        guard snapshot.rowCount > 0, snapshot.columnCount > 0 else { return nil }
        var occupied = Set<Int>()
        for cell in snapshot.cells {
            guard cell.row >= 0, cell.column >= 0, cell.rowSpan > 0, cell.colSpan > 0,
                cell.row + cell.rowSpan <= snapshot.rowCount,
                cell.column + cell.colSpan <= snapshot.columnCount
            else { return nil }
            for row in cell.row..<(cell.row + cell.rowSpan) {
                for column in cell.column..<(cell.column + cell.colSpan) {
                    guard occupied.insert(row * snapshot.columnCount + column).inserted else {
                        return nil
                    }
                }
            }
        }
        guard occupied.count == snapshot.rowCount * snapshot.columnCount else { return nil }

        let tableRect = normalizedTableRect(snapshot.tableRect)
        var tableCells: [TableStructureCell] = []
        for cell in snapshot.cells {
            let lines = snapshotLines(cell).sorted { left, right in
                if abs(left.rect.minY - right.rect.minY) > 0.004 {
                    return left.rect.minY < right.rect.minY
                }
                return left.rect.minX < right.rect.minX
            }
            let text =
                lines.isEmpty
                ? cell.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
                : TableCellTextAssembler.assemble(
                    lines, preserveLineBreaks: preserveLineBreaks)
            let rect = usableRect(cell.rect, cell: cell, snapshot: snapshot, tableRect: tableRect)
            let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
            // Direct document snapshots have no pixel-ink evidence, so an empty
            // result must remain unread/low-confidence rather than "explicitly empty".
            let explicitEmpty = false
            let confidence: Int
            if trimmedText.isEmpty {
                confidence = 0
            } else if lines.isEmpty {
                confidence = 80
            } else {
                let total = lines.reduce(0) { $0 + $1.confidence }
                confidence = Int((Double(total) / Double(lines.count)).rounded())
            }
            tableCells.append(
                TableStructureCell(
                    row: cell.row,
                    column: cell.column,
                    rowSpan: cell.rowSpan,
                    colSpan: cell.colSpan,
                    rect: rect,
                    text: text,
                    lines: lines,
                    confidence: confidence,
                    isExplicitlyEmpty: explicitEmpty
                )
            )
        }

        var structure = TableStructure(
            rowCount: snapshot.rowCount,
            columnCount: snapshot.columnCount,
            cells: tableCells,
            headerRowIndex: nil,
            engine: engine,
            tableRect: tableRect
        )
        structure.headerRowIndex = TableStructureHeuristics.inferHeaderRowIndex(in: structure)
        guard structure.isValid else { return nil }
        return DocumentTableBuildResult(structure: structure, isComplete: true)
    }

    private static func snapshotLines(_ cell: DocumentTableCellSnapshot) -> [TableStructureLine] {
        let lines = cell.lines.compactMap { line -> TableStructureLine? in
            let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return TableStructureLine(text: text, rect: line.rect, confidence: line.confidence)
        }
        if !lines.isEmpty { return lines }
        let transcript = cell.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !transcript.isEmpty else { return [] }
        return [
            TableStructureLine(
                text: transcript,
                rect: cell.rect.width > 0 && cell.rect.height > 0
                    ? cell.rect
                    : CGRect(
                        x: 0, y: 0, width: 1, height: 1
                    ),
                confidence: 80
            )
        ]
    }

    private static func normalizedTableRect(_ rect: CGRect?) -> CGRect? {
        guard let rect, rect.width > 0, rect.height > 0 else { return nil }
        return rect
    }

    private static func usableRect(
        _ raw: CGRect,
        cell: DocumentTableCellSnapshot,
        snapshot: DocumentTableSnapshot,
        tableRect: CGRect?
    ) -> CGRect {
        if raw.width > 0.0001, raw.height > 0.0001 { return raw }
        let base = tableRect ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        return CGRect(
            x: base.minX + CGFloat(cell.column) / CGFloat(snapshot.columnCount) * base.width,
            y: base.minY + CGFloat(cell.row) / CGFloat(snapshot.rowCount) * base.height,
            width: CGFloat(cell.colSpan) / CGFloat(snapshot.columnCount) * base.width,
            height: CGFloat(cell.rowSpan) / CGFloat(snapshot.rowCount) * base.height
        )
    }
}
// swiftlint:enable cyclomatic_complexity function_body_length
