import CoreGraphics
import Foundation
import OCRCore
import PlusAPI

/// Mutable fake provider for isolated FlowCLI authorization checks.
@MainActor
final class FlowTableAuthorizationProvider {
    var status: PlusCapabilityStatus

    init(status: PlusCapabilityStatus) {
        self.status = status
    }

    func makeEntry() -> PlusCapabilityEntry {
        PlusCapabilityEntry(
            status: { [self] _ in status },
            makeUnlockView: { _ in nil },
            refresh: { _ in }
        )
    }
}

/// One isolated registry/provider pair so table checks never share state.
@MainActor
final class FlowTableAuthorizationFixture {
    let provider: FlowTableAuthorizationProvider
    let registry: PlusCapabilityRegistry

    init(authorized: Bool) {
        provider = FlowTableAuthorizationProvider(
            status: authorized
                ? PlusCapabilityStatus(state: .authorized)
                : PlusCapabilityStatus(state: .locked, reason: .subscriptionInactive)
        )
        registry = PlusCapabilityRegistry()
        registry.install(provider.makeEntry(), for: .tableAutomation)
    }

    func setAuthorized(_ authorized: Bool, reason: PlusCapabilityReason = .subscriptionInactive) {
        provider.status =
            authorized
            ? PlusCapabilityStatus(state: .authorized)
            : PlusCapabilityStatus(state: .locked, reason: reason)
        registry.notifyChanged()
    }
}

/// Deterministic delayed engine used to exercise lock-during-scan cancellation.
struct FlowSlowTableEngine: TableStructureEngine {
    let delayMilliseconds: Int
    let descriptor = TableStructureEngineDescriptor.ruledGrid
    var isAvailable: Bool { true }

    func recognizeTable(
        in image: CGImage,
        options: TableRecognitionOptions
    ) async throws -> TableStructure {
        _ = image
        _ = options
        try await Task.sleep(for: .milliseconds(delayMilliseconds))
        try Task.checkCancellation()
        return Self.structure
    }

    static var structure: TableStructure {
        TableStructure(
            rowCount: 2,
            columnCount: 2,
            cells: [
                TableStructureCell(
                    row: 0,
                    column: 0,
                    rect: CGRect(x: 0, y: 0, width: 0.5, height: 0.5),
                    text: "Name",
                    confidence: 95
                ),
                TableStructureCell(
                    row: 0,
                    column: 1,
                    rect: CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5),
                    text: "Value",
                    confidence: 95
                ),
                TableStructureCell(
                    row: 1,
                    column: 0,
                    rect: CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5),
                    text: "A",
                    confidence: 95
                ),
                TableStructureCell(
                    row: 1,
                    column: 1,
                    rect: CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5),
                    text: "1",
                    confidence: 95
                ),
            ],
            headerRowIndex: 0,
            columnEdges: [0, 0.5, 1],
            rowEdges: [0, 0.5, 1],
            engine: .ruledGrid
        )
    }
}

/// Deterministic engine that returns only a header row, forcing `.noRows`.
struct FlowHeaderOnlyTableEngine: TableStructureEngine {
    let descriptor = TableStructureEngineDescriptor.ruledGrid
    var isAvailable: Bool { true }

    func recognizeTable(
        in image: CGImage,
        options: TableRecognitionOptions
    ) async throws -> TableStructure {
        _ = image
        _ = options
        return TableStructure(
            rowCount: 1,
            columnCount: 2,
            cells: [
                TableStructureCell(
                    row: 0,
                    column: 0,
                    rect: CGRect(x: 0, y: 0, width: 0.5, height: 1),
                    text: "Name",
                    confidence: 95
                ),
                TableStructureCell(
                    row: 0,
                    column: 1,
                    rect: CGRect(x: 0.5, y: 0, width: 0.5, height: 1),
                    text: "Value",
                    confidence: 95
                ),
            ],
            headerRowIndex: 0,
            columnEdges: [0, 0.5, 1],
            rowEdges: [0, 1],
            engine: .ruledGrid
        )
    }
}

/// Shared async wait helper for model scans in headless checks.
@MainActor
enum FlowTableWait {
    static func until(
        timeout: TimeInterval = 2,
        _ predicate: @escaping @MainActor () -> Bool
    ) async -> Bool {
        var waited = 0.0
        while waited < timeout {
            if predicate() { return true }
            try? await Task.sleep(for: .milliseconds(25))
            waited += 0.025
        }
        return predicate()
    }

    static func forReady(_ model: ReviewBoardModel, timeout: TimeInterval) async -> Bool {
        var waited = 0.0
        while waited < timeout {
            if model.status == .ready { return true }
            if case .failed = model.status { return false }
            try? await Task.sleep(for: .milliseconds(50))
            waited += 0.05
        }
        return model.status == .ready
    }
}

extension FlowGroupC {
    // MARK: - Save authorization decision

    @MainActor
    static func checkSaveDecision(_ recorder: FlowRecorder) {
        let url = URL(fileURLWithPath: "/tmp/snapglass-should-not-write.tsv")
        var authorized = true
        var wrote = false
        let saved = TableTransfer.finishSave(
            panelURL: url,
            canWrite: { authorized },
            write: { _ in wrote = true }
        )
        recorder.check(
            "授权时保存决策写入文件",
            saved == .saved(url) && wrote
        )

        authorized = false
        wrote = false
        let denied = TableTransfer.finishSave(
            panelURL: url,
            canWrite: { authorized },
            write: { _ in wrote = true }
        )
        recorder.check(
            "面板返回后才锁定则拒绝写入",
            denied == .denied && !wrote
        )
        recorder.check(
            "拒绝写入映射专用锁定提示",
            TableAutomationSaveDecision.notice(for: denied, authorized: false) == .locked
        )
        recorder.check(
            "取消保存不写入且不改提示",
            TableTransfer.finishSave(
                panelURL: nil,
                canWrite: { true },
                write: { _ in wrote = true }
            ) == .cancelled
                && TableAutomationSaveDecision.notice(for: .cancelled, authorized: true) == nil
        )
        let failed = TableTransfer.finishSave(
            panelURL: url,
            canWrite: { true },
            write: { _ in throw NSError(domain: "FlowTableSave", code: 1) }
        )
        recorder.check(
            "写入失败映射 saveFailed 且锁定态不误报",
            failed == .failed
                && TableAutomationSaveDecision.notice(for: failed, authorized: true) == .saveFailed
                && TableAutomationSaveDecision.notice(for: .failed, authorized: false) == .locked
        )
    }

    // MARK: - Ready draft lock / resume

    @MainActor
    // swiftlint:disable:next function_body_length
    static func checkReadyDraftLockAndResume(_ recorder: FlowRecorder) async {
        let image: CGImage
        do {
            image = try makeTableFixture()
        } catch {
            recorder.check("草稿锁定检查用合成图可创建", false, "\(error)")
            return
        }
        let fixture = FlowTableAuthorizationFixture(authorized: true)
        let model = ReviewBoardModel(
            images: [image],
            onClose: {},
            engine: FlowSlowTableEngine(delayMilliseconds: 5),
            registry: fixture.registry
        )
        model.start()
        guard await FlowTableWait.forReady(model, timeout: 5) else {
            recorder.check("草稿模型可进入 ready", false, "status=\(model.status)")
            return
        }
        guard let template = model.template,
            let firstColumn = template.columns.first,
            template.columns.count >= 2,
            let cellID = model.rows.first?.cells.first?.id
        else {
            recorder.check("草稿模型包含可测试列与单元格", false)
            return
        }
        let secondColumn = template.columns[1]
        model.correct(cellID: cellID, text: "B")
        model.renameColumn(firstColumn.id, name: "   ")
        model.removeColumn(secondColumn.id)
        let preservedTemplate = model.template
        let preservedColumns = preservedTemplate?.columns.map(\.name) ?? []
        let preservedRevision = preservedTemplate?.revision ?? 0
        let preservedRows = model.rows.map { $0.cells.map(\.effectiveText) }
        let baselinePayload = model.makePayload()?.tsv.text
        recorder.check(
            "已就绪草稿可编辑且可交付",
            preservedColumns.count == 1
                && preservedRows == [["B"]]
                && model.canUndo
                && model.canUndoColumnRemoval
                && baselinePayload != nil
        )

        fixture.setAuthorized(false, reason: .subscriptionInactive)
        let becameReadOnly = await FlowTableWait.until(timeout: 2) {
            model.status == .readOnlyLocked
        }
        recorder.check(
            "注册表通知自动将已就绪草稿转为只读且保留内容",
            becameReadOnly
                && model.status == .readOnlyLocked
                && model.template?.columns.map(\.name) == preservedColumns
                && model.template?.revision == preservedRevision
                && model.rows.map { $0.cells.map(\.effectiveText) } == preservedRows
                && model.canUndo
                && model.canUndoColumnRemoval
        )

        recorder.check(
            "锁定只读草稿阻止全部交付接口",
            model.makePayload() == nil
                && model.makeTSV() == nil
                && model.verifiedSummary() == nil
                && model.dragProvider() == nil
                && model.makeSelectionPayload(rowRange: 0...0, columnRange: 0...0) == nil
        )

        model.correct(cellID: cellID, text: "LOCKED")
        recorder.check(
            "锁定更正被拒绝且保留原修订",
            model.notice == .locked
                && model.rows.first?.cells.first?.effectiveText == "B"
        )
        model.undoLastCorrection()
        recorder.check(
            "锁定撤销被拒绝且保留撤销栈",
            model.notice == .locked && model.canUndo
                && model.rows.first?.cells.first?.effectiveText == "B"
        )
        let lockedCell = model.rows.first?.cells.first
        model.convertUnit(cellID: cellID)
        recorder.check(
            "锁定换算被拒绝",
            model.notice == .locked && model.rows.first?.cells.first == lockedCell
        )
        model.setColumnKind(firstColumn.id, kind: .number(unit: "h"))
        recorder.check(
            "锁定改列类型被拒绝",
            model.notice == .locked
                && model.column(at: 0)?.kind == .text
                && model.template?.revision == preservedRevision
        )
        model.addColumn()
        recorder.check(
            "锁定加列被拒绝",
            model.notice == .locked
                && model.template?.columns.count == 1
                && model.template?.revision == preservedRevision
        )
        model.renameColumn(firstColumn.id, name: "Locked Rename")
        recorder.check(
            "锁定改列名被拒绝",
            model.notice == .locked
                && model.column(at: 0)?.name == "   "
                && model.template?.revision == preservedRevision
        )
        model.normalizeEmptyColumnNames()
        recorder.check(
            "锁定规范化空列名被拒绝",
            model.notice == .locked
                && model.column(at: 0)?.name == "   "
                && model.template?.revision == preservedRevision
        )
        model.removeColumn(firstColumn.id)
        recorder.check(
            "锁定删列被拒绝",
            model.notice == .locked
                && model.template?.columns.count == 1
                && model.template?.revision == preservedRevision
        )
        model.undoColumnRemoval()
        recorder.check(
            "锁定撤销删列被拒绝",
            model.notice == .locked
                && model.template?.columns.count == 1
                && model.canUndoColumnRemoval
        )
        model.copyToPasteboard()
        recorder.check(
            "锁定复制报告专用锁定提示",
            model.notice == .locked
        )
        model.saveFile()
        recorder.check(
            "锁定保存报告专用锁定提示而非 saveFailed",
            model.notice == .locked
        )
        model.start()
        recorder.check(
            "只读草稿上 start 不重新扫描",
            model.status == .readOnlyLocked
        )

        fixture.setAuthorized(true)
        let resumed = await FlowTableWait.until(timeout: 2) {
            model.status == .ready
        }
        recorder.check(
            "注册表通知自动解锁并原地恢复草稿与交付",
            resumed
                && model.status == .ready
                && model.template?.columns.map(\.name) == preservedColumns
                && model.rows.map { $0.cells.map(\.effectiveText) } == preservedRows
                && model.makePayload()?.tsv.text == baselinePayload
        )

        model.undoLastCorrection()
        recorder.check(
            "解锁后撤销恢复原文",
            model.notice == .undone
                && !model.canUndo
                && model.rows.first?.cells.first?.effectiveText == "A"
        )
        model.undoColumnRemoval()
        recorder.check(
            "解锁后撤销删列恢复列",
            model.notice == .columnRestored
                && model.template?.columns.count == 2
                && model.column(at: 1)?.id == secondColumn.id
        )
        model.normalizeEmptyColumnNames()
        recorder.check(
            "解锁后规范化空列名生效",
            model.column(at: 0)?.name == AppLocalization.string("Column %d", 1)
        )
        model.renameColumn(firstColumn.id, name: "Renamed")
        recorder.check("解锁后改列名生效", model.column(at: 0)?.name == "Renamed")
        model.setColumnKind(firstColumn.id, kind: .number(unit: "h"))
        recorder.check(
            "解锁后改列类型生效",
            model.column(at: 0)?.kind == .number(unit: "h")
        )
        model.addColumn()
        recorder.check(
            "解锁后加列生效",
            model.notice == .columnAdded && model.template?.columns.count == 3
        )
        model.removeColumn(secondColumn.id)
        recorder.check(
            "解锁后删列生效",
            model.notice == .columnRemoved && model.template?.columns.count == 2
        )
    }

    // MARK: - Failed noRows lock / unlock

    @MainActor
    static func checkFailedNoRowsLocking(_ recorder: FlowRecorder) async {
        let image: CGImage
        do {
            image = try makeTableFixture()
        } catch {
            recorder.check("noRows 检查用合成图可创建", false, "\(error)")
            return
        }
        let fixture = FlowTableAuthorizationFixture(authorized: true)
        let model = ReviewBoardModel(
            images: [image],
            onClose: {},
            engine: FlowHeaderOnlyTableEngine(),
            registry: fixture.registry
        )
        model.start()
        let failed = await FlowTableWait.until(timeout: 3) {
            model.status == .failed(.noRows)
        }
        recorder.check(
            "仅有表头时进入 failed.noRows 且不留下模板",
            failed && model.status == .failed(.noRows)
                && model.template == nil && model.rows.isEmpty
        )

        fixture.setAuthorized(false, reason: .subscriptionInactive)
        let locked = await FlowTableWait.until(timeout: 2) {
            model.status == .locked
        }
        recorder.check(
            "failed.noRows 锁定后不提升为只读草稿",
            locked && model.status == .locked
                && model.template == nil && model.rows.isEmpty
        )

        fixture.setAuthorized(true)
        let unstarted = await FlowTableWait.until(timeout: 2) {
            model.status == .scanning(done: 0, total: 0)
        }
        recorder.check(
            "failed.noRows 解锁后不提升为 ready",
            unstarted && model.status != .ready
                && model.template == nil && model.makePayload() == nil
        )
        model.start()
        let failedAgain = await FlowTableWait.until(timeout: 3) {
            model.status == .failed(.noRows)
        }
        recorder.check(
            "failed.noRows 解锁后可重新开始扫描",
            failedAgain && model.status == .failed(.noRows)
        )
    }
}
