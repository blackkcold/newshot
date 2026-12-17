import AppKit
import Foundation
import UniformTypeIdentifiers

/// 一次导出的结果：文本、行列数、留空数量和防护记录。
struct TableTSV: Sendable, Equatable {
    let text: String
    let rowCount: Int
    let columnCount: Int
    let emptyCells: Int
    let warnings: [TableTransferWarning]

    var isEmpty: Bool { rowCount == 0 }
}

/// 导出时做过的防护。界面据此告诉用户「有值被转义 / 留空」，不静默处理。
enum TableTransferWarning: Sendable, Equatable {
    case unverifiedCells(Int)
    case formulaEscaped(Int)
    case invisiblePrefixRemoved(Int)
    case controlCharactersReplaced(Int)
}

/// 表格交付：只出用户看到的内容，一次一种派生。
///
/// 规则：单元格里的制表符、换行、控制符一律换成空格，绝不注入额外单元格；
/// 以公式字符开头的文本加引号前缀，避免接收方当公式执行；严格模式只导出已核实的
/// 值，其余留空但保留行和来源序号，绝不把待确认的猜测写成结果。
enum TableTransfer {
    /// 拖出用的建议文件名。
    static let suggestedFileName = "table.tsv"

    /// 生成 TSV。`strict` 为真时只导出已核实（含用户确认换算）的格子。
    static func tsv(
        columns: [TableColumn],
        rows: [[TableCellEvidence]],
        strict: Bool,
        includeSource: Bool
    ) -> TableTSV {
        var unverified = 0
        var formulaEscaped = 0
        var invisibleRemoved = 0
        var controlReplaced = 0
        var emptyCells = 0

        var header = columns.map { sanitize($0.name).text }
        if includeSource {
            header.insert(sanitized(AppLocalization.string("Source")), at: 0)
        }
        var lines: [String] = [header.joined(separator: "\t")]

        for row in rows {
            var fields: [String] = []
            if includeSource {
                let member = row.first?.memberIndex ?? 0
                fields.append(String(member + 1))
            }
            for index in columns.indices {
                let cell = index < row.count ? row[index] : nil
                let result = cellText(cell, strict: strict)
                if result.text.isEmpty { emptyCells += 1 }
                unverified += result.unverified
                formulaEscaped += result.formulaEscaped
                invisibleRemoved += result.invisibleRemoved
                controlReplaced += result.controlReplaced
                fields.append(result.text)
            }
            lines.append(fields.joined(separator: "\t"))
        }

        var warnings: [TableTransferWarning] = []
        if unverified > 0 { warnings.append(.unverifiedCells(unverified)) }
        if formulaEscaped > 0 { warnings.append(.formulaEscaped(formulaEscaped)) }
        if invisibleRemoved > 0 { warnings.append(.invisiblePrefixRemoved(invisibleRemoved)) }
        if controlReplaced > 0 { warnings.append(.controlCharactersReplaced(controlReplaced)) }

        return TableTSV(
            text: lines.joined(separator: "\n"),
            rowCount: rows.count,
            columnCount: columns.count + (includeSource ? 1 : 0),
            emptyCells: emptyCells,
            warnings: warnings
        )
    }

    /// 单个格子的导出文本，以及这一格触发了哪些防护。
    struct TableCellTransfer: Equatable {
        let text: String
        var unverified = 0
        var formulaEscaped = 0
        var invisibleRemoved = 0
        var controlReplaced = 0

        static let empty = TableCellTransfer(text: "")
    }

    /// 单个格子的导出文本。
    static func cellText(_ cell: TableCellEvidence?, strict: Bool) -> TableCellTransfer {
        guard let cell, !cell.isMissing else { return .empty }
        let value: String
        switch cell.state {
        case .value(let number):
            value = TableText.format(number)
        case .converted(let number, _, _, _, _, _):
            value = TableText.format(number)
        case .text:
            value = cell.effectiveText
        case .needsReview:
            if strict {
                return TableCellTransfer(text: "", unverified: 1)
            }
            value = cell.effectiveText
        case .missing:
            return .empty
        }
        let clean = sanitize(value)
        return TableCellTransfer(
            text: clean.text,
            formulaEscaped: clean.warnings.contains(where: isFormulaWarning) ? 1 : 0,
            invisibleRemoved: clean.warnings.contains(where: isInvisibleWarning) ? 1 : 0,
            controlReplaced: clean.warnings.contains(where: isControlWarning) ? 1 : 0
        )
    }

    /// 单元格清洗：分隔符与不可见字符换成空格，公式首字转义。
    static func sanitize(_ raw: String) -> (text: String, warnings: [TableTransferWarning]) {
        var warnings: [TableTransferWarning] = []
        let scalars = Array(raw.unicodeScalars)
        var index = 0
        var prefixRemoved = 0
        while index < scalars.count, isInvisiblePrefix(scalars[index]) {
            index += 1
            prefixRemoved += 1
        }
        if prefixRemoved > 0 { warnings.append(.invisiblePrefixRemoved(prefixRemoved)) }

        var output = ""
        var replaced = 0
        var lastWasSpace = false
        while index < scalars.count {
            let scalar = scalars[index]
            index += 1
            if isCellBreaking(scalar) || isInvisibleFormat(scalar) {
                replaced += 1
                if !lastWasSpace {
                    output += " "
                    lastWasSpace = true
                }
                continue
            }
            output.append(Character(String(scalar)))
            lastWasSpace = (scalar == " ")
        }
        if replaced > 0 { warnings.append(.controlCharactersReplaced(replaced)) }

        var text = output.trimmingCharacters(in: .whitespaces)
        if TableText.looksLikeFormula(text), !isStrictNumber(text) {
            text = "'" + text
            warnings.append(.formulaEscaped(1))
        }
        return (text, warnings)
    }

    // MARK: - 明确出口

    /// 用户按下「复制表格」才写剪贴板；不自动、不在后台写。
    @MainActor
    static func copy(_ tsv: TableTSV) -> Bool {
        guard !tsv.text.isEmpty else { return false }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        return pasteboard.setString(tsv.text, forType: .string)
    }

    /// 明确另存为 UTF-8 文本。返回写入的 URL；取消或失败返回 `nil`。
    @MainActor
    static func save(_ tsv: TableTSV, suggestedName: String = suggestedFileName) -> URL? {
        guard !tsv.text.isEmpty else { return nil }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType.tabSeparatedText]
        panel.nameFieldStringValue = suggestedName
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        do {
            try tsv.text.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    /// 拖出只用纯文本，不夹带图片、路径或原文以外的东西。
    @MainActor
    static func itemProvider(_ tsv: TableTSV) -> NSItemProvider {
        NSItemProvider(object: tsv.text as NSString)
    }

    // MARK: - 字符判定

    private static func sanitized(_ text: String) -> String {
        sanitize(text).text
    }

    private static func isStrictNumber(_ text: String) -> Bool {
        if case .number = ColumnTemplate.readNumber(text) { return true }
        return false
    }

    private static func isCellBreaking(_ scalar: UnicodeScalar) -> Bool {
        if scalar == "\t" || scalar == "\n" || scalar == "\r" { return true }
        if scalar == "\u{2028}" || scalar == "\u{2029}" || scalar == "\u{0085}" { return true }
        return CharacterSet.controlCharacters.contains(scalar)
    }

    private static func isInvisiblePrefix(_ scalar: UnicodeScalar) -> Bool {
        scalar == "\u{FEFF}" || scalar == "\u{200B}" || scalar == "\u{200C}" || scalar == "\u{200D}"
            || scalar == "\u{00AD}"
    }

    private static func isInvisibleFormat(_ scalar: UnicodeScalar) -> Bool {
        if (0x202A...0x202E).contains(scalar.value) { return true }
        if (0x2060...0x2064).contains(scalar.value) { return true }
        if (0x2066...0x2069).contains(scalar.value) { return true }
        if (0x200B...0x200F).contains(scalar.value) { return true }
        return scalar == "\u{FEFF}"
    }

    private static func isFormulaWarning(_ warning: TableTransferWarning) -> Bool {
        if case .formulaEscaped = warning { return true }
        return false
    }

    private static func isInvisibleWarning(_ warning: TableTransferWarning) -> Bool {
        if case .invisiblePrefixRemoved = warning { return true }
        return false
    }

    private static func isControlWarning(_ warning: TableTransferWarning) -> Bool {
        if case .controlCharactersReplaced = warning { return true }
        return false
    }
}
