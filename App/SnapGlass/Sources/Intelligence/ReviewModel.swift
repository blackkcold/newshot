import Combine
import CoreGraphics
import Foundation
import OCRCore
import PlusAPI

/// 核对板的状态：一次扫描、一个模板、一张汇总表。
///
/// 只用传进来的 `CGImage` 和现有 `OCRPipeline`：不读屏幕、不联网、不写库。
/// 每格都带来源序号、修订和原图矩形；更正是覆盖在原文之上的另一层，原文不动。
@MainActor
final class ReviewBoardModel: ObservableObject {
    enum Status: Equatable {
        /// Initial locked state before any scan work has been started.
        case locked
        /// An already-ready draft kept visible and readable, but read-only.
        case readOnlyLocked
        case scanning(done: Int, total: Int)
        case ready
        case failed(TableReviewFailure)
    }

    let images: [CGImage]
    /// 宿主是否给了「结束本组」的处理口；没给就不在菜单里承诺清除。
    let canEndGroup: Bool
    let onClose: () -> Void
    let onEnd: () -> Void
    /// The single authorization gate for this model and all its child views.
    private let gate: TableAutomationGate
    private var registryCancellable: AnyCancellable?
    private var lastAuthorizedState: Bool

    @Published private(set) var status: Status
    @Published private(set) var capabilityStatus: PlusCapabilityStatus
    /// Increments when authorization changes so views can retry `start()` on unlock.
    @Published private(set) var authorizationRevision: UInt64 = 0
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

    private let injectedEngine: (any TableStructureEngine)?
    private var engine: (any TableStructureEngine)?
    private var scanTask: Task<Void, Never>?
    private var undoRecord: ReviewUndo?
    private var columnUndo: ColumnRemovalUndo?
    private var hasStarted = false

    init(
        images: [CGImage],
        onClose: @escaping () -> Void,
        onEnd: (() -> Void)? = nil,
        engine: (any TableStructureEngine)? = nil,
        registry: PlusCapabilityRegistry = .shared,
        gate: TableAutomationGate? = nil
    ) {
        let resolvedGate = gate ?? TableAutomationGate(registry: registry)
        let resolvedStatus = resolvedGate.status()
        let authorized = resolvedStatus.state == .authorized
        self.images = images
        self.canEndGroup = onEnd != nil
        self.onClose = onClose
        self.onEnd = onEnd ?? onClose
        self.gate = resolvedGate
        self.capabilityStatus = resolvedStatus
        self.lastAuthorizedState = authorized
        self.status = authorized ? .scanning(done: 0, total: 0) : .locked
        self.injectedEngine = engine
        if let observedRegistry = resolvedGate.registry {
            self.registryCancellable = observedRegistry.objectWillChange.sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    await Task.yield()
                    self?.syncAuthorization()
                }
            }
        }
    }

    /// Whether the model is currently authorized for new work and delivery.
    var isAuthorized: Bool { gate.isAuthorized }

    /// Whether the model is currently locked (including read-only ready drafts).
    var isLocked: Bool { !gate.isAuthorized }

    /// Re-reads authorization and transitions between locked, scanning and
    /// read-only states. Cancels in-flight scans and discards partial output.
    func syncAuthorization() {
        let newStatus = gate.status()
        capabilityStatus = newStatus
        if newStatus.state == .authorized {
            applyAuthorizedState()
        } else {
            applyLockedState()
        }
    }

    private func applyAuthorizedState() {
        if !lastAuthorizedState {
            lastAuthorizedState = true
            authorizationRevision &+= 1
        }
        if notice == .locked { notice = nil }
        switch status {
        case .locked:
            status = .scanning(done: 0, total: 0)
        case .readOnlyLocked:
            status = .ready
        default:
            break
        }
    }

    private func applyLockedState() {
        if lastAuthorizedState {
            lastAuthorizedState = false
            authorizationRevision &+= 1
        }
        if let task = scanTask {
            task.cancel()
            scanTask = nil
        }
        let hasReadyDraft =
            (status == .ready || status == .readOnlyLocked) && !rows.isEmpty
        if hasReadyDraft {
            if status != .readOnlyLocked {
                status = .readOnlyLocked
            }
            return
        }
        switch status {
        case .scanning, .failed, .ready:
            status = .locked
            hasStarted = false
        default:
            break
        }
    }

    /// Returns whether a mutation or delivery may proceed; locked calls fail
    /// closed and record a dedicated locked notice instead of a false export error.
    func authorize(notify: Bool = true) -> Bool {
        syncAuthorization()
        guard gate.isAuthorized else {
            if notify { notice = .locked }
            return false
        }
        return true
    }

    /// Updates the local notice from an extension method in the same module.
    func setNotice(_ newNotice: TableReviewNotice?) {
        notice = newNotice
    }

    private func ensureResources() {
        if thumbnails.isEmpty {
            thumbnails = images.map { PartPixels.downscaled($0, maxDimension: 160) }
        }
        if engine == nil {
            engine = injectedEngine ?? TableRecognitionPreferences.makeEngine()
        }
    }

    // MARK: - 扫描

    func start() {
        syncAuthorization()
        guard gate.isAuthorized else { return }
        guard !hasStarted else { return }
        hasStarted = true
        ensureResources()
        status = .scanning(done: 0, total: images.count)
        scanTask = Task { [weak self] in
            await self?.scan()
        }
    }

    private func scanAllowsWork() -> Bool {
        if Task.isCancelled { return false }
        if gate.isAuthorized { return true }
        syncAuthorization()
        return false
    }

    private func scan() async {
        guard let engine else {
            syncAuthorization()
            return
        }
        guard scanAllowsWork() else { return }
        var structures: [TableStructure] = []
        structures.reserveCapacity(images.count)
        let options = TableRecognitionOptions(
            languages: Self.ocrLanguages,
            preserveLayout: true
        )
        for (index, image) in images.enumerated() {
            do {
                let structure = try await engine.recognizeTable(in: image, options: options)
                guard scanAllowsWork() else { return }
                guard structure.isValid else {
                    status = .failed(.recognitionFailed(index: index))
                    return
                }
                structures.append(structure)
            } catch is CancellationError {
                return
            } catch {
                guard scanAllowsWork() else { return }
                status = .failed(.recognitionFailed(index: index))
                return
            }
            guard scanAllowsWork() else { return }
            status = .scanning(done: index + 1, total: images.count)
        }
        guard scanAllowsWork() else { return }
        build(structures: structures)
    }

    private func build(structures: [TableStructure]) {
        guard !Task.isCancelled, gate.isAuthorized else {
            syncAuthorization()
            return
        }
        let sizes = images.map { CGSize(width: $0.width, height: $0.height) }
        guard
            let built = TableStructureReviewAdapter.build(
                structures: structures,
                imageSizes: sizes
            )
        else {
            status = .failed(.noColumns)
            return
        }
        guard gate.isAuthorized else {
            syncAuthorization()
            return
        }
        guard !built.rows.isEmpty else {
            status = .failed(.noRows)
            return
        }
        template = built.template
        members = built.members
        rows = built.rows
        status = .ready
    }

    // MARK: - 选择与回查

    func select(cellID: UUID) {
        selectedCellID = cellID
    }

    /// 点格子：右栏换成该来源的原图，并描出整格；返回后仍是同一格。
    func inspect(cellID: UUID) {
        guard let location = locate(cellID) else { return }
        let row = rows[location.row]
        let cell = row.cells[location.cell]
        selectedCellID = cellID
        let rects: [CGRect]
        if cell.rowSpan > 1 || cell.colSpan > 1 {
            rects = [cell.rect]
        } else if !cell.lineRects.isEmpty {
            rects = cell.lineRects
        } else {
            rects = [cell.rect]
        }
        inspection = TableReviewInspection(
            memberIndex: row.memberIndex,
            rowID: row.id,
            cellID: cellID,
            rect: cell.rect,
            rects: rects.isEmpty ? [cell.rect] : rects
        )
    }

    /// 点左栏缩略图：只看这张图，不绑定具体格子。
    func inspect(memberIndex: Int) {
        guard images.indices.contains(memberIndex) else { return }
        inspection = TableReviewInspection(
            memberIndex: memberIndex,
            rowID: nil,
            cellID: nil,
            rect: CGRect(x: 0, y: 0, width: 1, height: 1),
            rects: [CGRect(x: 0, y: 0, width: 1, height: 1)]
        )
    }

    func dismissInspection() {
        inspection = nil
    }

    // MARK: - 更正

    /// 用户更正一格。只改这一格，原文保留；撤销栈只保留上一步。
    func correct(cellID: UUID, text: String) {
        guard authorize() else { return }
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
        guard authorize() else { return }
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
        guard authorize() else { return }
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
        guard authorize() else { return }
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
            guard !cell.isMissing, !cell.isCoveredByMerge, !cell.isExplicitlyEmpty else { continue }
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
        guard authorize() else { return }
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
        guard authorize() else { return }
        guard var template else { return }
        guard template.renameColumn(id: columnID, name: name) else { return }
        self.template = template
    }

    /// 关闭列管理时把空列名补成通用名，避免导出空表头。
    func normalizeEmptyColumnNames() {
        guard authorize() else { return }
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
        guard authorize() else { return }
        guard var template, let index = template.columns.firstIndex(where: { $0.id == columnID })
        else { return }
        if rows.contains(where: { row in
            row.cells.enumerated().contains { cellIndex, cell in
                !cell.isCoveredByMerge && cell.colSpan > 1
                    && cellIndex <= index && index < cellIndex + cell.colSpan
            }
        }) {
            notice = .columnInMergedSpan
            return
        }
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
        guard authorize() else { return }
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

    // MARK: - 定位

    func locate(_ cellID: UUID) -> (row: Int, cell: Int)? {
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
