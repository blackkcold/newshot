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
        preserveLineBreaks: Bool = false,
        evidence: TablePixelEvidence? = nil,
        lines: [TableStructureLine] = []
    ) -> DocumentTableBuildResult? {
        if let geometry {
            return reconcile(
                snapshot: snapshot, geometry: geometry, engine: engine,
                preserveLineBreaks: preserveLineBreaks, evidence: evidence)
        }
        return direct(
            snapshot: snapshot, engine: engine,
            preserveLineBreaks: preserveLineBreaks, evidence: evidence, lines: lines)
    }

    // MARK: - Ruled-grid reconciliation

    private static func reconcile(
        snapshot: DocumentTableSnapshot,
        geometry: RuledGridGeometry,
        engine: TableStructureEngineDescriptor,
        preserveLineBreaks: Bool = false,
        evidence: TablePixelEvidence? = nil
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
        let rects = tableCells.map {
            TableSpanRect(
                row: $0.row, column: $0.column,
                rowSpan: $0.rowSpan, colSpan: $0.colSpan
            )
        }
        guard
            TableSpanArbiter.validateSemantics(
                rowCount: geometry.rowCount,
                columnCount: geometry.columnCount,
                rects: rects
            ).isValid
        else { return nil }
        _ = evidence
        return DocumentTableBuildResult(structure: structure, isComplete: isComplete)
    }

    // MARK: - Direct document structure

    private static func direct(
        snapshot: DocumentTableSnapshot,
        engine: TableStructureEngineDescriptor,
        preserveLineBreaks: Bool = false,
        evidence: TablePixelEvidence? = nil,
        lines: [TableStructureLine] = []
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
        let snapshotRects = snapshot.cells.map {
            TableSpanRect(
                row: $0.row, column: $0.column,
                rowSpan: $0.rowSpan, colSpan: $0.colSpan
            )
        }
        let inferenceLines =
            lines.isEmpty ? snapshot.cells.flatMap(snapshotLines) : lines
        let inferredGrid: BorderlessGridInferenceResult? = evidence.flatMap { evidence in
            try? BorderlessGridInference.infer(
                lines: inferenceLines,
                evidence: evidence,
                preserveLineBreaks: preserveLineBreaks
            )
        }
        let decision = TableSpanArbiter.resolveDocumentSpans(
            rowCount: snapshot.rowCount,
            columnCount: snapshot.columnCount,
            snapshotRects: snapshotRects,
            evidence: evidence,
            inferredGrid: inferredGrid
        )
        guard decision.semanticValidation.isValid else { return nil }
        var snapshotByRect: [TableSpanRect: DocumentTableCellSnapshot] = [:]
        for (index, cell) in snapshot.cells.enumerated() {
            snapshotByRect[snapshotRects[index]] = cell
        }
        let splitGrid = inferredGrid.flatMap { grid in
            grid.usedPixelEvidence && grid.rowCount == snapshot.rowCount
                && grid.columnCount == snapshot.columnCount ? grid : nil
        }
        let splitLines = splitSnapshotLines(
            snapshotByRect: snapshotByRect, grid: splitGrid
        )
        var tableCells: [TableStructureCell] = []
        tableCells.reserveCapacity(decision.resolutions.count)
        for resolution in decision.resolutions {
            let rect = resolution.rect
            if let exact = snapshotByRect[rect] {
                let lines = snapshotLines(exact).sorted { left, right in
                    if abs(left.rect.minY - right.rect.minY) > 0.004 {
                        return left.rect.minY < right.rect.minY
                    }
                    return left.rect.minX < right.rect.minX
                }
                let text =
                    lines.isEmpty
                    ? exact.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
                    : TableCellTextAssembler.assemble(
                        lines, preserveLineBreaks: preserveLineBreaks)
                let cellRect = usableRect(
                    exact.rect, cell: exact, snapshot: snapshot, tableRect: tableRect
                )
                let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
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
                        row: rect.row,
                        column: rect.column,
                        rowSpan: rect.rowSpan,
                        colSpan: rect.colSpan,
                        rect: cellRect,
                        text: text,
                        lines: lines,
                        confidence: confidence,
                        isExplicitlyEmpty: false
                    )
                )
                continue
            }
            let lines = (splitLines[rect] ?? []).sorted { left, right in
                if abs(left.rect.minY - right.rect.minY) > 0.004 {
                    return left.rect.minY < right.rect.minY
                }
                return left.rect.minX < right.rect.minX
            }
            let text = TableCellTextAssembler.assemble(lines, preserveLineBreaks: preserveLineBreaks)
            let total = lines.reduce(0) { $0 + $1.confidence }
            let confidence = lines.isEmpty ? 0 : Int((Double(total) / Double(lines.count)).rounded())
            let cellRect =
                splitGrid.map { splitSlotRect(rect, grid: $0) }
                ?? slotRect(
                    row: rect.row, column: rect.column,
                    snapshot: snapshot, tableRect: tableRect
                )
            tableCells.append(
                TableStructureCell(
                    row: rect.row,
                    column: rect.column,
                    rowSpan: rect.rowSpan,
                    colSpan: rect.colSpan,
                    rect: cellRect,
                    text: text,
                    lines: lines,
                    confidence: confidence,
                    isExplicitlyEmpty: false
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
        let resolvedRects = decision.resolutions.map(\.rect)
        guard
            TableSpanArbiter.validateSemantics(
                rowCount: snapshot.rowCount,
                columnCount: snapshot.columnCount,
                rects: resolvedRects
            ).isValid
        else { return nil }
        return DocumentTableBuildResult(structure: structure, isComplete: true)
    }

    private static func splitSnapshotLines(
        snapshotByRect: [TableSpanRect: DocumentTableCellSnapshot],
        grid: BorderlessGridInferenceResult?
    ) -> [TableSpanRect: [TableStructureLine]] {
        var result: [TableSpanRect: [TableStructureLine]] = [:]
        for (span, cell) in snapshotByRect where !span.isSingle {
            let anchor = TableSpanRect(row: span.row, column: span.column, rowSpan: 1, colSpan: 1)
            let lines = snapshotLines(cell)
            guard let grid, !cell.lines.isEmpty else {
                result[anchor] = lines
                continue
            }
            var slots: [(key: TableSpanRect, bounds: CGRect)] = []
            for row in span.row..<(span.row + span.rowSpan) {
                for column in span.column..<(span.column + span.colSpan) {
                    let slot = TableSpanRect(row: row, column: column, rowSpan: 1, colSpan: 1)
                    slots.append((slot, splitSlotRect(slot, grid: grid)))
                }
            }
            for line in lines {
                // Crossing or unlocated text stays at the original anchor.
                // Only a whole observed line can move; never split its text.
                let slot = slots.first { !line.rect.isEmpty && $0.bounds.contains(line.rect) }?.key
                result[slot ?? anchor, default: []].append(line)
            }
        }
        return result
    }

    private static func splitSlotRect(_ rect: TableSpanRect, grid: BorderlessGridInferenceResult) -> CGRect {
        let left = grid.columnEdges[rect.column]
        let top = grid.rowEdges[rect.row]
        return CGRect(
            x: left, y: top,
            width: grid.columnEdges[rect.column + rect.colSpan] - left,
            height: grid.rowEdges[rect.row + rect.rowSpan] - top
        )
    }

    private static func slotRect(
        row: Int,
        column: Int,
        snapshot: DocumentTableSnapshot,
        tableRect: CGRect?
    ) -> CGRect {
        let base = tableRect ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        return CGRect(
            x: base.minX + CGFloat(column) / CGFloat(snapshot.columnCount) * base.width,
            y: base.minY + CGFloat(row) / CGFloat(snapshot.rowCount) * base.height,
            width: base.width / CGFloat(snapshot.columnCount),
            height: base.height / CGFloat(snapshot.rowCount)
        )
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
