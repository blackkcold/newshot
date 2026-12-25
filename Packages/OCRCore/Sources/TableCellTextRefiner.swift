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
        let candidates = structure.cells.indices.compactMap { index -> (Int, TableStructureCell)? in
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
        let selected = candidates.prefix(maxRetriedCells)
        guard !selected.isEmpty else { return structure }

        var cells = structure.cells
        for (index, cell) in selected {
            try Task.checkCancellation()
            guard let crop = TableImageTools.croppedCellImage(from: image, cellRect: cell.rect)
            else { continue }
            let cropLines: [TableStructureLine]
            do {
                cropLines = try await recognizer.recognize(crop, options: options)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                continue
            }
            guard !cropLines.isEmpty else { continue }
            let mapped = cropLines.map { line in
                TableStructureLine(
                    text: line.text,
                    rect: CGRect(
                        x: cell.rect.minX + line.rect.minX * cell.rect.width,
                        y: cell.rect.minY + line.rect.minY * cell.rect.height,
                        width: line.rect.width * cell.rect.width,
                        height: line.rect.height * cell.rect.height
                    ),
                    confidence: max(0, min(100, line.confidence))
                )
            }
            let sorted = mapped.sorted { left, right in
                if abs(left.rect.minY - right.rect.minY) > 0.004 {
                    return left.rect.minY < right.rect.minY
                }
                return left.rect.minX < right.rect.minX
            }
            let newText = TableCellTextAssembler.assemble(
                sorted, preserveLineBreaks: options.preserveLayout)
            let trimmedNew = newText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedNew.isEmpty else { continue }
            let newConfidence = Int(
                (Double(sorted.reduce(0) { $0 + $1.confidence }) /
                 Double(sorted.count)).rounded()
            )
            let oldText = cell.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard oldText.isEmpty || newConfidence > cell.confidence else { continue }
            cells[index] = TableStructureCell(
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
}
