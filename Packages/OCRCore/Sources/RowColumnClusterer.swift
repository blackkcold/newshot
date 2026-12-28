// swiftlint:disable cyclomatic_complexity function_body_length
import CoreGraphics
import Foundation

enum RowColumnAxis: String, Sendable, Hashable {
    /// Along y: row boundaries / row ink projection.
    case vertical
    /// Along x: column boundaries / column ink projection.
    case horizontal
}

enum ClusterBoundarySource: String, Sendable, Hashable {
    case line
    case whitespace
    case ocr
}

struct AxisBoundaryCluster: Sendable, Equatable {
    let center: Double
    let weight: Double
    let source: ClusterBoundarySource
}

struct OCRRowGroup: Sendable, Equatable {
    let rect: CGRect
    let cells: [TableStructureLine]
}

struct OCRGridAlignment: Sendable, Equatable {
    let rows: [OCRRowGroup]
    let columnCenters: [Double]
    let columnBoundaries: [Double]
    let rowBoundaries: [Double]
    let occupiedColumnCounts: [Int]
    let filledSlots: Int
    let totalSlots: Int
    let fillRatio: Double
    let repeatedColumnCount: Int
    let alignedRowCount: Int
    let maxColumnsInRow: Int
    let medianCellWidth: Double
    let medianCellHeight: Double

    var rowCount: Int { rows.count }
    var columnCount: Int { columnCenters.count }

    var proseLike: Bool {
        rowCount >= 2 && (maxColumnsInRow < 2 || columnCount < 2)
    }

    var twoColumnProseLike: Bool {
        columnCount == 2 && maxColumnsInRow <= 2 && medianCellWidth > 0.28
    }

    var sparseLayout: Bool {
        guard totalSlots > 0 else { return true }
        return fillRatio < 0.55 || repeatedColumnCount < min(columnCount, 2)
    }
}

/// Adaptive clustering shared by preflight and later borderless inference.
enum RowColumnClusterer {
    static func adaptiveTolerance(evidence: TablePixelEvidence) -> Double {
        let longest = Double(max(evidence.width, evidence.height))
        return max(0.004, min(0.03, 4.0 / max(1, longest)))
    }

    /// Weighted 1D clustering with an adaptive merge distance; returns merged
    /// centers sorted ascending. Inputs use normalized 0...1 coordinates.
    static func clusterLinePositions(
        _ positions: [(position: Double, weight: Double)],
        tolerance: Double
    ) -> [AxisBoundaryCluster] {
        let filtered = positions.filter { $0.position.isFinite && $0.position >= 0 && $0.position <= 1 }
        guard !filtered.isEmpty else { return [] }
        let sorted = filtered.sorted { $0.position < $1.position }
        let mergeGap = max(0.0005, tolerance)
        var groups: [[(position: Double, weight: Double)]] = []
        for entry in sorted {
            if let last = groups.last?.last, entry.position - last.position <= mergeGap {
                groups[groups.count - 1].append(entry)
            } else {
                groups.append([entry])
            }
        }
        var result: [AxisBoundaryCluster] = []
        for group in groups {
            let totalWeight = group.reduce(0.0) { $0 + max(0.0, $1.weight) }
            let weight = totalWeight > 0 ? totalWeight : Double(group.count)
            let weighted = group.reduce(0.0) { $0 + $1.position * max(0.0001, $1.weight) }
            let center =
                totalWeight > 0 ? weighted / totalWeight : group.map(\.position).reduce(0, +) / Double(group.count)
            result.append(AxisBoundaryCluster(center: center, weight: weight, source: .line))
        }
        var deduped: [AxisBoundaryCluster] = []
        for cluster in result {
            if let last = deduped.last, cluster.center - last.center <= mergeGap {
                let combinedWeight = last.weight + cluster.weight
                let combinedCenter =
                    (last.center * last.weight + cluster.center * cluster.weight)
                    / max(0.0001, combinedWeight)
                deduped[deduped.count - 1] = AxisBoundaryCluster(
                    center: combinedCenter,
                    weight: combinedWeight,
                    source: last.source
                )
            } else {
                deduped.append(cluster)
            }
        }
        return deduped
    }

    static func clusterLinePositions(
        normalized positions: [Double],
        evidence: TablePixelEvidence
    ) -> [AxisBoundaryCluster] {
        let entries = positions.map { (position: $0, weight: 1.0) }
        return clusterLinePositions(entries, tolerance: adaptiveTolerance(evidence: evidence))
    }

    /// Ink projection along an axis, normalized by the perpendicular dimension.
    static func inkProjection(
        evidence: TablePixelEvidence,
        axis: RowColumnAxis
    ) -> [Double] {
        let width = evidence.width
        let height = evidence.height
        let ink = evidence.raster.ink
        if axis == .vertical {
            let denominator = Double(max(1, width))
            var projection = [Double](repeating: 0, count: height)
            for row in 0..<height {
                let base = row * width
                var count = 0
                for column in 0..<width where ink[base + column] != 0 { count += 1 }
                projection[row] = Double(count) / denominator
            }
            return projection
        }
        let denominator = Double(max(1, height))
        var projection = [Double](repeating: 0, count: width)
        for row in 0..<height {
            let base = row * width
            for column in 0..<width where ink[base + column] != 0 {
                projection[column] += 1
            }
        }
        for column in 0..<width {
            projection[column] /= denominator
        }
        return projection
    }

    /// Blank runs in the ink projection, returned as normalized ranges.
    static func whitespaceBands(
        evidence: TablePixelEvidence,
        axis: RowColumnAxis,
        threshold: Double = 0.0005,
        minRunFraction: Double = 0.01
    ) -> [ClosedRange<Double>] {
        let projection = inkProjection(evidence: evidence, axis: axis)
        let length = projection.count
        guard length > 0 else { return [] }
        let minimumRun = max(2, Int((Double(length) * minRunFraction).rounded()))
        var bands: [ClosedRange<Double>] = []
        var start: Int?
        for index in 0..<length {
            if projection[index] <= threshold {
                if start == nil { start = index }
            } else if let begin = start {
                if index - begin >= minimumRun {
                    bands.append(
                        Double(begin) / Double(length)...Double(index - 1) / Double(length)
                    )
                }
                start = nil
            }
        }
        if let begin = start, length - begin >= minimumRun {
            bands.append(Double(begin) / Double(length)...Double(length - 1) / Double(length))
        }
        return bands
    }

    /// Ink runs along an axis, returned as normalized ranges.
    static func inkBands(
        evidence: TablePixelEvidence,
        axis: RowColumnAxis,
        threshold: Double = 0.002,
        minRunFraction: Double = 0.01
    ) -> [ClosedRange<Double>] {
        let projection = inkProjection(evidence: evidence, axis: axis)
        let length = projection.count
        guard length > 0 else { return [] }
        let minimumRun = max(2, Int((Double(length) * minRunFraction).rounded()))
        var bands: [ClosedRange<Double>] = []
        var start: Int?
        for index in 0..<length {
            if projection[index] > threshold {
                if start == nil { start = index }
            } else if let begin = start {
                if index - begin >= minimumRun {
                    bands.append(
                        Double(begin) / Double(length)...Double(index - 1) / Double(length)
                    )
                }
                start = nil
            }
        }
        if let begin = start, length - begin >= minimumRun {
            bands.append(Double(begin) / Double(length)...Double(length - 1) / Double(length))
        }
        return bands
    }

    /// Groups OCR lines into visual rows and aligns cells into columns. Pure
    /// geometry with no engine assumptions; used by preflight layout checks.
    static func alignOCRLines(_ input: [TableStructureLine]) -> OCRGridAlignment {
        let lines = input.compactMap { line -> TableStructureLine? in
            let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            let rect = line.rect
            guard rect.minX.isFinite, rect.minY.isFinite,
                rect.width.isFinite, rect.height.isFinite,
                rect.width > 0, rect.height > 0
            else { return nil }
            let clipped = rect.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
            guard !clipped.isNull, clipped.width > 0, clipped.height > 0 else { return nil }
            return TableStructureLine(text: text, rect: clipped, confidence: line.confidence)
        }
        guard !lines.isEmpty else {
            return OCRGridAlignment(
                rows: [],
                columnCenters: [],
                columnBoundaries: [],
                rowBoundaries: [],
                occupiedColumnCounts: [],
                filledSlots: 0,
                totalSlots: 0,
                fillRatio: 0,
                repeatedColumnCount: 0,
                alignedRowCount: 0,
                maxColumnsInRow: 0,
                medianCellWidth: 0,
                medianCellHeight: 0
            )
        }
        let sorted = lines.sorted { left, right in
            if abs(left.rect.minY - right.rect.minY) > 0.004 {
                return left.rect.minY < right.rect.minY
            }
            return left.rect.minX < right.rect.minX
        }
        let medianHeight = median(sorted.map(\.rect.height))
        var rowGroups: [(rect: CGRect, cells: [TableStructureLine])] = []
        for line in sorted {
            if let last = rowGroups.last, verticalOverlap(line.rect, last.rect) >= 0.5 {
                var updated = last
                updated.rect = updated.rect.union(line.rect)
                updated.cells.append(line)
                rowGroups[rowGroups.count - 1] = updated
            } else {
                rowGroups.append((rect: line.rect, cells: [line]))
            }
        }
        let rows = rowGroups.map { group -> OCRRowGroup in
            let merged = mergeFragments(group.cells, medianHeight: medianHeight)
            let rect = merged.reduce(group.rect) { partial, line in
                partial.union(line.rect)
            }
            return OCRRowGroup(rect: rect, cells: merged)
        }
        let allCells = rows.flatMap(\.cells)
        let medianWidth = median(allCells.map(\.rect.width))
        let maximumRowCells = rows.map(\.cells.count).max() ?? 0
        let templateRow = rows.first { $0.cells.count == maximumRowCells }
        let templateCells = (templateRow?.cells ?? []).sorted { left, right in
            if left.rect.midX != right.rect.midX { return left.rect.midX < right.rect.midX }
            return left.rect.minX < right.rect.minX
        }
        var columnCenters = templateCells.map { Double($0.rect.midX) }
        if columnCenters.count >= 2 {
            var mergedCenters: [Double] = []
            for center in columnCenters {
                if let last = mergedCenters.last, center - last <= max(medianHeight * 0.25, 0.004) {
                    mergedCenters[mergedCenters.count - 1] = (last + center) / 2.0
                } else {
                    mergedCenters.append(center)
                }
            }
            columnCenters = mergedCenters
        }
        if columnCenters.isEmpty {
            columnCenters = clusterColumnCenters(
                allCells,
                tolerance: max(medianHeight * 0.75, 0.008)
            )
        }
        var boundaries: [Double] = [0]
        if columnCenters.count > 1 {
            for index in 0..<(columnCenters.count - 1) {
                boundaries.append((columnCenters[index] + columnCenters[index + 1]) / 2.0)
            }
        }
        boundaries.append(1)
        var rowBoundaries: [Double] = [0]
        if rows.count > 1 {
            for index in 0..<(rows.count - 1) {
                let mid = (rows[index].rect.maxY + rows[index + 1].rect.minY) / 2.0
                rowBoundaries.append(Double(max(0, min(1, mid))))
            }
        }
        rowBoundaries.append(1)
        var occupied = [Int](repeating: 0, count: columnCenters.count)
        var filled = 0
        var alignedRows = 0
        var maxColumns = 0
        let columnCount = columnCenters.count
        for row in rows {
            var assigned = Set<Int>()
            let sortedCells = row.cells.sorted { $0.rect.minX < $1.rect.minX }
            if sortedCells.count == columnCount {
                for index in 0..<columnCount { assigned.insert(index) }
            } else {
                for cell in sortedCells {
                    guard let column = columnIndex(for: cell.rect, boundaries: boundaries),
                        column < columnCount
                    else { continue }
                    assigned.insert(column)
                }
            }
            maxColumns = max(maxColumns, assigned.count)
            if assigned.count >= 2 { alignedRows += 1 }
            filled += assigned.count
            for column in assigned where column < occupied.count {
                occupied[column] += 1
            }
        }
        let total = rows.count * max(1, columnCenters.count)
        let repeatedColumns = occupied.filter { $0 >= 2 }.count
        return OCRGridAlignment(
            rows: rows,
            columnCenters: columnCenters,
            columnBoundaries: boundaries,
            rowBoundaries: rowBoundaries,
            occupiedColumnCounts: occupied,
            filledSlots: filled,
            totalSlots: total,
            fillRatio: Double(filled) / Double(max(1, total)),
            repeatedColumnCount: repeatedColumns,
            alignedRowCount: alignedRows,
            maxColumnsInRow: maxColumns,
            medianCellWidth: medianWidth,
            medianCellHeight: medianHeight
        )
    }

    /// Combines explicit line positions with OCR/whitespace fallback along one
    /// axis. Explicit lines win when at least two clustered boundaries exist;
    /// otherwise OCR alignment edges or whitespace-band centers are used.
    static func rowColumnBoundaries(
        linePositions: [Double],
        evidence: TablePixelEvidence,
        ocrLines: [TableStructureLine],
        axis: RowColumnAxis
    ) -> [AxisBoundaryCluster] {
        let tolerance = adaptiveTolerance(evidence: evidence)
        let lineClusters = clusterLinePositions(
            linePositions.map { (position: $0, weight: 1.0) },
            tolerance: tolerance
        )
        if lineClusters.count >= 2 {
            return lineClusters
        }
        let alignment = alignOCRLines(ocrLines)
        let alignmentEdges: [Double]
        if axis == .vertical {
            alignmentEdges = Array(alignment.rowBoundaries.dropFirst().dropLast())
        } else {
            alignmentEdges = Array(alignment.columnBoundaries.dropFirst().dropLast())
        }
        if alignmentEdges.count >= 1 {
            return alignmentEdges.map {
                AxisBoundaryCluster(center: $0, weight: 1.0, source: .ocr)
            }
        }
        let whitespace = whitespaceBands(evidence: evidence, axis: axis)
        let centers = whitespace.map { ($0.lowerBound + $0.upperBound) / 2.0 }
        if !centers.isEmpty {
            return clusterLinePositions(
                centers.map { (position: $0, weight: 1.0) },
                tolerance: tolerance
            ).map { AxisBoundaryCluster(center: $0.center, weight: $0.weight, source: .whitespace) }
        }
        return lineClusters
    }

    // MARK: - Helpers

    private static func mergeFragments(
        _ cells: [TableStructureLine],
        medianHeight: CGFloat
    ) -> [TableStructureLine] {
        let sorted = cells.sorted { left, right in
            if left.rect.minX != right.rect.minX { return left.rect.minX < right.rect.minX }
            return left.rect.minY < right.rect.minY
        }
        var merged: [TableStructureLine] = []
        for cell in sorted {
            if let last = merged.last {
                let gap = cell.rect.minX - last.rect.maxX
                if gap <= medianHeight * 0.55 {
                    let text = last.text + (gap > medianHeight * 0.15 ? " " : "") + cell.text
                    merged[merged.count - 1] = TableStructureLine(
                        text: text,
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

    private static func clusterColumnCenters(
        _ cells: [TableStructureLine],
        tolerance: Double
    ) -> [Double] {
        guard !cells.isEmpty else { return [] }
        let entries = cells.map { cell -> (position: Double, weight: Double) in
            let weight = max(1.0, Double(cell.rect.width) * 100.0)
            return (Double(cell.rect.midX), weight)
        }
        let sorted = entries.sorted { $0.position < $1.position }
        var groups: [[(position: Double, weight: Double)]] = []
        for entry in sorted {
            if let last = groups.last?.last, entry.position - last.position <= tolerance {
                groups[groups.count - 1].append(entry)
            } else {
                groups.append([entry])
            }
        }
        return groups.map { group in
            let total = group.reduce(0.0) { $0 + $1.weight }
            guard total > 0 else { return group.map(\.position).reduce(0, +) / Double(group.count) }
            return group.reduce(0.0) { $0 + $1.position * $1.weight } / total
        }
    }

    private static func columnIndex(for rect: CGRect, boundaries: [Double]) -> Int? {
        guard boundaries.count >= 2 else { return nil }
        var bestIndex = 0
        var bestOverlap: CGFloat = -1
        for index in 0..<(boundaries.count - 1) {
            let left = CGFloat(boundaries[index])
            let right = CGFloat(boundaries[index + 1])
            let overlap = max(0, min(rect.maxX, right) - max(rect.minX, left))
            if overlap > bestOverlap {
                bestOverlap = overlap
                bestIndex = index
            }
        }
        if bestOverlap > 0 { return bestIndex }
        let mid = Double(rect.midX)
        return boundaries.indices.dropLast().min {
            abs((boundaries[$0] + boundaries[$0 + 1]) / 2.0 - mid)
                < abs((boundaries[$1] + boundaries[$1 + 1]) / 2.0 - mid)
        }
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
}
// swiftlint:enable cyclomatic_complexity function_body_length
