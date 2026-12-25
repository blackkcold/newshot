import CoreGraphics
import Foundation

/// Bounded text-layer refinement for Apple Document API cells: low-confidence or
/// empty cells are cropped and re-read with the local OCR recognizer; a crop
/// result is adopted only when it is non-empty and stronger than the existing
/// text. Format/structure/spans are never changed here.
enum TableCellTextRefiner {
    static let lowConfidenceThreshold = 60
    static let maxRetriedCells = 24

    static func refine(
        structure: TableStructure,
        image: CGImage,
        options: TableRecognitionOptions,
        recognizer: any TableOCRRecognizing
    ) async throws -> TableStructure {
        try Task.checkCancellation()
        guard structure.isValid else { return structure }
        let selected = candidates(in: structure).prefix(maxRetriedCells)
        guard !selected.isEmpty else { return structure }

        var cells = structure.cells
        for (index, cell) in selected {
            try Task.checkCancellation()
            if let replacement = try await refinedCell(
                cell, image: image, options: options, recognizer: recognizer)
            {
                cells[index] = replacement
            }
        }
        return TableStructure(
            rowCount: structure.rowCount,
            columnCount: structure.columnCount,
            cells: cells,
            headerRowIndex: structure.headerRowIndex,
            columnEdges: structure.columnEdges,
            rowEdges: structure.rowEdges,
            engine: structure.engine,
            warnings: structure.warnings,
            tableRect: structure.tableRect
        )
    }

    private static func candidates(
        in structure: TableStructure
    ) -> [(index: Int, cell: TableStructureCell)] {
        structure.cells.indices.compactMap { index in
            let cell = structure.cells[index]
            guard !cell.isExplicitlyEmpty else { return nil }
            let trimmed = cell.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.isEmpty || cell.confidence < lowConfidenceThreshold else { return nil }
            return (index, cell)
        }.sorted { lhs, rhs in
            if lhs.1.confidence != rhs.1.confidence {
                return lhs.1.confidence < rhs.1.confidence
            }
            if lhs.1.row != rhs.1.row { return lhs.1.row < rhs.1.row }
            return lhs.1.column < rhs.1.column
        }
    }

    private static func refinedCell(
        _ cell: TableStructureCell,
        image: CGImage,
        options: TableRecognitionOptions,
        recognizer: any TableOCRRecognizing
    ) async throws -> TableStructureCell? {
        guard let crop = TableImageTools.croppedCellImage(from: image, cellRect: cell.rect)
        else { return nil }
        let cropLines: [TableStructureLine]
        do {
            cropLines = try await recognizer.recognize(crop, options: options)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return nil
        }
        guard !cropLines.isEmpty else { return nil }
        let sorted = mappedLines(cropLines, in: cell.rect).sorted { left, right in
            if abs(left.rect.minY - right.rect.minY) > 0.004 {
                return left.rect.minY < right.rect.minY
            }
            return left.rect.minX < right.rect.minX
        }
        let newText = TableCellTextAssembler.assemble(
            sorted, preserveLineBreaks: options.preserveLayout)
        guard !newText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        let newConfidence = averageConfidence(sorted)
        let oldText = cell.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard oldText.isEmpty || newConfidence > cell.confidence else { return nil }
        return TableStructureCell(
            row: cell.row,
            column: cell.column,
            rowSpan: cell.rowSpan,
            colSpan: cell.colSpan,
            rect: cell.rect,
            text: newText,
            lines: sorted,
            confidence: newConfidence,
            isExplicitlyEmpty: cell.isExplicitlyEmpty
        )
    }

    private static func mappedLines(
        _ cropLines: [TableStructureLine],
        in cellRect: CGRect
    ) -> [TableStructureLine] {
        cropLines.map { line in
            TableStructureLine(
                text: line.text,
                rect: CGRect(
                    x: cellRect.minX + line.rect.minX * cellRect.width,
                    y: cellRect.minY + line.rect.minY * cellRect.height,
                    width: line.rect.width * cellRect.width,
                    height: line.rect.height * cellRect.height
                ),
                confidence: max(0, min(100, line.confidence))
            )
        }
    }

    private static func averageConfidence(_ lines: [TableStructureLine]) -> Int {
        let total = lines.reduce(0) { $0 + $1.confidence }
        return Int((Double(total) / Double(lines.count)).rounded())
    }
}
