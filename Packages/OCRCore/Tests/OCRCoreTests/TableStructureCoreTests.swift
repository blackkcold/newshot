// swiftlint:disable identifier_name
import CoreGraphics
import Foundation
import Testing

@testable import OCRCore

struct TableStructureCoreTests {
    private func cell(
        _ row: Int,
        _ column: Int,
        rowSpan: Int = 1,
        colSpan: Int = 1,
        text: String = "",
        lines: [TableStructureLine] = [],
        explicitEmpty: Bool = false
    ) -> TableStructureCell {
        let width = 1.0 / 3.0
        let height = 1.0 / 5.0
        return TableStructureCell(
            row: row,
            column: column,
            rowSpan: rowSpan,
            colSpan: colSpan,
            rect: CGRect(
                x: Double(column) * width,
                y: Double(row) * height,
                width: Double(colSpan) * width,
                height: Double(rowSpan) * height
            ),
            text: text,
            lines: lines,
            confidence: explicitEmpty ? 100 : 90,
            isExplicitlyEmpty: explicitEmpty
        )
    }

    @Test func mergedCellCoversAllItsSlotsAndValidates() throws {
        var cells: [TableStructureCell] = [
            cell(0, 0, rowSpan: 4, text: "3月-年会")
        ]
        for row in 0..<4 {
            cells.append(cell(row, 1, text: "item \(row)"))
            cells.append(cell(row, 2, explicitEmpty: true))
        }
        cells.append(cell(4, 0, explicitEmpty: true))
        cells.append(cell(4, 1, text: "tail"))
        cells.append(cell(4, 2, explicitEmpty: true))

        let structure = TableStructure(
            rowCount: 5,
            columnCount: 3,
            cells: cells,
            headerRowIndex: nil,
            columnEdges: [0, 1.0 / 3.0, 2.0 / 3.0, 1],
            rowEdges: [0, 0.2, 0.4, 0.6, 0.8, 1],
            engine: .ruledGrid
        )

        #expect(structure.isValid)
        #expect(structure.cell(coveringRow: 2, column: 0)?.text == "3月-年会")
        #expect(structure.cell(coveringRow: 3, column: 0)?.rowSpan == 4)
        #expect(structure.cell(coveringRow: 4, column: 0)?.text == "")
    }

    @Test func overlappingOrOutOfBoundsCellsAreInvalid() {
        let overlap = TableStructure(
            rowCount: 2,
            columnCount: 2,
            cells: [
                cell(0, 0, rowSpan: 2, colSpan: 1, text: "left"),
                cell(1, 0, text: "duplicate slot"),
                cell(0, 1, text: "right 0"),
                cell(1, 1, text: "right 1"),
            ],
            headerRowIndex: nil,
            columnEdges: nil,
            rowEdges: nil,
            engine: .ruledGrid
        )
        #expect(!overlap.isValid)

        let outOfBounds = TableStructure(
            rowCount: 2,
            columnCount: 2,
            cells: [cell(1, 1, rowSpan: 2, text: "overflow")],
            headerRowIndex: nil,
            columnEdges: nil,
            rowEdges: nil,
            engine: .ruledGrid
        )
        #expect(!outOfBounds.isValid)
    }

    @Test func headerInferenceRejectsMergedMultilineContentAndFindsRealHeader() {
        var contentCells: [TableStructureCell] = [
            cell(0, 0, rowSpan: 4, text: "3月-年会")
        ]
        for row in 0..<4 {
            let text = row == 0 ? "1.官方文件\n1）文件.pdf" : "内容 \(row)"
            contentCells.append(cell(row, 1, text: text))
            contentCells.append(cell(row, 2, explicitEmpty: true))
        }
        contentCells.append(cell(4, 0, explicitEmpty: true))
        contentCells.append(cell(4, 1, text: "tail"))
        contentCells.append(cell(4, 2, explicitEmpty: true))
        let content = TableStructure(
            rowCount: 5,
            columnCount: 3,
            cells: contentCells,
            headerRowIndex: nil,
            columnEdges: nil,
            rowEdges: nil,
            engine: .ruledGrid
        )
        #expect(TableStructureHeuristics.inferHeaderRowIndex(in: content) == nil)

        let tableCells = [
            cell(0, 0, text: "Price"),
            cell(0, 1, text: "Model"),
            cell(0, 2, text: "Note"),
            cell(1, 0, text: "5999"),
            cell(1, 1, text: "A12"),
            cell(1, 2, text: "ok"),
            cell(2, 0, text: "4999"),
            cell(2, 1, text: "A13"),
            cell(2, 2, text: "ok"),
        ]
        let table = TableStructure(
            rowCount: 3,
            columnCount: 3,
            cells: tableCells,
            headerRowIndex: 0,
            columnEdges: nil,
            rowEdges: nil,
            engine: .borderlessFallback
        )
        #expect(TableStructureHeuristics.inferHeaderRowIndex(in: table) == 0)
    }

    @Test func assemblerPreservesHardListBreaksAndJoinsSoftWraps() {
        func line(_ text: String, y: Double, x: Double = 0.1) -> TableStructureLine {
            TableStructureLine(
                text: text,
                rect: CGRect(x: x, y: y, width: 0.3, height: 0.03),
                confidence: 80
            )
        }
        let lines = [
            line("3.现场执行", y: 0.30),
            line("3）【PC2256】论坛现场执行细节对齐.pdf：含参会须知、酒店、用车、餐饮及", y: 0.34),
            line("现场执行分工等一切细节", y: 0.38),
            line("4）【官方新闻稿】vivo作为战略合作伙伴再次亮相论坛，向世界展现科技企业应有风范", y: 0.42),
            line("0330.docx", y: 0.46),
        ]

        let text = TableCellTextAssembler.assemble(lines)
        #expect(
            text == "3.现场执行\n"
                + "3）【PC2256】论坛现场执行细节对齐.pdf：含参会须知、酒店、用车、餐饮及现场执行分工等一切细节\n"
                + "4）【官方新闻稿】vivo作为战略合作伙伴再次亮相论坛，向世界展现科技企业应有风范0330.docx"
        )
    }

    @Test func assemblerJoinsWrappedURLIntoOneLineWithoutWhitespace() {
        func line(_ text: String, y: Double) -> TableStructureLine {
            TableStructureLine(
                text: text,
                rect: CGRect(x: 0.4, y: y, width: 0.5, height: 0.03),
                confidence: 50
            )
        }
        let lines = [
            line("【PC2256】论坛现场执行细节对齐BPM：", y: 0.31),
            line("https://bpm.vivo.xyz/GGXZ/HYJY00/Index_ V5?Message=wVz6", y: 0.35),
            line("yKy67nmw9bgw_d9RnADXJh 7ZsQmTND9dsw", y: 0.39),
            line("r_tn OvPNJctdL", y: 0.43),
        ]

        let text = TableCellTextAssembler.assemble(lines)
        #expect(
            text == "【PC2256】论坛现场执行细节对齐BPM：\n"
                + "https://bpm.vivo.xyz/GGXZ/HYJY00/Index_V5?Message=wVz6"
                + "yKy67nmw9bgw_d9RnADXJh7ZsQmTND9dswr_tnOvPNJctdL"
        )
        guard let newline = text.firstIndex(of: "\n") else {
            Issue.record("assembled URL cell has no title line break")
            return
        }
        #expect(!text.dropFirst(newline.utf16Offset(in: text)).contains(" "))
    }

    @Test func assemblerMergesSameBaselineFragments() {
        let lines = [
            TableStructureLine(
                text: "2）",
                rect: CGRect(x: 0.1, y: 0.2, width: 0.02, height: 0.03),
                confidence: 90
            ),
            TableStructureLine(
                text: "【0327中文】2023年年会部分确认嘉宾名单.pdf",
                rect: CGRect(x: 0.13, y: 0.2, width: 0.3, height: 0.03),
                confidence: 80
            ),
        ]

        let text = TableCellTextAssembler.assemble(lines)
        #expect(text == "2）【0327中文】2023年年会部分确认嘉宾名单.pdf")
    }

    @Test func assemblerPreservesEveryVisualLineWhenLineBreaksRequested() {
        func line(_ text: String, y: Double) -> TableStructureLine {
            TableStructureLine(
                text: text,
                rect: CGRect(x: 0.1, y: y, width: 0.4, height: 0.04),
                confidence: 80
            )
        }
        let lines = [
            line("Left part", y: 0.10),
            line("第二段", y: 0.20),
        ]
        let legacy = TableCellTextAssembler.assemble(lines)
        let preserved = TableCellTextAssembler.assemble(lines, preserveLineBreaks: true)
        #expect(legacy == "Left part第二段")
        #expect(preserved == "Left part\n第二段")
    }

    @Test func assemblerKeepsRemarksAndSecondURLSeparateFromFirstURL() {
        func line(_ text: String, y: Double) -> TableStructureLine {
            TableStructureLine(
                text: text,
                rect: CGRect(x: 0.4, y: y, width: 0.5, height: 0.03),
                confidence: 80
            )
        }
        let url = "https://example.com/a?b=1"
        #expect(
            TableCellTextAssembler.assemble([
                line(url, y: 0.20),
                line("备注：每周五更新", y: 0.24),
            ]) == url + "\n备注：每周五更新"
        )
        #expect(
            TableCellTextAssembler.assemble([
                line(url, y: 0.20),
                line("https://other.example/b", y: 0.24),
            ]) == url + "\nhttps://other.example/b"
        )
        #expect(
            TableCellTextAssembler.assemble([
                line("见 https://example.com/a 备注", y: 0.20)
            ]) == "见 https://example.com/a 备注"
        )
        // Case-insensitive URL lookup must not slice with lowercased indices.
        #expect(
            TableCellTextAssembler.assemble([
                line("İ https://example.com/a b", y: 0.20)
            ]) == "İ https://example.com/ab"
        )
    }
}
// swiftlint:enable identifier_name
