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
/// A complete clipboard payload for one visible table (or selection): the
/// semantic HTML table plus the TSV plain-text fallback. Built purely so CLI
/// checks can inspect exactly what gets written without touching the clipboard.
struct TableClipboardPayload: Equatable {
    let tsv: TableTSV
    let html: String
    let strict: Bool
    let includeSource: Bool
}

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

    static func payload(
        columns: [TableColumn],
        rows: [[TableCellEvidence]],
        strict: Bool,
        includeSource: Bool
    ) -> TableClipboardPayload {
        TableClipboardPayload(
            tsv: tsv(columns: columns, rows: rows, strict: strict, includeSource: includeSource),
            html: html(columns: columns, rows: rows, strict: strict, includeSource: includeSource),
            strict: strict,
            includeSource: includeSource
        )
    }

    /// 生成按网格行导出的 TSV：来源列读取 `memberIndex`，覆盖占位格不计数。
    static func tsv(
        columns: [TableColumn],
        rows: [TableReviewRow],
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
                fields.append(String(row.memberIndex + 1))
            }
            for index in columns.indices {
                let cell = index < row.cells.count ? row.cells[index] : nil
                let result = cellText(cell, strict: strict)
                if result.text.isEmpty, cell?.isCoveredByMerge != true {
                    emptyCells += 1
                }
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

    /// 生成带 `rowspan`/`colspan` 与格内换行的 HTML 表格。
    static func payload(
        columns: [TableColumn],
        rows: [TableReviewRow],
        strict: Bool,
        includeSource: Bool
    ) -> TableClipboardPayload {
        TableClipboardPayload(
            tsv: tsv(columns: columns, rows: rows, strict: strict, includeSource: includeSource),
            html: html(columns: columns, rows: rows, strict: strict, includeSource: includeSource),
            strict: strict,
            includeSource: includeSource
        )
    }

    static func html(
        columns: [TableColumn],
        rows: [TableReviewRow],
        strict: Bool,
        includeSource: Bool
    ) -> String {
        var headerCells = columns.map { "<th>\(htmlEscape(sanitize($0.name).text))</th>" }
        if includeSource {
            headerCells.insert("<th>\(htmlEscape(sanitized(AppLocalization.string("Source"))))</th>", at: 0)
        }
        var bodyRows: [String] = []
        for row in rows {
            var cells: [String] = []
            if includeSource {
                cells.append("<td>\(row.memberIndex + 1)</td>")
            }
            for index in columns.indices {
                let cell = index < row.cells.count ? row.cells[index] : nil
                if let cell, cell.isCoveredByMerge { continue }
                let value = htmlCellText(cell, strict: strict)
                var attributes = ""
                if let cell {
                    if cell.rowSpan > 1 { attributes += " rowspan=\"\(cell.rowSpan)\"" }
                    if cell.colSpan > 1 { attributes += " colspan=\"\(cell.colSpan)\"" }
                }
                let escaped = htmlEscape(value)
                    .replacingOccurrences(of: "\n", with: "<br>")
                cells.append("<td\(attributes)>\(escaped)</td>")
            }
            // Keep one <tr> per selected row even when every grid slot is
            // covered by an earlier rowspan/colspan, so HTML row count stays
            // aligned with TSV and rowspans never clamp at the table edge.
            bodyRows.append("<tr>\(cells.joined())</tr>")
        }
        let header = "<thead><tr>\(headerCells.joined())</tr></thead>"
        let body = "<tbody>\(bodyRows.joined())</tbody>"
        let documentStart = "<!DOCTYPE html><html><head><meta charset=\"utf-8\"></head><body>"
        let tableOpen = "<table border=\"1\" cellspacing=\"0\" cellpadding=\"4\">"
        return documentStart + tableOpen + header + body + "</table></body></html>"
    }

    // swiftlint:disable cyclomatic_complexity
    /// HTML 单元格保留逻辑换行（后续转为 `<br>`），仍清掉不可见/控制符与公式风险。
    private static func htmlCellText(_ cell: TableCellEvidence?, strict: Bool) -> String {
        guard let cell, !cell.isMissing, !cell.isCoveredByMerge else { return "" }
        let value: String
        switch cell.state {
        case .value(let number):
            value = TableText.format(number)
        case .converted(let number, _, _, _, _, _):
            value = TableText.format(number)
        case .text:
            value = cell.effectiveText
        case .needsReview:
            if strict { return "" }
            value = cell.effectiveText
        case .missing:
            return ""
        }
        let scalars = Array(value.unicodeScalars)
        var index = 0
        while index < scalars.count, isInvisiblePrefix(scalars[index]) { index += 1 }
        var output = ""
        var lastWasSpace = false
        for scalar in scalars.dropFirst(index) {
            if scalar == "\n" {
                output.append("\n")
                lastWasSpace = false
                continue
            }
            if isCellBreaking(scalar) || isInvisibleFormat(scalar) {
                if !lastWasSpace {
                    output.append(" ")
                    lastWasSpace = true
                }
                continue
            }
            output.append(Character(String(scalar)))
            lastWasSpace = scalar == " "
        }
        var text = output.trimmingCharacters(in: .whitespacesAndNewlines)
        if TableText.looksLikeFormula(text), !isStrictNumber(text) {
            text = "'" + text
        }
        return text
    }

    /// 语义化 HTML 表格，用于剪贴板富文本与导出；HTML 转义所有单元格文本。
    static func html(
        columns: [TableColumn],
        rows: [[TableCellEvidence]],
        strict: Bool,
        includeSource: Bool
    ) -> String {
        var headerCells = columns.map { "<th>\(htmlEscape(sanitize($0.name).text))</th>" }
        if includeSource {
            headerCells.insert("<th>\(htmlEscape(sanitized(AppLocalization.string("Source"))))</th>", at: 0)
        }
        var bodyRows: [String] = []
        for row in rows {
            var cells: [String] = []
            if includeSource {
                let member = row.first?.memberIndex ?? 0
                cells.append("<td>\(member + 1)</td>")
            }
            for index in columns.indices {
                let cell = index < row.count ? row[index] : nil
                let value = cellText(cell, strict: strict).text
                cells.append("<td>\(htmlEscape(value))</td>")
            }
            bodyRows.append("<tr>\(cells.joined())</tr>")
        }
        let header = "<thead><tr>\(headerCells.joined())</tr></thead>"
        let body = "<tbody>\(bodyRows.joined())</tbody>"
        let documentStart = "<!DOCTYPE html><html><head><meta charset=\"utf-8\"></head><body>"
        let tableOpen = "<table border=\"1\" cellspacing=\"0\" cellpadding=\"4\">"
        return documentStart + tableOpen + header + body + "</table></body></html>"
    }

    private static func htmlEscape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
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
        guard let cell, !cell.isMissing, !cell.isCoveredByMerge else { return .empty }
        if cell.isExplicitlyEmpty { return .empty }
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

    // swiftlint:enable cyclomatic_complexity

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

    /// 用户按下「复制表格」才写剪贴板；同时提供 HTML 表格与 TSV 明文
    /// 两种 flavor，让 Excel / Google Sheets / Numbers / HTML 编辑器都能取最合适的格式。
    @MainActor
    static func copy(
        _ payload: TableClipboardPayload,
        pasteboard: NSPasteboard = .general
    ) -> Bool {
        copy(payload.tsv, html: payload.html, pasteboard: pasteboard)
    }

    @MainActor
    static func copy(
        _ tsv: TableTSV,
        html: String? = nil,
        pasteboard: NSPasteboard = .general
    ) -> Bool {
        guard !tsv.text.isEmpty else { return false }
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        if let html, !html.isEmpty {
            item.setData(Data(html.utf8), forType: .html)
        }
        item.setString(tsv.text, forType: .string)
        return pasteboard.writeObjects([item])
    }

    /// Outcome of an explicit save attempt, separating cancellation, lock denial
    /// after the modal panel re-entered the run loop, and write failure.
    enum SaveOutcome: Equatable {
        case saved(URL)
        case cancelled
        case denied
        case failed
    }

    /// Pure decision/write step after the save panel closes. `canWrite` is
    /// evaluated immediately before writing so a lock during the modal panel
    /// prevents the file write.
    @MainActor
    static func finishSave(
        panelURL: URL?,
        canWrite: @MainActor () -> Bool,
        write: (URL) throws -> Void
    ) -> SaveOutcome {
        guard let url = panelURL else { return .cancelled }
        guard canWrite() else { return .denied }
        do {
            try write(url)
            return .saved(url)
        } catch {
            return .failed
        }
    }

    /// 明确另存为 UTF-8 文本。返回写入的 URL；取消、锁定或失败返回 `nil`。
    @MainActor
    static func save(
        _ tsv: TableTSV,
        suggestedName: String = suggestedFileName,
        canWrite: @MainActor () -> Bool = { true }
    ) -> URL? {
        guard
            case .saved(let url) = saveOutcome(
                tsv,
                suggestedName: suggestedName,
                canWrite: canWrite
            )
        else { return nil }
        return url
    }

    /// 明确另存为 UTF-8 文本，并区分取消、授权锁定与写入失败。
    @MainActor
    static func saveOutcome(
        _ tsv: TableTSV,
        suggestedName: String = suggestedFileName,
        canWrite: @MainActor () -> Bool = { true }
    ) -> SaveOutcome {
        guard !tsv.text.isEmpty else { return .failed }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType.tabSeparatedText]
        panel.nameFieldStringValue = suggestedName
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        let response = panel.runModal()
        let url = response == .OK ? panel.url : nil
        return finishSave(panelURL: url, canWrite: canWrite) { target in
            try tsv.text.write(to: target, atomically: true, encoding: .utf8)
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
