// swiftlint:disable cyclomatic_complexity function_body_length
import CoreGraphics
import Foundation

struct TableCandidate: Sendable, Equatable {
    let structure: TableStructure
    let prior: Double

    init(structure: TableStructure, prior: Double = 0) {
        self.structure = structure
        self.prior = prior
    }
}

struct TableScoringContext: Sendable {
    let evidence: TablePixelEvidence?
    let lines: [TableStructureLine]
    let preflight: TablePreflightResult?
    let inferredGrid: BorderlessGridInferenceResult?

    init(
        evidence: TablePixelEvidence? = nil,
        lines: [TableStructureLine] = [],
        preflight: TablePreflightResult? = nil,
        inferredGrid: BorderlessGridInferenceResult? = nil
    ) {
        self.evidence = evidence
        self.lines = lines
        self.preflight = preflight
        self.inferredGrid = inferredGrid
    }
}

struct TableCandidateValidation: Sendable, Equatable {
    let isValid: Bool
    let topologyValid: Bool
    let semanticValid: Bool
    let issues: [String]
}

struct TableCandidateScore: Sendable, Equatable {
    let total: Double
    let validation: TableCandidateValidation
    let components: [String: Double]
}

struct TableCandidateSelection: Sendable, Equatable {
    let chosenIndex: Int?
    let chosen: TableCandidate?
    let scores: [TableCandidateScore]
    let trace: [String]
    let rejectedLowScoreIndices: [Int]
    let invalidIndices: [Int]
}

/// Deterministic candidate scoring and fallback. Candidates are never mixed;
/// valid candidates are ranked deterministically, with pixel-backed text
/// completions allowed to break a borderless routing preference.
enum TableCandidateScorer {
    static let defaultMinimumScore = 0.2

    static func validateTopology(_ structure: TableStructure) -> TableCandidateValidation {
        var issues: [String] = []
        var topologyValid = structure.isValid
        if !topologyValid { issues.append("topology_invalid") }
        let rects = structure.cells.map {
            TableSpanRect(
                row: $0.row, column: $0.column,
                rowSpan: $0.rowSpan, colSpan: $0.colSpan
            )
        }
        let semantic = TableSpanArbiter.validateSemantics(
            rowCount: structure.rowCount,
            columnCount: structure.columnCount,
            rects: rects
        )
        if !semantic.isValid {
            topologyValid = false
            issues.append(contentsOf: semantic.issues)
        }
        return TableCandidateValidation(
            isValid: topologyValid && semantic.isValid,
            topologyValid: structure.isValid,
            semanticValid: semantic.isValid,
            issues: issues
        )
    }

    static func score(
        _ structure: TableStructure,
        context: TableScoringContext
    ) -> TableCandidateScore {
        let validation = validateTopology(structure)
        guard validation.isValid else {
            return TableCandidateScore(
                total: -1000,
                validation: validation,
                components: ["invalid": -1]
            )
        }
        var components: [String: Double] = [:]
        components["topology"] = 0.2
        components["semantic"] = 0.1
        var gridFit = 0.0
        if let grid = context.inferredGrid, grid.usedPixelEvidence {
            let rowsMatch = structure.rowCount == grid.rowCount
            let columnsMatch = structure.columnCount == grid.columnCount
            if rowsMatch && columnsMatch {
                gridFit += 0.4
            } else {
                gridFit -= 0.25
                if rowsMatch || columnsMatch { gridFit += 0.08 }
            }
            let spans = structure.cells.filter {
                $0.rowSpan > 1 || $0.colSpan > 1
            }
            let cellCount = max(1, structure.cells.count)
            var supported = 0
            var contradicted = 0
            for cell in spans {
                if spanSupported(cell, grid: grid) {
                    supported += 1
                } else {
                    contradicted += 1
                }
            }
            gridFit +=
                (Double(supported) - 1.5 * Double(contradicted))
                / Double(cellCount) * 0.5
            let inferredSpans = Set(
                grid.cells.filter { $0.rowSpan > 1 || $0.colSpan > 1 }.map {
                    TableSpanRect(
                        row: $0.row, column: $0.column,
                        rowSpan: $0.rowSpan, colSpan: $0.colSpan
                    )
                }
            )
            let candidateSpans = Set(
                spans.map {
                    TableSpanRect(
                        row: $0.row, column: $0.column,
                        rowSpan: $0.rowSpan, colSpan: $0.colSpan
                    )
                }
            )
            if !inferredSpans.isEmpty, contradicted == 0 {
                if candidateSpans == inferredSpans {
                    gridFit += 0.15
                } else if candidateSpans.isSubset(of: inferredSpans) {
                    gridFit -= 0.08
                } else if candidateSpans.isSuperset(of: inferredSpans) {
                    gridFit += 0.02
                } else {
                    gridFit -= 0.12
                }
            }
        }
        components["gridFit"] = gridFit
        var textFit = 0.0
        if !context.lines.isEmpty {
            var crossing = 0
            var unassigned = 0
            for line in context.lines {
                let lineRect = line.rect
                let lineArea = max(0.000_001, lineRect.width * lineRect.height)
                var overlapCount = 0
                for cell in structure.cells {
                    let intersection = lineRect.intersection(cell.rect)
                    guard !intersection.isNull, intersection.width > 0,
                        intersection.height > 0
                    else { continue }
                    let area = intersection.width * intersection.height
                    if area / lineArea > 0.1 {
                        overlapCount += 1
                    }
                }
                if overlapCount == 0 { unassigned += 1 } else if overlapCount > 1 { crossing += 1 }
            }
            let total = Double(context.lines.count)
            let crossingFraction = Double(crossing) / total
            let unassignedFraction = Double(unassigned) / total
            textFit =
                0.15
                * max(0, 1 - crossingFraction - 0.5 * unassignedFraction)
        }
        components["textFit"] = textFit
        var prior = 0.0
        if let preflight = context.preflight {
            let engineID = structure.engine.id
            switch preflight.decision {
            case .headerLine, .horizontalLines, .weakGrid:
                if engineID == TableStructureEngineID.macDocument.rawValue { prior += 0.05 }
            case .borderlessLikely:
                if engineID == TableStructureEngineID.borderlessFallback.rawValue { prior += 0.05 }
            case .strongGrid:
                if engineID == TableStructureEngineID.ruledGrid.rawValue { prior += 0.05 }
            case .reject:
                break
            }
        }
        components["prior"] = prior
        let total = components.values.reduce(0, +)
        return TableCandidateScore(
            total: total,
            validation: validation,
            components: components
        )
    }

    static func select(
        from candidates: [TableCandidate],
        context: TableScoringContext,
        minimumScore: Double = defaultMinimumScore
    ) -> TableCandidateSelection {
        var scores: [TableCandidateScore] = []
        var validIndices: [Int] = []
        var invalidIndices: [Int] = []
        var lowScoreIndices: [Int] = []
        var trace: [String] = []
        for (index, candidate) in candidates.enumerated() {
            let score = score(candidate.structure, context: context)
            let effective = score.total + candidate.prior
            scores.append(
                TableCandidateScore(
                    total: effective,
                    validation: score.validation,
                    components: score.components
                )
            )
            if !score.validation.isValid {
                invalidIndices.append(index)
                trace.append(
                    "reject:invalid:\(index):\(candidate.structure.engine.id):"
                        + score.validation.issues.joined(separator: "|")
                )
                continue
            }
            if effective < minimumScore {
                lowScoreIndices.append(index)
                trace.append(
                    "reject:lowScore:\(index):\(candidate.structure.engine.id):"
                        + String(format: "%.4f", effective)
                )
                continue
            }
            validIndices.append(index)
        }
        let ranked = validIndices.sorted { left, right in
            let leftScore = scores[left].total
            let rightScore = scores[right].total
            if abs(leftScore - rightScore) > 0.000_000_1 {
                return leftScore > rightScore
            }
            let leftPrior = candidates[left].prior
            let rightPrior = candidates[right].prior
            if abs(leftPrior - rightPrior) > 0.000_000_1 {
                return leftPrior > rightPrior
            }
            let leftEngine = candidates[left].structure.engine.id
            let rightEngine = candidates[right].structure.engine.id
            if leftEngine != rightEngine { return leftEngine < rightEngine }
            return topologySignature(candidates[left].structure)
                < topologySignature(candidates[right].structure)
        }
        guard let leader = ranked.first else {
            trace.append("fallback:none")
            return TableCandidateSelection(
                chosenIndex: nil,
                chosen: nil,
                scores: scores,
                trace: trace,
                rejectedLowScoreIndices: lowScoreIndices,
                invalidIndices: invalidIndices
            )
        }
        let chosen =
            ranked.dropFirst().first { index in
                candidates[index].prior == candidates[leader].prior
                    && scores[index].components["gridFit"] == scores[leader].components["gridFit"]
                    && scores[index].components["textFit"] == scores[leader].components["textFit"]
                    && completesText(
                        candidates[index].structure, over: candidates[leader].structure, context: context)
            } ?? leader
        trace.append(
            "choose:\(chosen):\(candidates[chosen].structure.engine.id):"
                + String(format: "%.4f", scores[chosen].total)
        )
        return TableCandidateSelection(
            chosenIndex: chosen,
            chosen: candidates[chosen],
            scores: scores,
            trace: trace,
            rejectedLowScoreIndices: lowScoreIndices,
            invalidIndices: invalidIndices
        )
    }

    private static func completesText(
        _ candidate: TableStructure, over leader: TableStructure, context: TableScoringContext
    ) -> Bool {
        guard context.preflight?.decision == .borderlessLikely,
            let evidence = context.evidence,
            let grid = context.inferredGrid, grid.usedPixelEvidence,
            grid.rowCount == leader.rowCount, grid.columnCount == leader.columnCount,
            topologySignature(candidate) == topologySignature(leader)
        else { return false }
        let cellsBySlot = Dictionary(
            uniqueKeysWithValues: candidate.cells.map { ($0.row * candidate.columnCount + $0.column, $0) }
        )
        var addsText = false
        for original in leader.cells {
            let slot = original.row * leader.columnCount + original.column
            guard let filled = cellsBySlot[slot] else { return false }
            let previous = original.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let next = filled.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if previous == next {
                if original.isExplicitlyEmpty && !filled.isExplicitlyEmpty { return false }
                continue
            }
            guard previous.isEmpty, !next.isEmpty,
                !original.isExplicitlyEmpty, !filled.isExplicitlyEmpty,
                filled.confidence >= 80, !filled.lines.isEmpty,
                filled.lines.allSatisfy({ line in
                    line.confidence >= 80 && !line.rect.isEmpty
                        && line.rect != filled.rect
                        && original.rect.contains(line.rect) && filled.rect.contains(line.rect)
                        && evidence.hasInk(inNormalizedRect: line.rect, minimumPixels: 3)
                })
            else { return false }
            addsText = true
        }
        return addsText
    }

    private static func topologySignature(_ structure: TableStructure) -> String {
        let cells = structure.cells.sorted { left, right in
            if left.row != right.row { return left.row < right.row }
            return left.column < right.column
        }.map {
            "\($0.row):\($0.column):\($0.rowSpan):\($0.colSpan)"
        }.joined(separator: ",")
        return "\(structure.rowCount)x\(structure.columnCount)|\(cells)"
    }

    private static func spanSupported(
        _ cell: TableStructureCell,
        grid: BorderlessGridInferenceResult
    ) -> Bool {
        guard cell.row >= 0, cell.column >= 0,
            cell.row + cell.rowSpan <= grid.rowCount,
            cell.column + cell.colSpan <= grid.columnCount
        else { return false }
        if cell.rowSpan == 1, cell.colSpan == 1 { return true }
        let left = grid.columnEdges[cell.column]
        let right = grid.columnEdges[cell.column + cell.colSpan]
        if cell.colSpan > 1 {
            for row in cell.row..<(cell.row + cell.rowSpan)
            where row < grid.rowPixelIntervals.count {
                let intervals = grid.rowPixelIntervals[row]
                let overlapping = intervals.filter { interval in
                    let center = (interval.lowerBound + interval.upperBound) / 2
                    return center >= left && center <= right
                }
                if overlapping.count > 1 { return false }
            }
        }
        if cell.rowSpan > 1 {
            var rowsWithInk = 0
            for row in cell.row..<(cell.row + cell.rowSpan)
            where row < grid.rowPixelIntervals.count {
                let intervals = grid.rowPixelIntervals[row]
                let overlapping = intervals.filter { interval in
                    let center = (interval.lowerBound + interval.upperBound) / 2
                    return center >= left && center <= right
                }
                if !overlapping.isEmpty { rowsWithInk += 1 }
            }
            if rowsWithInk > 1 { return false }
        }
        return true
    }
}
// swiftlint:enable cyclomatic_complexity function_body_length
