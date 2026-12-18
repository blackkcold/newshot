import Combine
import CoreGraphics
import Foundation
import OCRCore

/// 核对板的一行：来源序号、整行矩形和按列排好的格子。
struct TableReviewRow: Identifiable, Sendable, Equatable {
    let id: UUID
    let memberIndex: Int
    /// 整行在原图里的归一化矩形，点格子时用它描出原行。
    let rowRect: CGRect
    var cells: [TableCellEvidence]
}

/// 一个来源的状态。告警只说明「哪里不对」，不替用户补值。
struct TableReviewMember: Identifiable, Sendable, Equatable {
    /// 与 `images` 同序的序号（0 起）。
    let id: Int
    let warnings: [TableMemberWarning]
    let headerFound: Bool
    let fit: ColumnTemplateFit
    let rowCount: Int
}

/// 回查状态：右栏换成原图并描出一行，不新开窗口。
struct TableReviewInspection: Sendable, Equatable {
    let memberIndex: Int
    let rowID: UUID?
    let cellID: UUID?
    /// 要描出的矩形（整行）。
    let rect: CGRect
}

/// 核对板的一行提示。
enum TableReviewNotice: Equatable {
    case copied(rows: Int, empty: Int)
    case saved
    case saveFailed
    case nothingToExport
    case corrected
    case undone
    case converted
    case cannotConvert
    case columnUpdated
    case columnAdded
    case columnRemoved
    case columnRestored
    case lastColumn
}

/// 扫描失败的原因。
enum TableReviewFailure: Equatable {
    case recognitionFailed(index: Int)
    case noColumns
    case noRows
}

extension TableReviewFailure {
    /// 一行说明；四语共用同一键。
    func localizedText() -> String {
        switch self {
        case .recognitionFailed(let index):
            return AppLocalization.string("Couldn't read source %d", index + 1)
        case .noColumns:
            return AppLocalization.string("No table columns found · use the original images")
        case .noRows:
            return AppLocalization.string("No rows found in these images")
        }
    }
}

/// 需要用户先看的疑点。
struct TableReviewDoubt: Identifiable, Equatable {
    let id: UUID
    let memberIndex: Int
    let rowID: UUID
    let columnName: String
    let issue: TableCellIssue?
    let isMissing: Bool
}

/// 核对板的状态：一次扫描、一个模板、一张汇总表。
///
/// 只用传进来的 `CGImage` 和现有 `OCRPipeline`：不读屏幕、不联网、不写库。
/// 每格都带来源序号、修订和原图矩形；更正是覆盖在原文之上的另一层，原文不动。
@MainActor
final class ReviewBoardModel: ObservableObject {
    enum Status: Equatable {
        case scanning(done: Int, total: Int)
        case ready
        case failed(TableReviewFailure)
    }

    let images: [CGImage]
    /// 宿主是否给了「结束本组」的处理口；没给就不在菜单里承诺清除。
    let canEndGroup: Bool
    private let onClose: () -> Void
    private let onEnd: () -> Void

    @Published private(set) var status: Status = .scanning(done: 0, total: 0)
    @Published private(set) var template: ColumnTemplate?
    @Published private(set) var rows: [TableReviewRow] = []
    @Published private(set) var members: [TableReviewMember] = []
    @Published private(set) var inspection: TableReviewInspection?
    @Published private(set) var selectedCellID: UUID?
    @Published private(set) var notice: TableReviewNotice?
    @Published private(set) var canUndo = false
    /// 左栏缩略图：一次性缩好，避免每次重绘都解一张大图。
    private(set) var thumbnails: [CGImage?] = []
    /// 只取已核对：默认开，未处理的格子留空。
    @Published var isStrict = true
    /// 是否带上来源序号；默认带，方便回查。
    @Published var includeSource = true

    private let pipeline: OCRPipeline
    private var scanTask: Task<Void, Never>?
    private var undoRecord: ReviewUndo?
    private var columnUndo: ColumnRemovalUndo?
    private var hasStarted = false

    init(images: [CGImage], onClose: @escaping () -> Void, onEnd: (() -> Void)? = nil) {
        self.images = images
        self.canEndGroup = onEnd != nil
        self.onClose = onClose
        self.onEnd = onEnd ?? onClose
        self.pipeline = OCRPipeline(
            options: OCROptions(languages: Self.ocrLanguages, preserveLayout: true)
        )
        self.thumbnails = images.map { PartPixels.downscaled($0, maxDimension: 160) }
    }

    // MARK: - 派生

    var doubts: [TableReviewDoubt] {
        var result: [TableReviewDoubt] = []
        for row in rows {
            for (index, cell) in row.cells.enumerated() {
                guard let column = column(at: index) else { continue }
                if cell.isMissing {
                    result.append(
                        TableReviewDoubt(
                            id: cell.id,
                            memberIndex: row.memberIndex,
                            rowID: row.id,
                            columnName: column.name,
                            issue: nil,
                            isMissing: true
                        )
                    )
                } else if let issue = cell.issue {
                    result.append(
                        TableReviewDoubt(
                            id: cell.id,
                            memberIndex: row.memberIndex,
                            rowID: row.id,
                            columnName: column.name,
                            issue: issue,
                            isMissing: false
                        )
                    )
                }
            }
        }
        return result
    }

    var inspectedCell: TableCellEvidence? {
        guard let id = inspection?.cellID else { return nil }
        return cell(for: id)
    }

    var canConvertInspected: Bool {
        guard let cell = inspectedCell else { return false }
        return cell.convertedToColumnUnit() != nil
    }

    func image(at index: Int) -> CGImage? {
        images.indices.contains(index) ? images[index] : nil
    }

    func thumbnail(at index: Int) -> CGImage? {
        thumbnails.indices.contains(index) ? thumbnails[index] : nil
    }

    func column(at index: Int) -> TableColumn? {
        guard let columns = template?.columns, columns.indices.contains(index) else { return nil }
        return columns[index]
    }

    func cell(for id: UUID) -> TableCellEvidence? {
        guard let location = locate(id) else { return nil }
        return rows[location.row].cells[location.cell]
    }

    // MARK: - 扫描

    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        status = .scanning(done: 0, total: images.count)
        scanTask = Task { [weak self] in
            await self?.scan()
        }
    }

    private func scan() async {
        var perMember: [[TableTextLine]] = []
        perMember.reserveCapacity(images.count)
        for (index, image) in images.enumerated() {
            if Task.isCancelled { return }
            do {
                let result = try await pipeline.recognize(image)
                perMember.append(TableLayout.lines(from: result))
            } catch {
                status = .failed(.recognitionFailed(index: index))
                return
            }
            status = .scanning(done: index + 1, total: images.count)
        }
        build(perMember: perMember)
    }

    private func build(perMember: [[TableTextLine]]) {
        guard let first = perMember.first else {
            status = .failed(.noColumns)
            return
        }
        let firstRows = TableLayout.rows(from: first)
        let imageSize = images.first.map { CGSize(width: $0.width, height: $0.height) } ?? .zero
        guard let template = TableLayout.makeTemplate(from: firstRows, imageSize: imageSize) else {
            status = .failed(.noColumns)
            return
        }
        self.template = template

        var collectedMembers: [TableReviewMember] = []
        var collectedRows: [TableReviewRow] = []
        for (index, lines) in perMember.enumerated() {
            let rowGroups = TableLayout.rows(from: lines)
            let table = TableLayout.extractRows(
                from: rowGroups,
                template: template,
                memberIndex: index,
                revision: UInt64(index + 1)
            )
            collectedMembers.append(
                TableReviewMember(
                    id: index,
                    warnings: table.warnings,
                    headerFound: table.headerFound,
                    fit: table.fit,
                    rowCount: table.rows.count
                )
            )
            for cells in table.rows {
                let rect = cells.reduce(CGRect.null) { partial, cell in
                    cell.isMissing ? partial : partial.union(cell.rect)
                }
                let rowRect = rect.isNull ? CGRect(x: 0, y: 0, width: 1, height: 1) : rect
                collectedRows.append(
                    TableReviewRow(
                        id: UUID(),
                        memberIndex: index,
                        rowRect: rowRect,
                        cells: cells
                    )
                )
            }
        }
        members = collectedMembers
        rows = collectedRows
        status = collectedRows.isEmpty ? .failed(.noRows) : .ready
    }

    // MARK: - 选择与回查

    func select(cellID: UUID) {
        selectedCellID = cellID
    }

    /// 点格子：右栏换成该来源的原图，并描出整行；返回后仍是同一格。
    func inspect(cellID: UUID) {
        guard let location = locate(cellID) else { return }
        let row = rows[location.row]
        selectedCellID = cellID
        inspection = TableReviewInspection(
            memberIndex: row.memberIndex,
            rowID: row.id,
            cellID: cellID,
            rect: row.rowRect
        )
    }

    /// 点左栏缩略图：只看这张图，不绑定具体格子。
    func inspect(memberIndex: Int) {
        guard images.indices.contains(memberIndex) else { return }
        inspection = TableReviewInspection(
            memberIndex: memberIndex,
            rowID: nil,
            cellID: nil,
            rect: CGRect(x: 0, y: 0, width: 1, height: 1)
        )
    }

    func dismissInspection() {
        inspection = nil
    }

    // MARK: - 更正

    /// 用户更正一格。只改这一格，原文保留；撤销栈只保留上一步。
    func correct(cellID: UUID, text: String) {
        guard let location = locate(cellID), let template else { return }
        guard template.columns.indices.contains(location.cell) else { return }
        let current = rows[location.row].cells[location.cell]
        guard TextCorrection.differs(text, from: current.effectiveText) else { return }
        let updated = current.reclassified(
            text: text.trimmingCharacters(in: .whitespacesAndNewlines),
            column: template.columns[location.cell]
        )
        undoRecord = ReviewUndo(cell: current)
        canUndo = true
        rows[location.row].cells[location.cell] = updated
        notice = .corrected
    }

    func undoLastCorrection() {
        guard let undoRecord else { return }
        guard let location = locate(undoRecord.cell.id) else {
            self.undoRecord = nil
            canUndo = false
            return
        }
        rows[location.row].cells[location.cell] = undoRecord.cell
        self.undoRecord = nil
        canUndo = false
        notice = .undone
    }

    /// 用户确认换算：`720 min ÷ 60 = 12 h`，原值保留在证据里。
    func convertUnit(cellID: UUID) {
        guard let location = locate(cellID) else { return }
        let current = rows[location.row].cells[location.cell]
        guard let converted = current.convertedToColumnUnit() else {
            notice = .cannotConvert
            return
        }
        undoRecord = ReviewUndo(cell: current)
        canUndo = true
        rows[location.row].cells[location.cell] = converted
        notice = .converted
    }

    /// 改一列的类型或单位：只重算本组这一列，不改任何来源。
    func setColumnKind(_ columnID: UUID, kind: TableColumnKind) {
        guard var template, let index = template.columns.firstIndex(where: { $0.id == columnID })
        else { return }
        guard template.columns[index].kind != kind else { return }
        template.columns[index].kind = kind
        template.revision += 1
        self.template = template
        reclassify(columnIndex: index, column: template.columns[index])
        notice = .columnUpdated
    }

    private func reclassify(columnIndex: Int, column: TableColumn) {
        for rowIndex in rows.indices {
            guard rows[rowIndex].cells.indices.contains(columnIndex) else { continue }
            let cell = rows[rowIndex].cells[columnIndex]
            guard !cell.isMissing else { continue }
            let text = cell.correction ?? cell.original
            rows[rowIndex].cells[columnIndex].state = ColumnTemplate.classify(
                text: text,
                column: column,
                confidence: cell.confidence,
                isUserEdit: cell.correction != nil
            )
        }
        undoRecord = nil
        canUndo = false
    }

    /// 加一列：默认文本列，落在末尾空隙；已有行同步补一个空格子，等用户自己填。
    func addColumn() {
        guard var template else { return }
        let name = AppLocalization.string("Column %d", template.columns.count + 1)
        template.appendColumn(named: name, kind: .text)
        self.template = template
        guard let band = template.columns.last?.band else { return }
        for index in rows.indices {
            let row = rows[index]
            rows[index].cells.append(
                TableCellEvidence(
                    memberIndex: row.memberIndex,
                    memberRevision: row.cells.first?.memberRevision ?? 1,
                    rect: CGRect(
                        x: band.start,
                        y: Double(row.rowRect.minY),
                        width: band.width,
                        height: Double(row.rowRect.height)
                    ),
                    original: "",
                    state: .missing,
                    confidence: 0
                )
            )
        }
        notice = .columnAdded
    }

    /// 改名只动列定义；已填的值与更正都留在单元格里。
    func renameColumn(_ columnID: UUID, name: String) {
        guard var template else { return }
        guard template.renameColumn(id: columnID, name: name) else { return }
        self.template = template
    }

    /// 关闭列管理时把空列名补成通用名，避免导出空表头。
    func normalizeEmptyColumnNames() {
        guard var template else { return }
        var changed = false
        for index in template.columns.indices {
            let trimmed = template.columns[index].name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.isEmpty else { continue }
            template.columns[index].name = AppLocalization.string("Column %d", index + 1)
            changed = true
        }
        guard changed else { return }
        template.markDuplicateNames()
        self.template = template
    }

    /// 删一列，连同这一列的格子一起移出；保留一份可原位撤销的快照。
    func removeColumn(_ columnID: UUID) {
        guard var template, let index = template.columns.firstIndex(where: { $0.id == columnID })
        else { return }
        let column = template.columns[index]
        guard let removedIndex = template.removeColumn(id: columnID) else {
            notice = .lastColumn
            return
        }
        self.template = template
        var removedCells: [Int: TableCellEvidence] = [:]
        for rowIndex in rows.indices {
            guard rows[rowIndex].cells.indices.contains(removedIndex) else { continue }
            removedCells[rowIndex] = rows[rowIndex].cells[removedIndex]
            rows[rowIndex].cells.remove(at: removedIndex)
        }
        columnUndo = ColumnRemovalUndo(
            index: removedIndex,
            column: column,
            cells: removedCells
        )
        notice = .columnRemoved
    }

    var canUndoColumnRemoval: Bool { columnUndo != nil }

    /// 原位撤销删列，把列定义和那一列的每一格一起放回去。
    func undoColumnRemoval() {
        guard let columnUndo, var template else { return }
        template.insertColumn(columnUndo.column, at: columnUndo.index)
        self.template = template
        for rowIndex in rows.indices {
            guard let cell = columnUndo.cells[rowIndex] else { continue }
            // 删除最后一列时，撤销位置等于当前数量，需要允许追加。
            guard rows[rowIndex].cells.count >= columnUndo.index else { continue }
            rows[rowIndex].cells.insert(cell, at: columnUndo.index)
        }
        self.columnUndo = nil
        notice = .columnRestored
    }

    /// 需要手工补列的情形：只有一列，或所有来源都没认出表头。
    var needsManualColumns: Bool {
        guard let template else { return false }
        if template.columns.count <= 1 { return true }
        return !members.isEmpty && members.allSatisfy { !$0.headerFound }
    }

    // MARK: - 交付

    func makePayload() -> TableClipboardPayload? {
        guard let template else { return nil }
        return TableTransfer.payload(
            columns: template.columns,
            rows: rows.map(\.cells),
            strict: isStrict,
            includeSource: includeSource
        )
    }

    func makeTSV() -> TableTSV? {
        makePayload()?.tsv
    }

    /// 本机已核对的草稿，只给对照面板本地显示，不随图片上传。
    func verifiedSummary() -> String? {
        guard let tsv = makeTSV(), !tsv.isEmpty else { return nil }
        guard tsv.text.count > 1_200 else { return tsv.text }
        return String(tsv.text.prefix(1_200))
    }

    func copyToPasteboard() {
        guard let payload = makePayload(), !payload.tsv.isEmpty else {
            notice = .nothingToExport
            return
        }
        guard TableTransfer.copy(payload) else {
            notice = .nothingToExport
            return
        }
        notice = .copied(rows: payload.tsv.rowCount, empty: payload.tsv.emptyCells)
    }

    func saveFile() {
        guard let tsv = makeTSV(), !tsv.isEmpty else {
            notice = .nothingToExport
            return
        }
        notice = TableTransfer.save(tsv) == nil ? .saveFailed : .saved
    }

    func dragProvider() -> NSItemProvider? {
        guard let tsv = makeTSV(), !tsv.isEmpty else { return nil }
        return TableTransfer.itemProvider(tsv)
    }

    // MARK: - 收起与结束

    func close() {
        onClose()
    }

    /// 结束本组：清后果由宿主执行，这里只转发用户的明确确认。
    func endGroup() {
        onEnd()
    }

    // MARK: - 定位

    private func locate(_ cellID: UUID) -> (row: Int, cell: Int)? {
        for (rowIndex, row) in rows.enumerated() {
            if let cellIndex = row.cells.firstIndex(where: { $0.id == cellID }) {
                return (rowIndex, cellIndex)
            }
        }
        return nil
    }

    /// 单步撤销按格子的 ID 定位，不记行号列号：加删列之后仍然回到原来那一格。
    private struct ReviewUndo {
        let cell: TableCellEvidence
    }

    /// 删列的撤销：记住位置、列定义和那一列每一行的格子。
    private struct ColumnRemovalUndo {
        let index: Int
        let column: TableColumn
        let cells: [Int: TableCellEvidence]
    }

    /// 识别语言跟着界面语言走，同时保留中英两种常见表头。
    private static var ocrLanguages: [String] {
        let identifier = AppLocalization.locale().language.languageCode?.identifier ?? "en"
        switch identifier {
        case "zh": return ["zh-Hans", "en"]
        case "ja": return ["ja", "zh-Hans", "en"]
        case "ko": return ["ko", "zh-Hans", "en"]
        default: return ["en", "zh-Hans"]
        }
    }
}

/// 更正文本与原文的比较。空白差异不算一次编辑，避免空点也进撤销栈。
enum TextCorrection {
    static func differs(_ text: String, from original: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            != original.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
