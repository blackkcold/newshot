// swiftlint:disable identifier_name cyclomatic_complexity function_body_length
import CoreGraphics
import Foundation

/// Deterministic ruled-grid table structure engine.
///
/// It recovers the visible grid from pixels (including merged cells and
/// cropped open edges), runs OCR on the whole image, maps lines into logical
/// cells, and only re-OCRs cells whose line crossed a boundary or was missed.
public struct RuledGridTableStructureEngine: TableStructureEngine {
    /// Engine descriptor.
    public let descriptor = TableStructureEngineDescriptor.ruledGrid
    /// Always available on macOS 13+.
    public var isAvailable: Bool { true }

    private let recognizer: any TableOCRRecognizing

    /// Creates a ruled-grid engine with the local Vision text recognizer.
    public init() {
        self.recognizer = VisionTableOCRRecognizer()
    }

    init(recognizer: any TableOCRRecognizing) {
        self.recognizer = recognizer
    }

    /// Recognizes a ruled table structure from an image.
    public func recognizeTable(
        in image: CGImage,
        options: TableRecognitionOptions
    ) async throws -> TableStructure {
        try Task.checkCancellation()
        let session = TableRecognitionSession()
        return try await recognizeTable(
            in: image,
            options: options,
            session: session
        )
    }

    /// Internal session/evidence entry used by the automatic chain so the
    /// pixel raster and OCR line cache are built at most once per recognition.
    func recognizeTable(
        in image: CGImage,
        options: TableRecognitionOptions,
        session: TableRecognitionSession
    ) async throws -> TableStructure {
        try Task.checkCancellation()
        guard let evidence = session.pixelEvidence(for: image) else {
            throw TableStructureEngineError.noTableFound
        }
        return try await recognizeTable(
            in: image,
            options: options,
            evidence: evidence,
            session: session
        )
    }

    func recognizeTable(
        in image: CGImage,
        options: TableRecognitionOptions,
        evidence: TablePixelEvidence,
        session: TableRecognitionSession?
    ) async throws -> TableStructure {
        try Task.checkCancellation()
        guard let detected = RuledGridDetector.detect(in: evidence) else {
            throw TableStructureEngineError.noTableFound
        }
        let lineEvidence = GridLineEvidence.extract(from: evidence)
        let geometry = TableSpanArbiter.reconcileRuledGeometry(
            detected,
            evidence: evidence,
            lineEvidence: lineEvidence
        )
        session?.recordTrace("ruled.detected.geometry")
        let inkedCellCount = geometry.cells.count { $0.hasInk }
        let fullLines: [TableStructureLine]
        if inkedCellCount <= Self.maxCellsForDirectOCR {
            // Typical screenshots have a handful of text cells. Cropping each
            // non-empty cell preserves list markers and avoids cross-column OCR
            // line merging on dense Chinese/URL cells.
            fullLines = []
        } else {
            let upscaled = TableImageTools.upscaledForTableOCR(image)
            if let session {
                fullLines = try await session.recognizeLines(
                    upscaled,
                    scope: .tableUpscaled,
                    options: options,
                    recognizer: recognizer
                )
            } else {
                fullLines = try await recognizer.recognize(upscaled, options: options)
            }
        }
        try Task.checkCancellation()

        return try await Self.assemble(
            geometry: geometry,
            fullLines: fullLines,
            preserveLineBreaks: options.preserveLayout
        ) { cell in
            try Task.checkCancellation()
            guard let crop = TableImageTools.croppedCellImage(from: image, cellRect: cell.rect)
            else { return [] }
            let cropLines: [TableStructureLine]
            do {
                if let session {
                    cropLines = try await session.recognizeUncached(
                        crop,
                        kind: .cellCrop,
                        traceName: "cell.\(cell.row).\(cell.column)",
                        options: options,
                        recognizer: recognizer
                    )
                } else {
                    cropLines = try await recognizer.recognize(crop, options: options)
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                return []
            }
            return cropLines.map { line in
                let nx = cell.rect.minX + line.rect.minX * cell.rect.width
                let ny = cell.rect.minY + line.rect.minY * cell.rect.height
                return TableStructureLine(
                    text: line.text,
                    rect: CGRect(
                        x: nx,
                        y: ny,
                        width: line.rect.width * cell.rect.width,
                        height: line.rect.height * cell.rect.height
                    ),
                    confidence: line.confidence
                )
            }
        }
    }

    /// Above this many inked cells, one whole-image OCR pass is cheaper; only
    /// cells whose line crossed a boundary, was missed, or whose assigned OCR
    /// confidence is low are re-OCR'd (with a bounded low-confidence retry set).
    static let maxCellsForDirectOCR = 24
    static let lowConfidenceCropThreshold = 60
    static let maxLowConfidenceCellOCR = 24

    /// Pure assignment/assembly core, injectable for tests.
    static func assemble(
        geometry: RuledGridGeometry,
        fullLines: [TableStructureLine],
        preserveLineBreaks: Bool = false,
        cellOCR: (RuledGridCell) async throws -> [TableStructureLine]
    ) async throws -> TableStructure {
        struct CellState {
            var lines: [TableStructureLine] = []
            var needsCrop = false
        }
        var states = [Int: CellState]()
        for line in fullLines {
            let lineArea = max(line.rect.width * line.rect.height, 0.000_001)
            var overlaps: [(index: Int, area: CGFloat)] = []
            for (index, cell) in geometry.cells.enumerated() {
                let intersection = line.rect.intersection(cell.rect)
                guard !intersection.isNull, intersection.width > 0, intersection.height > 0 else {
                    continue
                }
                let area = intersection.width * intersection.height
                if area / lineArea > 0.01 {
                    overlaps.append((index, area))
                }
            }
            guard !overlaps.isEmpty else { continue }
            overlaps.sort { left, right in
                if left.area != right.area { return left.area > right.area }
                return left.index < right.index
            }
            let owner = overlaps[0].index
            let crossing = overlaps.dropFirst().filter { $0.area / lineArea > 0.12 }
            if !crossing.isEmpty {
                states[owner, default: CellState()].lines = []
                states[owner, default: CellState()].needsCrop = true
                for other in crossing {
                    states[other.index, default: CellState()].lines = []
                    states[other.index, default: CellState()].needsCrop = true
                }
                continue
            }
            states[owner, default: CellState()].lines.append(line)
        }

        typealias LowConfidenceCandidate = (index: Int, confidence: Double)
        let lowConfidenceCandidates = geometry.cells.indices.compactMap { index -> LowConfidenceCandidate? in
            guard let state = states[index], !state.needsCrop,
                !state.lines.isEmpty, geometry.cells[index].hasInk
            else { return nil }
            let average = Self.averageConfidence(state.lines)
            guard average < Double(Self.lowConfidenceCropThreshold) else { return nil }
            return (index: index, confidence: average)
        }.sorted { left, right in
            if left.confidence != right.confidence { return left.confidence < right.confidence }
            return left.index < right.index
        }
        let lowConfidenceCropIndices = Set(
            lowConfidenceCandidates.prefix(Self.maxLowConfidenceCellOCR).map(\.index)
        )

        var tableCells: [TableStructureCell] = []
        tableCells.reserveCapacity(geometry.cells.count)
        var hasLowConfidence = false
        for (index, cell) in geometry.cells.enumerated() {
            try Task.checkCancellation()
            var lines = states[index]?.lines ?? []
            let explicitEmpty = !cell.hasInk && lines.isEmpty
            let mandatoryCrop = states[index]?.needsCrop == true || lines.isEmpty
            if !explicitEmpty, mandatoryCrop || lowConfidenceCropIndices.contains(index) {
                let existing = lines
                let cropLines = try await cellOCR(cell)
                if mandatoryCrop || existing.isEmpty {
                    lines = cropLines
                } else if !cropLines.isEmpty,
                    Self.averageConfidence(cropLines) > Self.averageConfidence(existing)
                {
                    lines = cropLines
                }
            }
            let sorted = lines.sorted { left, right in
                if abs(left.rect.minY - right.rect.minY) > 0.004 {
                    return left.rect.minY < right.rect.minY
                }
                return left.rect.minX < right.rect.minX
            }
            let text =
                explicitEmpty
                ? ""
                : TableCellTextAssembler.assemble(
                    sorted, preserveLineBreaks: preserveLineBreaks)
            let confidence: Int
            if explicitEmpty {
                confidence = 100
            } else if sorted.isEmpty {
                confidence = 0
            } else {
                let total = sorted.reduce(0) { $0 + $1.confidence }
                confidence = Int((Double(total) / Double(sorted.count)).rounded())
            }
            if !explicitEmpty,
                text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || confidence < 40
            {
                hasLowConfidence = true
            }
            tableCells.append(
                TableStructureCell(
                    row: cell.row,
                    column: cell.column,
                    rowSpan: cell.rowSpan,
                    colSpan: cell.colSpan,
                    rect: cell.rect,
                    text: text,
                    lines: sorted,
                    confidence: confidence,
                    isExplicitlyEmpty: explicitEmpty
                )
            )
        }

        var warnings = geometry.warnings
        if hasLowConfidence { warnings.append(.lowConfidence) }
        var structure = TableStructure(
            rowCount: geometry.rowCount,
            columnCount: geometry.columnCount,
            cells: tableCells,
            headerRowIndex: nil,
            columnEdges: geometry.columnEdges,
            rowEdges: geometry.rowEdges,
            engine: .ruledGrid,
            warnings: warnings
        )
        structure.headerRowIndex = TableStructureHeuristics.inferHeaderRowIndex(in: structure)
        return structure
    }

    private static func averageConfidence(_ lines: [TableStructureLine]) -> Double {
        guard !lines.isEmpty else { return -1 }
        let total = lines.reduce(0) { $0 + $1.confidence }
        return Double(total) / Double(lines.count)
    }
}
// swiftlint:enable identifier_name cyclomatic_complexity function_body_length
