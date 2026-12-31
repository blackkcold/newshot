// swiftlint:disable file_length
// swiftlint:disable function_body_length identifier_name
// swiftlint:disable closure_parameter_position
import CoreGraphics
import Foundation
import Testing

@testable import OCRCore

private actor Phase3CallLog {
    private var entries: [String] = []

    func add(_ entry: String) { entries.append(entry) }
    func snapshot() -> [String] { entries }
}

private final class Phase3CountingRecognizer: TableOCRRecognizing, @unchecked Sendable {
    private let lock = NSLock()
    private let lines: [TableStructureLine]
    private let failure: Error?
    private var calls = 0

    init(lines: [TableStructureLine], failure: Error? = nil) {
        self.lines = lines
        self.failure = failure
    }

    var callCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return calls
    }

    private func increment() {
        lock.lock()
        calls += 1
        lock.unlock()
    }

    func recognize(
        _ image: CGImage,
        options: TableRecognitionOptions
    ) async throws -> [TableStructureLine] {
        increment()
        if let failure { throw failure }
        return lines
    }
}

private struct Phase3FakeEngine: TableStructureEngine {
    enum Outcome: Sendable {
        case structure(TableStructure)
        case noTable
        case invalid
        case cancelled
    }

    let descriptor: TableStructureEngineDescriptor
    let isAvailable: Bool
    let outcome: Outcome
    let call: String
    let log: Phase3CallLog?

    func recognizeTable(
        in image: CGImage,
        options: TableRecognitionOptions
    ) async throws -> TableStructure {
        await log?.add(call)
        switch outcome {
        case .structure(let structure):
            return structure
        case .noTable:
            throw TableStructureEngineError.noTableFound
        case .invalid:
            throw TableStructureEngineError.invalidStructure("phase3 invalid")
        case .cancelled:
            throw CancellationError()
        }
    }
}

private func phase3Line(
    _ text: String,
    x: Double,
    y: Double,
    width: Double,
    height: Double = 0.04,
    confidence: Int = 90
) -> TableStructureLine {
    TableStructureLine(
        text: text,
        rect: CGRect(x: x, y: y, width: width, height: height),
        confidence: confidence
    )
}

private func phase3Structure(
    rows: Int = 2,
    columns: Int = 2,
    engine: TableStructureEngineDescriptor = .borderlessFallback,
    mergedTop: Bool = false
) -> TableStructure {
    if mergedTop, rows == 2, columns == 2 {
        return TableStructure(
            rowCount: 2,
            columnCount: 2,
            cells: [
                TableStructureCell(
                    row: 0, column: 0, colSpan: 2,
                    rect: CGRect(x: 0, y: 0, width: 1, height: 0.5),
                    text: "top", confidence: 90
                ),
                TableStructureCell(
                    row: 1, column: 0,
                    rect: CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5),
                    text: "c", confidence: 90
                ),
                TableStructureCell(
                    row: 1, column: 1,
                    rect: CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5),
                    text: "d", confidence: 90
                ),
            ],
            engine: engine
        )
    }
    var cells: [TableStructureCell] = []
    for row in 0..<rows {
        for column in 0..<columns {
            cells.append(
                TableStructureCell(
                    row: row,
                    column: column,
                    rect: CGRect(
                        x: Double(column) / Double(columns),
                        y: Double(row) / Double(rows),
                        width: 1.0 / Double(columns),
                        height: 1.0 / Double(rows)
                    ),
                    text: "r\(row)c\(column)",
                    confidence: 90
                )
            )
        }
    }
    return TableStructure(
        rowCount: rows, columnCount: columns, cells: cells, engine: engine
    )
}

struct Phase3BorderlessInferenceTests {
    @Test func pixelBandsMergeMultilineCellAndKeepEmptyCell() throws {
        let image = Phase2TestImages.makeImage(width: 400, height: 300) { pixels in
            Phase2TestImages.fillRect(
                &pixels, width: 400, x: 40, y: 30, rectWidth: 30, rectHeight: 8,
                color: Phase2TestImages.black)
            Phase2TestImages.fillRect(
                &pixels, width: 400, x: 220, y: 30, rectWidth: 30, rectHeight: 8,
                color: Phase2TestImages.black)
            Phase2TestImages.fillRect(
                &pixels, width: 400, x: 40, y: 100, rectWidth: 30, rectHeight: 8,
                color: Phase2TestImages.black)
            Phase2TestImages.fillRect(
                &pixels, width: 400, x: 40, y: 111, rectWidth: 30, rectHeight: 8,
                color: Phase2TestImages.black)
            Phase2TestImages.fillRect(
                &pixels, width: 400, x: 220, y: 104, rectWidth: 30, rectHeight: 8,
                color: Phase2TestImages.black)
            Phase2TestImages.fillRect(
                &pixels, width: 400, x: 40, y: 200, rectWidth: 30, rectHeight: 8,
                color: Phase2TestImages.black)
        }
        let evidence = try #require(TablePixelEvidence.make(image))
        let lines = [
            phase3Line("A1", x: 0.10, y: 0.10, width: 0.075, height: 0.027),
            phase3Line("B1", x: 0.55, y: 0.10, width: 0.075, height: 0.027),
            phase3Line("Line A", x: 0.10, y: 0.333, width: 0.075, height: 0.027),
            phase3Line("Line B", x: 0.10, y: 0.370, width: 0.075, height: 0.027),
            phase3Line("Middle", x: 0.55, y: 0.347, width: 0.075, height: 0.027),
            phase3Line("C1", x: 0.10, y: 0.667, width: 0.075, height: 0.027),
        ]
        let result = try BorderlessGridInference.infer(
            lines: lines, evidence: evidence, preserveLineBreaks: true
        )
        #expect(result.usedPixelEvidence)
        #expect(result.rowCount == 3 && result.columnCount == 2)
        #expect(result.cells.allSatisfy { $0.rowSpan == 1 && $0.colSpan == 1 })
        let multiline = try #require(
            result.cells.first { $0.row == 1 && $0.column == 0 }
        )
        #expect(multiline.lines.count == 2)
        #expect(multiline.text.contains("Line A"))
        #expect(multiline.text.contains("Line B"))
        let empty = try #require(
            result.cells.first { $0.row == 2 && $0.column == 1 }
        )
        #expect(empty.text.isEmpty)
        #expect(empty.lines.isEmpty)
        #expect(result.warnings.contains(.lowConfidence))
        let structure = BorderlessGridInference.structure(from: result)
        #expect(structure.isValid)
        let emptyCell = try #require(structure.cell(coveringRow: 2, column: 1))
        #expect(!emptyCell.isExplicitlyEmpty)
    }

    @Test func acceptsConsistent4x4AndRejectsInconsistentOrNonTableLayouts() throws {
        let image = Phase2TestImages.foregroundBlocksImage()
        let evidence = try #require(TablePixelEvidence.make(image))
        let positive = Phase2TestImages.borderlessTableLines(rows: 4, columns: 4)
        let result = try BorderlessGridInference.infer(
            lines: positive, evidence: evidence
        )
        #expect(result.rowCount == 4 && result.columnCount == 4)
        #expect(result.cells.count == 16)
        #expect(result.cells.allSatisfy { $0.rowSpan == 1 && $0.colSpan == 1 })

        let inconsistent = Phase2TestImages.borderlessTableLines(
            rows: 4, columns: 4, includeLastColumn: false
        )
        #expect(throws: TableStructureEngineError.noTableFound) {
            _ = try BorderlessGridInference.infer(
                lines: inconsistent, evidence: evidence
            )
        }

        let prose = (0..<8).map { row in
            phase3Line(
                "a long prose line number \(row)",
                x: 0.08, y: 0.08 + Double(row) * 0.1,
                width: 0.72, height: 0.05
            )
        }
        #expect(throws: TableStructureEngineError.noTableFound) {
            _ = try BorderlessGridInference.infer(lines: prose, evidence: evidence)
        }

        var twoColumn: [TableStructureLine] = []
        for row in 0..<6 {
            let y = 0.06 + Double(row) * 0.12
            twoColumn.append(
                phase3Line(
                    "left column long prose \(row)",
                    x: 0.06, y: y, width: 0.4, height: 0.05
                )
            )
            twoColumn.append(
                phase3Line(
                    "right column long prose \(row)",
                    x: 0.53, y: y, width: 0.4, height: 0.05
                )
            )
        }
        #expect(throws: TableStructureEngineError.noTableFound) {
            _ = try BorderlessGridInference.infer(
                lines: twoColumn, evidence: evidence
            )
        }

        let list = (0..<5).map { row in
            phase3Line(
                "list item \(row)",
                x: 0.1, y: 0.12 + Double(row) * 0.12,
                width: 0.5, height: 0.05
            )
        }
        #expect(throws: TableStructureEngineError.noTableFound) {
            _ = try BorderlessGridInference.infer(lines: list, evidence: evidence)
        }
    }

    @Test func infersHeaderSpanAndMultilineSummarySpanFromPixelEvidence() throws {
        let headerImage = Phase2TestImages.makeImage(width: 400, height: 300) { pixels in
            Phase2TestImages.fillRect(
                &pixels, width: 400, x: 20, y: 40, rectWidth: 120, rectHeight: 6,
                color: Phase2TestImages.black)
            Phase2TestImages.fillRect(
                &pixels, width: 400, x: 280, y: 40, rectWidth: 30, rectHeight: 6,
                color: Phase2TestImages.black)
            for x in [20, 160, 280] {
                Phase2TestImages.fillRect(
                    &pixels, width: 400, x: x, y: 200, rectWidth: 25, rectHeight: 6,
                    color: Phase2TestImages.black)
            }
        }
        let headerEvidence = try #require(TablePixelEvidence.make(headerImage))
        let headerLines = [
            phase3Line("Summary", x: 0.05, y: 0.133, width: 0.30, height: 0.02),
            phase3Line("Head", x: 0.70, y: 0.133, width: 0.075, height: 0.02),
            phase3Line("A", x: 0.05, y: 0.667, width: 0.0625, height: 0.02),
            phase3Line("B", x: 0.40, y: 0.667, width: 0.0625, height: 0.02),
            phase3Line("C", x: 0.70, y: 0.667, width: 0.0625, height: 0.02),
        ]
        let header = try BorderlessGridInference.infer(
            lines: headerLines, evidence: headerEvidence
        )
        #expect(header.rowCount == 2 && header.columnCount == 3)
        let headerSpan = try #require(
            header.cells.first { $0.row == 0 && $0.column == 0 }
        )
        #expect(headerSpan.colSpan == 2 && headerSpan.rowSpan == 1)
        #expect(header.cells.count == 5)

        let summaryImage = Phase2TestImages.makeImage(width: 400, height: 300) { pixels in
            for x in [20, 160, 280] {
                Phase2TestImages.fillRect(
                    &pixels, width: 400, x: x, y: 40, rectWidth: 25, rectHeight: 6,
                    color: Phase2TestImages.black)
            }
            for y in [200, 208, 216] {
                Phase2TestImages.fillRect(
                    &pixels, width: 400, x: 20, y: y, rectWidth: 100, rectHeight: 6,
                    color: Phase2TestImages.black)
            }
        }
        let summaryEvidence = try #require(TablePixelEvidence.make(summaryImage))
        let summaryLines = [
            phase3Line("A", x: 0.05, y: 0.133, width: 0.0625, height: 0.02),
            phase3Line("B", x: 0.40, y: 0.133, width: 0.0625, height: 0.02),
            phase3Line("C", x: 0.70, y: 0.133, width: 0.0625, height: 0.02),
            phase3Line("Long 1", x: 0.05, y: 0.667, width: 0.25, height: 0.02),
            phase3Line("Long 2", x: 0.05, y: 0.693, width: 0.25, height: 0.02),
            phase3Line("Long 3", x: 0.05, y: 0.720, width: 0.25, height: 0.02),
        ]
        let summary = try BorderlessGridInference.infer(
            lines: summaryLines, evidence: summaryEvidence
        )
        #expect(summary.rowCount == 2 && summary.columnCount == 3)
        let summarySpan = try #require(
            summary.cells.first { $0.row == 1 && $0.column == 0 }
        )
        #expect(summarySpan.colSpan == 3 && summarySpan.lines.count == 3)
        #expect(summary.cells.count == 4)
        #expect(summary.cells.map(\.text) == ["A", "B", "C", "Long 1 Long 2 Long 3"])
    }

    @Test func lastRowAmountStaysInItsColumn() throws {
        let image = Phase2TestImages.makeImage(width: 400, height: 300) { pixels in
            for y in [40, 105] {
                for x in [20, 160, 280] {
                    Phase2TestImages.fillRect(
                        &pixels, width: 400, x: x, y: y, rectWidth: 25, rectHeight: 6,
                        color: Phase2TestImages.black)
                }
            }
            Phase2TestImages.fillRect(
                &pixels, width: 400, x: 280, y: 220, rectWidth: 25, rectHeight: 9,
                color: Phase2TestImages.black)
        }
        let evidence = try #require(TablePixelEvidence.make(image))
        let lines = [
            phase3Line("A", x: 0.05, y: 40.0 / 300, width: 0.0625, height: 0.02),
            phase3Line("B", x: 0.40, y: 40.0 / 300, width: 0.0625, height: 0.02),
            phase3Line("C", x: 0.70, y: 40.0 / 300, width: 0.0625, height: 0.02),
            phase3Line("Item", x: 0.05, y: 0.35, width: 0.0625, height: 0.02),
            phase3Line("1", x: 0.40, y: 0.35, width: 0.0625, height: 0.02),
            phase3Line("$12.00", x: 0.70, y: 0.35, width: 0.0625, height: 0.02),
            phase3Line("$12.00", x: 0.70, y: 220.0 / 300, width: 0.0625, height: 0.03),
        ]
        let grid = try BorderlessGridInference.infer(lines: lines, evidence: evidence)
        #expect(grid.usedPixelEvidence)
        #expect(grid.rowCount == 3 && grid.columnCount == 3)
        #expect(grid.rowPixelIntervals.last?.count == 1)
        #expect(grid.rowEdges[3] - grid.rowEdges[2] > 1.75 * 0.02)
        let table = BorderlessGridInference.structure(from: grid)
        #expect(table.isValid)
        #expect(table.cells.map(\.text) == ["A", "B", "C", "Item", "1", "$12.00", "", "", "$12.00"])
        #expect(table.cells.allSatisfy { $0.colSpan == 1 && $0.rowSpan == 1 })
    }

    @Test func noPixelEvidenceNeverFabricatesSpans() throws {
        let lines = [
            phase3Line("Price", x: 0.04, y: 0.10, width: 0.12),
            phase3Line("Model", x: 0.35, y: 0.10, width: 0.15),
            phase3Line("Note", x: 0.66, y: 0.10, width: 0.10),
            phase3Line("5999", x: 0.04, y: 0.45, width: 0.10),
            phase3Line("A12", x: 0.35, y: 0.45, width: 0.08),
            phase3Line("ok", x: 0.66, y: 0.45, width: 0.06),
            phase3Line("4999", x: 0.04, y: 0.78, width: 0.10),
            phase3Line("A13", x: 0.35, y: 0.78, width: 0.08),
            phase3Line("ok", x: 0.66, y: 0.78, width: 0.06),
        ]
        let result = try BorderlessGridInference.infer(lines: lines, evidence: nil)
        #expect(!result.usedPixelEvidence)
        #expect(result.rowCount == 3 && result.columnCount == 3)
        #expect(result.cells.allSatisfy { $0.rowSpan == 1 && $0.colSpan == 1 })
    }
}

struct Phase3SpanArbiterTests {
    @Test func noEvidenceProducesNoSpansAndConflictIsDeterministic() {
        let noEvidence = TableSpanArbiter.arbitrate(
            rowCount: 2,
            columnCount: 2,
            proposals: [
                TableSpanProposal(
                    row: 0, column: 0, rowSpan: 1, colSpan: 2,
                    tier: .documentAPI, support: 0.9
                )
            ],
            hasPixelEvidence: false
        )
        #expect(noEvidence.acceptedSpanCount == 0)
        #expect(noEvidence.rects.allSatisfy { $0.isSingle })
        #expect(noEvidence.trace.contains { $0.contains("no_pixel_evidence") })

        let conflicting = [
            TableSpanProposal(
                row: 0, column: 0, rowSpan: 1, colSpan: 2,
                tier: .documentAPI, support: 0.6
            ),
            TableSpanProposal(
                row: 0, column: 0, rowSpan: 1, colSpan: 1,
                tier: .ocrPixel, support: 0.9
            ),
            TableSpanProposal(
                row: 0, column: 1, rowSpan: 1, colSpan: 1,
                tier: .ocrPixel, support: 0.9
            ),
        ]
        let first = TableSpanArbiter.arbitrate(
            rowCount: 2, columnCount: 2, proposals: conflicting,
            hasPixelEvidence: true
        )
        let second = TableSpanArbiter.arbitrate(
            rowCount: 2, columnCount: 2, proposals: conflicting.reversed(),
            hasPixelEvidence: true
        )
        #expect(first == second)
        #expect(first.acceptedSpanCount == 0)
        #expect(first.rects.allSatisfy { $0.isSingle })
        #expect(first.semanticValidation.isValid)

        let documentWin = TableSpanArbiter.arbitrate(
            rowCount: 2,
            columnCount: 2,
            proposals: [
                TableSpanProposal(
                    row: 0, column: 0, rowSpan: 1, colSpan: 2,
                    tier: .documentAPI, support: 0.8
                )
            ],
            hasPixelEvidence: true
        )
        #expect(documentWin.acceptedSpanCount == 1)
        #expect(documentWin.resolutions.first?.source == .documentAPI)
        #expect(documentWin.resolutions.first?.rect.colSpan == 2)
    }

    @Test func rejectsIllegalOverlappingAndOutOfBoundsSpans() {
        let outOfBounds = TableSpanArbiter.arbitrate(
            rowCount: 2,
            columnCount: 2,
            proposals: [
                TableSpanProposal(
                    row: 1, column: 1, rowSpan: 2, colSpan: 1,
                    tier: .ocrPixel, support: 0.9
                )
            ],
            hasPixelEvidence: true
        )
        #expect(outOfBounds.acceptedSpanCount == 0)
        #expect(outOfBounds.semanticValidation.isValid)
        #expect(outOfBounds.trace.contains { $0.contains("reject:invalid") })

        let wholeTable = TableSpanArbiter.arbitrate(
            rowCount: 2,
            columnCount: 2,
            proposals: [
                TableSpanProposal(
                    row: 0, column: 0, rowSpan: 2, colSpan: 2,
                    tier: .ocrPixel, support: 0.9
                )
            ],
            hasPixelEvidence: true
        )
        #expect(wholeTable.acceptedSpanCount == 0)
        #expect(wholeTable.trace.contains { $0.contains("whole_table") })

        let overlap = TableSpanArbiter.arbitrate(
            rowCount: 2,
            columnCount: 2,
            proposals: [
                TableSpanProposal(
                    row: 0, column: 0, rowSpan: 1, colSpan: 2,
                    tier: .ocrPixel, support: 0.9
                ),
                TableSpanProposal(
                    row: 0, column: 1, rowSpan: 1, colSpan: 1,
                    tier: .ocrPixel, support: 0.85
                ),
            ],
            hasPixelEvidence: true
        )
        #expect(overlap.acceptedSpanCount == 1)
        #expect(overlap.trace.contains { $0.contains("skip:overlap") })
        #expect(overlap.semanticValidation.isValid)

        let invalid = TableSpanArbiter.validateSemantics(
            rowCount: 2,
            columnCount: 2,
            rects: [
                TableSpanRect(row: 0, column: 0, rowSpan: 1, colSpan: 2),
                TableSpanRect(row: 0, column: 1, rowSpan: 1, colSpan: 1),
                TableSpanRect(row: 1, column: 0, rowSpan: 1, colSpan: 1),
            ]
        )
        #expect(!invalid.isValid)
        #expect(invalid.issues.contains { $0.hasPrefix("overlap") })
        #expect(invalid.issues.contains { $0.hasPrefix("out_of_bounds") || $0 == "incomplete_coverage" })
    }

    @Test func ruledGeometryReconcileMergesOnlyWhenRuleDoesNotCoverRange() throws {
        let image = Phase2TestImages.makeImage(width: 400, height: 300)
        let evidence = try #require(TablePixelEvidence.make(image))
        let vertical = GridLine(
            orientation: .vertical,
            position: 200,
            thickness: 2,
            start: 150,
            end: 270,
            maxSegmentLength: 121,
            coverage: 1,
            lineType: .solid,
            isPairedDouble: false,
            segments: [GridLineSegment(start: 150, end: 270)]
        )
        let lineEvidence = GridLineEvidence(
            width: 400,
            height: 300,
            horizontalLines: [],
            verticalLines: [vertical],
            dominantHorizontalType: nil,
            dominantVerticalType: .solid,
            hasHeaderLine: false,
            isHorizontalOnly: false,
            gapTolerance: 4,
            thinThreshold: 4,
            doublePairGap: 4
        )
        let geometry = RuledGridGeometry(
            width: 400,
            height: 300,
            columnEdges: [0, 0.5, 1],
            rowEdges: [0, 0.5, 1],
            cells: [
                RuledGridCell(
                    row: 0, column: 0, rowSpan: 1, colSpan: 1,
                    rect: CGRect(x: 0, y: 0, width: 0.5, height: 0.5), hasInk: true
                ),
                RuledGridCell(
                    row: 0, column: 1, rowSpan: 1, colSpan: 1,
                    rect: CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5), hasInk: false
                ),
                RuledGridCell(
                    row: 1, column: 0, rowSpan: 1, colSpan: 1,
                    rect: CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5), hasInk: true
                ),
                RuledGridCell(
                    row: 1, column: 1, rowSpan: 1, colSpan: 1,
                    rect: CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5), hasInk: true
                ),
            ],
            warnings: []
        )
        let reconciled = TableSpanArbiter.reconcileRuledGeometry(
            geometry, evidence: evidence, lineEvidence: lineEvidence
        )
        let merged = try #require(
            reconciled.cells.first { $0.row == 0 && $0.column == 0 }
        )
        #expect(merged.colSpan == 2)
        #expect(reconciled.cells.count == 3)
        #expect(
            TableSpanArbiter.validateSemantics(
                rowCount: 2, columnCount: 2,
                rects: reconciled.cells.map {
                    TableSpanRect(
                        row: $0.row, column: $0.column,
                        rowSpan: $0.rowSpan, colSpan: $0.colSpan
                    )
                }
            ).isValid)
    }
}

struct Phase3CandidateScorerTests {
    @Test func pixelBackedCellCompletionWinsWithoutOverwritingOtherText() throws {
        let image = Phase2TestImages.foregroundBlocksImage()
        let evidence = try #require(TablePixelEvidence.make(image))
        var allLines: [TableStructureLine] = []
        for row in 0..<4 {
            for column in 0..<4 {
                let x = Double(30 + column * 85) / 400.0
                let y = Double(25 + row * 62) / 300.0
                allLines.append(phase3Line("r\(row)c\(column)", x: x, y: y, width: 0.035, height: 0.02))
            }
        }
        let missing = 10
        let lines = allLines.enumerated().filter { $0.offset != missing }.map(\.element)
        let preflight = TablePreflight.evaluate(evidence: evidence, lines: lines)
        #expect(preflight.decision == .borderlessLikely)
        #expect(preflight.candidateOrder == [.macDocument, .borderlessFallback])
        let grid = try BorderlessGridInference.infer(
            lines: lines, evidence: evidence, lineEvidence: preflight.lineEvidence
        )
        let borderless = BorderlessGridInference.structure(from: grid)
        try #require(borderless.cells.count == 16)
        #expect(borderless.cells[missing].text.isEmpty)
        let context = TableScoringContext(
            evidence: evidence, lines: lines, preflight: preflight, inferredGrid: grid
        )
        let noInk = phase3Line("r2c2", x: 0.55, y: 0.54, width: 0.02, height: 0.01)
        #expect(borderless.cells[missing].rect.contains(noInk.rect))
        #expect(!evidence.hasInk(inNormalizedRect: noInk.rect))
        struct Variant {
            let replacement: TableStructureLine
            var conflict = false
            var wins = false
        }
        let variants = [
            Variant(replacement: allLines[missing], wins: true),
            Variant(replacement: noInk),
            Variant(
                replacement: phase3Line("r2c2", x: 0.50, y: 149.0 / 300, width: 0.035, height: 0.02, confidence: 40)),
            Variant(replacement: allLines[missing], conflict: true),
        ]
        for variant in variants {
            let cells = borderless.cells.enumerated().map { index, cell in
                let original = allLines[index]
                let line =
                    index == missing
                    ? variant.replacement
                    : (variant.conflict && index == 0
                        ? TableStructureLine(text: "other", rect: original.rect, confidence: 90)
                        : original)
                return DocumentTableCellSnapshot(
                    row: cell.row, column: cell.column, rect: cell.rect,
                    lines: [line], transcript: line.text
                )
            }
            let document = try #require(
                DocumentTableStructureBuilder.build(
                    snapshot: DocumentTableSnapshot(rowCount: 4, columnCount: 4, cells: cells),
                    geometry: nil, evidence: evidence, lines: lines
                )
            ).structure
            #expect(
                TableCandidateScorer.score(document, context: context).components["textFit"]
                    == TableCandidateScorer.score(borderless, context: context).components["textFit"])
            let result = TableCandidateScorer.select(
                from: [TableCandidate(structure: document), TableCandidate(structure: borderless)],
                context: context
            )
            let chosen = try #require(result.chosen?.structure)
            #expect(chosen == (variant.wins ? document : borderless))
            #expect(chosen.engine == (variant.wins ? .macDocument : .borderlessFallback))
            var texts = [
                "r0c0", "r0c1", "r0c2", "r0c3", "r1c0", "r1c1", "r1c2", "r1c3",
                "r2c0", "r2c1", "r2c2", "r2c3", "r3c0", "r3c1", "r3c2", "r3c3",
            ]
            if !variant.wins { texts[missing] = "" }
            #expect(chosen.cells.map(\.text) == texts)
            #expect(chosen.isValid)
        }
    }

    @Test func tieBreakIsDeterministicAndInvalidCandidatesFallBack() {
        let candidateA = TableCandidate(
            structure: phase3Structure(engine: TableStructureEngineDescriptor(id: "a", displayName: "A"))
        )
        let candidateB = TableCandidate(
            structure: phase3Structure(engine: TableStructureEngineDescriptor(id: "b", displayName: "B"))
        )
        let context = TableScoringContext()
        let first = TableCandidateScorer.select(from: [candidateB, candidateA], context: context)
        let second = TableCandidateScorer.select(from: [candidateB, candidateA], context: context)
        #expect(first == second)
        #expect(first.chosenIndex == 1)
        #expect(first.chosen?.structure.engine.id == "a")

        let invalid = TableStructure(
            rowCount: 2, columnCount: 2,
            cells: [
                TableStructureCell(
                    row: 0, column: 0, rowSpan: 2,
                    rect: CGRect(x: 0, y: 0, width: 0.5, height: 1),
                    text: "only", confidence: 80
                )
            ],
            engine: .macDocument
        )
        let fallback = TableCandidateScorer.select(
            from: [TableCandidate(structure: invalid), candidateA],
            context: context
        )
        #expect(fallback.chosenIndex == 1)
        #expect(fallback.invalidIndices == [0])
        #expect(fallback.chosen?.structure == candidateA.structure)
    }

    @Test func lowScoreIsRejectedAndTopologiesAreNeverMixed() throws {
        let image = Phase2TestImages.foregroundBlocksImage()
        let evidence = try #require(TablePixelEvidence.make(image))
        let lines = Phase2TestImages.borderlessTableLines(rows: 4, columns: 4)
        let grid = try BorderlessGridInference.infer(
            lines: lines, evidence: evidence
        )
        let context = TableScoringContext(
            evidence: evidence, lines: lines, inferredGrid: grid
        )
        let mismatched = TableCandidate(
            structure: phase3Structure(rows: 3, columns: 3, engine: .macDocument)
        )
        let matching = TableCandidate(
            structure: phase3Structure(rows: 4, columns: 4, engine: .borderlessFallback)
        )
        let rejected = TableCandidateScorer.select(
            from: [mismatched], context: context
        )
        #expect(rejected.chosen == nil)
        #expect(rejected.rejectedLowScoreIndices == [0])

        let merged = TableCandidate(
            structure: phase3Structure(
                rows: 2, columns: 2, engine: .macDocument, mergedTop: true
            )
        )
        let plain = TableCandidate(
            structure: phase3Structure(
                rows: 2, columns: 2, engine: .borderlessFallback
            )
        )
        let selection = TableCandidateScorer.select(
            from: [merged, plain], context: context, minimumScore: 0
        )
        let chosen = try #require(selection.chosen?.structure)
        #expect(chosen == merged.structure || chosen == plain.structure)
        #expect(
            chosen.cells.contains { $0.rowSpan > 1 || $0.colSpan > 1 }
                == (chosen == merged.structure))
        let highThreshold = TableCandidateScorer.select(
            from: [matching], context: context, minimumScore: 2
        )
        #expect(highThreshold.chosen == nil)
        #expect(highThreshold.rejectedLowScoreIndices == [0])
    }
}

struct Phase3DocumentDirectSpanTests {
    @Test(arguments: [false, true], [false, true])
    func splitDocumentTextSurvivesCropSuccessOrFailure(cropSucceeds: Bool, includesCrossingLine: Bool) async throws {
        let image = Phase2TestImages.makeImage(width: 400, height: 300) { pixels in
            for y in [50, 200] {
                for x in [70, 290] {
                    Phase2TestImages.fillRect(
                        &pixels, width: 400, x: x, y: y, rectWidth: 30, rectHeight: 8,
                        color: Phase2TestImages.black)
                }
            }
        }
        let evidence = try #require(TablePixelEvidence.make(image))
        let left = phase3Line("A", x: 0.175, y: 0.17, width: 0.075, height: 0.02, confidence: 95)
        let right = phase3Line("B", x: 0.725, y: 0.17, width: 0.075, height: 0.02, confidence: 88)
        let crossing = phase3Line("keep together", x: 0.40, y: 0.22, width: 0.20, height: 0.02, confidence: 95)
        let sourceLines = includesCrossingLine ? [right, crossing, left] : [right, left]
        let base = snapshotCell(row: 0, column: 0, colSpan: 2)
        let snapshot = DocumentTableSnapshot(
            rowCount: 2, columnCount: 2,
            cells: [
                DocumentTableCellSnapshot(
                    row: 0, column: 0, colSpan: 2, rect: base.rect, lines: sourceLines, transcript: ""
                ),
                snapshotCell(row: 1, column: 0, text: "C"),
                snapshotCell(row: 1, column: 1, text: "D"),
            ],
            tableRect: CGRect(x: 0, y: 0, width: 1, height: 1)
        )
        let lines = [
            left, right,
            phase3Line("C", x: 0.175, y: 0.67, width: 0.075, height: 0.02),
            phase3Line("D", x: 0.725, y: 0.67, width: 0.075, height: 0.02),
        ]
        let direct = try #require(
            DocumentTableStructureBuilder.build(
                snapshot: snapshot, geometry: nil, preserveLineBreaks: true,
                evidence: evidence, lines: lines
            )
        ).structure
        let recognizer = Phase3CountingRecognizer(
            lines: [phase3Line("B", x: 0.2, y: 0.2, width: 0.15)],
            failure: cropSucceeds ? nil : TableStructureEngineError.noTableFound
        )
        let result = try await TableCellTextRefiner.refine(
            structure: direct, image: image, options: TableRecognitionOptions(), recognizer: recognizer
        )
        #expect(result.isValid)
        let anchorText = includesCrossingLine ? "A\nkeep together" : "A"
        #expect(result.cells.map(\.text) == [anchorText, "B", "C", "D"])
        #expect(result.cells.map(\.confidence) == [95, 88, 80, 80])
        #expect(result.cells[0].lines == (includesCrossingLine ? [left, crossing] : [left]))
        #expect(result.cells[1].lines == [right])
        #expect(recognizer.callCount == 0)
    }

    private func snapshotCell(
        row: Int,
        column: Int,
        rowSpan: Int = 1,
        colSpan: Int = 1,
        text: String = ""
    ) -> DocumentTableCellSnapshot {
        DocumentTableCellSnapshot(
            row: row, column: column, rowSpan: rowSpan, colSpan: colSpan,
            rect: CGRect(
                x: Double(column) / 2, y: Double(row) / 2,
                width: Double(colSpan) / 2, height: Double(rowSpan) / 2
            ),
            lines: [],
            transcript: text
        )
    }

    @Test func directWithoutPixelEvidenceSplitsAppleSpansToAllSingles() throws {
        let snapshot = DocumentTableSnapshot(
            rowCount: 2,
            columnCount: 2,
            cells: [
                snapshotCell(row: 0, column: 0, colSpan: 2, text: "Title"),
                snapshotCell(row: 1, column: 0, text: "left"),
                snapshotCell(row: 1, column: 1, text: "right"),
            ]
        )
        let built = try #require(
            DocumentTableStructureBuilder.build(
                snapshot: snapshot, geometry: nil, engine: .macDocument
            )
        )
        #expect(built.structure.isValid)
        #expect(built.structure.cells.count == 4)
        #expect(built.structure.cells.allSatisfy { $0.rowSpan == 1 && $0.colSpan == 1 })
        #expect(built.structure.engine.id == TableStructureEngineID.macDocument.rawValue)
        #expect(built.structure.cell(coveringRow: 0, column: 0)?.text == "Title")
        let covered = try #require(built.structure.cell(coveringRow: 0, column: 1))
        #expect(covered.text.isEmpty)
        #expect(!covered.isExplicitlyEmpty)
    }

    @Test func directWithEvidencePreservesSupportedSpanAndSplitsContradictedSpan() throws {
        func makeImage(contradict: Bool) -> CGImage {
            Phase2TestImages.makeImage(width: 400, height: 300) { pixels in
                if contradict {
                    Phase2TestImages.fillRect(
                        &pixels, width: 400, x: 80, y: 50, rectWidth: 30, rectHeight: 8,
                        color: Phase2TestImages.black)
                    Phase2TestImages.fillRect(
                        &pixels, width: 400, x: 290, y: 50, rectWidth: 30, rectHeight: 8,
                        color: Phase2TestImages.black)
                } else {
                    Phase2TestImages.fillRect(
                        &pixels, width: 400, x: 185, y: 50, rectWidth: 30, rectHeight: 8,
                        color: Phase2TestImages.black)
                }
                Phase2TestImages.fillRect(
                    &pixels, width: 400, x: 70, y: 200, rectWidth: 30, rectHeight: 8,
                    color: Phase2TestImages.black)
                Phase2TestImages.fillRect(
                    &pixels, width: 400, x: 290, y: 200, rectWidth: 30, rectHeight: 8,
                    color: Phase2TestImages.black)
            }
        }
        let snapshot = DocumentTableSnapshot(
            rowCount: 2,
            columnCount: 2,
            cells: [
                snapshotCell(row: 0, column: 0, colSpan: 2, text: "Title"),
                snapshotCell(row: 1, column: 0, text: "left"),
                snapshotCell(row: 1, column: 1, text: "right"),
            ]
        )
        let supportedImage = makeImage(contradict: false)
        let supportedEvidence = try #require(TablePixelEvidence.make(supportedImage))
        let supportedLines = [
            phase3Line("Title", x: 0.46, y: 0.167, width: 0.08, height: 0.05),
            phase3Line("left", x: 0.175, y: 0.667, width: 0.075, height: 0.05),
            phase3Line("right", x: 0.725, y: 0.667, width: 0.075, height: 0.05),
        ]
        let directGrid = try BorderlessGridInference.infer(
            lines: supportedLines, evidence: supportedEvidence
        )
        #expect(directGrid.rowCount == 2 && directGrid.columnCount == 2)
        #expect(directGrid.usedPixelEvidence)
        let preserved = try #require(
            DocumentTableStructureBuilder.build(
                snapshot: snapshot,
                geometry: nil,
                engine: .macDocument,
                evidence: supportedEvidence,
                lines: supportedLines
            )
        )
        #expect(preserved.structure.isValid)
        #expect(preserved.structure.cells.count == 3)
        let merged = try #require(preserved.structure.cell(coveringRow: 0, column: 0))
        #expect(merged.colSpan == 2)
        #expect(preserved.structure.engine.id == TableStructureEngineID.macDocument.rawValue)

        let contradictedImage = makeImage(contradict: true)
        let contradictedEvidence = try #require(TablePixelEvidence.make(contradictedImage))
        let contradictedLines = [
            phase3Line("Left top", x: 0.20, y: 0.167, width: 0.075, height: 0.05),
            phase3Line("Right top", x: 0.725, y: 0.167, width: 0.075, height: 0.05),
            phase3Line("left", x: 0.175, y: 0.667, width: 0.075, height: 0.05),
            phase3Line("right", x: 0.725, y: 0.667, width: 0.075, height: 0.05),
        ]
        let split = try #require(
            DocumentTableStructureBuilder.build(
                snapshot: snapshot,
                geometry: nil,
                engine: .macDocument,
                evidence: contradictedEvidence,
                lines: contradictedLines
            )
        )
        #expect(split.structure.isValid)
        #expect(split.structure.cells.count == 4)
        #expect(split.structure.cells.allSatisfy { $0.rowSpan == 1 && $0.colSpan == 1 })
    }
}

struct Phase3AutomaticControlTests {
    @Test func preflightCancellationPropagatesFromBorderlessCandidate() async {
        let log = Phase3CallLog()
        let recognizer = Phase3CountingRecognizer(
            lines: Phase2TestImages.borderlessTableLines()
        )
        let evaluator: @Sendable (TablePixelEvidence, [TableStructureLine]) -> TablePreflightResult = {
            evidence, _ in
            TablePreflightResult(
                decision: .borderlessLikely,
                inkStats: evidence.stats,
                lineEvidence: nil,
                ocrAlignment: nil,
                trace: [],
                candidateOrder: [.borderlessFallback]
            )
        }
        let engine = AutomaticTableStructureEngine(
            primary: nil,
            ruled: Phase3FakeEngine(
                descriptor: .ruledGrid, isAvailable: true,
                outcome: .noTable, call: "ruled", log: log
            ),
            borderless: Phase3FakeEngine(
                descriptor: .borderlessFallback, isAvailable: true,
                outcome: .cancelled, call: "borderless", log: log
            ),
            preflight: AutomaticPreflightConfiguration(
                recognizer: recognizer, evaluate: evaluator
            )
        )
        await #expect(throws: CancellationError.self) {
            _ = try await engine.recognizeTable(
                in: Phase2TestImages.foregroundBlocksImage(),
                options: TableRecognitionOptions()
            )
        }
        #expect(await log.snapshot() == ["borderless"])
    }

    @Test func invalidBorderlessStructureFailsClosed() async {
        let log = Phase3CallLog()
        let recognizer = Phase3CountingRecognizer(
            lines: Phase2TestImages.borderlessTableLines()
        )
        let evaluator: @Sendable (TablePixelEvidence, [TableStructureLine]) -> TablePreflightResult = {
            evidence, _ in
            TablePreflightResult(
                decision: .borderlessLikely,
                inkStats: evidence.stats,
                lineEvidence: nil,
                ocrAlignment: nil,
                trace: [],
                candidateOrder: [.borderlessFallback]
            )
        }
        let invalid = TableStructure(
            rowCount: 2,
            columnCount: 2,
            cells: [
                TableStructureCell(
                    row: 0, column: 0, rowSpan: 2,
                    rect: CGRect(x: 0, y: 0, width: 0.5, height: 1),
                    text: "bad", confidence: 80
                )
            ],
            engine: .borderlessFallback
        )
        let engine = AutomaticTableStructureEngine(
            primary: nil,
            ruled: Phase3FakeEngine(
                descriptor: .ruledGrid, isAvailable: true,
                outcome: .noTable, call: "ruled", log: log
            ),
            borderless: Phase3FakeEngine(
                descriptor: .borderlessFallback, isAvailable: true,
                outcome: .structure(invalid), call: "borderless", log: log
            ),
            preflight: AutomaticPreflightConfiguration(
                recognizer: recognizer, evaluate: evaluator
            )
        )
        await #expect(throws: TableStructureEngineError.self) {
            _ = try await engine.recognizeTable(
                in: Phase2TestImages.foregroundBlocksImage(),
                options: TableRecognitionOptions()
            )
        }
        #expect(await log.snapshot() == ["borderless"])
    }
}
// swiftlint:enable function_body_length identifier_name
// swiftlint:enable closure_parameter_position
