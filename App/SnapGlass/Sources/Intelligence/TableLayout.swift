import CoreGraphics
import Foundation
import OCRCore

/// 一行 OCR 文本，换成左上角原点的归一化矩形和整数置信度。
struct TableTextLine: Sendable, Equatable {
    let text: String
    let rect: CGRect
    let confidence: Int
}

/// 表格的一行：整行矩形 + 按横向间隙切开的单元格。
struct TableRowGroup: Sendable, Equatable {
    let index: Int
    let rect: CGRect
    let cells: [TableTextLine]
}

/// 用模板取一张图的结果，带该成员自己的告警。
struct TableMemberTable: Sendable, Equatable {
    let headerFound: Bool
    let headerNames: [String]
    let fit: ColumnTemplateFit
    let offset: Double
    let warnings: [TableMemberWarning]
    let rows: [[TableCellEvidence]]
}

/// 单个成员的告警。界面按条列出，不隐藏、也不自动补值。
enum TableMemberWarning: Sendable, Equatable {
    case headerMissing
    case headerMismatch([String])
    case unmatchedCells(Int)
    case lowConfidenceCells(Int)
}

/// 表头识别的中间结果。
private struct MemberHeader {
    let found: Bool
    let names: [String]
    let offset: Double
    let dataRows: [TableRowGroup]
    let warnings: [TableMemberWarning]
}

/// 一行分格的结果。
private struct AssignedCells {
    let cells: [TableCellEvidence]
    let matched: Bool
    let lowConfidence: Int
}

/// 从 OCR 文本行还原「行 / 列 / 格子」。
///
/// 只做几何：按纵向重叠分行，按横向间隙分格，再按列位把格子分给列。
/// 表头必须与模板同名同序才算自动复用；偏移超过 3% 或表头缺失都停下来说清楚，
/// 不靠拉伸或猜测把缺的表头补齐。
enum TableLayout {
    /// 同一行的判定：纵向重叠至少占较矮者的一半。
    static let minimumRowOverlap: CGFloat = 0.5
    /// 同一行的相邻片段：间隙小于字高的 0.55 视为同一格。
    static let mergeGapRatio: CGFloat = 0.55
    /// 一个片段的横向重叠达到较窄者的 50% 才归入该列。
    static let columnAssignOverlap: Double = 0.5
    /// 数值列的判定比例：数据格里至少 60% 能按严格规则读出数字。
    static let numericColumnRatio = 0.6

    // MARK: - OCR 结果

    /// 把 `OCRResult` 的归一化文本行换成左上角原点的矩形。
    static func lines(from result: OCRResult) -> [TableTextLine] {
        result.observations.compactMap { line in
            let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            let box = line.boundingBox
            let rect = CGRect(
                x: box.minX,
                y: 1 - box.maxY,
                width: box.width,
                height: box.height
            )
            guard rect.width > 0, rect.height > 0 else { return nil }
            return TableTextLine(
                text: text,
                rect: rect,
                confidence: Int((line.confidence * 100).rounded())
            )
        }
    }

    // MARK: - 行与格

    /// 分行，再把每一行按横向间隙切成单元格。
    static func rows(from lines: [TableTextLine]) -> [TableRowGroup] {
        let sorted = lines.sorted { left, right in
            if abs(left.rect.minY - right.rect.minY) > 0.004 {
                return left.rect.minY < right.rect.minY
            }
            return left.rect.minX < right.rect.minX
        }
        guard !sorted.isEmpty else { return [] }
        let medianHeight = median(sorted.map { $0.rect.height })
        var groups: [(rect: CGRect, lines: [TableTextLine])] = []
        for line in sorted {
            if let last = groups.last,
                verticalOverlap(line.rect, last.rect) >= minimumRowOverlap
            {
                var updated = last
                updated.rect = updated.rect.union(line.rect)
                updated.lines.append(line)
                groups[groups.count - 1] = updated
            } else {
                groups.append((line.rect, [line]))
            }
        }
        return groups.enumerated().map { index, group in
            TableRowGroup(
                index: index,
                rect: group.rect,
                cells: cells(in: group.lines, medianHeight: medianHeight)
            )
        }
    }

    private static func cells(in lines: [TableTextLine], medianHeight: CGFloat) -> [TableTextLine] {
        let sorted = lines.sorted { $0.rect.minX < $1.rect.minX }
        var merged: [TableTextLine] = []
        for line in sorted {
            if let last = merged.last {
                let gap = line.rect.minX - last.rect.maxX
                if gap <= medianHeight * mergeGapRatio {
                    merged[merged.count - 1] = TableTextLine(
                        text: TableText.join(last.text, line.text),
                        rect: last.rect.union(line.rect),
                        confidence: min(last.confidence, line.confidence)
                    )
                    continue
                }
            }
            merged.append(line)
        }
        return merged
    }

    // MARK: - 模板

    /// Pure presence check for capture-time table hints. Mirrors the header-row
    /// selection of ``makeTemplate(from:imageSize:)`` without constructing any
    /// `ColumnTemplate` or table structure.
    static func hasTableLayout(from rows: [TableRowGroup]) -> Bool {
        guard !rows.isEmpty else { return false }
        let textualHeader = rows.firstIndex { row in
            row.cells.count >= 2
                && row.cells.allSatisfy { cell in
                    if case .number = ColumnTemplate.readNumber(cell.text) { return false }
                    return true
                }
        }
        let headerIndex =
            textualHeader
            ?? rows.firstIndex { $0.cells.count >= 2 }
            ?? rows.indices.max { rows[$0].cells.count < rows[$1].cells.count }
        guard let headerIndex else { return false }
        let headerCells = rows[headerIndex].cells.sorted { $0.rect.minX < $1.rect.minX }
        guard !headerCells.isEmpty else { return false }
        let columnCount = headerCells.reduce(into: 0) { count, cell in
            let band = TableColumnBand(
                start: Double(cell.rect.minX),
                end: Double(cell.rect.maxX)
            )
            if band.width > 0.005 { count += 1 }
        }
        return columnCount >= 2
    }

    /// 用第一张图建模板：表头行给出列名和列位；没有明显表头就退到格子最多的那一行，
    /// 名字直接取该行文本，绝不编造字段名。
    static func makeTemplate(from rows: [TableRowGroup], imageSize: CGSize) -> ColumnTemplate? {
        guard !rows.isEmpty else { return nil }
        // Prefer a row whose cells are all textual labels (a real header) over
        // a title/meta line that happens to contain a number or date.
        let textualHeader = rows.firstIndex { row in
            row.cells.count >= 2
                && row.cells.allSatisfy { cell in
                    if case .number = ColumnTemplate.readNumber(cell.text) { return false }
                    return true
                }
        }
        let headerIndex =
            textualHeader
            ?? rows.firstIndex { $0.cells.count >= 2 }
            ?? rows.indices.max { rows[$0].cells.count < rows[$1].cells.count }
        guard let headerIndex else { return nil }
        let header = rows[headerIndex]
        let headerCells = header.cells.sorted { $0.rect.minX < $1.rect.minX }
        guard !headerCells.isEmpty else { return nil }

        // 选中的那一行如果全是数字，它其实是数据行，不是表头：
        // 列名改成通用名，不把「12」「10」当字段名。
        let looksLikeData = headerCells.allSatisfy { cell in
            if case .number = ColumnTemplate.readNumber(cell.text) { return true }
            return false
        }
        var columns: [TableColumn] = []
        for (index, cell) in headerCells.enumerated() {
            let band = TableColumnBand(
                start: Double(cell.rect.minX),
                end: Double(cell.rect.maxX)
            )
            guard band.width > 0.005 else { continue }
            let dataRows = Array(rows[(headerIndex + 1)...])
            let name =
                looksLikeData
                ? AppLocalization.string("Column %d", index + 1)
                : cell.text
            columns.append(
                TableColumn(
                    name: name,
                    kind: inferredKind(in: dataRows, band: band),
                    band: band
                )
            )
        }
        guard !columns.isEmpty else { return nil }
        var template = ColumnTemplate(
            columns: columns,
            headerBand: TableColumnBand(
                start: Double(header.rect.minY),
                end: Double(header.rect.maxY)
            ),
            originSize: imageSize
        )
        template.markDuplicateNames()
        return template
    }

    /// 按数据格的严格读数推断列类型与单位。混着单位或读不出的都按文本处理。
    private static func inferredKind(in rows: [TableRowGroup], band: TableColumnBand) -> TableColumnKind {
        var readings = 0
        var numbers = 0
        var units: Set<String> = []
        for row in rows {
            for cell in row.cells {
                let cellBand = TableColumnBand(
                    start: Double(cell.rect.minX),
                    end: Double(cell.rect.maxX)
                )
                guard TableColumnBand.overlapRatio(cellBand, band) >= columnAssignOverlap else {
                    continue
                }
                readings += 1
                guard case .number(_, let unit) = ColumnTemplate.readNumber(cell.text) else {
                    continue
                }
                numbers += 1
                if let unit, let normalized = TableUnit.normalize(unit) {
                    units.insert(normalized)
                }
            }
        }
        guard readings > 0, Double(numbers) / Double(readings) >= numericColumnRatio else {
            return .text
        }
        let unit = units.count == 1 ? units.first : nil
        return .number(unit: unit)
    }

    // MARK: - 按模板取数

    /// 用模板从一张图取数。表头缺失、错位和单位冲突都只标记，不猜。
    static func extractRows(
        from rows: [TableRowGroup],
        template: ColumnTemplate,
        memberIndex: Int,
        revision: UInt64
    ) -> TableMemberTable {
        let header = memberHeader(rows: rows, template: template)
        var warnings = header.warnings
        let fit = template.fit(headerNames: header.names, offset: header.offset)
        if case .headerMismatch(let names) = fit {
            warnings.append(.headerMismatch(names))
        }

        var result: [[TableCellEvidence]] = []
        var unmatchedCells = 0
        var lowConfidenceCells = 0
        // Preserve every data row. Rows whose cells matched no template column
        // become missing-cell rows (flagged by `unmatchedCells`) instead of
        // silently disappearing from the table the user sees.
        for row in header.dataRows {
            let assigned = assignCells(
                row: row,
                template: template,
                memberIndex: memberIndex,
                revision: revision
            )
            if !assigned.matched {
                unmatchedCells += row.cells.count
            }
            result.append(assigned.cells)
            lowConfidenceCells += assigned.lowConfidence
        }

        if unmatchedCells > 0 { warnings.append(.unmatchedCells(unmatchedCells)) }
        if lowConfidenceCells > 0 { warnings.append(.lowConfidenceCells(lowConfidenceCells)) }

        return TableMemberTable(
            headerFound: header.found,
            headerNames: header.names,
            fit: fit,
            offset: header.offset,
            warnings: warnings,
            rows: result
        )
    }

    /// 认表头：名字对得上才算找到，并顺带算出位置偏移。
    private static func memberHeader(
        rows: [TableRowGroup],
        template: ColumnTemplate
    ) -> MemberHeader {
        guard let headerIndex = rows.firstIndex(where: { rowMatchesHeader($0, template: template) })
        else {
            return MemberHeader(
                found: false,
                names: [],
                offset: 0,
                dataRows: rows,
                warnings: [.headerMissing]
            )
        }
        let header = rows[headerIndex]
        let headerCells = header.cells.sorted { $0.rect.minX < $1.rect.minX }
        let names = headerCells.map(\.text)
        var offset = 0.0
        if headerCells.count == template.columns.count {
            let bands = headerCells.map {
                TableColumnBand(start: Double($0.rect.minX), end: Double($0.rect.maxX))
            }
            offset = zip(bands, template.columns).reduce(0.0) { current, pair in
                max(current, abs(pair.0.start - pair.1.band.start))
            }
        }
        return MemberHeader(
            found: true,
            names: names,
            offset: offset,
            dataRows: Array(rows[(headerIndex + 1)...]),
            warnings: []
        )
    }

    /// 一行按列位分格；同列出现两个片段时标为疑似的合并格。
    private static func assignCells(
        row: TableRowGroup,
        template: ColumnTemplate,
        memberIndex: Int,
        revision: UInt64
    ) -> AssignedCells {
        var cells: [TableCellEvidence] = []
        var matchedAny = false
        var lowConfidence = 0
        for column in template.columns {
            let match = bestCell(in: row, column: column)
            guard let best = match.best else {
                cells.append(missingCell(row: row, column: column, memberIndex: memberIndex, revision: revision))
                continue
            }
            matchedAny = true
            if best.cell.confidence < 60 { lowConfidence += 1 }
            cells.append(
                TableCellEvidence(
                    memberIndex: memberIndex,
                    memberRevision: revision,
                    rect: best.cell.rect,
                    original: best.cell.text,
                    state: cellState(
                        text: best.cell.text,
                        column: column,
                        confidence: best.cell.confidence,
                        isMerged: match.runnerUp >= columnAssignOverlap
                    ),
                    confidence: best.cell.confidence
                )
            )
        }
        return AssignedCells(cells: cells, matched: matchedAny, lowConfidence: lowConfidence)
    }

    /// 一列里重叠最多的那个片段，以及第二名的重叠比例。
    private static func bestCell(
        in row: TableRowGroup,
        column: TableColumn
    ) -> (best: (cell: TableTextLine, ratio: Double)?, runnerUp: Double) {
        var best: (cell: TableTextLine, ratio: Double)?
        var runnerUp = 0.0
        for cell in row.cells {
            let band = TableColumnBand(start: Double(cell.rect.minX), end: Double(cell.rect.maxX))
            let ratio = TableColumnBand.overlapRatio(band, column.band)
            guard ratio >= columnAssignOverlap else { continue }
            guard let current = best else {
                best = (cell, ratio)
                continue
            }
            if ratio > current.ratio {
                runnerUp = max(runnerUp, current.ratio)
                best = (cell, ratio)
            } else {
                runnerUp = max(runnerUp, ratio)
            }
        }
        return (best, runnerUp)
    }

    private static func missingCell(
        row: TableRowGroup,
        column: TableColumn,
        memberIndex: Int,
        revision: UInt64
    ) -> TableCellEvidence {
        TableCellEvidence(
            memberIndex: memberIndex,
            memberRevision: revision,
            rect: CGRect(
                x: column.band.start,
                y: Double(row.rect.minY),
                width: column.band.width,
                height: Double(row.rect.height)
            ),
            original: "",
            state: .missing,
            confidence: 0
        )
    }

    private static func cellState(
        text: String,
        column: TableColumn,
        confidence: Int,
        isMerged: Bool
    ) -> TableCellState {
        let state = ColumnTemplate.classify(
            text: text,
            column: column,
            confidence: confidence,
            isUserEdit: false
        )
        if isMerged {
            return .needsReview(.mergedCell)
        }
        if confidence < 40, case .value = state {
            return .needsReview(.lowConfidence(confidence))
        }
        return state
    }

    /// 表头对得上：同名项达到一半以上，或数量一致且至少匹配两项。
    private static func rowMatchesHeader(_ row: TableRowGroup, template: ColumnTemplate) -> Bool {
        let expected = Set(template.columns.map { TableText.normalizeHeader($0.name) })
        let actual = Set(row.cells.map { TableText.normalizeHeader($0.text) })
        guard !actual.isEmpty else { return false }
        let matched = actual.intersection(expected).count
        if matched >= 2, matched * 2 >= template.columns.count { return true }
        return row.cells.count >= template.columns.count
            && matched == template.columns.count
    }

    // MARK: - 几何工具

    private static func verticalOverlap(_ lhs: CGRect, _ rhs: CGRect) -> CGFloat {
        let overlap = min(lhs.maxY, rhs.maxY) - max(lhs.minY, rhs.minY)
        guard overlap > 0 else { return 0 }
        let shorter = max(0.0001, min(lhs.height, rhs.height))
        return overlap / shorter
    }

    private static func median(_ values: [CGFloat]) -> CGFloat {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        if sorted.count % 2 == 0 {
            return (sorted[middle - 1] + sorted[middle]) / 2
        }
        return sorted[middle]
    }
}
