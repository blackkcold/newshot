import CoreGraphics
import Foundation

extension FlowGroupC {
    static func checkReadings(_ recorder: FlowRecorder) throws {
        let hours = TableColumn(name: "Hours", kind: .number(unit: "h"), band: .init(start: 0.5, end: 0.9))
        func reading(_ text: String) -> TableCellEvidence {
            TableCellEvidence(
                memberIndex: 0, memberRevision: 5, rect: CGRect(x: 0.5, y: 0.2, width: 0.4, height: 0.1),
                original: text,
                state: ColumnTemplate.classify(text: text, column: hours, confidence: 95, isUserEdit: false),
                confidence: 95)
        }
        recorder.equal("等值单位别名", reading("12 hours").exportedNumber, 12)
        recorder.equal("保留负号", reading("-10 h").exportedNumber, -10)
        for text in ["1O", "1,000", "1.2.3", "１２", "12 kg", "12", "=1+1", ""] {
            recorder.check("未核实读数不导出：\(text)", TableTransfer.cellText(reading(text), strict: true).text.isEmpty)
        }
        let corrected = reading("1O").reclassified(text: "10", column: hours)
        recorder.equal("手工确认裸数按当前列解释", corrected.exportedNumber, 10)
        recorder.equal("更正保留 OCR 原文", corrected.original, "1O")
        let wrongUnit = reading("720 min").reclassified(text: "12 kg", column: hours)
        recorder.check("手工输入异族单位不能默认为小时", !wrongUnit.isVerified)
        recorder.check("纠正为异族单位后不能换算旧原文", wrongUnit.convertedToColumnUnit() == nil)
        let minutes = reading("720 min")
        recorder.check("换算前先留空", !minutes.isVerified)
        recorder.equal("确认后 720 分钟转为 12 小时", minutes.convertedToColumnUnit()?.exportedNumber, 12)
        let edited = minutes.reclassified(text: "600 min", column: hours)
        recorder.check("修改数值后仍要确认换算", !edited.isVerified)
        recorder.equal("确认换算使用最新更正而非旧原文", edited.convertedToColumnUnit()?.exportedNumber, 10)
        recorder.equal("更正换算不改原始证据", edited.convertedToColumnUnit()?.original, "720 min")
        recorder.check("无损换算不接受循环小数", TableUnit.convert(1, from: "min", into: "h") == nil)
        let readings = ["12 h", "10 h", "1O", "720 min", ""].map(reading)
        func export(_ cells: [TableCellEvidence]) -> [String] {
            TableTransfer.tsv(columns: [hours], rows: cells.map { [$0] }, strict: true, includeSource: false)
                .text.components(separatedBy: "\n")
        }
        recorder.equal("严格 TSV 未确认项保留原行", export(readings), ["Hours", "12", "10", "", "", ""])
        guard let converted = minutes.convertedToColumnUnit() else { throw FlowCLIError.setup("duration") }
        recorder.equal(
            "更正换算后只放行相应项", export([readings[0], readings[1], corrected, converted, readings[4]]),
            ["Hours", "12", "10", "10", "12", ""])

        func rows(_ values: [String]) -> [TableRowGroup] {
            var lines: [TableTextLine] = []
            for (index, value) in (["Hours"] + values).enumerated() {
                let top = 0.1 + CGFloat(index) * 0.1
                lines.append(
                    .init(
                        text: index == 0 ? "Name" : "row \(index)",
                        rect: .init(x: 0.1, y: top, width: 0.2, height: 0.05),
                        confidence: 99))
                lines.append(.init(text: value, rect: .init(x: 0.5, y: top, width: 0.4, height: 0.05), confidence: 99))
            }
            return TableLayout.rows(from: lines)
        }
        let size = CGSize(width: 800, height: 600)
        let data = rows(["12 h", "10 h", "1O", "8 h", "n/a"])
        guard let template = TableLayout.makeTemplate(from: data, imageSize: size),
            let below = TableLayout.makeTemplate(from: rows(["12 h", "10 h", "1O", "n/a", "none"]), imageSize: size)
        else { throw FlowCLIError.setup("table layout") }
        recorder.equal("3/5 达到数值列阈值", template.columns.last?.kind, .number(unit: "h"))
        recorder.equal("2/5 未达到阈值", below.columns.last?.kind, .text)
        let table = TableLayout.extractRows(from: data, template: template, memberIndex: 2, revision: 5)
        recorder.equal("原表五行不因未核实而消失", table.rows.count, 5)
        recorder.equal("核对格保留来源与版本", table.rows.first?.last?.memberRevision, 5)
        recorder.equal(
            "严格导出保留每行出处及空格",
            TableTransfer.tsv(columns: template.columns, rows: table.rows, strict: true, includeSource: true)
                .emptyCells,
            2)
    }
}
