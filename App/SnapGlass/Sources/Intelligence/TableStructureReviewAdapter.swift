import CoreGraphics
import Foundation
import OCRCore

/// Result of adapting engine-neutral table structures into the review board's
/// column template, flat rows, and member metadata.
struct TableStructureReviewBuild {
    let template: ColumnTemplate
    let rows: [TableReviewRow]
    let members: [TableReviewMember]
}

/// Bridges `OCRCore.TableStructure` (logical cells with rowSpan/colSpan,
/// explicit empty cells, multi-line text) into `ReviewBoardModel`'s existing
/// column-indexed row model, keeping covered/empty metadata intact.
enum TableStructureReviewAdapter {
    /// 与引擎 hasLowConfidence 阈值一致；Vision 中文/长文本常见 50 仍视为可读。
    static let lowConfidenceThreshold = 40

    // swiftlint:disable:next function_body_length cyclomatic_complexity
    static func build(
        structures: [TableStructure],
        imageSizes: [CGSize] = []
    ) -> TableStructureReviewBuild? {
        guard let first = structures.first, first.isValid else { return nil }
        let columnCount = first.columnCount
        guard columnCount >= 1 else { return nil }
        let bands = columnBands(for: first, columnCount: columnCount)
        guard bands.count == columnCount else { return nil }

        let templateHeaderRow = first.headerRowIndex
        let columnNames = headerNames(
            structure: first,
            headerRow: templateHeaderRow,
            columnCount: columnCount
        )
        let columns = (0..<columnCount).map { columnIndex in
            TableColumn(
                name: columnNames[columnIndex],
                kind: inferKind(
                    structure: first,
                    headerRow: templateHeaderRow,
                    column: columnIndex
                ),
                band: bands[columnIndex]
            )
        }
        let headerBand = templateHeaderRow.flatMap {
            rowBand(for: first, row: $0, bands: bands)
        }
        var template = ColumnTemplate(
            columns: columns,
            headerBand: headerBand,
            originSize: imageSizes.first ?? CGSize(width: 1, height: 1)
        )
        template.markDuplicateNames()
        let templateHadHeader = templateHeaderRow != nil
        let expectedHeader = columns.map { TableText.normalizeHeader($0.name) }

        var collectedRows: [TableReviewRow] = []
        var collectedMembers: [TableReviewMember] = []
        for (memberIndex, structure) in structures.enumerated() {
            guard structure.isValid else { return nil }
            let revision = UInt64(memberIndex + 1)
            let memberHeader: Int?
            var headerFound = false
            var fit: ColumnTemplateFit = .headerMissing
            var warnings: [TableMemberWarning] = []
            if memberIndex == 0 {
                memberHeader = templateHeaderRow
                headerFound = templateHeaderRow != nil
                fit = headerFound ? .exact : .headerMissing
            } else if let found = matchingHeaderRow(
                in: structure,
                expected: expectedHeader,
                columnCount: columnCount
            ) {
                memberHeader = found
                headerFound = true
                fit = .exact
            } else {
                memberHeader = nil
                if templateHadHeader {
                    warnings.append(.headerMissing)
                }
            }

            var anchorIDs: [String: UUID] = [:]
            for cell in structure.cells {
                anchorIDs["\(cell.row):\(cell.column)"] = UUID()
            }
            let dataRowIndices = (0..<structure.rowCount).filter { $0 != memberHeader }
            let rowBounds = rowEdges(for: structure)
            var unmatchedCells = 0
            for rowIndex in dataRowIndices {
                let rowRect = rowRect(
                    structure: structure,
                    row: rowIndex,
                    bands: bands,
                    rowEdges: rowBounds
                )
                var cells: [TableCellEvidence] = []
                cells.reserveCapacity(columnCount)
                for columnIndex in 0..<columnCount {
                    if let source = structure.cell(coveringRow: rowIndex, column: columnIndex) {
                        let key = "\(source.row):\(source.column)"
                        if source.row == rowIndex, source.column == columnIndex,
                            columnIndex < columnCount
                        {
                            let id = anchorIDs[key] ?? UUID()
                            let rect = usableRect(
                                source.rect,
                                fallback: CGRect(
                                    x: bands[columnIndex].start,
                                    y: Double(rowRect.minY),
                                    width: bands[columnIndex].width,
                                    height: Double(rowRect.height)
                                ))
                            let state: TableCellState
                            if source.isExplicitlyEmpty {
                                state = .missing
                            } else {
                                var classified = ColumnTemplate.classify(
                                    text: source.text,
                                    column: columns[columnIndex],
                                    confidence: source.confidence,
                                    isUserEdit: false
                                )
                                if source.confidence < Self.lowConfidenceThreshold {
                                    switch classified {
                                    case .value, .text, .converted:
                                        classified = .needsReview(.lowConfidence(source.confidence))
                                    case .needsReview, .missing:
                                        break
                                    }
                                }
                                state = classified
                            }
                            cells.append(
                                TableCellEvidence(
                                    id: id,
                                    memberIndex: memberIndex,
                                    memberRevision: revision,
                                    rect: rect,
                                    original: source.text,
                                    state: state,
                                    confidence: source.confidence,
                                    rowSpan: source.rowSpan,
                                    colSpan: source.colSpan,
                                    isCoveredByMerge: false,
                                    anchorCellID: nil,
                                    isExplicitlyEmpty: source.isExplicitlyEmpty,
                                    lineRects: source.lines.map(\.rect)
                                )
                            )
                        } else {
                            cells.append(
                                TableCellEvidence(
                                    memberIndex: memberIndex,
                                    memberRevision: revision,
                                    rect: source.rect,
                                    original: "",
                                    state: .missing,
                                    confidence: 0,
                                    isCoveredByMerge: true,
                                    anchorCellID: anchorIDs[key]
                                )
                            )
                        }
                    } else {
                        unmatchedCells += 1
                        cells.append(
                            TableCellEvidence(
                                memberIndex: memberIndex,
                                memberRevision: revision,
                                rect: CGRect(
                                    x: bands[columnIndex].start,
                                    y: Double(rowRect.minY),
                                    width: bands[columnIndex].width,
                                    height: Double(rowRect.height)
                                ),
                                original: "",
                                state: .missing,
                                confidence: 0
                            )
                        )
                    }
                }
                let row = TableReviewRow(
                    id: UUID(),
                    memberIndex: memberIndex,
                    rowRect: rowRect,
                    cells: cells
                )
                collectedRows.append(row)
            }

            if unmatchedCells > 0 { warnings.append(.unmatchedCells(unmatchedCells)) }
            let lowConfidence =
                collectedRows
                .filter { $0.memberIndex == memberIndex }
                .flatMap(\.cells)
                .filter {
                    !$0.isCoveredByMerge && !$0.isExplicitlyEmpty
                        && $0.confidence < Self.lowConfidenceThreshold
                        && !$0.isVerified
                }
                .count
            if lowConfidence > 0 { warnings.append(.lowConfidenceCells(lowConfidence)) }
            collectedMembers.append(
                TableReviewMember(
                    id: memberIndex,
                    warnings: warnings,
                    headerFound: headerFound,
                    fit: fit,
                    rowCount: dataRowIndices.count
                )
            )
        }

        return TableStructureReviewBuild(
            template: template,
            rows: collectedRows,
            members: collectedMembers
        )
    }

    // MARK: - Column layout

    private static func columnBands(
        for structure: TableStructure,
        columnCount: Int
    ) -> [TableColumnBand] {
        if let edges = structure.columnEdges, edges.count == columnCount + 1 {
            let bands = zip(edges, edges.dropFirst()).map {
                TableColumnBand(start: max(0, min(1, $0)), end: max(0, min(1, $1)))
            }
            if isValidBands(bands) { return bands }
        }
        var starts = [CGFloat](repeating: .infinity, count: columnCount)
        var ends = [CGFloat](repeating: -.infinity, count: columnCount)
        for cell in structure.cells where cell.colSpan == 1 && cell.column < columnCount {
            starts[cell.column] = min(starts[cell.column], cell.rect.minX)
            ends[cell.column] = max(ends[cell.column], cell.rect.maxX)
        }
        if starts.allSatisfy({ $0.isFinite }) {
            var bands: [TableColumnBand] = []
            for column in 0..<columnCount {
                let bandStart = max(0, starts[column])
                let bandEnd = min(1, max(ends[column], bandStart + 0.006))
                bands.append(TableColumnBand(start: Double(bandStart), end: Double(bandEnd)))
            }
            if isValidBands(bands) { return bands }
        }
        let width = 1.0 / Double(columnCount)
        return (0..<columnCount).map { index in
            TableColumnBand(
                start: width * Double(index),
                end: width * Double(index + 1)
            )
        }
    }

    private static func isValidBands(_ bands: [TableColumnBand]) -> Bool {
        guard !bands.isEmpty else { return false }
        for (index, band) in bands.enumerated() {
            guard band.start >= 0, band.end <= 1.0001, band.width > 0.005 else { return false }
            if index > 0, band.start < bands[index - 1].end - 0.0001 { return false }
        }
        return true
    }

    private static func rowEdges(for structure: TableStructure) -> [Double]? {
        guard let edges = structure.rowEdges, edges.count == structure.rowCount + 1 else {
            return nil
        }
        for index in 1..<edges.count where edges[index] <= edges[index - 1] {
            return nil
        }
        return edges
    }

    private static func rowBand(
        for structure: TableStructure,
        row: Int,
        bands: [TableColumnBand]
    ) -> TableColumnBand? {
        if let edges = rowEdges(for: structure) {
            return TableColumnBand(start: edges[row], end: edges[row + 1])
        }
        let cells = structure.cells.filter { cell in
            row >= cell.row && row < cell.row + cell.rowSpan
        }
        guard let minY = cells.map(\.rect.minY).min(),
            let maxY = cells.map(\.rect.maxY).max(),
            maxY > minY
        else { return nil }
        return TableColumnBand(start: Double(minY), end: Double(maxY))
    }

    private static func rowRect(
        structure: TableStructure,
        row: Int,
        bands: [TableColumnBand],
        rowEdges: [Double]?
    ) -> CGRect {
        let tableStart = bands.first?.start ?? 0
        let tableEnd = bands.last?.end ?? 1
        if let rowEdges {
            let top = rowEdges[row]
            let bottom = rowEdges[row + 1]
            return CGRect(x: tableStart, y: top, width: tableEnd - tableStart, height: bottom - top)
        }
        let cells = structure.cells.filter { cell in
            row >= cell.row && row < cell.row + cell.rowSpan
        }
        let union = cells.reduce(CGRect.null) { $0.union($1.rect) }
        if !union.isNull, union.width > 0, union.height > 0 {
            return CGRect(x: tableStart, y: union.minY, width: tableEnd - tableStart, height: union.height)
        }
        let height = 1.0 / Double(max(1, structure.rowCount))
        return CGRect(
            x: tableStart,
            y: height * Double(row),
            width: tableEnd - tableStart,
            height: height
        )
    }

    private static func usableRect(_ rect: CGRect, fallback: CGRect) -> CGRect {
        rect.width > 0.0001 && rect.height > 0.0001 ? rect : fallback
    }

    // MARK: - Header and type inference

    private static func headerNames(
        structure: TableStructure,
        headerRow: Int?,
        columnCount: Int
    ) -> [String] {
        guard let headerRow else {
            return (0..<columnCount).map { AppLocalization.string("Column %d", $0 + 1) }
        }
        return (0..<columnCount).map { column in
            let text = structure.cell(coveringRow: headerRow, column: column)?.text ?? ""
            let flattened = text.split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            return flattened.isEmpty
                ? AppLocalization.string("Column %d", column + 1)
                : flattened
        }
    }

    private static func matchingHeaderRow(
        in structure: TableStructure,
        expected: [String],
        columnCount: Int
    ) -> Int? {
        guard !expected.isEmpty else { return nil }
        for row in 0..<structure.rowCount {
            var actual: [String] = []
            for column in 0..<columnCount {
                guard
                    let cell = structure.cell(coveringRow: row, column: column),
                    cell.row == row, cell.column == column,
                    cell.rowSpan == 1, cell.colSpan == 1
                else {
                    actual = []
                    break
                }
                let normalized = TableText.normalizeHeader(cell.text)
                guard !normalized.isEmpty else {
                    actual = []
                    break
                }
                actual.append(normalized)
            }
            if actual == expected { return row }
        }
        return nil
    }

    private static func inferKind(
        structure: TableStructure,
        headerRow: Int?,
        column: Int
    ) -> TableColumnKind {
        var readings = 0
        var numbers = 0
        var units: Set<String> = []
        for row in 0..<structure.rowCount where row != headerRow {
            guard let cell = structure.cell(coveringRow: row, column: column) else { continue }
            // Count each logical cell once: a merged anchor is returned for every
            // covered row/column and must not bias a column's numeric ratio.
            guard cell.row == row, cell.column == column else { continue }
            let text = cell.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, !cell.isExplicitlyEmpty else { continue }
            readings += 1
            guard case .number(_, let unit) = ColumnTemplate.readNumber(text) else { continue }
            // A title such as "3月-年会" starts with a number but its suffix is
            // descriptive text, not a unit; it must stay a text column.
            if let unit, !isPlausibleNumericUnit(unit) { continue }
            numbers += 1
            if let unit, let normalized = TableUnit.normalize(unit) {
                units.insert(normalized)
            }
        }
        guard readings > 0, Double(numbers) / Double(readings) >= TableLayout.numericColumnRatio
        else { return .text }
        let unit = units.count == 1 ? units.first : nil
        return .number(unit: unit)
    }

    private static func isPlausibleNumericUnit(_ raw: String) -> Bool {
        let unit = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !unit.isEmpty else { return true }
        if TableUnit.family(of: unit) != nil { return true }
        guard unit.count <= 3 else { return false }
        if unit.unicodeScalars.contains(where: {
            CharacterSet.punctuationCharacters.contains($0) || CharacterSet.symbols.contains($0)
        }) {
            return false
        }
        let cjkCount = unit.unicodeScalars.filter { $0.value >= 0x2E80 }.count
        return cjkCount <= 2
    }
}
