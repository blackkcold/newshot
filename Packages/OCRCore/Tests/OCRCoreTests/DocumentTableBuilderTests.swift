// swiftlint:disable identifier_name
import CoreGraphics
import Foundation
import Testing

@testable import OCRCore

struct DocumentTableBuilderTests {
    private func line(_ text: String, x: Double, y: Double) -> TableStructureLine {
        TableStructureLine(
            text: text,
            rect: CGRect(x: x, y: y, width: 0.2, height: 0.04),
            confidence: 90
        )
    }

    private func snapshotCell(
        _ row: Int,
        _ column: Int,
        rowSpan: Int = 1,
        colSpan: Int = 1,
        text: String = "",
        lines: [TableStructureLine] = []
    ) -> DocumentTableCellSnapshot {
        DocumentTableCellSnapshot(
            row: row,
            column: column,
            rowSpan: rowSpan,
            colSpan: colSpan,
            rect: CGRect(x: Double(column) / 3, y: Double(row) / 3, width: 1.0 / 3, height: 1.0 / 3),
            lines: lines,
            transcript: text
        )
    }

    private func geometry3x3(mergedRows: Int = 3, mergeLeftColumn: Bool = true) -> RuledGridGeometry {
        var cells: [RuledGridCell] = []
        for row in 0..<3 {
            for column in 0..<3 where !(mergeLeftColumn && column == 0 && row > 0) {
                let rowSpan = mergeLeftColumn && column == 0 && row == 0 ? mergedRows : 1
                let width = 1.0 / 3
                cells.append(
                    RuledGridCell(
                        row: row,
                        column: column,
                        rowSpan: rowSpan,
                        colSpan: 1,
                        rect: CGRect(
                            x: Double(column) * width,
                            y: Double(row) / 3,
                            width: width,
                            height: Double(rowSpan) / 3
                        ),
                        hasInk: true
                    )
                )
            }
        }
        return RuledGridGeometry(
            width: 300,
            height: 300,
            columnEdges: [0, 1.0 / 3, 2.0 / 3, 1],
            rowEdges: [0, 1.0 / 3, 2.0 / 3, 1],
            cells: cells,
            warnings: []
        )
    }

    @Test func reconcileRecoversRowSpanFromRuledGrid() throws {
        let snapshot = DocumentTableSnapshot(
            rowCount: 3,
            columnCount: 3,
            cells: [
                snapshotCell(0, 0, text: ""),
                snapshotCell(1, 0, text: "3月-年会"),
                snapshotCell(2, 0, text: ""),
                snapshotCell(0, 1, lines: [line("Line A", x: 0.35, y: 0.05)]),
                snapshotCell(0, 2, lines: [line("A", x: 0.68, y: 0.05)]),
                snapshotCell(1, 1, lines: [line("Line B", x: 0.35, y: 0.38)]),
                snapshotCell(1, 2, lines: [line("B", x: 0.68, y: 0.38)]),
                snapshotCell(2, 1, lines: [line("Line C", x: 0.35, y: 0.72)]),
                snapshotCell(2, 2, lines: [line("C", x: 0.68, y: 0.72)]),
            ]
        )
        let result = try #require(
            DocumentTableStructureBuilder.build(snapshot: snapshot, geometry: geometry3x3())
        )
        #expect(result.isComplete)
        #expect(result.structure.isValid)
        #expect(result.structure.engine.id == TableStructureEngineID.macDocument.rawValue)
        let merged = try #require(result.structure.cell(coveringRow: 2, column: 0))
        #expect(merged.rowSpan == 3 && merged.colSpan == 1)
        #expect(merged.text == "3月-年会")
        #expect(result.structure.headerRowIndex == nil)
        #expect(result.structure.cell(coveringRow: 1, column: 1)?.text == "Line B")
    }

    @Test func reconcileFlagsInkedCellWithoutAppleTextAsIncomplete() throws {
        let snapshot = DocumentTableSnapshot(
            rowCount: 3,
            columnCount: 3,
            cells: [
                snapshotCell(0, 0, text: "3月-年会"),
                snapshotCell(1, 0, text: ""),
                snapshotCell(2, 0, text: ""),
                snapshotCell(0, 1, text: ""),
                snapshotCell(0, 2, text: "A"),
                snapshotCell(1, 1, text: "B"),
                snapshotCell(1, 2, text: "B2"),
                snapshotCell(2, 1, text: "C"),
                snapshotCell(2, 2, text: "C2"),
            ]
        )
        let result = try #require(
            DocumentTableStructureBuilder.build(snapshot: snapshot, geometry: geometry3x3())
        )
        #expect(!result.isComplete)
        let cell = try #require(result.structure.cell(coveringRow: 0, column: 1))
        #expect(!cell.isExplicitlyEmpty)
        #expect(cell.text.isEmpty)
    }

    @Test func directBuildWithoutGeometryKeepsAppleRangesAndInfersHeader() throws {
        let snapshot = DocumentTableSnapshot(
            rowCount: 3,
            columnCount: 3,
            cells: [
                snapshotCell(0, 0, lines: [line("Price", x: 0.04, y: 0.10)]),
                snapshotCell(0, 1, lines: [line("Model", x: 0.35, y: 0.10)]),
                snapshotCell(0, 2, lines: [line("Note", x: 0.66, y: 0.10)]),
                snapshotCell(1, 0, lines: [line("5999", x: 0.04, y: 0.45)]),
                snapshotCell(1, 1, lines: [line("A12", x: 0.35, y: 0.45)]),
                snapshotCell(1, 2, lines: [line("ok", x: 0.66, y: 0.45)]),
                snapshotCell(2, 0, lines: [line("4999", x: 0.04, y: 0.78)]),
                snapshotCell(2, 1, lines: [line("A13", x: 0.35, y: 0.78)]),
                snapshotCell(2, 2, lines: [line("ok", x: 0.66, y: 0.78)]),
            ]
        )
        let result = try #require(
            DocumentTableStructureBuilder.build(snapshot: snapshot, geometry: nil)
        )
        #expect(result.isComplete)
        #expect(result.structure.isValid)
        #expect(result.structure.headerRowIndex == 0)
        #expect(result.structure.cell(coveringRow: 0, column: 0)?.text == "Price")
        #expect(result.structure.cell(coveringRow: 1, column: 0)?.text == "5999")

        var incompleteCells = snapshot.cells
        incompleteCells.removeLast()
        let incomplete = DocumentTableSnapshot(
            rowCount: snapshot.rowCount,
            columnCount: snapshot.columnCount,
            cells: incompleteCells
        )
        #expect(DocumentTableStructureBuilder.build(snapshot: incomplete, geometry: nil) == nil)
    }

    @Test func directEmptyCellWithoutPixelInkEvidenceIsNotExplicitEmpty() throws {
        let snapshot = DocumentTableSnapshot(
            rowCount: 2,
            columnCount: 2,
            cells: [
                snapshotCell(0, 0, lines: [line("Price", x: 0.04, y: 0.10)]),
                snapshotCell(0, 1, lines: [line("Note", x: 0.35, y: 0.10)]),
                snapshotCell(1, 0, lines: [line("5999", x: 0.04, y: 0.45)]),
                snapshotCell(1, 1, text: ""),
            ]
        )
        let result = try #require(
            DocumentTableStructureBuilder.build(snapshot: snapshot, geometry: nil)
        )
        let unknownEmpty = try #require(result.structure.cell(coveringRow: 1, column: 1))
        #expect(unknownEmpty.text.isEmpty)
        #expect(!unknownEmpty.isExplicitlyEmpty)
        #expect(unknownEmpty.confidence == 0)
    }

    @Test func availabilityMatchesCompileTimeOSAndDefaultCatalog() {
        let expected: Bool
        if #available(macOS 26.0, *) {
            expected = true
        } else {
            expected = false
        }
        let engine = DocumentTableStructureEngine()
        #expect(engine.isAvailable == expected)
        #expect(AutomaticTableStructureEngine().descriptor.id == TableStructureEngineID.automatic.rawValue)

        let values = TableEngineCatalog().choices().map(\.rawValue)
        #expect(values.first == "automatic")
        #expect(values.contains("ruledGrid"))
        #expect(values.contains("macDocument") == expected)
        #expect(!values.contains { $0.hasPrefix("offline:") })
    }
}
// swiftlint:enable identifier_name
