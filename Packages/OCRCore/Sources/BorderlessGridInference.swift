// swiftlint:disable file_length
// swiftlint:disable cyclomatic_complexity function_body_length type_body_length
// swiftlint:disable function_parameter_count identifier_name
import CoreGraphics
import Foundation

struct BorderlessInferredCell: Sendable, Equatable {
    let row: Int
    let column: Int
    let rowSpan: Int
    let colSpan: Int
    let rect: CGRect
    let lines: [TableStructureLine]
    let text: String
    let confidence: Int
}

struct BorderlessGridInferenceResult: Sendable, Equatable {
    let rowCount: Int
    let columnCount: Int
    let rowEdges: [Double]
    let columnEdges: [Double]
    let cells: [BorderlessInferredCell]
    let headerRowIndex: Int?
    let warnings: [TableStructureWarning]
    /// Per-row normalized x ranges of separate pixel text clusters. Used as
    /// independent pixel evidence when arbitrating spans.
    let rowPixelIntervals: [[ClosedRange<Double>]]
    let usedPixelEvidence: Bool
}

/// Infers a borderless table grid from OCR line geometry and pixel ink.
///
/// Rows come from horizontal rule evidence when available, otherwise ink
/// projection bands that merge wrapped/multi-line cell text into one row.
/// Columns come from per-row pixel text clusters separated by adaptive gaps,
/// with OCR line geometry as a fallback when no pixel evidence exists.
enum BorderlessGridInference {
    private struct PixelGrid {
        let rowCount: Int
        let columnCount: Int
        let rowEdges: [Double]
        let columnEdges: [Double]
        let rowPixelIntervals: [[ClosedRange<Double>]]
        let medianTextHeightPx: Double
    }

    static func infer(
        lines input: [TableStructureLine],
        evidence: TablePixelEvidence?,
        lineEvidence: GridLineEvidence? = nil,
        preserveLineBreaks: Bool = false
    ) throws -> BorderlessGridInferenceResult {
        let lines = sanitizeLines(input)
        guard !lines.isEmpty else { throw TableStructureEngineError.noTableFound }

        let alignment = RowColumnClusterer.alignOCRLines(lines)
        try rejectNonTableLayout(alignment: alignment, lines: lines)

        if let evidence, !evidence.stats.isEmpty,
            evidence.stats.hasForeground,
            let pixelGrid = try pixelGrid(
                lines: lines,
                evidence: evidence,
                lineEvidence: lineEvidence
            )
        {
            return try buildResult(
                lines: lines,
                rowCount: pixelGrid.rowCount,
                columnCount: pixelGrid.columnCount,
                rowEdges: pixelGrid.rowEdges,
                columnEdges: pixelGrid.columnEdges,
                rowPixelIntervals: pixelGrid.rowPixelIntervals,
                usedPixelEvidence: true,
                preserveLineBreaks: preserveLineBreaks
            )
        }

        return try legacyResult(
            lines: lines,
            alignment: alignment,
            preserveLineBreaks: preserveLineBreaks
        )
    }

    static func makeStructure(
        lines input: [TableStructureLine],
        evidence: TablePixelEvidence?,
        lineEvidence: GridLineEvidence? = nil,
        preserveLineBreaks: Bool = false,
        engine: TableStructureEngineDescriptor = .borderlessFallback
    ) throws -> TableStructure {
        let inferred = try infer(
            lines: input,
            evidence: evidence,
            lineEvidence: lineEvidence,
            preserveLineBreaks: preserveLineBreaks
        )
        return structure(from: inferred, engine: engine)
    }

    static func structure(
        from inferred: BorderlessGridInferenceResult,
        engine: TableStructureEngineDescriptor = .borderlessFallback
    ) -> TableStructure {
        let cells = inferred.cells.map { cell in
            TableStructureCell(
                row: cell.row,
                column: cell.column,
                rowSpan: cell.rowSpan,
                colSpan: cell.colSpan,
                rect: cell.rect,
                text: cell.text,
                lines: cell.lines,
                confidence: cell.confidence,
                isExplicitlyEmpty: false
            )
        }
        return TableStructure(
            rowCount: inferred.rowCount,
            columnCount: inferred.columnCount,
            cells: cells,
            headerRowIndex: inferred.headerRowIndex,
            columnEdges: inferred.columnEdges,
            rowEdges: inferred.rowEdges,
            engine: engine,
            warnings: inferred.warnings
        )
    }

    // MARK: - Sanitising and rejection

    private static func sanitizeLines(_ input: [TableStructureLine]) -> [TableStructureLine] {
        input.compactMap { line in
            let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            let rect = line.rect
            guard rect.minX.isFinite, rect.minY.isFinite,
                rect.width.isFinite, rect.height.isFinite,
                rect.width > 0, rect.height > 0
            else { return nil }
            let clipped = rect.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
            guard !clipped.isNull, clipped.width > 0.0001, clipped.height > 0.0001 else {
                return nil
            }
            return TableStructureLine(text: text, rect: clipped, confidence: line.confidence)
        }
    }

    private static func rejectNonTableLayout(
        alignment: OCRGridAlignment,
        lines: [TableStructureLine]
    ) throws {
        guard alignment.rowCount >= 2, alignment.maxColumnsInRow >= 2,
            alignment.columnCount >= 2
        else { throw TableStructureEngineError.noTableFound }
        if alignment.twoColumnProseLike {
            throw TableStructureEngineError.noTableFound
        }
        if alignment.rowCount == 4, alignment.columnCount == 4 {
            if alignment.repeatedColumnCount < 4
                || alignment.alignedRowCount < 3
                || alignment.fillRatio < 0.65
            {
                throw TableStructureEngineError.noTableFound
            }
        }
        _ = lines
    }

    // MARK: - Pixel-backed grid inference

    private static func pixelGrid(
        lines: [TableStructureLine],
        evidence: TablePixelEvidence,
        lineEvidence: GridLineEvidence?
    ) throws -> PixelGrid? {
        let width = evidence.width
        let height = evidence.height
        guard width >= 4, height >= 4 else { return nil }
        let extracted: GridLineEvidence?
        if let lineEvidence {
            extracted = lineEvidence
        } else {
            extracted = GridLineEvidence.extract(from: evidence)
        }
        let horizontalLines = logicalHorizontalLines(
            lineEvidence: extracted,
            width: width,
            height: height
        )
        let verticalLines = logicalVerticalLines(
            lineEvidence: extracted,
            width: width,
            height: height
        )
        let mask = makeTextMask(evidence: evidence, lines: lines)
        let excludedRows = excludedLineRows(
            horizontalLines: horizontalLines,
            height: height
        )
        let excludedCols = excludedLineCols(
            verticalLines: verticalLines,
            width: width
        )
        let clearMask = mask.cleared(
            rows: excludedRows,
            cols: excludedCols,
            width: width,
            height: height
        )
        guard
            let medianInkRowHeight = medianInkRowHeight(
                mask: clearMask,
                width: width,
                height: height
            )
        else { return nil }

        let medianTextHeightPx = medianTextHeight(
            lines: lines,
            height: height,
            fallback: medianInkRowHeight
        )
        let rawRowBands = rawRowBands(
            mask: clearMask,
            width: width,
            height: height
        )
        let contentTop = min(
            rawRowBands.first?.lowerBound ?? height,
            Int((lines.map(\.rect.minY).min() ?? 1) * CGFloat(height))
        )
        let contentBottom = max(
            rawRowBands.last?.upperBound ?? 0,
            Int((lines.map(\.rect.maxY).max() ?? 0) * CGFloat(height))
        )
        guard contentBottom > contentTop else { return nil }
        let contentTopNorm = max(0, Double(contentTop) / Double(height))
        let contentBottomNorm = min(1, Double(contentBottom) / Double(height))
        let rowEdges = rowEdges(
            horizontalLines: horizontalLines.map { $0 / Double(height) },
            rawRowBands: rawRowBands,
            contentTop: contentTopNorm,
            contentBottom: contentBottomNorm,
            height: height,
            lines: lines
        )
        guard let rowEdges, rowEdges.count >= 3, rowEdges.count <= 201 else { return nil }
        let rowCount = rowEdges.count - 1
        let gapThresholdPx = max(2.5, 0.55 * medianTextHeightPx)
        let rowIntervals = rowPixelIntervals(
            mask: clearMask,
            width: width,
            height: height,
            rowEdges: rowEdges,
            gapThresholdPx: gapThresholdPx
        )
        guard
            let columnInfo = columnEdges(
                rowIntervals: rowIntervals,
                width: width,
                rowCount: rowCount,
                medianTextHeightPx: medianTextHeightPx
            )
        else { return nil }
        guard columnInfo.edges.count >= 3, columnInfo.edges.count <= 65 else { return nil }
        return PixelGrid(
            rowCount: rowCount,
            columnCount: columnInfo.edges.count - 1,
            rowEdges: rowEdges,
            columnEdges: columnInfo.edges,
            rowPixelIntervals: rowIntervals.map { intervals in
                intervals.map { interval in
                    (Double(interval.lowerBound) / Double(width))...(Double(interval.upperBound) / Double(width))
                }
            },
            medianTextHeightPx: medianTextHeightPx
        )
    }

    private static func makeTextMask(
        evidence: TablePixelEvidence,
        lines: [TableStructureLine]
    ) -> PixelMask {
        let width = evidence.width
        let height = evidence.height
        let border = evidence.raster.border
        var borderCount = 0
        for value in border where value != 0 { borderCount += 1 }
        let ratio = Double(borderCount) / Double(max(1, width * height))
        // High-contrast pixels approximate glyph ink without background tint.
        // Fall back to the ink map on very faint tables.
        if ratio >= 0.0002 || lines.isEmpty {
            return PixelMask(values: border, width: width, height: height)
        }
        return PixelMask(values: evidence.raster.ink, width: width, height: height)
    }

    private static func logicalHorizontalLines(
        lineEvidence: GridLineEvidence?,
        width: Int,
        height: Int
    ) -> [Double] {
        guard let lineEvidence else { return [] }
        let minimumExtent = max(8.0, 0.30 * Double(width))
        let minimumSegment = max(10.0, 0.35 * Double(width))
        let candidates = lineEvidence.horizontalLines
            .filter {
                Double($0.extent) >= minimumExtent
                    && Double($0.maxSegmentLength) >= minimumSegment
            }
            .map { $0.position }
        let tolerance = max(4.0, 0.008 * Double(height))
        var grouped: [Double] = []
        for position in candidates.sorted() {
            if let last = grouped.last, abs(position - last) <= tolerance {
                grouped[grouped.count - 1] = (last + position) / 2
            } else {
                grouped.append(position)
            }
        }
        return grouped
    }

    private static func logicalVerticalLines(
        lineEvidence: GridLineEvidence?,
        width: Int,
        height: Int
    ) -> [Double] {
        guard let lineEvidence else { return [] }
        let minimumExtent = max(8.0, 0.25 * Double(height))
        let minimumSegment = max(10.0, 0.30 * Double(height))
        let candidates = lineEvidence.verticalLines
            .filter {
                Double($0.extent) >= minimumExtent
                    && Double($0.maxSegmentLength) >= minimumSegment
            }
            .map { $0.position }
        let tolerance = max(4.0, 0.008 * Double(width))
        var grouped: [Double] = []
        for position in candidates.sorted() {
            if let last = grouped.last, abs(position - last) <= tolerance {
                grouped[grouped.count - 1] = (last + position) / 2
            } else {
                grouped.append(position)
            }
        }
        return grouped
    }

    private static func excludedLineRows(
        horizontalLines: [Double],
        height: Int
    ) -> [Bool] {
        var excluded = [Bool](repeating: false, count: height)
        let margin = max(4, min(10, Int((0.008 * Double(height)).rounded()) + 4))
        for position in horizontalLines {
            let center = Int(position.rounded())
            let low = max(0, center - margin)
            let high = min(height - 1, center + margin)
            if low <= high {
                for row in low...high { excluded[row] = true }
            }
        }
        return excluded
    }

    private static func excludedLineCols(
        verticalLines: [Double],
        width: Int
    ) -> [Bool] {
        var excluded = [Bool](repeating: false, count: width)
        let margin = max(4, min(10, Int((0.008 * Double(width)).rounded()) + 4))
        for position in verticalLines {
            let center = Int(position.rounded())
            let low = max(0, center - margin)
            let high = min(width - 1, center + margin)
            if low <= high {
                for column in low...high { excluded[column] = true }
            }
        }
        return excluded
    }

    private struct PixelMask {
        let values: [UInt8]
        let width: Int
        let height: Int

        func cleared(rows: [Bool], cols: [Bool], width: Int, height: Int) -> PixelMask {
            var copy = values
            for row in 0..<height where rows[row] {
                let base = row * width
                for column in 0..<width { copy[base + column] = 0 }
            }
            for column in 0..<width where cols[column] {
                for row in 0..<height { copy[row * width + column] = 0 }
            }
            return PixelMask(values: copy, width: width, height: height)
        }
    }

    private static func rowProjection(_ mask: PixelMask) -> [Double] {
        var projection = [Double](repeating: 0, count: mask.height)
        for row in 0..<mask.height {
            let base = row * mask.width
            var count = 0
            for column in 0..<mask.width where mask.values[base + column] != 0 { count += 1 }
            projection[row] = Double(count)
        }
        return projection
    }

    private static func rawRowBands(
        mask: PixelMask,
        width: Int,
        height: Int
    ) -> [ClosedRange<Int>] {
        let projection = rowProjection(mask)
        let threshold = max(2.0, 0.0008 * Double(width))
        var runs: [ClosedRange<Int>] = []
        var start: Int?
        for row in 0..<height {
            let on = projection[row] > threshold
            if on {
                if start == nil { start = row }
            } else if let begin = start {
                if row - begin >= 2 { runs.append(begin...(row - 1)) }
                start = nil
            }
        }
        if let begin = start, height - begin >= 2 { runs.append(begin...(height - 1)) }
        let minimumInk = max(2.0, 0.0002 * Double(width) * 8.0)
        return runs.filter { band in
            var ink = 0
            for row in band {
                let base = row * width
                for column in 0..<width { ink += mask.values[base + column] == 0 ? 0 : 1 }
            }
            return Double(ink) >= minimumInk
        }
    }

    private static func medianInkRowHeight(
        mask: PixelMask,
        width: Int,
        height: Int
    ) -> Double? {
        let bands = rawRowBands(mask: mask, width: width, height: height)
        guard !bands.isEmpty else { return nil }
        let heights = bands.map { Double($0.upperBound - $0.lowerBound + 1) }.sorted()
        return heights[heights.count / 2]
    }

    private static func medianTextHeight(
        lines: [TableStructureLine],
        height: Int,
        fallback: Double
    ) -> Double {
        let heights = lines.map { Double($0.rect.height) * Double(height) }.filter { $0 > 0 }
        guard !heights.isEmpty else { return max(2, fallback) }
        let sorted = heights.sorted()
        return max(2, sorted[sorted.count / 2])
    }

    private static func rowEdges(
        horizontalLines: [Double],
        rawRowBands: [ClosedRange<Int>],
        contentTop: Double,
        contentBottom: Double,
        height: Int,
        lines: [TableStructureLine]
    ) -> [Double]? {
        let margin = max(4.0, 0.006 * Double(height)) / Double(height)
        if horizontalLines.count >= 2 {
            let first = horizontalLines[0]
            let last = horizontalLines[horizontalLines.count - 1]
            let hasAbove = contentTop < first - margin
            let hasBelow = contentBottom > last + margin
            var internalLines = horizontalLines
            let outerTop: Double
            if hasAbove {
                outerTop = max(0, contentTop)
            } else if !internalLines.isEmpty {
                outerTop = internalLines.removeFirst()
            } else {
                outerTop = 0
            }
            let outerBottom: Double
            if hasBelow {
                outerBottom = min(1, contentBottom)
            } else if !internalLines.isEmpty {
                outerBottom = internalLines.removeLast()
            } else {
                outerBottom = 1
            }
            let edges = [outerTop] + internalLines + [outerBottom]
            if edges.count >= 3, strictlyIncreasing(edges) {
                return edges
            }
        }
        // Header-line-only or rule-free tables: use pixel ink row bands.
        let mergedBands = mergeRowBands(
            rawRowBands,
            medianHeight: medianBandHeight(rawRowBands)
        )
        if mergedBands.count >= 2 {
            var edges: [Double] = [max(0, contentTop)]
            for index in 0..<(mergedBands.count - 1) {
                let midpoint =
                    Double(mergedBands[index].upperBound + mergedBands[index + 1].lowerBound)
                    / 2.0 / Double(height)
                edges.append(midpoint)
            }
            edges.append(min(1, contentBottom))
            if edges.count >= 3, strictlyIncreasing(edges) {
                return edges
            }
        }
        // Last resort: OCR row groups.
        let alignment = RowColumnClusterer.alignOCRLines(lines)
        guard alignment.rows.count >= 2 else { return nil }
        var edges: [Double] = [0]
        for index in 0..<(alignment.rows.count - 1) {
            let next = alignment.rows[index].rect.maxY
            let following = alignment.rows[index + 1].rect.minY
            edges.append(Double(max(0, min(1, (next + following) / 2))))
        }
        edges.append(1)
        return strictlyIncreasing(edges) ? edges : nil
    }

    private static func medianBandHeight(_ bands: [ClosedRange<Int>]) -> Double {
        guard !bands.isEmpty else { return 2 }
        let heights = bands.map { Double($0.upperBound - $0.lowerBound + 1) }.sorted()
        return max(1, heights[heights.count / 2])
    }

    private static func mergeRowBands(
        _ bands: [ClosedRange<Int>],
        medianHeight: Double
    ) -> [ClosedRange<Int>] {
        guard !bands.isEmpty else { return [] }
        let maxGap = Int((medianHeight * 0.5).rounded())
        var merged: [ClosedRange<Int>] = []
        for band in bands {
            if let last = merged.last, band.lowerBound - last.upperBound - 1 <= maxGap {
                merged[merged.count - 1] = last.lowerBound...max(last.upperBound, band.upperBound)
            } else {
                merged.append(band)
            }
        }
        let minimumHeight = max(2, Int((medianHeight * 0.25).rounded()))
        return merged.filter { $0.upperBound - $0.lowerBound + 1 >= minimumHeight }
    }

    private static func rowPixelIntervals(
        mask: PixelMask,
        width: Int,
        height: Int,
        rowEdges: [Double],
        gapThresholdPx: Double
    ) -> [[ClosedRange<Int>]] {
        var result: [[ClosedRange<Int>]] = []
        result.reserveCapacity(max(0, rowEdges.count - 1))
        for index in 0..<(rowEdges.count - 1) {
            let yStart = max(0, Int((rowEdges[index] * Double(height)).rounded()) + 1)
            let yEnd = min(height, Int((rowEdges[index + 1] * Double(height)).rounded()) - 1)
            guard yEnd > yStart else {
                result.append([])
                continue
            }
            var counts = [Int](repeating: 0, count: width)
            for row in yStart..<yEnd {
                let base = row * width
                for column in 0..<width where mask.values[base + column] != 0 {
                    counts[column] += 1
                }
            }
            var runs: [(Int, Int)] = []
            var start: Int?
            for column in 0..<width {
                let isOn = counts[column] > 0
                if isOn {
                    if start == nil { start = column }
                } else if let begin = start {
                    runs.append((begin, column))
                    start = nil
                }
            }
            if let begin = start { runs.append((begin, width)) }
            let filtered = runs.filter { run in
                var ink = 0
                for row in yStart..<yEnd {
                    let base = row * width
                    for column in run.0..<run.1 where mask.values[base + column] != 0 {
                        ink += 1
                    }
                }
                return ink >= 2
            }
            var merged: [ClosedRange<Int>] = []
            let maxGap = Int(gapThresholdPx.rounded())
            for run in filtered {
                if let last = merged.last, run.0 - last.upperBound - 1 <= maxGap {
                    merged[merged.count - 1] = last.lowerBound...(run.1 - 1)
                } else {
                    merged.append(run.0...(run.1 - 1))
                }
            }
            result.append(merged)
        }
        return result
    }

    private struct ColumnGridInfo {
        let edges: [Double]
    }

    private static func columnEdges(
        rowIntervals: [[ClosedRange<Int>]],
        width: Int,
        rowCount: Int,
        medianTextHeightPx: Double
    ) -> ColumnGridInfo? {
        let counts = rowIntervals.map(\.count)
        guard let maximum = counts.max(), maximum >= 2 else { return nil }
        var frequencies: [Int: Int] = [:]
        for count in counts { frequencies[count, default: 0] += 1 }
        let minSupport = max(1, Int((Double(rowCount) * 0.08).rounded(.up)))
        let supported = frequencies.filter { $0.key >= 2 && $0.value >= minSupport }.keys
        let columnCount = supported.max() ?? maximum
        guard columnCount >= 2, columnCount <= 64 else { return nil }
        let fullRows = rowIntervals.filter { $0.count == columnCount }
        guard !fullRows.isEmpty else { return nil }
        var edges: [Double] = [0]
        for index in 0..<(columnCount - 1) {
            var midpoints: [Double] = []
            for row in fullRows {
                let left = row[index].upperBound
                let right = row[index + 1].lowerBound
                if right >= left {
                    midpoints.append((Double(left) + Double(right)) / 2.0 / Double(width))
                }
            }
            guard !midpoints.isEmpty else { return nil }
            midpoints.sort()
            edges.append(midpoints[midpoints.count / 2])
        }
        var left = 1.0
        var right = 0.0
        for row in rowIntervals where !row.isEmpty {
            left = min(left, Double(row[0].lowerBound) / Double(width))
            right = max(right, Double(row[row.count - 1].upperBound) / Double(width))
        }
        guard right > left else { return nil }
        let padding = 0.4 * medianTextHeightPx / Double(width)
        edges[0] = max(0, left - padding)
        edges.append(min(1, right + padding))
        for index in 1..<(edges.count - 1) {
            let minimum = edges[index - 1] + 0.001
            if edges[index] < minimum { edges[index] = minimum }
        }
        if let last = edges.last, last <= edges[edges.count - 2] {
            edges[edges.count - 1] = min(1, edges[edges.count - 2] + 0.001)
        }
        guard strictlyIncreasing(edges) else { return nil }
        return ColumnGridInfo(edges: edges)
    }

    private static func strictlyIncreasing(_ values: [Double]) -> Bool {
        guard values.count >= 2 else { return false }
        for index in 1..<values.count where values[index] <= values[index - 1] {
            return false
        }
        return true
    }

    // MARK: - Result construction

    private static func buildResult(
        lines: [TableStructureLine],
        rowCount: Int,
        columnCount: Int,
        rowEdges: [Double],
        columnEdges: [Double],
        rowPixelIntervals: [[ClosedRange<Double>]],
        usedPixelEvidence: Bool,
        preserveLineBreaks: Bool
    ) throws -> BorderlessGridInferenceResult {
        var spanRects = inferSpans(
            lines: lines,
            rowCount: rowCount,
            columnCount: columnCount,
            rowEdges: rowEdges,
            columnEdges: columnEdges,
            rowPixelIntervals: rowPixelIntervals
        )
        if !spanRects.isEmpty {
            let validation = TableSpanArbiter.validateSemantics(
                rowCount: rowCount,
                columnCount: columnCount,
                rects: spanRects
                    + singleRects(
                        excluding: spanRects,
                        rowCount: rowCount,
                        columnCount: columnCount
                    )
            )
            if !validation.isValid { spanRects = [] }
        }
        let logicalCells = logicalCellRects(
            spans: spanRects,
            rowCount: rowCount,
            columnCount: columnCount
        )
        var slotToCell = [Int](repeating: -1, count: rowCount * columnCount)
        for (index, rect) in logicalCells.enumerated() {
            for row in rect.row..<(rect.row + rect.rowSpan) {
                for column in rect.column..<(rect.column + rect.colSpan) {
                    slotToCell[row * columnCount + column] = index
                }
            }
        }
        var cellLines = [[TableStructureLine]](
            repeating: [], count: logicalCells.count
        )
        var linesByRow = [[TableStructureLine]](repeating: [], count: rowCount)
        for line in lines {
            let rowIndex = rowIndex(for: line, rowEdges: rowEdges)
            let columnIndex = columnIndex(for: line, columnEdges: columnEdges)
            guard rowIndex >= 0, rowIndex < rowCount,
                columnIndex >= 0, columnIndex < columnCount
            else { continue }
            let slot = rowIndex * columnCount + columnIndex
            let cellIndex = slotToCell[slot]
            guard cellIndex >= 0, cellIndex < cellLines.count else { continue }
            cellLines[cellIndex].append(line)
            linesByRow[rowIndex].append(line)
        }
        let headerIndex = linesByRow.firstIndex { rowLines in
            guard rowLines.count >= 2 else { return false }
            let texts = rowLines.map(\.text)
            return texts.allSatisfy { !isNumeric($0) && !$0.isEmpty }
                && texts.contains(where: containsLetter)
        }
        var cells: [BorderlessInferredCell] = []
        cells.reserveCapacity(logicalCells.count)
        var hasLowConfidence = false
        for (index, rect) in logicalCells.enumerated() {
            let assigned = cellLines[index].sorted { left, right in
                if abs(left.rect.minY - right.rect.minY) > 0.004 {
                    return left.rect.minY < right.rect.minY
                }
                return left.rect.minX < right.rect.minX
            }
            if assigned.isEmpty { hasLowConfidence = true }
            let text =
                assigned.isEmpty
                ? ""
                : TableCellTextAssembler.assemble(
                    assigned, preserveLineBreaks: preserveLineBreaks
                )
            let confidence: Int
            if assigned.isEmpty {
                confidence = 0
            } else {
                let total = assigned.reduce(0) { $0 + $1.confidence }
                confidence = Int((Double(total) / Double(assigned.count)).rounded())
            }
            let cellRect = CGRect(
                x: columnEdges[rect.column],
                y: rowEdges[rect.row],
                width: max(
                    0.001,
                    columnEdges[rect.column + rect.colSpan] - columnEdges[rect.column]
                ),
                height: max(
                    0.001,
                    rowEdges[rect.row + rect.rowSpan] - rowEdges[rect.row]
                )
            )
            cells.append(
                BorderlessInferredCell(
                    row: rect.row,
                    column: rect.column,
                    rowSpan: rect.rowSpan,
                    colSpan: rect.colSpan,
                    rect: cellRect,
                    lines: assigned,
                    text: text,
                    confidence: confidence
                )
            )
        }
        var warnings: [TableStructureWarning] = []
        if hasLowConfidence { warnings.append(.lowConfidence) }
        return BorderlessGridInferenceResult(
            rowCount: rowCount,
            columnCount: columnCount,
            rowEdges: rowEdges,
            columnEdges: columnEdges,
            cells: cells,
            headerRowIndex: headerIndex,
            warnings: warnings,
            rowPixelIntervals: rowPixelIntervals,
            usedPixelEvidence: usedPixelEvidence
        )
    }

    private static func inferSpans(
        lines: [TableStructureLine],
        rowCount: Int,
        columnCount: Int,
        rowEdges: [Double],
        columnEdges: [Double],
        rowPixelIntervals: [[ClosedRange<Double>]]
    ) -> [TableSpanRect] {
        guard rowCount >= 2, columnCount >= 3,
            rowPixelIntervals.count == rowCount,
            columnEdges.count == columnCount + 1,
            rowEdges.count == rowCount + 1
        else { return [] }
        var spans: [TableSpanRect] = []
        let heights = lines.map { Double($0.rect.height) }.filter { $0 > 0 }.sorted()
        let medianLineHeight = heights.isEmpty ? 0 : heights[heights.count / 2]

        // Multi-line summary row at the bottom: a single merged cell anchored
        // at column 0, optionally followed by small single note cells.
        if medianLineHeight > 0 {
            let row = rowCount - 1
            let rowHeight = rowEdges[row + 1] - rowEdges[row]
            let ratio = rowHeight / medianLineHeight
            let intervals = rowPixelIntervals[row]
            if ratio > 1.75, let first = intervals.first, intervals.count < columnCount,
                first.lowerBound < columnEdges[1], first.upperBound > columnEdges[0]
            {
                if intervals.count == 1 {
                    spans.append(
                        TableSpanRect(
                            row: row, column: 0, rowSpan: 1, colSpan: columnCount
                        )
                    )
                } else {
                    let noteColumns = intervals.dropFirst().map {
                        mappedColumn(for: $0, columnEdges: columnEdges)
                    }
                    if let firstNoteColumn = noteColumns.min(),
                        firstNoteColumn >= 2, firstNoteColumn <= columnCount - 1
                    {
                        spans.append(
                            TableSpanRect(
                                row: row, column: 0, rowSpan: 1,
                                colSpan: firstNoteColumn
                            )
                        )
                    }
                }
            }
        }

        // Header row with a wide summary cell anchored at column 0 followed by
        // the remaining single header columns.
        if columnCount >= 3 {
            let intervals = rowPixelIntervals[0]
            if intervals.count >= 2, intervals.count < columnCount {
                let first = intervals[0]
                let typicalColumnWidth =
                    (columnEdges[columnCount] - columnEdges[0])
                    / Double(columnCount)
                let firstWidth = first.upperBound - first.lowerBound
                let nextColumns = intervals.dropFirst().map {
                    mappedColumn(for: $0, columnEdges: columnEdges)
                }
                if let firstNext = nextColumns.first,
                    firstNext >= 2, firstNext <= columnCount - 1,
                    nextColumns == Array(firstNext..<columnCount),
                    firstWidth >= 0.75 * typicalColumnWidth,
                    overlappedColumnCount(first, columnEdges: columnEdges) >= 2
                {
                    spans.append(
                        TableSpanRect(
                            row: 0, column: 0, rowSpan: 1,
                            colSpan: firstNext
                        )
                    )
                }
            }
        }
        return spans
    }

    private static func mappedColumn(
        for interval: ClosedRange<Double>,
        columnEdges: [Double]
    ) -> Int {
        var best = 0
        var bestOverlap = -1.0
        for column in 0..<(columnEdges.count - 1) {
            let overlap = max(
                0,
                min(interval.upperBound, columnEdges[column + 1])
                    - max(interval.lowerBound, columnEdges[column])
            )
            if overlap > bestOverlap {
                bestOverlap = overlap
                best = column
            }
        }
        if bestOverlap > 0 { return best }
        let center = (interval.lowerBound + interval.upperBound) / 2
        var nearest = 0
        var nearestDistance = Double.greatestFiniteMagnitude
        for column in 0..<(columnEdges.count - 1) {
            let midpoint = (columnEdges[column] + columnEdges[column + 1]) / 2
            let distance = abs(midpoint - center)
            if distance < nearestDistance {
                nearestDistance = distance
                nearest = column
            }
        }
        return nearest
    }

    private static func overlappedColumnCount(
        _ interval: ClosedRange<Double>,
        columnEdges: [Double]
    ) -> Int {
        let width = max(0.000_001, interval.upperBound - interval.lowerBound)
        var count = 0
        for column in 0..<(columnEdges.count - 1) {
            let overlap = max(
                0,
                min(interval.upperBound, columnEdges[column + 1])
                    - max(interval.lowerBound, columnEdges[column])
            )
            if overlap > 0.15 * width { count += 1 }
        }
        return count
    }

    private static func singleRects(
        excluding spans: [TableSpanRect],
        rowCount: Int,
        columnCount: Int
    ) -> [TableSpanRect] {
        var occupied = Set<Int>()
        for span in spans {
            for row in span.row..<(span.row + span.rowSpan) {
                for column in span.column..<(span.column + span.colSpan) {
                    occupied.insert(row * columnCount + column)
                }
            }
        }
        var singles: [TableSpanRect] = []
        for row in 0..<rowCount {
            for column in 0..<columnCount where !occupied.contains(row * columnCount + column) {
                singles.append(
                    TableSpanRect(
                        row: row, column: column, rowSpan: 1, colSpan: 1
                    )
                )
            }
        }
        return singles
    }

    private static func logicalCellRects(
        spans: [TableSpanRect],
        rowCount: Int,
        columnCount: Int
    ) -> [TableSpanRect] {
        var occupied = Set<Int>()
        var cells: [TableSpanRect] = []
        for span in spans {
            var overlap = false
            for row in span.row..<(span.row + span.rowSpan) {
                for column in span.column..<(span.column + span.colSpan)
                where occupied.contains(row * columnCount + column) {
                    overlap = true
                }
            }
            guard !overlap else { continue }
            for row in span.row..<(span.row + span.rowSpan) {
                for column in span.column..<(span.column + span.colSpan) {
                    occupied.insert(row * columnCount + column)
                }
            }
            cells.append(span)
        }
        for row in 0..<rowCount {
            for column in 0..<columnCount where !occupied.contains(row * columnCount + column) {
                cells.append(
                    TableSpanRect(
                        row: row, column: column, rowSpan: 1, colSpan: 1
                    )
                )
            }
        }
        cells.sort { left, right in
            if left.row != right.row { return left.row < right.row }
            return left.column < right.column
        }
        return cells
    }

    private static func rowIndex(for line: TableStructureLine, rowEdges: [Double]) -> Int {
        let center = Double(line.rect.midY)
        for index in 0..<(rowEdges.count - 1) {
            if center >= rowEdges[index], center < rowEdges[index + 1] {
                return index
            }
        }
        var best = 0
        var bestDistance = Double.greatestFiniteMagnitude
        for index in 0..<(rowEdges.count - 1) {
            let midpoint = (rowEdges[index] + rowEdges[index + 1]) / 2
            let distance = abs(midpoint - center)
            if distance < bestDistance {
                bestDistance = distance
                best = index
            }
        }
        return best
    }

    private static func columnIndex(for line: TableStructureLine, columnEdges: [Double]) -> Int {
        let left = Double(line.rect.minX)
        let right = Double(line.rect.maxX)
        var best = 0
        var bestOverlap = -1.0
        for index in 0..<(columnEdges.count - 1) {
            let overlap = max(
                0,
                min(right, columnEdges[index + 1]) - max(left, columnEdges[index])
            )
            if overlap > bestOverlap {
                bestOverlap = overlap
                best = index
            }
        }
        if bestOverlap > 0 { return best }
        let center = Double(line.rect.midX)
        var nearest = 0
        var nearestDistance = Double.greatestFiniteMagnitude
        for index in 0..<(columnEdges.count - 1) {
            let midpoint = (columnEdges[index] + columnEdges[index + 1]) / 2
            let distance = abs(midpoint - center)
            if distance < nearestDistance {
                nearestDistance = distance
                nearest = index
            }
        }
        return nearest
    }

    // MARK: - OCR-only fallback (no pixel evidence)

    private static func legacyResult(
        lines: [TableStructureLine],
        alignment: OCRGridAlignment,
        preserveLineBreaks: Bool
    ) throws -> BorderlessGridInferenceResult {
        let sorted = lines.sorted { left, right in
            if abs(left.rect.minY - right.rect.minY) > 0.004 {
                return left.rect.minY < right.rect.minY
            }
            return left.rect.minX < right.rect.minX
        }
        let medianHeight = median(sorted.map(\.rect.height))
        var rows: [(rect: CGRect, cells: [TableStructureLine])] = []
        for line in sorted {
            if let index = rows.lastIndex(where: { verticalOverlap(line.rect, $0.rect) >= 0.5 }) {
                var updated = rows[index]
                updated.rect = updated.rect.union(line.rect)
                updated.cells.append(line)
                rows[index] = updated
            } else {
                rows.append((rect: line.rect, cells: [line]))
            }
        }
        for index in rows.indices {
            rows[index].cells = mergeFragments(rows[index].cells, medianHeight: medianHeight)
        }
        guard rows.count >= 2 else { throw TableStructureEngineError.noTableFound }
        let maxCells = rows.map(\.cells.count).max() ?? 0
        guard maxCells >= 1 else { throw TableStructureEngineError.noTableFound }
        let templateIndex =
            rows.indices.max { rows[$0].cells.count < rows[$1].cells.count } ?? 0
        let template = rows[templateIndex].cells.sorted { $0.rect.minX < $1.rect.minX }
        let columnCount = max(maxCells, template.count)
        guard columnCount >= 1 else { throw TableStructureEngineError.noTableFound }
        let edges = legacyColumnEdges(from: template)
        guard edges.count == template.count + 1 else {
            throw TableStructureEngineError.noTableFound
        }
        var rowEdges: [Double] = [0]
        if rows.count > 1 {
            for index in 0..<(rows.count - 1) {
                rowEdges.append(
                    Double((rows[index].rect.maxY + rows[index + 1].rect.minY) / 2)
                )
            }
        }
        rowEdges.append(1)
        let rowCount = rows.count
        var cellLines = [[[TableStructureLine]]](
            repeating: [[TableStructureLine]](repeating: [], count: template.count),
            count: rowCount
        )
        for (rowIndex, row) in rows.enumerated() {
            let assignments = assign(
                row.cells,
                template: template,
                edges: edges
            )
            for columnIndex in 0..<template.count {
                if let cell = assignments[columnIndex] {
                    let text = cell.text
                    cellLines[rowIndex][columnIndex].append(
                        TableStructureLine(
                            text: text, rect: cell.rect, confidence: cell.confidence
                        )
                    )
                }
            }
        }
        // Reuse buildResult with a legacy shape (no pixel intervals).
        let headerIndex = rows.firstIndex { row in
            row.cells.count >= 2
                && row.cells.allSatisfy { !isNumeric($0.text) && !$0.text.isEmpty }
                && row.cells.contains { containsLetter($0.text) }
        }
        var cells: [BorderlessInferredCell] = []
        cells.reserveCapacity(rowCount * template.count)
        var hasLowConfidence = false
        for row in 0..<rowCount {
            for column in 0..<template.count {
                let assigned = cellLines[row][column]
                if assigned.isEmpty { hasLowConfidence = true }
                let text =
                    assigned.isEmpty
                    ? ""
                    : TableCellTextAssembler.assemble(
                        assigned, preserveLineBreaks: preserveLineBreaks
                    )
                let confidence =
                    assigned.isEmpty
                    ? 0 : (assigned.map(\.confidence).reduce(0, +) / assigned.count)
                let rect = CGRect(
                    x: edges[column],
                    y: rowEdges[row],
                    width: max(0.001, edges[column + 1] - edges[column]),
                    height: max(0.001, rowEdges[row + 1] - rowEdges[row])
                )
                cells.append(
                    BorderlessInferredCell(
                        row: row,
                        column: column,
                        rowSpan: 1,
                        colSpan: 1,
                        rect: rect,
                        lines: assigned,
                        text: text,
                        confidence: confidence
                    )
                )
            }
        }
        var warnings: [TableStructureWarning] = []
        if hasLowConfidence { warnings.append(.lowConfidence) }
        _ = alignment
        return BorderlessGridInferenceResult(
            rowCount: rowCount,
            columnCount: template.count,
            rowEdges: rowEdges,
            columnEdges: edges,
            cells: cells,
            headerRowIndex: headerIndex,
            warnings: warnings,
            rowPixelIntervals: [],
            usedPixelEvidence: false
        )
    }

    private static func legacyColumnEdges(from cells: [TableStructureLine]) -> [Double] {
        guard !cells.isEmpty else { return [] }
        var edges: [Double] = [0]
        if cells.count > 1 {
            for index in 0..<(cells.count - 1) {
                edges.append(
                    Double((cells[index].rect.maxX + cells[index + 1].rect.minX) / 2)
                )
            }
        }
        edges.append(1)
        return edges.sorted()
    }

    private static func assign(
        _ cells: [TableStructureLine],
        template: [TableStructureLine],
        edges: [Double]
    ) -> [Int: TableStructureLine] {
        var result: [Int: TableStructureLine] = [:]
        for cell in cells.sorted(by: { $0.rect.minX < $1.rect.minX }) {
            var best: (index: Int, overlap: CGFloat)?
            for index in template.indices {
                let left = CGFloat(edges[index])
                let right = CGFloat(edges[index + 1])
                let overlap = max(0, min(cell.rect.maxX, right) - max(cell.rect.minX, left))
                if best == nil || overlap > (best?.overlap ?? 0) {
                    best = (index, overlap)
                }
            }
            let target: Int
            if let best, best.overlap > 0 {
                target = best.index
            } else {
                target =
                    template.indices.min {
                        abs(template[$0].rect.midX - cell.rect.midX)
                            < abs(template[$1].rect.midX - cell.rect.midX)
                    } ?? 0
            }
            if let existing = result[target] {
                result[target] = TableStructureLine(
                    text: joinLanguageAware(existing.text, cell.text),
                    rect: existing.rect.union(cell.rect),
                    confidence: min(existing.confidence, cell.confidence)
                )
            } else {
                result[target] = cell
            }
        }
        return result
    }

    private static func mergeFragments(
        _ cells: [TableStructureLine],
        medianHeight: CGFloat
    ) -> [TableStructureLine] {
        let sorted = cells.sorted { $0.rect.minX < $1.rect.minX }
        var merged: [TableStructureLine] = []
        for cell in sorted {
            if let last = merged.last {
                let gap = cell.rect.minX - last.rect.maxX
                if gap <= medianHeight * 0.55 {
                    merged[merged.count - 1] = TableStructureLine(
                        text: joinLanguageAware(last.text, cell.text),
                        rect: last.rect.union(cell.rect),
                        confidence: min(last.confidence, cell.confidence)
                    )
                    continue
                }
            }
            merged.append(cell)
        }
        return merged
    }

    private static func verticalOverlap(_ lhs: CGRect, _ rhs: CGRect) -> CGFloat {
        let overlap = min(lhs.maxY, rhs.maxY) - max(lhs.minY, rhs.minY)
        guard overlap > 0 else { return 0 }
        return overlap / max(0.0001, min(lhs.height, rhs.height))
    }

    private static func median(_ values: [CGFloat]) -> CGFloat {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        if sorted.count.isMultiple(of: 2) {
            return (sorted[middle - 1] + sorted[middle]) / 2
        }
        return sorted[middle]
    }

    private static func isNumeric(_ text: String) -> Bool {
        let cleaned = text.replacingOccurrences(of: ",", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return false }
        return Double(cleaned) != nil
    }

    private static func containsLetter(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            CharacterSet.letters.contains(scalar) || scalar.value >= 0x2E80
        }
    }

    private static func joinLanguageAware(_ left: String, _ right: String) -> String {
        guard !left.isEmpty else { return right }
        guard !right.isEmpty else { return left }
        let leftScalar = left.unicodeScalars.last ?? " "
        let rightScalar = right.unicodeScalars.first ?? " "
        if isCJKOrFullwidth(leftScalar) || isCJKOrFullwidth(rightScalar) {
            return left + right
        }
        return left + " " + right
    }

    private static func isCJKOrFullwidth(_ scalar: UnicodeScalar) -> Bool {
        switch scalar.value {
        case 0x2E80...0x9FFF, 0xF900...0xFAFF, 0xFE30...0xFE4F, 0xFF00...0xFFEF:
            return true
        default:
            return false
        }
    }
}
// swiftlint:enable cyclomatic_complexity function_body_length type_body_length
// swiftlint:enable function_parameter_count identifier_name
