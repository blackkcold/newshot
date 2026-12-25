// swiftlint:disable identifier_name
import CoreGraphics
import Foundation
import Testing

@testable import OCRCore

private struct FakeTableRecognizer: TableOCRRecognizing {
    let lines: [TableStructureLine]

    func recognize(
        _ image: CGImage,
        options: TableRecognitionOptions
    ) async throws -> [TableStructureLine] {
        lines
    }
}

struct TableStructureEngineTests {
    private func line(
        _ text: String,
        x: Double,
        y: Double,
        width: Double = 0.2,
        height: Double = 0.04,
        confidence: Int = 80
    ) -> TableStructureLine {
        TableStructureLine(
            text: text,
            rect: CGRect(x: x, y: y, width: width, height: height),
            confidence: confidence
        )
    }

    @Test func ruledAssembleUsesGeometryCropsCrossingLinesAndKeepsEmptyCells() async throws {
        let geometry = RuledGridGeometry(
            width: 300,
            height: 200,
            columnEdges: [0, 0.5, 1],
            rowEdges: [0, 0.5, 1],
            cells: [
                RuledGridCell(
                    row: 0,
                    column: 0,
                    rowSpan: 1,
                    colSpan: 1,
                    rect: CGRect(x: 0, y: 0, width: 0.5, height: 0.5),
                    hasInk: true
                ),
                RuledGridCell(
                    row: 0,
                    column: 1,
                    rowSpan: 1,
                    colSpan: 1,
                    rect: CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5),
                    hasInk: false
                ),
                RuledGridCell(
                    row: 1,
                    column: 0,
                    rowSpan: 1,
                    colSpan: 1,
                    rect: CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5),
                    hasInk: true
                ),
                RuledGridCell(
                    row: 1,
                    column: 1,
                    rowSpan: 1,
                    colSpan: 1,
                    rect: CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5),
                    hasInk: true
                ),
            ],
            warnings: []
        )
        let fullLines = [
            line("Head", x: 0.08, y: 0.12),
            // Crosses the vertical grid boundary: both cells must be re-OCR'd.
            line("Cross", x: 0.35, y: 0.60, width: 0.3, height: 0.05),
        ]
        var cropped: Set<String> = []
        let structure = try await RuledGridTableStructureEngine.assemble(
            geometry: geometry,
            fullLines: fullLines
        ) { cell in
            cropped.insert("\(cell.row):\(cell.column)")
            if cell.row == 1, cell.column == 0 {
                return [
                    line("Left part", x: 0.05, y: 0.56),
                    line("1）子项", x: 0.05, y: 0.63),
                ]
            }
            return [line("https://example.com/a b", x: 0.58, y: 0.60)]
        }

        #expect(structure.isValid)
        #expect(structure.rowCount == 2 && structure.columnCount == 2)
        #expect(cropped == ["1:0", "1:1"])
        #expect(structure.cell(coveringRow: 0, column: 0)?.text == "Head")
        let empty = try #require(structure.cell(coveringRow: 0, column: 1))
        #expect(empty.isExplicitlyEmpty)
        #expect(empty.confidence == 100)
        #expect(structure.cell(coveringRow: 1, column: 0)?.text == "Left part\n1）子项")
        #expect(structure.cell(coveringRow: 1, column: 1)?.text == "https://example.com/ab")
        #expect(structure.headerRowIndex == nil)
    }

    @Test func borderlessEngineProducesPriceHeaderAndExactDataRows() async throws {
        let recognizer = FakeTableRecognizer(lines: [
            line("Price", x: 0.04, y: 0.10, width: 0.12),
            line("Model", x: 0.35, y: 0.10, width: 0.15),
            line("Note", x: 0.66, y: 0.10, width: 0.10),
            line("5999", x: 0.04, y: 0.45, width: 0.10),
            line("A12", x: 0.35, y: 0.45, width: 0.08),
            line("ok", x: 0.66, y: 0.45, width: 0.06),
            line("4999", x: 0.04, y: 0.78, width: 0.10),
            line("A13", x: 0.35, y: 0.78, width: 0.08),
            line("ok", x: 0.66, y: 0.78, width: 0.06),
        ])
        let engine = BorderlessTableStructureEngine(recognizer: recognizer)
        let image = Self.blankImage(width: 900, height: 300)
        let structure = try await engine.recognizeTable(
            in: image,
            options: TableRecognitionOptions()
        )

        #expect(structure.isValid)
        #expect(structure.engine.id == TableStructureEngineID.borderlessFallback.rawValue)
        #expect(structure.headerRowIndex == 0)
        #expect(structure.rowCount == 3 && structure.columnCount == 3)
        #expect(structure.cell(coveringRow: 0, column: 0)?.text == "Price")
        #expect(structure.cell(coveringRow: 1, column: 0)?.text == "5999")
        #expect(structure.cell(coveringRow: 1, column: 1)?.text == "A12")
        #expect(structure.cell(coveringRow: 2, column: 0)?.text == "4999")
        #expect(structure.cell(coveringRow: 2, column: 1)?.text == "A13")
        #expect(structure.cell(coveringRow: 2, column: 2)?.text == "ok")
    }

    @Test func borderlessEngineThrowsWhenNoLinesExist() async {
        let engine = BorderlessTableStructureEngine(recognizer: FakeTableRecognizer(lines: []))
        await #expect(throws: TableStructureEngineError.self) {
            _ = try await engine.recognizeTable(
                in: Self.blankImage(width: 300, height: 180),
                options: TableRecognitionOptions()
            )
        }
    }

    @Test func borderlessUnassignedColumnIsLowConfidenceNotExplicitlyEmpty() async throws {
        let recognizer = FakeTableRecognizer(lines: [
            line("Price", x: 0.04, y: 0.10, width: 0.12),
            line("Model", x: 0.35, y: 0.10, width: 0.15),
            line("Note", x: 0.66, y: 0.10, width: 0.10),
            line("5999", x: 0.04, y: 0.45, width: 0.10),
            line("A12", x: 0.35, y: 0.45, width: 0.08),
            line("4999", x: 0.04, y: 0.78, width: 0.10),
            line("A13", x: 0.35, y: 0.78, width: 0.08),
            line("ok", x: 0.66, y: 0.78, width: 0.06),
        ])
        let engine = BorderlessTableStructureEngine(recognizer: recognizer)
        let structure = try await engine.recognizeTable(
            in: Self.blankImage(width: 900, height: 300),
            options: TableRecognitionOptions()
        )
        let unassigned = try #require(structure.cell(coveringRow: 1, column: 2))
        #expect(unassigned.text.isEmpty)
        #expect(!unassigned.isExplicitlyEmpty)
        #expect(unassigned.confidence == 0)
        #expect(structure.warnings.contains(.lowConfidence))
    }

    @Test func ruledAssembleKeepsInkedUnreadCellAsLowConfidenceNotEmpty() async throws {
        let cells = [
            RuledGridCell(
                row: 0, column: 0, rowSpan: 1, colSpan: 1,
                rect: CGRect(x: 0, y: 0, width: 0.5, height: 1),
                hasInk: true
            ),
            RuledGridCell(
                row: 0, column: 1, rowSpan: 1, colSpan: 1,
                rect: CGRect(x: 0.5, y: 0, width: 0.5, height: 1),
                hasInk: false
            ),
        ]
        let geometry = RuledGridGeometry(
            width: 200, height: 100,
            columnEdges: [0, 0.5, 1], rowEdges: [0, 1],
            cells: cells, warnings: []
        )
        let structure = try await RuledGridTableStructureEngine.assemble(
            geometry: geometry,
            fullLines: []
        ) { _ in [] }
        let unread = try #require(structure.cell(coveringRow: 0, column: 0))
        #expect(!unread.isExplicitlyEmpty)
        #expect(unread.confidence == 0)
        #expect(structure.warnings.contains(.lowConfidence))
        let empty = try #require(structure.cell(coveringRow: 0, column: 1))
        #expect(empty.isExplicitlyEmpty)
        #expect(empty.confidence == 100)
    }

    @Test func ruledAssemblePreservesLineBreaksWhenRequested() async throws {
        let geometry = RuledGridGeometry(
            width: 200, height: 100,
            columnEdges: [0, 1], rowEdges: [0, 1],
            cells: [
                RuledGridCell(
                    row: 0, column: 0, rowSpan: 1, colSpan: 1,
                    rect: CGRect(x: 0, y: 0, width: 1, height: 1),
                    hasInk: true
                )
            ],
            warnings: []
        )
        let fullLines = [
            line("First", x: 0.1, y: 0.10),
            line("Second", x: 0.1, y: 0.30),
        ]
        let legacy = try await RuledGridTableStructureEngine.assemble(
            geometry: geometry, fullLines: fullLines
        ) { _ in [] }
        #expect(legacy.cell(coveringRow: 0, column: 0)?.text == "First Second")
        let preserved = try await RuledGridTableStructureEngine.assemble(
            geometry: geometry, fullLines: fullLines, preserveLineBreaks: true
        ) { _ in [] }
        #expect(preserved.cell(coveringRow: 0, column: 0)?.text == "First\nSecond")
    }

    @Test func ruledAssembleRetriesLowConfidenceCellsAndKeepsHigherConfidenceText() async throws {
        let geometry = RuledGridGeometry(
            width: 200, height: 100,
            columnEdges: [0, 0.5, 1], rowEdges: [0, 1],
            cells: [
                RuledGridCell(
                    row: 0, column: 0, rowSpan: 1, colSpan: 1,
                    rect: CGRect(x: 0, y: 0, width: 0.5, height: 1),
                    hasInk: true
                ),
                RuledGridCell(
                    row: 0, column: 1, rowSpan: 1, colSpan: 1,
                    rect: CGRect(x: 0.5, y: 0, width: 0.5, height: 1),
                    hasInk: true
                ),
            ],
            warnings: []
        )
        let fullLines = [
            line("0ld", x: 0.10, y: 0.20, width: 0.20, confidence: 30),
            line("G00d", x: 0.60, y: 0.20, width: 0.20, confidence: 30),
        ]
        var cropped: Set<String> = []
        let structure = try await RuledGridTableStructureEngine.assemble(
            geometry: geometry, fullLines: fullLines
        ) { cell in
            cropped.insert("\(cell.row):\(cell.column)")
            if cell.column == 0 {
                return [self.line("Fixed", x: 0.10, y: 0.20, width: 0.20, confidence: 90)]
            }
            return [self.line("Worse", x: 0.60, y: 0.20, width: 0.20, confidence: 10)]
        }
        #expect(cropped == ["0:0", "0:1"])
        let fixed = try #require(structure.cell(coveringRow: 0, column: 0))
        #expect(fixed.text == "Fixed")
        #expect(fixed.confidence == 90)
        let kept = try #require(structure.cell(coveringRow: 0, column: 1))
        #expect(kept.text == "G00d")
        #expect(kept.confidence == 30)
    }

    @Test func ruledAssemblePropagatesCancellationDuringCellOCR() async {
        let geometry = RuledGridGeometry(
            width: 200, height: 100,
            columnEdges: [0, 1], rowEdges: [0, 1],
            cells: [
                RuledGridCell(
                    row: 0, column: 0, rowSpan: 1, colSpan: 1,
                    rect: CGRect(x: 0, y: 0, width: 1, height: 1),
                    hasInk: true
                )
            ],
            warnings: []
        )
        await #expect(throws: CancellationError.self) {
            _ = try await RuledGridTableStructureEngine.assemble(
                geometry: geometry,
                fullLines: []
            ) { _ in throw CancellationError() }
        }
    }

    @Test func textRefinerRetriesLowConfidenceAndEmptyCellsUsingHigherConfidenceCrops() async throws {
        func cell(_ column: Int, _ text: String, _ confidence: Int) -> TableStructureCell {
            TableStructureCell(
                row: 0, column: column, rowSpan: 1, colSpan: 1,
                rect: CGRect(x: Double(column) / 3.0, y: 0, width: 1.0 / 3.0, height: 1),
                text: text, lines: [], confidence: confidence
            )
        }
        let structure = TableStructure(
            rowCount: 1, columnCount: 3,
            cells: [cell(0, "", 0), cell(1, "Old", 50), cell(2, "Keep", 90)],
            engine: .macDocument
        )
        let recognizer = FakeTableRecognizer(lines: [
            line("New", x: 0.10, y: 0.20, width: 0.30, height: 0.05, confidence: 90)
        ])
        let refined = try await TableCellTextRefiner.refine(
            structure: structure,
            image: Self.blankImage(width: 300, height: 100),
            options: TableRecognitionOptions(),
            recognizer: recognizer
        )
        #expect(refined.cell(coveringRow: 0, column: 0)?.text == "New")
        #expect(refined.cell(coveringRow: 0, column: 0)?.confidence == 90)
        #expect(refined.cell(coveringRow: 0, column: 1)?.text == "New")
        #expect(refined.cell(coveringRow: 0, column: 2)?.text == "Keep")
        #expect(refined.cell(coveringRow: 0, column: 2)?.confidence == 90)
    }

    @Test func textRefinerKeepsOriginalWhenCropConfidenceIsLower() async throws {
        let cell = TableStructureCell(
            row: 0, column: 0, rowSpan: 1, colSpan: 1,
            rect: CGRect(x: 0, y: 0, width: 1, height: 1),
            text: "Old", lines: [], confidence: 50
        )
        let structure = TableStructure(
            rowCount: 1, columnCount: 1, cells: [cell], engine: .macDocument
        )
        let recognizer = FakeTableRecognizer(lines: [
            line("Worse", x: 0.1, y: 0.2, width: 0.3, height: 0.05, confidence: 30)
        ])
        let refined = try await TableCellTextRefiner.refine(
            structure: structure,
            image: Self.blankImage(width: 200, height: 100),
            options: TableRecognitionOptions(),
            recognizer: recognizer
        )
        #expect(refined.cell(coveringRow: 0, column: 0)?.text == "Old")
        #expect(refined.cell(coveringRow: 0, column: 0)?.confidence == 50)
    }

    @Test func textRefinerSkipsExplicitlyEmptyCellsAndPreservesStructureMetadata() async throws {
        let emptyCell = TableStructureCell(
            row: 0, column: 0, rowSpan: 1, colSpan: 1,
            rect: CGRect(x: 0, y: 0, width: 0.5, height: 1),
            text: "", lines: [], confidence: 0, isExplicitlyEmpty: true
        )
        let lowCell = TableStructureCell(
            row: 0, column: 1, rowSpan: 1, colSpan: 1,
            rect: CGRect(x: 0.5, y: 0, width: 0.5, height: 1),
            text: "Old", lines: [], confidence: 40
        )
        let structure = TableStructure(
            rowCount: 1, columnCount: 2, cells: [emptyCell, lowCell],
            headerRowIndex: 0, columnEdges: [0, 0.5, 1], rowEdges: [0, 1],
            engine: .macDocument, warnings: [.lowConfidence],
            tableRect: CGRect(x: 0, y: 0, width: 1, height: 1)
        )
        let recognizer = FakeTableRecognizer(lines: [
            line("New", x: 0.10, y: 0.20, width: 0.30, height: 0.05, confidence: 90)
        ])
        let refined = try await TableCellTextRefiner.refine(
            structure: structure,
            image: Self.blankImage(width: 200, height: 100),
            options: TableRecognitionOptions(),
            recognizer: recognizer
        )
        #expect(refined.cell(coveringRow: 0, column: 0)?.text == "")
        #expect(refined.cell(coveringRow: 0, column: 0)?.isExplicitlyEmpty == true)
        #expect(refined.cell(coveringRow: 0, column: 1)?.text == "New")
        #expect(refined.cell(coveringRow: 0, column: 1)?.rowSpan == 1)
        #expect(refined.cell(coveringRow: 0, column: 1)?.colSpan == 1)
        #expect(refined.headerRowIndex == 0)
        #expect(refined.columnEdges == [0, 0.5, 1])
        #expect(refined.rowEdges == [0, 1])
        #expect(refined.engine == .macDocument)
        #expect(refined.warnings == [.lowConfidence])
        #expect(refined.tableRect == CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    private static func blankImage(width: Int, height: Int) -> CGImage {
        guard
            let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else { fatalError("cannot create test context") }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let image = context.makeImage() else { fatalError("cannot create test image") }
        return image
    }
}
// swiftlint:enable identifier_name
