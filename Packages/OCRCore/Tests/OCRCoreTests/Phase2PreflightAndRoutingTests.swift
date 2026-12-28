// swiftlint:disable function_body_length identifier_name
import CoreGraphics
import Foundation
import Testing

@testable import OCRCore

private actor Phase2CallLog {
    private var entries: [String] = []

    func add(_ entry: String) {
        entries.append(entry)
    }

    func snapshot() -> [String] { entries }
}

private final class Phase2CountingRecognizer: TableOCRRecognizing, @unchecked Sendable {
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

private struct Phase2FakeEngine: TableStructureEngine {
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
    let log: Phase2CallLog?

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
            throw TableStructureEngineError.invalidStructure("fake invalid")
        case .cancelled:
            throw CancellationError()
        }
    }
}

private func phase2Structure(engine: TableStructureEngineDescriptor) -> TableStructure {
    TableStructure(
        rowCount: 2,
        columnCount: 2,
        cells: [
            TableStructureCell(
                row: 0, column: 0, rect: CGRect(x: 0, y: 0, width: 0.5, height: 0.5),
                text: "a", confidence: 90
            ),
            TableStructureCell(
                row: 0, column: 1, rect: CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5),
                text: "b", confidence: 90
            ),
            TableStructureCell(
                row: 1, column: 0, rect: CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5),
                text: "c", confidence: 90
            ),
            TableStructureCell(
                row: 1, column: 1, rect: CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5),
                text: "d", confidence: 90
            ),
        ],
        engine: engine
    )
}

struct Phase2TablePreflightTests {
    @Test func strongGridAndLineOnlyDecisionsRouteCandidates() throws {
        let gridImage = Phase2TestImages.gridImage(
            width: 420, height: 300, rows: 4, columns: 4, style: .solid
        )
        let gridEvidence = try #require(TablePixelEvidence.make(gridImage))
        let tableLines = Phase2TestImages.borderlessTableLines()
        let strong = TablePreflight.evaluate(evidence: gridEvidence, lines: tableLines)
        #expect(strong.decision == .strongGrid)
        #expect(strong.candidateOrder.first == .ruledGrid)
        #expect(strong.candidateOrder.contains(.macDocument) == false)
        #expect(!strong.trace.isEmpty)

        let horizontalImage = Phase2TestImages.makeImage(width: 400, height: 300) { pixels in
            for y in [50, 120, 190, 260] {
                Phase2TestImages.horizontal(
                    &pixels, width: 400, y: y, xRange: 20...380, color: Phase2TestImages.lineInk
                )
            }
            Phase2TestImages.fillRect(
                &pixels, width: 400, x: 60, y: 80, rectWidth: 50, rectHeight: 8,
                color: Phase2TestImages.black
            )
        }
        let horizontalEvidence = try #require(TablePixelEvidence.make(horizontalImage))
        let horizontal = TablePreflight.evaluate(
            evidence: horizontalEvidence, lines: tableLines
        )
        #expect(horizontal.decision == .horizontalLines)
        #expect(horizontal.candidateOrder.first == .macDocument)
        #expect(!horizontal.candidateOrder.contains(.ruledGrid))

        let headerImage = Phase2TestImages.makeImage(width: 400, height: 300) { pixels in
            Phase2TestImages.horizontal(
                &pixels, width: 400, y: 105, xRange: 20...380,
                color: Phase2TestImages.lineInk
            )
            Phase2TestImages.fillRect(
                &pixels, width: 400, x: 40, y: 50, rectWidth: 60, rectHeight: 8,
                color: Phase2TestImages.black
            )
            Phase2TestImages.fillRect(
                &pixels, width: 400, x: 40, y: 160, rectWidth: 60, rectHeight: 8,
                color: Phase2TestImages.black
            )
        }
        let headerEvidence = try #require(TablePixelEvidence.make(headerImage))
        let header = TablePreflight.evaluate(evidence: headerEvidence, lines: tableLines)
        #expect(header.decision == .headerLine)
        #expect(header.candidateOrder.first == .macDocument)

        let weakImage = Phase2TestImages.makeImage(width: 400, height: 300) { pixels in
            for y in [50, 250] {
                Phase2TestImages.horizontal(
                    &pixels, width: 400, y: y, xRange: 30...370,
                    color: Phase2TestImages.lineInk
                )
            }
            for x in [30, 370] {
                Phase2TestImages.vertical(
                    &pixels, width: 400, x: x, yRange: 50...250,
                    color: Phase2TestImages.lineInk
                )
            }
        }
        let weakEvidence = try #require(TablePixelEvidence.make(weakImage))
        let weak = TablePreflight.evaluate(evidence: weakEvidence, lines: tableLines)
        #expect(weak.decision == .weakGrid)
        #expect(weak.candidateOrder.first == .macDocument)
        #expect(!weak.candidateOrder.contains(.ruledGrid))
    }

    @Test func borderlessAnd4x4RulesAcceptConsistentAlignmentAndRejectInconsistent() throws {
        let image = Phase2TestImages.foregroundBlocksImage()
        let evidence = try #require(TablePixelEvidence.make(image))
        let lines = Phase2TestImages.borderlessTableLines(rows: 4, columns: 4)
        let accepted = TablePreflight.evaluate(evidence: evidence, lines: lines)
        #expect(accepted.decision == .borderlessLikely)
        #expect(accepted.candidateOrder.first == .macDocument)
        #expect(accepted.candidateOrder.contains(.ruledGrid) == false)

        let inconsistent = Phase2TestImages.borderlessTableLines(
            rows: 4, columns: 4, includeLastColumn: false
        )
        let rejected = TablePreflight.evaluate(evidence: evidence, lines: inconsistent)
        #expect(rejected.isRejected)
        #expect(rejected.rejectionReason == .lowAlignmentConsistency)
        #expect(rejected.candidateOrder.isEmpty)
    }

    @Test func rejectsProseTwoColumnListDividerBlankAndUICards() throws {
        let evidence = try #require(
            TablePixelEvidence.make(Phase2TestImages.foregroundBlocksImage())
        )
        let singleColumnLines = (0..<8).map { row in
            Phase2TestImages.tableOCRLine(
                "line \(row)",
                x: 0.08,
                y: 0.08 + Double(row) * 0.1,
                width: 0.72,
                height: 0.05
            )
        }
        let prose = TablePreflight.evaluate(evidence: evidence, lines: singleColumnLines)
        #expect(prose.isRejected)
        #expect(prose.rejectionReason == .singleColumnList || prose.rejectionReason == .prose)

        let list = TablePreflight.evaluate(
            evidence: evidence,
            lines: Array(singleColumnLines.prefix(5))
        )
        #expect(list.isRejected)

        var twoColumnLines: [TableStructureLine] = []
        for row in 0..<8 {
            let y = 0.06 + Double(row) * 0.1
            twoColumnLines.append(
                Phase2TestImages.tableOCRLine(
                    "left column long prose text \(row)",
                    x: 0.06, y: y, width: 0.4, height: 0.05
                )
            )
            twoColumnLines.append(
                Phase2TestImages.tableOCRLine(
                    "right column long prose text \(row)",
                    x: 0.53, y: y, width: 0.4, height: 0.05
                )
            )
        }
        let twoColumn = TablePreflight.evaluate(evidence: evidence, lines: twoColumnLines)
        #expect(twoColumn.isRejected)
        #expect(twoColumn.rejectionReason == .twoColumnProse)

        var sparseLines: [TableStructureLine] = []
        for column in 0..<5 {
            sparseLines.append(
                Phase2TestImages.tableOCRLine(
                    "tab\(column)", x: 0.06 + Double(column) * 0.17,
                    y: 0.08, width: 0.05, height: 0.04
                )
            )
        }
        sparseLines.append(
            Phase2TestImages.tableOCRLine("a", x: 0.06, y: 0.3, width: 0.05, height: 0.04)
        )
        sparseLines.append(
            Phase2TestImages.tableOCRLine("b", x: 0.58, y: 0.3, width: 0.05, height: 0.04)
        )
        sparseLines.append(
            Phase2TestImages.tableOCRLine("c", x: 0.06, y: 0.55, width: 0.05, height: 0.04)
        )
        sparseLines.append(
            Phase2TestImages.tableOCRLine("d", x: 0.06, y: 0.78, width: 0.05, height: 0.04)
        )
        let uiCards = TablePreflight.evaluate(evidence: evidence, lines: sparseLines)
        #expect(uiCards.isRejected)
        #expect(uiCards.rejectionReason == .uiChrome)

        let dividerImage = Phase2TestImages.makeImage(width: 400, height: 300) { pixels in
            Phase2TestImages.horizontal(
                &pixels, width: 400, y: 150, xRange: 30...370,
                color: Phase2TestImages.lineInk
            )
            Phase2TestImages.fillRect(
                &pixels, width: 400, x: 60, y: 70, rectWidth: 220, rectHeight: 8,
                color: Phase2TestImages.black
            )
            Phase2TestImages.fillRect(
                &pixels, width: 400, x: 60, y: 180, rectWidth: 220, rectHeight: 8,
                color: Phase2TestImages.black
            )
        }
        let dividerEvidence = try #require(TablePixelEvidence.make(dividerImage))
        let divider = TablePreflight.evaluate(
            evidence: dividerEvidence,
            lines: [
                Phase2TestImages.tableOCRLine("title", x: 0.1, y: 0.22, width: 0.5, height: 0.05),
                Phase2TestImages.tableOCRLine("body", x: 0.1, y: 0.6, width: 0.7, height: 0.05),
            ]
        )
        #expect(divider.isRejected)
        #expect(divider.rejectionReason == .dividerLinesOnly)

        let blank = try #require(
            TablePixelEvidence.make(Phase2TestImages.makeImage(width: 400, height: 300))
        )
        let blankResult = TablePreflight.evaluate(evidence: blank, lines: singleColumnLines)
        #expect(blankResult.isRejected)
        #expect(blankResult.rejectionReason == .emptyImage)
    }

    @Test func cancellationAndInvalidInputFailClosed() throws {
        let gridEvidence = try #require(
            TablePixelEvidence.make(
                Phase2TestImages.gridImage(width: 420, height: 300, rows: 4, columns: 4)
            )
        )
        let cancelled = TablePreflight.evaluate(
            evidence: gridEvidence,
            lines: Phase2TestImages.borderlessTableLines(),
            isCancelled: { true }
        )
        #expect(cancelled.isRejected)
        #expect(cancelled.isCancelled)
        #expect(cancelled.rejectionReason == .cancelled)
        #expect(cancelled.candidateOrder.isEmpty)

        let evidence = try #require(
            TablePixelEvidence.make(Phase2TestImages.foregroundBlocksImage())
        )
        let invalidLines = [
            TableStructureLine(
                text: "invalid",
                rect: CGRect(x: CGFloat.nan, y: 0.2, width: 0.2, height: 0.04),
                confidence: 90
            )
        ]
        let invalid = TablePreflight.evaluate(evidence: evidence, lines: invalidLines)
        #expect(invalid.isRejected)
        #expect(invalid.rejectionReason == .invalidInput)

        let noText = TablePreflight.evaluate(evidence: evidence, lines: [])
        #expect(noText.isRejected)
        #expect(noText.rejectionReason == .insufficientTextEvidence)
    }
}

struct Phase2AutomaticRoutingTests {
    @Test func strongGridCallsOnlyRuledAndSkipsPrimary() async throws {
        let log = Phase2CallLog()
        let recognizer = Phase2CountingRecognizer(lines: Phase2TestImages.borderlessTableLines())
        let engine = AutomaticTableStructureEngine(
            primary: Phase2FakeEngine(
                descriptor: .macDocument, isAvailable: true,
                outcome: .structure(phase2Structure(engine: .macDocument)),
                call: "primary", log: log
            ),
            ruled: Phase2FakeEngine(
                descriptor: .ruledGrid, isAvailable: true,
                outcome: .structure(phase2Structure(engine: .ruledGrid)),
                call: "ruled", log: log
            ),
            borderless: Phase2FakeEngine(
                descriptor: .borderlessFallback, isAvailable: true,
                outcome: .structure(phase2Structure(engine: .borderlessFallback)),
                call: "borderless", log: log
            ),
            preflight: AutomaticPreflightConfiguration(recognizer: recognizer)
        )
        let image = Phase2TestImages.gridImage(
            width: 420, height: 300, rows: 4, columns: 4, style: .solid
        )
        let result = try await engine.recognizeTable(
            in: image, options: TableRecognitionOptions()
        )
        #expect(result.engine == .ruledGrid)
        #expect(await log.snapshot() == ["ruled"])
        #expect(recognizer.callCount == 0)
    }

    @Test func horizontalAndHeaderLinesTryPrimaryFirst() async throws {
        let log = Phase2CallLog()
        let recognizer = Phase2CountingRecognizer(lines: Phase2TestImages.borderlessTableLines())
        let engine = AutomaticTableStructureEngine(
            primary: Phase2FakeEngine(
                descriptor: .macDocument, isAvailable: true,
                outcome: .structure(phase2Structure(engine: .macDocument)),
                call: "primary", log: log
            ),
            ruled: Phase2FakeEngine(
                descriptor: .ruledGrid, isAvailable: true,
                outcome: .structure(phase2Structure(engine: .ruledGrid)),
                call: "ruled", log: log
            ),
            borderless: Phase2FakeEngine(
                descriptor: .borderlessFallback, isAvailable: true,
                outcome: .structure(phase2Structure(engine: .borderlessFallback)),
                call: "borderless", log: log
            ),
            preflight: AutomaticPreflightConfiguration(recognizer: recognizer)
        )
        let image = Phase2TestImages.makeImage(width: 400, height: 300) { pixels in
            for y in [50, 120, 190, 260] {
                Phase2TestImages.horizontal(
                    &pixels, width: 400, y: y, xRange: 20...380,
                    color: Phase2TestImages.lineInk
                )
            }
            Phase2TestImages.fillRect(
                &pixels, width: 400, x: 60, y: 80, rectWidth: 50, rectHeight: 8,
                color: Phase2TestImages.black
            )
        }
        let result = try await engine.recognizeTable(
            in: image, options: TableRecognitionOptions()
        )
        #expect(result.engine == .macDocument)
        #expect(await log.snapshot() == ["primary"])
        #expect(recognizer.callCount == 1)
    }

    @Test func negativePreflightRejectsWithoutCallingEngines() async {
        let log = Phase2CallLog()
        let singleColumn = (0..<7).map { row in
            Phase2TestImages.tableOCRLine(
                "prose line \(row)",
                x: 0.08, y: 0.08 + Double(row) * 0.1, width: 0.75, height: 0.05
            )
        }
        let recognizer = Phase2CountingRecognizer(lines: singleColumn)
        let engine = AutomaticTableStructureEngine(
            primary: Phase2FakeEngine(
                descriptor: .macDocument, isAvailable: true, outcome: .noTable,
                call: "primary", log: log
            ),
            ruled: Phase2FakeEngine(
                descriptor: .ruledGrid, isAvailable: true, outcome: .noTable,
                call: "ruled", log: log
            ),
            borderless: Phase2FakeEngine(
                descriptor: .borderlessFallback, isAvailable: true,
                outcome: .structure(phase2Structure(engine: .borderlessFallback)),
                call: "borderless", log: log
            ),
            preflight: AutomaticPreflightConfiguration(recognizer: recognizer)
        )
        await #expect(throws: TableStructureEngineError.noTableFound) {
            _ = try await engine.recognizeTable(
                in: Phase2TestImages.foregroundBlocksImage(),
                options: TableRecognitionOptions()
            )
        }
        #expect(await log.snapshot().isEmpty)
    }

    @Test func weakGridDoesNotRouteToRuledAndFallsBackToBorderless() async throws {
        let log = Phase2CallLog()
        let recognizer = Phase2CountingRecognizer(lines: Phase2TestImages.borderlessTableLines())
        let fixedEvaluator:
            @Sendable (TablePixelEvidence, [TableStructureLine]) ->
                TablePreflightResult = { evidence, _ in
                    TablePreflightResult(
                        decision: .weakGrid,
                        inkStats: evidence.stats,
                        lineEvidence: nil,
                        ocrAlignment: nil,
                        trace: [
                            TablePreflightTraceEntry(stage: "test", code: "weakGrid", detail: nil)
                        ],
                        candidateOrder: [.macDocument, .horizontalWhitespace, .borderlessFallback]
                    )
                }
        let engine = AutomaticTableStructureEngine(
            primary: Phase2FakeEngine(
                descriptor: .macDocument, isAvailable: true, outcome: .noTable,
                call: "primary", log: log
            ),
            ruled: Phase2FakeEngine(
                descriptor: .ruledGrid, isAvailable: true,
                outcome: .structure(phase2Structure(engine: .ruledGrid)),
                call: "ruled", log: log
            ),
            borderless: Phase2FakeEngine(
                descriptor: .borderlessFallback, isAvailable: true,
                outcome: .structure(phase2Structure(engine: .borderlessFallback)),
                call: "borderless", log: log
            ),
            preflight: AutomaticPreflightConfiguration(
                recognizer: recognizer,
                evaluate: fixedEvaluator
            )
        )
        let image = Phase2TestImages.foregroundBlocksImage()
        let result = try await engine.recognizeTable(
            in: image, options: TableRecognitionOptions()
        )
        #expect(result.engine == .borderlessFallback)
        #expect(await log.snapshot() == ["primary", "borderless"])
        #expect(result.warnings.contains(.documentAPIFallback))
        #expect(result.warnings.contains(.borderlessFallback))
    }

    @Test func cancellationFromPrimaryIsNotSwallowedByFallback() async {
        let log = Phase2CallLog()
        let recognizer = Phase2CountingRecognizer(lines: Phase2TestImages.borderlessTableLines())
        let fixedEvaluator:
            @Sendable (TablePixelEvidence, [TableStructureLine]) ->
                TablePreflightResult = { evidence, _ in
                    TablePreflightResult(
                        decision: .horizontalLines,
                        inkStats: evidence.stats,
                        lineEvidence: nil,
                        ocrAlignment: nil,
                        trace: [
                            TablePreflightTraceEntry(stage: "test", code: "horizontal", detail: nil)
                        ],
                        candidateOrder: [.macDocument, .horizontalWhitespace, .borderlessFallback]
                    )
                }
        let engine = AutomaticTableStructureEngine(
            primary: Phase2FakeEngine(
                descriptor: .macDocument, isAvailable: true, outcome: .cancelled,
                call: "primary", log: log
            ),
            ruled: Phase2FakeEngine(
                descriptor: .ruledGrid, isAvailable: true,
                outcome: .structure(phase2Structure(engine: .ruledGrid)),
                call: "ruled", log: log
            ),
            borderless: Phase2FakeEngine(
                descriptor: .borderlessFallback, isAvailable: true,
                outcome: .structure(phase2Structure(engine: .borderlessFallback)),
                call: "borderless", log: log
            ),
            preflight: AutomaticPreflightConfiguration(
                recognizer: recognizer,
                evaluate: fixedEvaluator
            )
        )
        await #expect(throws: CancellationError.self) {
            _ = try await engine.recognizeTable(
                in: Phase2TestImages.foregroundBlocksImage(),
                options: TableRecognitionOptions()
            )
        }
        #expect(await log.snapshot() == ["primary"])
    }

    @Test func invalidPrimaryFallsBackAndInvalidStrongRuledFallsBack() async throws {
        let log = Phase2CallLog()
        let recognizer = Phase2CountingRecognizer(lines: Phase2TestImages.borderlessTableLines())
        let fixedEvaluator:
            @Sendable (TablePixelEvidence, [TableStructureLine]) ->
                TablePreflightResult = { evidence, _ in
                    TablePreflightResult(
                        decision: .horizontalLines,
                        inkStats: evidence.stats,
                        lineEvidence: nil,
                        ocrAlignment: nil,
                        trace: [
                            TablePreflightTraceEntry(stage: "test", code: "horizontal", detail: nil)
                        ],
                        candidateOrder: [.macDocument, .horizontalWhitespace, .borderlessFallback]
                    )
                }
        let engine = AutomaticTableStructureEngine(
            primary: Phase2FakeEngine(
                descriptor: .macDocument, isAvailable: true, outcome: .invalid,
                call: "primary", log: log
            ),
            ruled: Phase2FakeEngine(
                descriptor: .ruledGrid, isAvailable: true, outcome: .noTable,
                call: "ruled", log: log
            ),
            borderless: Phase2FakeEngine(
                descriptor: .borderlessFallback, isAvailable: true,
                outcome: .structure(phase2Structure(engine: .borderlessFallback)),
                call: "borderless", log: log
            ),
            preflight: AutomaticPreflightConfiguration(
                recognizer: recognizer,
                evaluate: fixedEvaluator
            )
        )
        let result = try await engine.recognizeTable(
            in: Phase2TestImages.foregroundBlocksImage(),
            options: TableRecognitionOptions()
        )
        #expect(result.engine == .borderlessFallback)
        #expect(await log.snapshot() == ["primary", "borderless"])
        #expect(result.warnings.contains(.documentAPIFallback))

        let strongLog = Phase2CallLog()
        let strongEngine = AutomaticTableStructureEngine(
            primary: Phase2FakeEngine(
                descriptor: .macDocument, isAvailable: true,
                outcome: .structure(phase2Structure(engine: .macDocument)),
                call: "primary", log: strongLog
            ),
            ruled: Phase2FakeEngine(
                descriptor: .ruledGrid, isAvailable: true, outcome: .invalid,
                call: "ruled", log: strongLog
            ),
            borderless: Phase2FakeEngine(
                descriptor: .borderlessFallback, isAvailable: true,
                outcome: .structure(phase2Structure(engine: .borderlessFallback)),
                call: "borderless", log: strongLog
            ),
            preflight: AutomaticPreflightConfiguration(recognizer: recognizer)
        )
        let strongResult = try await strongEngine.recognizeTable(
            in: Phase2TestImages.gridImage(width: 420, height: 300, rows: 4, columns: 4),
            options: TableRecognitionOptions()
        )
        #expect(strongResult.engine == .borderlessFallback)
        #expect(await strongLog.snapshot() == ["ruled", "borderless"])
    }

    @Test func sessionReusesPrefetchedOCRLinesAcrossBorderlessFallback() async throws {
        let recognizer = Phase2CountingRecognizer(lines: Phase2TestImages.borderlessTableLines())
        let engine = AutomaticTableStructureEngine(
            primary: nil,
            ruled: Phase2FakeEngine(
                descriptor: .ruledGrid, isAvailable: true, outcome: .noTable,
                call: "ruled", log: nil
            ),
            borderless: BorderlessTableStructureEngine(recognizer: recognizer),
            preflight: AutomaticPreflightConfiguration(recognizer: recognizer)
        )
        let image = Phase2TestImages.foregroundBlocksImage()
        let result = try await engine.recognizeTable(
            in: image, options: TableRecognitionOptions()
        )
        #expect(result.engine == .borderlessFallback)
        #expect(result.rowCount == 4)
        #expect(result.columnCount == 4)
        #expect(recognizer.callCount == 1)
    }
}

struct Phase2SessionTests {
    @Test func cachesLinesCountsRequestsAndTracksBudgetAndTrace() async throws {
        let lines = Phase2TestImages.borderlessTableLines(rows: 2, columns: 2)
        let recognizer = Phase2CountingRecognizer(lines: lines)
        let evidence = try #require(
            TablePixelEvidence.make(Phase2TestImages.foregroundBlocksImage())
        )
        let session = TableRecognitionSession(
            evidence: evidence,
            budget: .init(requestBudget: 1, softTimeLimitMs: 100_000)
        )
        let image = Phase2TestImages.foregroundBlocksImage()
        let options = TableRecognitionOptions()
        let first = try await session.recognizeLines(
            image, scope: .tableUpscaled, options: options, recognizer: recognizer
        )
        let second = try await session.recognizeLines(
            image, scope: .tableUpscaled, options: options, recognizer: recognizer
        )
        #expect(first.count == second.count)
        #expect(recognizer.callCount == 1)
        #expect(session.requestCount == 1)
        #expect(!session.budgetTruncated)
        #expect(session.trace.contains("ocr.cacheHit.tableUpscaled"))
        #expect(session.pixelEvidence(for: image)?.width == evidence.width)
        #expect(session.evidence != nil)
        let snapshot = session.snapshot()
        #expect(snapshot.requestCount == 1)
        #expect(snapshot.cacheHitCount == 1)
        #expect(snapshot.hasEvidence)
        #expect(snapshot.requestsByKind[.text] == 1)

        let otherOptions = TableRecognitionOptions(languages: ["en"], preserveLayout: false)
        _ = try await session.recognizeLines(
            image, scope: .tableUpscaled, options: otherOptions, recognizer: recognizer
        )
        #expect(recognizer.callCount == 2)
        #expect(session.requestCount == 2)
        #expect(session.budgetTruncated)
    }

    @Test func cancellationIsRethrownAndNotCached() async throws {
        let failing = Phase2CountingRecognizer(
            lines: Phase2TestImages.borderlessTableLines(),
            failure: CancellationError()
        )
        let session = TableRecognitionSession()
        let image = Phase2TestImages.foregroundBlocksImage()
        await #expect(throws: CancellationError.self) {
            _ = try await session.recognizeLines(
                image,
                scope: .tableUpscaled,
                options: TableRecognitionOptions(),
                recognizer: failing
            )
        }
        #expect(failing.callCount == 1)
        #expect(session.requestCount == 1)
        #expect(session.trace.contains("cancelled"))
        #expect(session.budgetTruncated)
        let working = Phase2CountingRecognizer(lines: Phase2TestImages.borderlessTableLines())
        let retry = try await session.recognizeLines(
            image,
            scope: .tableUpscaled,
            options: TableRecognitionOptions(),
            recognizer: working
        )
        #expect(retry.count == 16)
        #expect(working.callCount == 1)
    }
}
// swiftlint:enable function_body_length identifier_name
