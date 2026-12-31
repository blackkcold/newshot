// swiftlint:disable file_length
// swiftlint:disable cyclomatic_complexity function_body_length type_body_length
// swiftlint:disable function_parameter_count
import CoreGraphics
import Foundation

enum TableSpanEvidenceTier: String, Sendable, Hashable, CaseIterable {
    case ruledGeometry
    case documentAPI
    case ocrPixel

    /// Higher wins a deterministic conflict when support ties.
    var conflictPriority: Int {
        switch self {
        case .ruledGeometry: return 3
        case .ocrPixel: return 2
        case .documentAPI: return 1
        }
    }
}

struct TableSpanRect: Sendable, Equatable, Hashable {
    let row: Int
    let column: Int
    let rowSpan: Int
    let colSpan: Int

    var isSingle: Bool { rowSpan == 1 && colSpan == 1 }
}

struct TableSpanProposal: Sendable, Equatable {
    let rect: TableSpanRect
    let tier: TableSpanEvidenceTier
    let support: Double

    init(
        row: Int,
        column: Int,
        rowSpan: Int,
        colSpan: Int,
        tier: TableSpanEvidenceTier,
        support: Double
    ) {
        self.rect = TableSpanRect(
            row: row, column: column, rowSpan: rowSpan, colSpan: colSpan
        )
        self.tier = tier
        self.support = support
    }
}

struct TableSpanResolution: Sendable, Equatable {
    let rect: TableSpanRect
    let source: TableSpanEvidenceTier?
    let support: Double
}

struct TableSemanticValidation: Sendable, Equatable {
    let isValid: Bool
    let issues: [String]
}

struct TableSpanDecision: Sendable, Equatable {
    let rowCount: Int
    let columnCount: Int
    let resolutions: [TableSpanResolution]
    let semanticValidation: TableSemanticValidation
    let trace: [String]
    let acceptedSpanCount: Int

    var rects: [TableSpanRect] { resolutions.map(\.rect) }
}

/// Arbitrates row/column spans from ruled geometry, Document API snapshots and
/// OCR+pixel evidence. It never mixes topologies: every conflict resolves to a
/// single deterministic winner and the final grid is validated semantically.
enum TableSpanArbiter {
    static func validateSemantics(
        rowCount: Int,
        columnCount: Int,
        rects: [TableSpanRect]
    ) -> TableSemanticValidation {
        var issues: [String] = []
        guard rowCount > 0, columnCount > 0 else {
            return TableSemanticValidation(
                isValid: false, issues: ["invalid_grid_dimensions"]
            )
        }
        guard !rects.isEmpty else {
            return TableSemanticValidation(
                isValid: false, issues: ["empty_grid"]
            )
        }
        let maximumRowSpan = rowCount
        let maximumColSpan = columnCount
        var anchors = Set<Int>()
        var occupied = Set<Int>()
        for rect in rects {
            guard rect.row >= 0, rect.column >= 0,
                rect.rowSpan >= 1, rect.colSpan >= 1
            else {
                issues.append("invalid_span:\(rect.row),\(rect.column)")
                continue
            }
            guard rect.row + rect.rowSpan <= rowCount,
                rect.column + rect.colSpan <= columnCount
            else {
                issues.append("out_of_bounds:\(rect.row),\(rect.column)")
                continue
            }
            let anchor = rect.row * columnCount + rect.column
            if !anchors.insert(anchor).inserted {
                issues.append("duplicate_anchor:\(rect.row),\(rect.column)")
            }
            if rect.rowSpan > maximumRowSpan {
                issues.append("row_span_too_large:\(rect.row),\(rect.column)")
            }
            if rect.colSpan > maximumColSpan {
                issues.append("col_span_too_large:\(rect.row),\(rect.column)")
            }
            if rect.rowSpan > 1, rect.colSpan > 1,
                rect.rowSpan * rect.colSpan >= rowCount * columnCount
            {
                issues.append("whole_table_merge:\(rect.row),\(rect.column)")
            }
            for row in rect.row..<(rect.row + rect.rowSpan) {
                for column in rect.column..<(rect.column + rect.colSpan) {
                    let slot = row * columnCount + column
                    if !occupied.insert(slot).inserted {
                        issues.append("overlap:\(row),\(column)")
                    }
                }
            }
        }
        if occupied.count != rowCount * columnCount {
            issues.append("incomplete_coverage")
        }
        return TableSemanticValidation(
            isValid: issues.isEmpty,
            issues: issues.sorted()
        )
    }

    static func splitAll(rowCount: Int, columnCount: Int) -> [TableSpanRect] {
        var result: [TableSpanRect] = []
        result.reserveCapacity(max(0, rowCount * columnCount))
        for row in 0..<max(0, rowCount) {
            for column in 0..<max(0, columnCount) {
                result.append(
                    TableSpanRect(
                        row: row, column: column, rowSpan: 1, colSpan: 1
                    )
                )
            }
        }
        return result
    }

    /// Resolves proposals deterministically.
    ///
    /// - No pixel evidence and no ruled geometry => no span is ever emitted.
    /// - Document API spans additionally require pixel evidence.
    /// - All conflicts choose one proposal; no hybrid topology is produced.
    static func arbitrate(
        rowCount: Int,
        columnCount: Int,
        proposals: [TableSpanProposal],
        hasPixelEvidence: Bool,
        hasRuledGeometry: Bool = false,
        minimumSupport: Double = 0.5
    ) -> TableSpanDecision {
        var trace: [String] = []
        var validProposals: [TableSpanProposal] = []
        let maximumRowSpan = rowCount
        for proposal in proposals {
            let rect = proposal.rect
            guard proposal.support.isFinite,
                proposal.support >= minimumSupport,
                proposal.support <= 1.0001,
                rect.row >= 0, rect.column >= 0,
                rect.rowSpan >= 1, rect.colSpan >= 1,
                rect.row + rect.rowSpan <= rowCount,
                rect.column + rect.colSpan <= columnCount
            else {
                trace.append(
                    "reject:invalid:\(proposal.tier.rawValue):"
                        + "\(rect.row),\(rect.column),\(rect.rowSpan),\(rect.colSpan)"
                )
                continue
            }
            if rect.rowSpan > maximumRowSpan || rect.colSpan > columnCount {
                trace.append(
                    "reject:max_span:\(proposal.tier.rawValue):"
                        + "\(rect.row),\(rect.column),\(rect.rowSpan),\(rect.colSpan)"
                )
                continue
            }
            if !rect.isSingle {
                if rect.rowSpan * rect.colSpan >= rowCount * columnCount,
                    rowCount * columnCount > 1
                {
                    trace.append(
                        "reject:whole_table:\(proposal.tier.rawValue):"
                            + "\(rect.row),\(rect.column)"
                    )
                    continue
                }
                if proposal.tier == .documentAPI, !hasPixelEvidence {
                    trace.append(
                        "reject:no_pixel_evidence:documentAPI:"
                            + "\(rect.row),\(rect.column),\(rect.rowSpan),\(rect.colSpan)"
                    )
                    continue
                }
                if proposal.tier == .ocrPixel, !hasPixelEvidence {
                    trace.append(
                        "reject:no_pixel_evidence:ocrPixel:"
                            + "\(rect.row),\(rect.column),\(rect.rowSpan),\(rect.colSpan)"
                    )
                    continue
                }
                if proposal.tier == .ruledGeometry, !hasRuledGeometry,
                    !hasPixelEvidence
                {
                    trace.append(
                        "reject:no_geometry_evidence:ruledGeometry:"
                            + "\(rect.row),\(rect.column),\(rect.rowSpan),\(rect.colSpan)"
                    )
                    continue
                }
            }
            validProposals.append(proposal)
        }
        let sorted = validProposals.sorted { left, right in
            if left.tier.conflictPriority != right.tier.conflictPriority {
                return left.tier.conflictPriority > right.tier.conflictPriority
            }
            if left.support != right.support {
                return left.support > right.support
            }
            if left.rect.isSingle != right.rect.isSingle {
                return left.rect.isSingle
            }
            if left.rect.row != right.rect.row { return left.rect.row < right.rect.row }
            if left.rect.column != right.rect.column {
                return left.rect.column < right.rect.column
            }
            if left.rect.rowSpan != right.rect.rowSpan {
                return left.rect.rowSpan < right.rect.rowSpan
            }
            if left.rect.colSpan != right.rect.colSpan {
                return left.rect.colSpan < right.rect.colSpan
            }
            return left.tier.rawValue < right.tier.rawValue
        }
        var occupied: [Int: Int] = [:]
        var resolutions: [TableSpanResolution] = []
        for proposal in sorted {
            let rect = proposal.rect
            let slots = coveredSlots(rect, columnCount: columnCount)
            if slots.contains(where: { occupied[$0] != nil }) {
                trace.append(
                    "skip:overlap:\(proposal.tier.rawValue):"
                        + "\(rect.row),\(rect.column),\(rect.rowSpan),\(rect.colSpan)"
                )
                continue
            }
            let index = resolutions.count
            for slot in slots { occupied[slot] = index }
            resolutions.append(
                TableSpanResolution(
                    rect: rect,
                    source: proposal.tier,
                    support: proposal.support
                )
            )
            trace.append(
                "accept:\(proposal.tier.rawValue):"
                    + "\(rect.row),\(rect.column),\(rect.rowSpan),\(rect.colSpan)"
            )
        }
        for row in 0..<rowCount {
            for column in 0..<columnCount {
                let slot = row * columnCount + column
                guard occupied[slot] == nil else { continue }
                resolutions.append(
                    TableSpanResolution(
                        rect: TableSpanRect(
                            row: row, column: column, rowSpan: 1, colSpan: 1
                        ),
                        source: nil,
                        support: 0
                    )
                )
            }
        }
        resolutions.sort { left, right in
            if left.rect.row != right.rect.row { return left.rect.row < right.rect.row }
            return left.rect.column < right.rect.column
        }
        let validation = validateSemantics(
            rowCount: rowCount,
            columnCount: columnCount,
            rects: resolutions.map(\.rect)
        )
        if !validation.isValid {
            trace.append("fallback:split_all:\(validation.issues.joined(separator: "|"))")
            let safe = splitAll(rowCount: rowCount, columnCount: columnCount).map {
                TableSpanResolution(rect: $0, source: nil, support: 0)
            }
            return TableSpanDecision(
                rowCount: rowCount,
                columnCount: columnCount,
                resolutions: safe,
                semanticValidation: validateSemantics(
                    rowCount: rowCount,
                    columnCount: columnCount,
                    rects: safe.map(\.rect)
                ),
                trace: trace,
                acceptedSpanCount: 0
            )
        }
        return TableSpanDecision(
            rowCount: rowCount,
            columnCount: columnCount,
            resolutions: resolutions,
            semanticValidation: validation,
            trace: trace,
            acceptedSpanCount: resolutions.filter { !$0.rect.isSingle }.count
        )
    }

    private static func coveredSlots(
        _ rect: TableSpanRect,
        columnCount: Int
    ) -> [Int] {
        var slots: [Int] = []
        slots.reserveCapacity(rect.rowSpan * rect.colSpan)
        for row in rect.row..<(rect.row + rect.rowSpan) {
            for column in rect.column..<(rect.column + rect.colSpan) {
                slots.append(row * columnCount + column)
            }
        }
        return slots
    }

    // MARK: - Ruled geometry validation

    /// Validates ruled pixel-grid spans and merges cells whose separating rule
    /// does not actually cover their shared range (text strokes near a rule end
    /// can otherwise look like a weak internal edge).
    static func reconcileRuledGeometry(
        _ geometry: RuledGridGeometry,
        evidence: TablePixelEvidence,
        lineEvidence: GridLineEvidence? = nil
    ) -> RuledGridGeometry {
        let rowCount = geometry.rowCount
        let columnCount = geometry.columnCount
        guard rowCount > 0, columnCount > 0, !geometry.cells.isEmpty else {
            return geometry
        }
        let rawRects = geometry.cells.map {
            TableSpanRect(
                row: $0.row, column: $0.column,
                rowSpan: $0.rowSpan, colSpan: $0.colSpan
            )
        }
        let initialValidation = validateSemantics(
            rowCount: rowCount, columnCount: columnCount, rects: rawRects
        )
        if !initialValidation.isValid {
            return splitGeometry(geometry, evidence: evidence)
        }
        guard let lines = lineEvidence ?? GridLineEvidence.extract(from: evidence)
        else { return geometry }
        let verticalLines = lines.verticalLines
        let horizontalLines = lines.horizontalLines
        var rects = rawRects
        var inkByRect: [TableSpanRect: Bool] = [:]
        for cell in geometry.cells {
            let rect = TableSpanRect(
                row: cell.row, column: cell.column,
                rowSpan: cell.rowSpan, colSpan: cell.colSpan
            )
            inkByRect[rect] = (inkByRect[rect] ?? false) || cell.hasInk
        }
        for _ in 0..<8 {
            var changed = false
            for mergeColumns in [true, false] {
                guard
                    let merge = findRuledMerge(
                        rects: rects,
                        rowCount: rowCount,
                        columnCount: columnCount,
                        geometry: geometry,
                        evidence: evidence,
                        lines: mergeColumns ? verticalLines : horizontalLines,
                        mergeColumns: mergeColumns
                    )
                else { continue }
                if let updated = applyMerge(
                    merge, rects: &rects, inkByRect: &inkByRect,
                    rowCount: rowCount, columnCount: columnCount
                ) {
                    rects = updated
                    changed = true
                }
            }
            if !changed { break }
        }
        let validation = validateSemantics(
            rowCount: rowCount, columnCount: columnCount, rects: rects
        )
        guard validation.isValid else { return splitGeometry(geometry, evidence: evidence) }
        let cells = rects.map { rect -> RuledGridCell in
            let xStart = geometry.columnEdges[rect.column]
            let xEnd = geometry.columnEdges[rect.column + rect.colSpan]
            let yStart = geometry.rowEdges[rect.row]
            let yEnd = geometry.rowEdges[rect.row + rect.rowSpan]
            return RuledGridCell(
                row: rect.row,
                column: rect.column,
                rowSpan: rect.rowSpan,
                colSpan: rect.colSpan,
                rect: CGRect(
                    x: xStart, y: yStart, width: xEnd - xStart, height: yEnd - yStart
                ),
                hasInk: inkByRect[rect] ?? false
            )
        }.sorted { left, right in
            if left.row != right.row { return left.row < right.row }
            return left.column < right.column
        }
        return RuledGridGeometry(
            width: geometry.width,
            height: geometry.height,
            columnEdges: geometry.columnEdges,
            rowEdges: geometry.rowEdges,
            cells: cells,
            warnings: geometry.warnings
        )
    }

    private struct RuledMerge {
        let first: TableSpanRect
        let second: TableSpanRect
        let merged: TableSpanRect
    }

    private static func findRuledMerge(
        rects: [TableSpanRect],
        rowCount: Int,
        columnCount: Int,
        geometry: RuledGridGeometry,
        evidence: TablePixelEvidence,
        lines: [GridLine],
        mergeColumns: Bool
    ) -> RuledMerge? {
        var owner: [Int: Int] = [:]
        for (index, rect) in rects.enumerated() {
            for slot in coveredSlots(rect, columnCount: columnCount) {
                owner[slot] = index
            }
        }
        let maximumRowSpan = rowCount
        for index in rects.indices {
            let first = rects[index]
            let neighborSlot: Int?
            if mergeColumns {
                neighborSlot =
                    first.column + first.colSpan < columnCount
                    ? first.row * columnCount + first.column + first.colSpan : nil
            } else {
                neighborSlot =
                    first.row + first.rowSpan < rowCount
                    ? (first.row + first.rowSpan) * columnCount + first.column : nil
            }
            guard let neighborSlot, let otherIndex = owner[neighborSlot],
                otherIndex != index
            else { continue }
            let second = rects[otherIndex]
            let merged: TableSpanRect
            if mergeColumns {
                guard first.row == second.row, first.rowSpan == second.rowSpan,
                    second.column == first.column + first.colSpan
                else { continue }
                merged = TableSpanRect(
                    row: first.row, column: first.column,
                    rowSpan: first.rowSpan, colSpan: first.colSpan + second.colSpan
                )
            } else {
                guard first.column == second.column,
                    first.colSpan == second.colSpan,
                    second.row == first.row + first.rowSpan
                else { continue }
                merged = TableSpanRect(
                    row: first.row, column: first.column,
                    rowSpan: first.rowSpan + second.rowSpan, colSpan: first.colSpan
                )
            }
            if merged.rowSpan > maximumRowSpan || merged.colSpan > columnCount {
                continue
            }
            if merged.rowSpan > 1, merged.colSpan > 1,
                merged.rowSpan * merged.colSpan >= rowCount * columnCount
            {
                continue
            }
            let linePosition: Double
            let rangeStart: Double
            let rangeEnd: Double
            let positionCoordinate: Double
            if mergeColumns {
                // Side-by-side cells: check the vertical rule between columns.
                linePosition = geometry.columnEdges[first.column + first.colSpan]
                rangeStart = geometry.rowEdges[merged.row]
                rangeEnd = geometry.rowEdges[merged.row + merged.rowSpan]
                positionCoordinate = linePosition * Double(geometry.width)
            } else {
                // Vertically stacked cells: check the horizontal rule.
                linePosition = geometry.rowEdges[first.row + first.rowSpan]
                rangeStart = geometry.columnEdges[merged.column]
                rangeEnd = geometry.columnEdges[merged.column + merged.colSpan]
                positionCoordinate = linePosition * Double(geometry.height)
            }
            if lineIsPresent(
                lines: lines,
                evidence: evidence,
                position: positionCoordinate,
                rangeStart: rangeStart,
                rangeEnd: rangeEnd,
                horizontal: !mergeColumns
            ) {
                continue
            }
            return RuledMerge(first: first, second: second, merged: merged)
        }
        return nil
    }

    private static func applyMerge(
        _ merge: RuledMerge,
        rects: inout [TableSpanRect],
        inkByRect: inout [TableSpanRect: Bool],
        rowCount: Int,
        columnCount: Int
    ) -> [TableSpanRect]? {
        var updated: [TableSpanRect] = []
        updated.reserveCapacity(rects.count - 1)
        for rect in rects {
            if rect == merge.first || rect == merge.second { continue }
            updated.append(rect)
        }
        updated.append(merge.merged)
        updated.sort { left, right in
            if left.row != right.row { return left.row < right.row }
            return left.column < right.column
        }
        let validation = validateSemantics(
            rowCount: rowCount, columnCount: columnCount, rects: updated
        )
        guard validation.isValid else { return nil }
        let ink =
            (inkByRect[merge.first] ?? false) || (inkByRect[merge.second] ?? false)
        inkByRect[merge.merged] = ink
        return updated
    }

    /// True when a detected rule actually covers the shared cell range. A rule
    /// that exists elsewhere on the same axis but stops before this range does
    /// not count as a real internal boundary.
    private static func lineIsPresent(
        lines: [GridLine],
        evidence: TablePixelEvidence,
        position: Double,
        rangeStart: Double,
        rangeEnd: Double,
        horizontal: Bool
    ) -> Bool {
        let rasterWidth = evidence.width
        let rasterHeight = evidence.height
        let axisLength = horizontal ? rasterWidth : rasterHeight
        let tolerance = max(3.0, 0.012 * Double(axisLength))
        guard
            let nearest = lines.min(by: {
                abs($0.position - position) < abs($1.position - position)
            }), abs(nearest.position - position) <= tolerance
        else {
            // No line was recovered at all: stay conservative and keep the
            // geometry's split rather than inventing a merge.
            return true
        }
        let start: Double
        let end: Double
        let spanLength: Double
        if horizontal {
            start = rangeStart * Double(rasterWidth)
            end = rangeEnd * Double(rasterWidth)
            spanLength = max(1, end - start)
        } else {
            start = rangeStart * Double(rasterHeight)
            end = rangeEnd * Double(rasterHeight)
            spanLength = max(1, end - start)
        }
        let inset = 4.0
        let low = start + inset
        let high = end - inset
        guard high > low else { return true }
        var covered = 0.0
        for segment in nearest.segments {
            let segmentLow = Double(segment.start)
            let segmentHigh = Double(segment.end)
            let overlap = max(0, min(high, segmentHigh) - max(low, segmentLow))
            covered += overlap
        }
        let coverage = covered / spanLength
        if coverage >= 0.25 { return true }
        // The line detector can drop a short real segment (for example at a
        // tinted header); trust strong pixel support before merging.
        return pixelEdgeSupport(
            evidence: evidence,
            position: position,
            rangeStart: rangeStart,
            rangeEnd: rangeEnd,
            horizontal: horizontal
        ) >= 0.80
    }

    private static func pixelEdgeSupport(
        evidence: TablePixelEvidence,
        position: Double,
        rangeStart: Double,
        rangeEnd: Double,
        horizontal: Bool
    ) -> Double {
        let width = evidence.width
        let height = evidence.height
        let center = Int(position.rounded())
        let start: Int
        let end: Int
        let low: Int
        let high: Int
        if horizontal {
            start = max(0, Int((rangeStart * Double(width)).rounded()) + 4)
            end = min(width, Int((rangeEnd * Double(width)).rounded()) - 4)
            low = max(0, center - 3)
            high = min(height - 1, center + 3)
        } else {
            start = max(0, Int((rangeStart * Double(height)).rounded()) + 4)
            end = min(height, Int((rangeEnd * Double(height)).rounded()) - 4)
            low = max(0, center - 3)
            high = min(width - 1, center + 3)
        }
        guard end > start, low <= high else { return 0 }
        let border = evidence.raster.border
        var presence: [Bool] = []
        presence.reserveCapacity(end - start)
        for index in start..<end {
            var found = false
            if horizontal {
                for rowIndex in low...high where border[rowIndex * width + index] != 0 {
                    found = true
                    break
                }
            } else {
                for columnIndex in low...high where border[index * width + columnIndex] != 0 {
                    found = true
                    break
                }
            }
            presence.append(found)
        }
        guard !presence.isEmpty else { return 0 }
        let supported = presence.reduce(0) { $0 + ($1 ? 1 : 0) }
        let coverage = Double(supported) / Double(presence.count)
        if coverage >= 0.55 { return coverage }
        guard coverage >= 0.12 else { return coverage }
        var runStart = -1
        var last = -1
        var best = 0
        for (index, present) in presence.enumerated() where present {
            if runStart < 0 {
                runStart = index
                last = index
            } else if index - last - 1 <= 4 {
                last = index
            } else {
                best = max(best, last - runStart + 1)
                runStart = index
                last = index
            }
        }
        if runStart >= 0 { best = max(best, last - runStart + 1) }
        let bridged = Double(best) / Double(presence.count)
        return bridged >= 0.55 ? bridged : coverage
    }

    private static func splitGeometry(
        _ geometry: RuledGridGeometry,
        evidence: TablePixelEvidence
    ) -> RuledGridGeometry {
        let rowCount = geometry.rowCount
        let columnCount = geometry.columnCount
        guard rowCount > 0, columnCount > 0 else { return geometry }
        var cells: [RuledGridCell] = []
        cells.reserveCapacity(rowCount * columnCount)
        for row in 0..<rowCount {
            for column in 0..<columnCount {
                let xStart = geometry.columnEdges[column]
                let xEnd = geometry.columnEdges[column + 1]
                let yStart = geometry.rowEdges[row]
                let yEnd = geometry.rowEdges[row + 1]
                let rect = CGRect(
                    x: xStart, y: yStart, width: xEnd - xStart, height: yEnd - yStart
                )
                cells.append(
                    RuledGridCell(
                        row: row, column: column, rowSpan: 1, colSpan: 1,
                        rect: rect,
                        hasInk: evidence.hasInk(inNormalizedRect: rect, minimumPixels: 4)
                    )
                )
            }
        }
        return RuledGridGeometry(
            width: geometry.width,
            height: geometry.height,
            columnEdges: geometry.columnEdges,
            rowEdges: geometry.rowEdges,
            cells: cells,
            warnings: geometry.warnings
        )
    }

    // MARK: - Direct Document snapshot spans

    /// Resolves Document API snapshot spans against pixel/OCR evidence.
    ///
    /// Without sufficient pixel evidence no Apple span is preserved and the
    /// grid is split into 1x1 cells. With matching inferred grid evidence, an
    /// Apple span is kept only when pixel text clusters do not contradict it.
    static func resolveDocumentSpans(
        rowCount: Int,
        columnCount: Int,
        snapshotRects: [TableSpanRect],
        evidence: TablePixelEvidence?,
        inferredGrid: BorderlessGridInferenceResult?
    ) -> TableSpanDecision {
        let hasPixelEvidence =
            evidence.map { !$0.stats.isEmpty && $0.stats.hasForeground } ?? false
        let inferredMatches =
            inferredGrid?.rowCount == rowCount && inferredGrid?.columnCount == columnCount
            && inferredGrid?.usedPixelEvidence == true
        var proposals: [TableSpanProposal] = []
        for rect in snapshotRects where !rect.isSingle {
            if hasPixelEvidence, inferredMatches, let grid = inferredGrid {
                if documentSpanSupported(rect, grid: grid) {
                    proposals.append(
                        TableSpanProposal(
                            row: rect.row, column: rect.column,
                            rowSpan: rect.rowSpan, colSpan: rect.colSpan,
                            tier: .documentAPI, support: 0.6
                        )
                    )
                } else {
                    for row in rect.row..<(rect.row + rect.rowSpan) {
                        for column in rect.column..<(rect.column + rect.colSpan) {
                            proposals.append(
                                TableSpanProposal(
                                    row: row, column: column,
                                    rowSpan: 1, colSpan: 1,
                                    tier: .ocrPixel, support: 0.9
                                )
                            )
                        }
                    }
                }
            } else {
                // Not enough independent pixel/geometry evidence: conservative
                // split, never keep an unverified Apple span.
                proposals.append(
                    TableSpanProposal(
                        row: rect.row, column: rect.column,
                        rowSpan: 1, colSpan: 1, tier: .documentAPI, support: 1.0
                    )
                )
            }
        }
        return arbitrate(
            rowCount: rowCount,
            columnCount: columnCount,
            proposals: proposals,
            hasPixelEvidence: hasPixelEvidence,
            hasRuledGeometry: false
        )
    }

    private static func documentSpanSupported(
        _ rect: TableSpanRect,
        grid: BorderlessGridInferenceResult
    ) -> Bool {
        guard rect.row >= 0, rect.column >= 0,
            rect.row + rect.rowSpan <= grid.rowCount,
            rect.column + rect.colSpan <= grid.columnCount
        else { return false }
        if rect.rowSpan == 1, rect.colSpan == 1 { return true }
        let left = grid.columnEdges[rect.column]
        let right = grid.columnEdges[rect.column + rect.colSpan]
        if rect.colSpan > 1 {
            var rowsWithMultipleClusters = 0
            for row in rect.row..<(rect.row + rect.rowSpan)
            where row < grid.rowPixelIntervals.count {
                let intervals = grid.rowPixelIntervals[row]
                let overlapping = intervals.filter { interval in
                    let center = (interval.lowerBound + interval.upperBound) / 2
                    return center >= left && center <= right
                }
                if overlapping.count > 1 { rowsWithMultipleClusters += 1 }
                // A single cluster that clearly sits outside the spanned
                // columns and no cluster inside means the span is empty/unsure.
                if overlapping.count == 1, rect.rowSpan == 1 {
                    let interval = overlapping[0]
                    let width = max(0.0001, interval.upperBound - interval.lowerBound)
                    let columnsCovered =
                        width / max(0.0001, (right - left) / Double(rect.colSpan))
                    if columnsCovered > 1.6 { return false }
                }
            }
            if rowsWithMultipleClusters > 0 { return false }
        }
        if rect.rowSpan > 1 {
            var rowsWithInk = 0
            for row in rect.row..<(rect.row + rect.rowSpan)
            where row < grid.rowPixelIntervals.count {
                let intervals = grid.rowPixelIntervals[row]
                let overlapping = intervals.filter { interval in
                    let center = (interval.lowerBound + interval.upperBound) / 2
                    return center >= left && center <= right
                }
                if !overlapping.isEmpty { rowsWithInk += 1 }
            }
            if rowsWithInk > 1 { return false }
            if rect.colSpan > 1, rowsWithInk == 0 { return false }
        }
        return true
    }
}
// swiftlint:enable cyclomatic_complexity function_body_length type_body_length
// swiftlint:enable function_parameter_count
