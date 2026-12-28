// swiftlint:disable cyclomatic_complexity function_body_length
import CoreGraphics
import Foundation

/// Borderless table fallback based on OCR line alignment and whitespace.
///
/// It preserves the simple Price/Model/Note behavior for images without ruling
/// lines while emitting the same logical-cell structure as the other engines.
public struct BorderlessTableStructureEngine: TableStructureEngine {
    /// Engine descriptor.
    public let descriptor = TableStructureEngineDescriptor.borderlessFallback
    /// Always available on macOS 13+.
    public var isAvailable: Bool { true }

    private let recognizer: any TableOCRRecognizing

    /// Creates a borderless engine with the local Vision text recognizer.
    public init() {
        self.recognizer = VisionTableOCRRecognizer()
    }

    init(recognizer: any TableOCRRecognizing) {
        self.recognizer = recognizer
    }

    /// Recognizes a borderless table from aligned OCR text lines.
    public func recognizeTable(
        in image: CGImage,
        options: TableRecognitionOptions
    ) async throws -> TableStructure {
        try Task.checkCancellation()
        let upscaled = TableImageTools.upscaledForTableOCR(image)
        let lines = try await recognizer.recognize(upscaled, options: options)
        return try Self.assemble(lines: lines)
    }

    /// Internal session overload reusing the shared OCR line cache.
    func recognizeTable(
        in image: CGImage,
        options: TableRecognitionOptions,
        session: TableRecognitionSession
    ) async throws -> TableStructure {
        try Task.checkCancellation()
        let upscaled = TableImageTools.upscaledForTableOCR(image)
        let lines = try await session.recognizeLines(
            upscaled,
            scope: .tableUpscaled,
            options: options,
            recognizer: recognizer
        )
        session.recordTrace("borderless.assemble")
        return try Self.assemble(lines: lines)
    }

    private struct CellLine {
        var text: String
        var rect: CGRect
        var confidence: Int
    }

    private struct RowGroup {
        var rect: CGRect
        var cells: [CellLine]
    }

    static func assemble(lines input: [TableStructureLine]) throws -> TableStructure {
        let trimmed = input.compactMap { line -> TableStructureLine? in
            let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return TableStructureLine(text: text, rect: line.rect, confidence: line.confidence)
        }
        guard !trimmed.isEmpty else { throw TableStructureEngineError.noTableFound }

        let sorted = trimmed.sorted { left, right in
            if abs(left.rect.minY - right.rect.minY) > 0.004 {
                return left.rect.minY < right.rect.minY
            }
            return left.rect.minX < right.rect.minX
        }
        let medianHeight = median(sorted.map(\.rect.height))
        var rows: [RowGroup] = []
        for line in sorted {
            if let last = rows.last, verticalOverlap(line.rect, last.rect) >= 0.5 {
                var updated = last
                updated.rect = updated.rect.union(line.rect)
                updated.cells.append(
                    CellLine(text: line.text, rect: line.rect, confidence: line.confidence)
                )
                rows[rows.count - 1] = updated
            } else {
                rows.append(
                    RowGroup(
                        rect: line.rect,
                        cells: [CellLine(text: line.text, rect: line.rect, confidence: line.confidence)]
                    )
                )
            }
        }
        for index in rows.indices {
            rows[index].cells = mergeFragments(in: rows[index].cells, medianHeight: medianHeight)
        }
        guard rows.count >= 2 else { throw TableStructureEngineError.noTableFound }

        let maxCells = rows.map(\.cells.count).max() ?? 0
        guard maxCells >= 1 else { throw TableStructureEngineError.noTableFound }

        let headerIndex = rows.firstIndex { row in
            row.cells.count >= 2
                && row.cells.allSatisfy { !isNumeric($0.text) && !$0.text.isEmpty }
                && row.cells.contains { containsLetter($0.text) }
        }
        let templateIndex =
            headerIndex ?? rows.indices.max { rows[$0].cells.count < rows[$1].cells.count } ?? 0
        let template = rows[templateIndex].cells.sorted { $0.rect.minX < $1.rect.minX }
        let columnCount = max(maxCells, template.count)
        guard columnCount >= 1 else { throw TableStructureEngineError.noTableFound }

        let columns = template
        let edges = columnEdges(from: columns)
        guard edges.count == columns.count + 1 else {
            throw TableStructureEngineError.invalidStructure("invalid borderless columns")
        }

        var tableCells: [TableStructureCell] = []
        tableCells.reserveCapacity(rows.count * columns.count)
        var hasLowConfidence = false
        for (rowIndex, row) in rows.enumerated() {
            let assignments = assign(row.cells, to: columns, edges: edges)
            for columnIndex in 0..<columns.count {
                let left = edges[columnIndex]
                let right = edges[columnIndex + 1]
                let rowTop = row.rect.minY
                let rowHeight = max(0.02, row.rect.height)
                let cellRect = CGRect(
                    x: left,
                    y: rowTop,
                    width: max(0.001, right - left),
                    height: rowHeight
                )
                let assigned = assignments[columnIndex]
                let text = assigned?.text ?? ""
                let confidence = assigned?.confidence ?? 0
                if assigned == nil {
                    // Text-layout OCR has no pixel-ink evidence: an absent
                    // column hit could be empty or unread, never "explicitly empty".
                    hasLowConfidence = true
                }
                tableCells.append(
                    TableStructureCell(
                        row: rowIndex,
                        column: columnIndex,
                        rect: cellRect,
                        text: text,
                        lines: assigned.map {
                            [TableStructureLine(text: $0.text, rect: $0.rect, confidence: $0.confidence)]
                        } ?? [],
                        confidence: confidence,
                        isExplicitlyEmpty: false
                    )
                )
            }
        }

        let structure = TableStructure(
            rowCount: rows.count,
            columnCount: columns.count,
            cells: tableCells,
            headerRowIndex: headerIndex,
            columnEdges: edges,
            rowEdges: rowEdges(for: rows),
            engine: .borderlessFallback,
            warnings: hasLowConfidence ? [.lowConfidence] : []
        )
        guard structure.isValid else {
            throw TableStructureEngineError.invalidStructure("borderless structure invalid")
        }
        return structure
    }

    // MARK: - Geometry helpers

    private static func mergeFragments(in cells: [CellLine], medianHeight: CGFloat) -> [CellLine] {
        let sorted = cells.sorted { $0.rect.minX < $1.rect.minX }
        var merged: [CellLine] = []
        for cell in sorted {
            if let last = merged.last {
                let gap = cell.rect.minX - last.rect.maxX
                if gap <= medianHeight * 0.55 {
                    merged[merged.count - 1] = CellLine(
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

    private static func columnEdges(from cells: [CellLine]) -> [Double] {
        guard !cells.isEmpty else { return [] }
        var edges: [Double] = [0]
        if cells.count > 1 {
            for index in 0..<(cells.count - 1) {
                let mid = (cells[index].rect.maxX + cells[index + 1].rect.minX) / 2
                edges.append(Double(mid))
            }
        }
        edges.append(1)
        return edges.sorted()
    }

    private static func rowEdges(for rows: [RowGroup]) -> [Double] {
        guard !rows.isEmpty else { return [] }
        var edges: [Double] = [0]
        if rows.count > 1 {
            for index in 0..<(rows.count - 1) {
                let mid = (rows[index].rect.maxY + rows[index + 1].rect.minY) / 2
                edges.append(Double(mid))
            }
        }
        edges.append(1)
        return edges
    }

    private static func assign(
        _ cells: [CellLine],
        to columns: [CellLine],
        edges: [Double]
    ) -> [Int: CellLine] {
        var result: [Int: CellLine] = [:]
        for cell in cells.sorted(by: { $0.rect.minX < $1.rect.minX }) {
            var best: (index: Int, overlap: CGFloat)?
            for index in columns.indices {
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
                    columns.indices.min {
                        abs(columns[$0].rect.midX - cell.rect.midX)
                            < abs(columns[$1].rect.midX - cell.rect.midX)
                    } ?? 0
            }
            if let existing = result[target] {
                result[target] = CellLine(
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
// swiftlint:enable cyclomatic_complexity function_body_length
