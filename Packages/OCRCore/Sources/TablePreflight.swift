// swiftlint:disable cyclomatic_complexity function_body_length
import CoreGraphics
import Foundation

enum TablePreflightRejectionReason: String, Sendable, Hashable, CaseIterable {
    case cancelled
    case invalidInput
    case emptyImage
    case insufficientInk
    case insufficientTextEvidence
    case prose
    case twoColumnProse
    case singleColumnList
    case dividerLinesOnly
    case uiChrome
    case lowAlignmentConsistency
    case insufficientColumns
    case weakGridWithoutStructure
}

enum TablePreflightDecision: Sendable, Equatable {
    case strongGrid
    case weakGrid
    case headerLine
    case horizontalLines
    case borderlessLikely
    case reject(TablePreflightRejectionReason)

    var isRejected: Bool {
        if case .reject = self { return true }
        return false
    }

    var rejectionReason: TablePreflightRejectionReason? {
        if case .reject(let reason) = self { return reason }
        return nil
    }
}

enum TablePreflightCandidate: String, Sendable, Equatable {
    case ruledGrid
    case macDocument
    case horizontalWhitespace
    case borderlessFallback
}

struct TablePreflightTraceEntry: Sendable, Equatable {
    let stage: String
    let code: String
    let detail: String?
}

struct TablePreflightResult: Sendable, Equatable {
    let decision: TablePreflightDecision
    let inkStats: InkStats
    let lineEvidence: GridLineEvidence?
    let ocrAlignment: OCRGridAlignment?
    let trace: [TablePreflightTraceEntry]
    let candidateOrder: [TablePreflightCandidate]

    var isRejected: Bool { decision.isRejected }
    var isCancelled: Bool { decision.rejectionReason == .cancelled }
    var rejectionReason: TablePreflightRejectionReason? { decision.rejectionReason }
    var reasonCodes: [String] {
        trace.map { entry in
            entry.detail.map { detail in "\(entry.code):\(detail)" } ?? entry.code
        }
    }
}

/// Pure synchronous table preflight. It only decides candidate collection
/// order/rejection; it never fabricates a final `TableStructure`.
enum TablePreflight {
    static func evaluate(
        evidence: TablePixelEvidence,
        lines: [TableStructureLine],
        isCancelled: @escaping () -> Bool = { Task.isCancelled }
    ) -> TablePreflightResult {
        var trace: [TablePreflightTraceEntry] = []
        func log(_ stage: String, _ code: String, _ detail: String? = nil) {
            trace.append(TablePreflightTraceEntry(stage: stage, code: code, detail: detail))
        }
        func reject(_ reason: TablePreflightRejectionReason) -> TablePreflightResult {
            log("decision", "reject", reason.rawValue)
            return TablePreflightResult(
                decision: .reject(reason),
                inkStats: evidence.stats,
                lineEvidence: nil,
                ocrAlignment: nil,
                trace: trace,
                candidateOrder: []
            )
        }
        if isCancelled() {
            return reject(.cancelled)
        }
        let stats = evidence.stats
        log("ink", "foreground", format(stats.foregroundRatio))
        log("ink", "borderRemoved", format(stats.borderRemovedForegroundRatio))
        if stats.isEmpty || stats.foregroundRatio < 0.0001 {
            return reject(.emptyImage)
        }
        if stats.foregroundRatio < 0.0005, stats.borderRemovedForegroundRatio < 0.0002 {
            return reject(.insufficientInk)
        }
        if isCancelled() { return reject(.cancelled) }

        // Sanitize OCR input. Non-finite/empty/out-of-range lines are ignored
        // with a trace; if every supplied line was invalid we fail closed.
        var validLines: [TableStructureLine] = []
        var invalidLineCount = 0
        for line in lines {
            let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let rect = line.rect
            guard !text.isEmpty, rect.minX.isFinite, rect.minY.isFinite,
                rect.width.isFinite, rect.height.isFinite,
                rect.width > 0, rect.height > 0
            else {
                invalidLineCount += 1
                continue
            }
            let clipped = rect.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
            guard !clipped.isNull, clipped.width > 0.0001, clipped.height > 0.0001 else {
                invalidLineCount += 1
                continue
            }
            validLines.append(
                TableStructureLine(text: text, rect: clipped, confidence: line.confidence)
            )
        }
        if !lines.isEmpty, validLines.isEmpty {
            log("ocr", "invalidLines", String(invalidLineCount))
            return reject(.invalidInput)
        }
        if invalidLineCount > 0 {
            log("ocr", "ignoredInvalidLines", String(invalidLineCount))
        }

        guard
            let lineEvidence = GridLineEvidence.extract(
                from: evidence,
                cancellationCheck: isCancelled
            )
        else {
            return reject(.cancelled)
        }
        if isCancelled() { return reject(.cancelled) }
        let boundaries = lineEvidence.inferredGridBoundaries()
        let horizontalLines = lineEvidence.horizontalLines
        let verticalLines = lineEvidence.verticalLines
        let logicalHorizontalCount = boundaries.horizontalPositions.count
        let logicalVerticalCount = boundaries.verticalPositions.count
        log(
            "lines",
            "counts",
            "h=\(horizontalLines.count) v=\(verticalLines.count) "
                + "logicalH=\(logicalHorizontalCount) logicalV=\(logicalVerticalCount)"
        )
        if let dominant = lineEvidence.dominantHorizontalType {
            log("lines", "horizontalType", dominant.rawValue)
        }
        if let dominant = lineEvidence.dominantVerticalType {
            log("lines", "verticalType", dominant.rawValue)
        }
        let openEdges = boundaries.openEdges
        if openEdges.left || openEdges.right || openEdges.top || openEdges.bottom {
            log(
                "lines",
                "openEdges",
                [
                    openEdges.left ? "left" : nil,
                    openEdges.right ? "right" : nil,
                    openEdges.top ? "top" : nil,
                    openEdges.bottom ? "bottom" : nil,
                ].compactMap { $0 }.joined(separator: ",")
            )
        }
        let alignment = RowColumnClusterer.alignOCRLines(validLines)
        log(
            "layout",
            "ocrAlignment",
            "rows=\(alignment.rowCount) cols=\(alignment.columnCount) "
                + "fill=\(format(alignment.fillRatio)) "
                + "alignedRows=\(alignment.alignedRowCount)"
        )

        // Strong ruled grid: full grid-like intersection, long lines spanning
        // the table, and no reliance on OCR (strong grids route straight to
        // the deterministic ruled engine).
        let width = Double(evidence.width)
        let height = Double(evidence.height)
        let longHorizontalCount = horizontalLines.filter { line in
            Double(line.maxSegmentLength) >= 0.45 * width
        }.count
        let longVerticalCount = verticalLines.filter { line in
            Double(line.maxSegmentLength) >= 0.30 * height
        }.count
        let strongGrid =
            logicalVerticalCount >= 3 && logicalHorizontalCount >= 2
            && longHorizontalCount >= 2 && longVerticalCount >= 2
        if strongGrid {
            log("decision", "strongGrid", "longH=\(longHorizontalCount) longV=\(longVerticalCount)")
            return TablePreflightResult(
                decision: .strongGrid,
                inkStats: stats,
                lineEvidence: lineEvidence,
                ocrAlignment: alignment,
                trace: trace,
                candidateOrder: [.ruledGrid, .borderlessFallback]
            )
        }

        let hasLines = !horizontalLines.isEmpty || !verticalLines.isEmpty
        let hasMultiColumnLayout = alignment.maxColumnsInRow >= 2 && alignment.columnCount >= 2
        let singleColumn = alignment.rowCount >= 1 && !hasMultiColumnLayout

        // Line-present but non-strong classifications.
        if hasLines {
            let horizontalOnlyLike =
                horizontalLines.count >= 2 && verticalLines.count < 2
            let headerLike =
                horizontalLines.count == 1 && verticalLines.count < 2
                && lineEvidence.hasHeaderLine
            if horizontalOnlyLike || headerLike {
                if !validLines.isEmpty {
                    if singleColumn {
                        let reason: TablePreflightRejectionReason =
                            horizontalLines.count <= 2 ? .dividerLinesOnly : .singleColumnList
                        log("layout", "rejected", reason.rawValue)
                        return reject(reason)
                    }
                    if alignment.twoColumnProseLike {
                        return reject(.twoColumnProse)
                    }
                }
                let decision: TablePreflightDecision =
                    headerLike ? .headerLine : .horizontalLines
                log("decision", decision == .headerLine ? "headerLine" : "horizontalLines")
                return TablePreflightResult(
                    decision: decision,
                    inkStats: stats,
                    lineEvidence: lineEvidence,
                    ocrAlignment: alignment,
                    trace: trace,
                    candidateOrder: [.macDocument, .horizontalWhitespace, .borderlessFallback]
                )
            }
            // Any remaining line configuration is a weak/incomplete grid.
            if !validLines.isEmpty {
                if singleColumn {
                    log("layout", "rejected", "singleColumn")
                    return reject(
                        horizontalLines.count <= 2 ? .dividerLinesOnly : .singleColumnList)
                }
                if alignment.twoColumnProseLike {
                    return reject(.twoColumnProse)
                }
                if alignment.sparseLayout {
                    log("layout", "rejected", "sparse")
                    return reject(.uiChrome)
                }
            }
            log("decision", "weakGrid")
            return TablePreflightResult(
                decision: .weakGrid,
                inkStats: stats,
                lineEvidence: lineEvidence,
                ocrAlignment: alignment,
                trace: trace,
                candidateOrder: [.macDocument, .horizontalWhitespace, .borderlessFallback]
            )
        }

        // No ruling lines: reject prose/two-column/list/UI before allowing a
        // borderless candidate. Pure pixel calls without OCR cannot prove a
        // table, so they fail closed.
        if validLines.isEmpty {
            return reject(.insufficientTextEvidence)
        }
        if singleColumn {
            let reason: TablePreflightRejectionReason =
                alignment.rowCount >= 6 ? .singleColumnList : .prose
            return reject(reason)
        }
        if alignment.twoColumnProseLike {
            return reject(.twoColumnProse)
        }
        if alignment.columnCount < 2 {
            return reject(.insufficientColumns)
        }
        if alignment.rowCount < 2 || alignment.alignedRowCount < 2 {
            return reject(.lowAlignmentConsistency)
        }
        if alignment.sparseLayout {
            return reject(
                alignment.fillRatio < 0.55 ? .uiChrome : .lowAlignmentConsistency)
        }
        let requiredRepeated = max(2, Int((Double(alignment.columnCount) * 0.75).rounded(.up)))
        if alignment.repeatedColumnCount < requiredRepeated {
            return reject(.lowAlignmentConsistency)
        }
        // A 4x4 borderless table is especially prone to prose/UI false
        // positives: require repeated columns and consistent row alignment.
        if alignment.rowCount == 4, alignment.columnCount == 4 {
            if alignment.repeatedColumnCount < 4
                || alignment.alignedRowCount < 3
                || alignment.fillRatio < 0.65
            {
                return reject(.lowAlignmentConsistency)
            }
        }
        log(
            "decision",
            "borderlessLikely",
            "cols=\(alignment.columnCount) repeated=\(alignment.repeatedColumnCount)"
        )
        return TablePreflightResult(
            decision: .borderlessLikely,
            inkStats: stats,
            lineEvidence: lineEvidence,
            ocrAlignment: alignment,
            trace: trace,
            candidateOrder: [.macDocument, .borderlessFallback]
        )
    }

    private static func format(_ value: Double) -> String {
        String(format: "%.4f", value)
    }
}
// swiftlint:enable cyclomatic_complexity function_body_length
