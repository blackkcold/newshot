import CoreGraphics
import CoreText
import Foundation
import PlusAPI

/// Group C: what the table export writes, and how a saved column template is
/// matched or edited.
///
/// Nothing here asserts localized copy: warnings and fit results are compared as
/// values, so a translation change cannot turn a check green or red. The one
/// copy-shaped check compares against the same lookup the product uses, never
/// against a hard-coded sentence.
enum FlowGroupC {
    @MainActor
    static func run(tempRoot: URL) async throws -> FlowGroupReport {
        let recorder = FlowRecorder(group: "c", title: "table transfer and column template")
        let columns = makeColumns()
        checkStrict(recorder, columns: columns)
        checkLoose(recorder, columns: columns)
        checkFit(recorder, columns: columns)
        checkColumnEditing(recorder, columns: columns)
        try checkReadings(recorder)
        checkSaveDecision(recorder)
        await checkReviewAuthorization(recorder)
        await checkReadyDraftLockAndResume(recorder)
        await checkFailedNoRowsLocking(recorder)
        await checkReviewNormalization(recorder)
        return recorder.report()
    }

    // MARK: - Table automation authorization

    @MainActor
    private static func checkReviewAuthorization(_ recorder: FlowRecorder) async {
        let image: CGImage
        do {
            image = try makeTableFixture()
        } catch {
            recorder.check("授权检查用合成表格图可创建", false, "\(error)")
            return
        }

        let unavailableRegistry = PlusCapabilityRegistry()
        let status = unavailableRegistry.status(for: .tableAutomation)
        recorder.check(
            "公开构建默认表格能力不可用且 presenter 拒绝构建",
            status.state == .unavailable && status.reason == .notInstalled
                && TableAutomationPresenterDecision.resolve(
                    status: status,
                    surface: .inlineTable
                ) == .showLockedView
                && TableAutomationPresenterDecision.resolve(
                    status: PlusCapabilityStatus(state: .authorized),
                    surface: .inlineTable
                ) == .present
        )

        let locked = ReviewBoardModel(images: [image], onClose: {}, registry: unavailableRegistry)
        recorder.check("默认锁定模型初始为 locked 且无模板", locked.status == .locked && locked.template == nil)
        locked.start()
        try? await Task.sleep(for: .milliseconds(150))
        recorder.check(
            "锁定态 start 不启动扫描且不产生任何交付",
            locked.status == .locked && locked.template == nil && locked.rows.isEmpty
                && locked.makePayload() == nil && locked.makeTSV() == nil
                && locked.verifiedSummary() == nil && locked.dragProvider() == nil
                && locked.makeSelectionPayload(rowRange: 0...0, columnRange: 0...0) == nil
        )
        locked.copyToPasteboard()
        recorder.check("锁定态复制报告专用锁定提示而非 nothingToExport", locked.notice == .locked)
        locked.saveFile()
        recorder.check("锁定态保存报告专用锁定提示而非 saveFailed", locked.notice == .locked)

        let provider = FlowTableAuthorizationProvider(status: PlusCapabilityStatus(state: .authorized))
        unavailableRegistry.install(provider.makeEntry(), for: .tableAutomation)
        locked.syncAuthorization()
        recorder.check("解锁后未扫描模型进入可扫描状态", locked.isAuthorized && locked.status != .locked)
        locked.start()
        let ready = await FlowTableWait.forReady(locked, timeout: 20)
        recorder.check("解锁后模型可以启动扫描并生成模板", ready && locked.template != nil)
        let providerLocked = FlowTableAuthorizationFixture(authorized: true)
        let slow = ReviewBoardModel(
            images: [image],
            onClose: {},
            engine: FlowSlowTableEngine(delayMilliseconds: 180),
            registry: providerLocked.registry
        )
        slow.start()
        recorder.check("已授权慢速扫描启动为 scanning", slow.status == .scanning(done: 0, total: 1))
        providerLocked.setAuthorized(false, reason: .revoked)
        slow.syncAuthorization()
        recorder.check("扫描中锁定立即取消并转为 locked", slow.status == .locked && slow.template == nil)
        try? await Task.sleep(for: .milliseconds(350))
        recorder.check(
            "取消后的扫描结果不会发布为 ready",
            slow.status == .locked && slow.template == nil && slow.rows.isEmpty
        )
        providerLocked.setAuthorized(true)
        slow.syncAuthorization()
        slow.start()
        let rescanReady = await FlowTableWait.forReady(slow, timeout: 10)
        recorder.check("取消后重新授权可以重新扫描", rescanReady && slow.template != nil)
    }

    // MARK: - Fixtures

    private static func makeColumns() -> [TableColumn] {
        [
            TableColumn(
                name: "价格",
                kind: .number(unit: "元"),
                band: TableColumnBand(start: 0, end: 0.3)
            ),
            TableColumn(name: "型号", kind: .text, band: TableColumnBand(start: 0.3, end: 0.6)),
            TableColumn(name: "备注", kind: .text, band: TableColumnBand(start: 0.6, end: 1.0)),
        ]
    }

    private static func cell(
        _ original: String,
        state: TableCellState,
        member: Int = 0
    ) -> TableCellEvidence {
        TableCellEvidence(
            memberIndex: member,
            memberRevision: 1,
            rect: CGRect(x: 0, y: 0, width: 0.1, height: 0.1),
            original: original,
            state: state,
            confidence: 92
        )
    }

    private static func makeRows() -> [[TableCellEvidence]] {
        [
            [
                cell("5999", state: .value(Decimal(5999))),
                cell("a\tb\nc", state: .text),
                cell("1O", state: .needsReview(.looksNumericButHasLetters("O"))),
            ],
            [
                cell("12.50", state: .value(Decimal(12.5))),
                cell("=1+1", state: .text),
                cell("ok", state: .text),
            ],
        ]
    }

    private static func lines(of tsv: TableTSV) -> [[String]] {
        tsv.text
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.split(separator: "\t", omittingEmptySubsequences: false).map(String.init) }
    }

    // MARK: - Strict export

    private static func checkStrict(_ recorder: FlowRecorder, columns: [TableColumn]) {
        let tsv = TableTransfer.tsv(columns: columns, rows: makeRows(), strict: true, includeSource: false)
        recorder.equal("严格模式保留两行", tsv.rowCount, 2)
        recorder.equal("严格模式列数", tsv.columnCount, 3)
        recorder.equal("严格模式留空 1 格", tsv.emptyCells, 1)

        let rows = lines(of: tsv)
        recorder.equal("头部加两行数据共三行", rows.count, 3)
        recorder.check("严格模式不删除未核实行", rows.count == tsv.rowCount + 1)

        recorder.equal("数值单元格格式化不带千分位", rows[1][0], "5999")
        recorder.equal(
            "含制表符与换行的单元格被替换成空格且不增加列",
            rows[1][1],
            "a b c"
        )
        recorder.equal("该行仍然是三列", rows[1].count, 3)
        recorder.equal("未核实的格子留空", rows[1][2], "")
        recorder.check(
            "严格模式对公式前缀转义",
            rows[2][1] == "'=1+1",
            "actual=\(rows[2][1])"
        )
        recorder.check("转义计入告警", tsv.warnings.contains(.formulaEscaped(1)))
        recorder.check(
            "控制符替换告警按受影响的格子计数",
            tsv.warnings.contains(.controlCharactersReplaced(1)),
            "一个格子里有两个控制符也只计 1：\(tsv.warnings)"
        )
        recorder.check(
            "未核实格子计入告警",
            tsv.warnings.contains(.unverifiedCells(1)),
            "\(tsv.warnings)"
        )
    }

    // MARK: - Loose export

    private static func checkLoose(_ recorder: FlowRecorder, columns: [TableColumn]) {
        let tsv = TableTransfer.tsv(columns: columns, rows: makeRows(), strict: false, includeSource: false)
        let rows = lines(of: tsv)
        recorder.equal("非严格模式不把待确认格留空", rows[1][2], "1O")
        recorder.equal("非严格模式没有留空格", tsv.emptyCells, 0)
        recorder.equal("非严格模式仍不增加列", rows[1].count, 3)

        let withSource = TableTransfer.tsv(columns: columns, rows: makeRows(), strict: true, includeSource: true)
        recorder.equal("带来源时多一列", withSource.columnCount, 4)
        recorder.equal("来源列写入 1 起的成员序号", lines(of: withSource)[1][0], "1")
    }

    // MARK: - Template fit

    private static func checkFit(_ recorder: FlowRecorder, columns: [TableColumn]) {
        let template = ColumnTemplate(columns: columns, originSize: CGSize(width: 1_200, height: 800))
        let headers = ["价格", "型号", "备注"]

        recorder.equal("偏移 0.5% 视为精确匹配", template.fit(headerNames: headers, offset: 0.005), .exact)
        recorder.equal("偏移 2% 返回 shifted", template.fit(headerNames: headers, offset: 0.02), .shifted(0.02))
        recorder.equal(
            "偏移正好 3% 仍可复用",
            template.fit(headerNames: headers, offset: 0.03),
            .shifted(0.03)
        )
        recorder.equal(
            "偏移 4% 返回 offsetTooLarge",
            template.fit(headerNames: headers, offset: 0.04),
            .offsetTooLarge(0.04)
        )
        recorder.equal(
            "表头缺失返回 headerMissing",
            template.fit(headerNames: [], offset: 0),
            .headerMissing
        )

        switch template.fit(headerNames: ["价格", "型号", "颜色"], offset: 0) {
        case .headerMismatch(let names):
            recorder.equal("表头不一致只列出对不上的名字", names, ["颜色"])
        default:
            recorder.check("表头不一致返回 headerMismatch", false, "got a different case")
        }

        let overlapping = ColumnTemplate(
            columns: [
                TableColumn(name: "A", kind: .text, band: TableColumnBand(start: 0, end: 0.5)),
                TableColumn(name: "B", kind: .text, band: TableColumnBand(start: 0.4, end: 0.9)),
            ],
            originSize: CGSize(width: 800, height: 600)
        )
        recorder.equal(
            "列位重叠时 fit 先报布局问题",
            overlapping.fit(headerNames: ["A", "B"], offset: 0),
            .invalidLayout(.overlapping(first: 0, second: 1))
        )
    }

    // MARK: - Column editing

    private static func checkColumnEditing(_ recorder: FlowRecorder, columns: [TableColumn]) {
        var template = ColumnTemplate(columns: columns, originSize: CGSize(width: 1_200, height: 800))
        let baseRevision = template.revision
        let target = template.columns[1].id

        recorder.check("重命名成功", template.renameColumn(id: target, name: "机型"))
        recorder.equal(
            "重命名一次只让 revision 前进 1",
            template.revision,
            baseRevision + 1
        )
        recorder.check("改成同名返回 false", !template.renameColumn(id: target, name: "机型"))
        recorder.equal("同名不改 revision", template.revision, baseRevision + 1)
        recorder.check(
            "未知列 id 的重命名返回 false",
            !template.renameColumn(id: UUID(), name: "无名")
        )
        recorder.equal("被拒绝的重命名不改 revision", template.revision, baseRevision + 1)

        var duplicate = ColumnTemplate(
            columns: [TableColumn(name: "价格", kind: .number(unit: "元"), band: TableColumnBand(start: 0, end: 0.9))],
            originSize: CGSize(width: 800, height: 600)
        )
        let beforeAppend = duplicate.revision
        duplicate.appendColumn(named: " 价格 ", kind: .number(unit: "元"))
        recorder.equal("追加一列只让 revision 前进 1", duplicate.revision, beforeAppend + 1)
        recorder.equal("追加后两列同名被标为重复", duplicate.columns.filter(\.isDuplicate).count, 2)
        recorder.check("模板报告存在重复名", duplicate.hasDuplicateNames)
        recorder.equal(
            "重复检测按空白归一后比较",
            duplicate.columns.map(\.name),
            ["价格", " 价格 "]
        )

        var removable = ColumnTemplate(columns: columns, originSize: CGSize(width: 1_200, height: 800))
        let beforeRemove = removable.revision
        recorder.equal("删除第三列返回原位置", removable.removeColumn(id: columns[2].id), 2)
        recorder.equal("删除一列只让 revision 前进 1", removable.revision, beforeRemove + 1)
        recorder.equal("删除后剩两列", removable.columns.count, 2)
        recorder.equal("删除后列名", removable.headerNames, ["价格", "型号"])
        let beforeInsert = removable.revision
        removable.insertColumn(columns[2], at: 2)
        recorder.equal("撤销删除只让 revision 前进 1", removable.revision, beforeInsert + 1)
        recorder.equal("撤销删除后列数恢复", removable.columns.count, 3)
        recorder.equal("撤销删除后列顺序恢复", removable.headerNames, ["价格", "型号", "备注"])

        var single = ColumnTemplate(columns: [columns[0]], originSize: CGSize(width: 800, height: 600))
        let beforeLastRemoval = single.revision
        recorder.check("最后一列不可删除", single.removeColumn(id: columns[0].id) == nil)
        recorder.equal("被拒绝的删除不改 revision", single.revision, beforeLastRemoval)
        recorder.equal("最后一列仍在", single.columns.count, 1)
        recorder.equal("按 id 取列位置", single.columnIndex(id: columns[0].id), 0)
    }

    // MARK: - Review board normalization

    /// The board fills empty column names when column management closes. One pass
    /// must advance the revision once, and must leave filled names alone.
    @MainActor
    private static func checkReviewNormalization(_ recorder: FlowRecorder) async {
        let image: CGImage
        do {
            image = try makeTableFixture()
        } catch {
            recorder.check("合成表格图可创建", false, "\(error)")
            return
        }

        let authorization = FlowTableAuthorizationFixture(authorized: true)
        let model = ReviewBoardModel(images: [image], onClose: {}, registry: authorization.registry)
        model.start()
        var waited = 0.0
        while waited < 20 {
            if model.status == .ready { break }
            if case .failed(let reason) = model.status {
                recorder.check("合成表格图被识别出列模板", false, "status failed: \(reason)")
                return
            }
            try? await Task.sleep(for: .milliseconds(100))
            waited += 0.1
        }
        guard let template = model.template else {
            recorder.check("合成表格图被识别出列模板", false, "no template after \(waited)s")
            return
        }
        recorder.check(
            "合成表格图被识别出至少两列",
            template.columns.count >= 2,
            "columns=\(template.columns.count) names=\(template.headerNames)"
        )

        guard let firstColumn = template.columns.first?.id else { return }
        let filledNames = Array(template.columns.dropFirst().map(\.name))
        model.renameColumn(firstColumn, name: "   ")
        guard let renamed = model.template?.columns.first?.name else {
            recorder.check("列名可暂时清空", false, "template disappeared")
            return
        }
        recorder.check(
            "列名可暂时清空（等待补名）",
            renamed.trimmingCharacters(in: .whitespaces).isEmpty,
            "name=\(renamed.debugDescription)"
        )

        let before = model.template?.revision ?? 0
        model.normalizeEmptyColumnNames()
        recorder.equal(
            "规范化一次只让 revision 前进 1",
            model.template?.revision ?? 0,
            before + 1
        )

        let normalized = model.template?.columns.first?.name ?? ""
        recorder.check(
            "空名被补成非空通用名",
            !normalized.trimmingCharacters(in: .whitespaces).isEmpty && normalized != renamed,
            "name=\(normalized.debugDescription)"
        )
        recorder.equal(
            "通用名按第一条列的编号生成",
            normalized,
            AppLocalization.string("Column %d", 1)
        )
        recorder.equal(
            "已填写的列名不被改写",
            Array((model.template?.columns ?? []).dropFirst().map(\.name)),
            filledNames
        )

        let settled = model.template?.revision ?? 0
        model.normalizeEmptyColumnNames()
        recorder.equal("没有空名时不再改 revision", model.template?.revision ?? 0, settled)
    }

    /// A white page with three header words and two rows of data.
    ///
    /// Drawn with CoreText into an in-memory bitmap: no window, no screen capture,
    /// no file. It exists so the board's own scan path can produce a template.
    static func makeTableFixture() throws -> CGImage {
        let width = 900
        let height = 300
        guard
            let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else { throw FlowCLIError.setup("cannot create the table fixture bitmap") }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))

        let font = CTFontCreateWithName("Helvetica" as CFString, 46, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            kCTFontAttributeName as NSAttributedString.Key: font,
            kCTForegroundColorAttributeName as NSAttributedString.Key: CGColor(
                red: 0,
                green: 0,
                blue: 0,
                alpha: 1
            ),
        ]
        let lines: [(text: String, origin: CGPoint)] = [
            ("Price", CGPoint(x: 40, y: 235)),
            ("Model", CGPoint(x: 350, y: 235)),
            ("Note", CGPoint(x: 660, y: 235)),
            ("5999", CGPoint(x: 40, y: 165)),
            ("A12", CGPoint(x: 350, y: 165)),
            ("ok", CGPoint(x: 660, y: 165)),
            ("4999", CGPoint(x: 40, y: 85)),
            ("A13", CGPoint(x: 350, y: 85)),
            ("ok", CGPoint(x: 660, y: 85)),
        ]
        for line in lines {
            let attributed = NSAttributedString(string: line.text, attributes: attributes)
            let ctLine = CTLineCreateWithAttributedString(attributed)
            context.textPosition = line.origin
            CTLineDraw(ctLine, context)
        }
        guard let image = context.makeImage() else {
            throw FlowCLIError.setup("cannot render the table fixture")
        }
        return image
    }
}
