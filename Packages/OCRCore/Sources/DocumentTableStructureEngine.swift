import CoreGraphics
import Foundation
import Vision

/// Local Apple Vision document-table engine (macOS 26 and later).
///
/// Apple's `RecognizeDocumentsRequest` returns table rows/columns and cell
/// ranges, but real spreadsheet screenshots can lose merged spans. When a
/// ruled pixel grid is present and compatible, the result is reconciled with
/// that grid so merged cells and rows stay correct without leaving the Mac.
public struct DocumentTableStructureEngine: TableStructureEngine {
    /// Engine descriptor.
    public let descriptor = TableStructureEngineDescriptor.macDocument
    /// True only on macOS 26+, where the Vision document API exists.
    public var isAvailable: Bool {
        if #available(macOS 26.0, *) { return true }
        return false
    }

    private let textRecognizer: any TableOCRRecognizing

    /// Creates the local Apple document-table engine.
    public init() {
        self.textRecognizer = VisionTableOCRRecognizer()
    }

    init(recognizer: any TableOCRRecognizing) {
        self.textRecognizer = recognizer
    }

    /// Recognizes a table with Apple Vision, reconciling spans with a ruled
    /// grid when the screenshot has one.
    public func recognizeTable(
        in image: CGImage,
        options: TableRecognitionOptions
    ) async throws -> TableStructure {
        try await recognizeTable(
            in: image,
            options: options,
            evidence: TablePixelEvidence.make(image),
            lines: []
        )
    }

    /// Internal overload reusing the automatic chain's pixel evidence and OCR
    /// lines for direct-path span arbitration.
    func recognizeTable(
        in image: CGImage,
        options: TableRecognitionOptions,
        evidence: TablePixelEvidence?,
        lines: [TableStructureLine]
    ) async throws -> TableStructure {
        guard #available(macOS 26.0, *) else {
            throw TableStructureEngineError.unavailable(.macDocument)
        }
        try Task.checkCancellation()
        let snapshot: DocumentTableSnapshot
        do {
            snapshot = try await Self.recognizeSnapshot(in: image, options: options)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as TableStructureEngineError {
            throw error
        } catch {
            throw TableStructureEngineError.ocrFailed(error.localizedDescription)
        }
        try Task.checkCancellation()

        let geometry: RuledGridGeometry?
        if let evidence {
            geometry = RuledGridDetector.detect(in: evidence)
        } else {
            geometry = RuledGridDetector.detect(in: image)
        }
        if let geometry {
            let reconciled: RuledGridGeometry
            if let evidence {
                reconciled = TableSpanArbiter.reconcileRuledGeometry(
                    geometry,
                    evidence: evidence,
                    lineEvidence: GridLineEvidence.extract(from: evidence)
                )
            } else {
                reconciled = geometry
            }
            guard
                let result = DocumentTableStructureBuilder.build(
                    snapshot: snapshot,
                    geometry: reconciled,
                    preserveLineBreaks: options.preserveLayout,
                    evidence: evidence,
                    lines: lines
                )
            else {
                throw TableStructureEngineError.invalidStructure(
                    "Apple table does not match the ruled grid"
                )
            }
            guard result.isComplete else {
                throw TableStructureEngineError.invalidStructure(
                    "Apple table missed inked cells"
                )
            }
            return try await TableCellTextRefiner.refine(
                structure: result.structure,
                image: image,
                options: options,
                recognizer: textRecognizer
            )
        }

        guard
            let direct = DocumentTableStructureBuilder.build(
                snapshot: snapshot,
                geometry: nil,
                preserveLineBreaks: options.preserveLayout,
                evidence: evidence,
                lines: lines
            )
        else {
            throw TableStructureEngineError.invalidStructure("Apple table structure is incomplete")
        }
        return try await TableCellTextRefiner.refine(
            structure: direct.structure,
            image: image,
            options: options,
            recognizer: textRecognizer
        )
    }

    @available(macOS 26.0, *)
    private static func recognizeSnapshot(
        in image: CGImage,
        options: TableRecognitionOptions
    ) async throws -> DocumentTableSnapshot {
        var request = RecognizeDocumentsRequest(.revision1)
        request.barcodeDetectionOptions.enabled = false
        request.textRecognitionOptions.recognitionLanguages = options.languages.map {
            Locale.Language(identifier: $0)
        }
        request.textRecognitionOptions.useLanguageCorrection = !options.preserveLayout
        request.textRecognitionOptions.automaticallyDetectLanguage = false
        let observations = try await request.perform(on: image)
        try Task.checkCancellation()

        let tables = observations.flatMap { $0.document.tables }
        guard !tables.isEmpty else { throw TableStructureEngineError.noTableFound }
        let table =
            tables.max { lhs, rhs in
                tableArea(lhs.boundingRegion.boundingBox.cgRect)
                    < tableArea(rhs.boundingRegion.boundingBox.cgRect)
            } ?? tables[0]
        return try map(table: table)
    }

    @available(macOS 26.0, *)
    private static func tableArea(_ rect: CGRect) -> CGFloat {
        max(0, rect.width) * max(0, rect.height)
    }

    @available(macOS 26.0, *)
    private static func topLeft(_ rect: CGRect) -> CGRect {
        CGRect(
            x: rect.minX,
            y: 1 - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }

    @available(macOS 26.0, *)
    private static func map(
        table: DocumentObservation.Container.Table
    ) throws -> DocumentTableSnapshot {
        let tableBox = topLeft(table.boundingRegion.boundingBox.cgRect)
        let tableRect = tableBox.width > 0 && tableBox.height > 0 ? tableBox : nil
        var unique: [String: DocumentTableCellSnapshot] = [:]
        var maxRow = table.rows.count
        var maxColumn = table.columns.count

        for row in table.rows {
            for cell in row {
                let rowRange = cell.rowRange
                let columnRange = cell.columnRange
                guard rowRange.lowerBound >= 0, columnRange.lowerBound >= 0 else { continue }
                maxRow = max(maxRow, rowRange.upperBound + 1)
                maxColumn = max(maxColumn, columnRange.upperBound + 1)
                let key =
                    "\(rowRange.lowerBound)-\(rowRange.upperBound):\(columnRange.lowerBound)-\(columnRange.upperBound)"
                if unique[key] != nil { continue }

                let lines = cell.content.text.lines.compactMap { observation -> TableStructureLine? in
                    let rawText =
                        observation.topCandidates(1).first?.string
                        ?? observation.transcript
                    let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { return nil }
                    let confidenceValue =
                        observation.topCandidates(1).first?.confidence
                        ?? observation.confidence
                    let rawRect = topLeft(observation.boundingRegion.boundingBox.cgRect)
                    return TableStructureLine(
                        text: text,
                        rect: rawRect,
                        confidence: Int((confidenceValue * 100).rounded())
                    )
                }
                let transcript = cell.content.text.transcript
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let rawCellRect = topLeft(cell.content.boundingRegion.boundingBox.cgRect)
                unique[key] = DocumentTableCellSnapshot(
                    row: rowRange.lowerBound,
                    column: columnRange.lowerBound,
                    rowSpan: rowRange.upperBound - rowRange.lowerBound + 1,
                    colSpan: columnRange.upperBound - columnRange.lowerBound + 1,
                    rect: rawCellRect,
                    lines: lines,
                    transcript: transcript
                )
            }
        }
        guard maxRow > 0, maxColumn > 0 else {
            throw TableStructureEngineError.noTableFound
        }
        let cells = unique.values.sorted { lhs, rhs in
            if lhs.row != rhs.row { return lhs.row < rhs.row }
            if lhs.column != rhs.column { return lhs.column < rhs.column }
            if lhs.rowSpan != rhs.rowSpan { return lhs.rowSpan < rhs.rowSpan }
            return lhs.colSpan < rhs.colSpan
        }
        return DocumentTableSnapshot(
            rowCount: maxRow,
            columnCount: maxColumn,
            cells: cells,
            tableRect: tableRect
        )
    }
}
