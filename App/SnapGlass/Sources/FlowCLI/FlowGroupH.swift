import BarcodeCore
import CoreGraphics
import Foundation
import PlusAPI

/// Group H: capture-time context actions, consent switches and the direct table
/// review-board path. Pure logic and in-memory fixtures only; no screen, TCC or
/// network access.
enum FlowGroupH {
    @MainActor
    static func run(tempRoot: URL) async throws -> FlowGroupReport {
        let recorder = FlowRecorder(group: "h", title: "capture quick actions and preferences")
        checkPreferences(recorder)
        checkBuilder(recorder)
        checkTableClipboard(recorder)
        await checkReviewBoardPath(recorder)
        return recorder.report()
    }

    // MARK: - Preferences

    @MainActor
    private static func checkPreferences(_ recorder: FlowRecorder) {
        let defaults = FlowEphemeralDefaults()
        let prefs = FlowPreferences(defaults: defaults)

        recorder.check(
            "所有增强默认关闭",
            FlowFeature.allCases.allSatisfy { !prefs.isOn($0) }
        )
        recorder.check(
            "截图快捷操作已在本版提供且不再依赖 Lift",
            FlowFeature.suggestions.isOfferedInThisBuild
                && FlowFeature.suggestions.requirements.isEmpty
        )
        recorder.check(
            "按画面查找相似图片仍是不可开启的实验占位",
            !FlowFeature.visualIndex.isOfferedInThisBuild
        )
        recorder.check(
            "截图快捷操作可在未开启 Lift 时启用",
            prefs.set(.suggestions, to: true) && prefs.suggestions
        )

        let relaunched = FlowPreferences(defaults: defaults)
        recorder.check(
            "截图快捷操作偏好跨启动保留",
            relaunched.suggestions
        )
        recorder.check(
            "实验占位无法被写入为开启",
            !prefs.set(.visualIndex, to: true) && !prefs.isOn(.visualIndex)
        )
        recorder.check(
            "未配置云端时云端开关被拒绝",
            !prefs.set(.hostedText, to: true) && !prefs.isOn(.hostedText)
        )

        recorder.check(
            "Lift 及其子项不再向用户提供",
            [FlowFeature.lift, .reuse, .parts, .batch].allSatisfy { !$0.isOfferedInThisBuild }
        )
        recorder.check(
            "旧 Lift 偏好无法重新开启",
            !prefs.set(.lift, to: true) && !prefs.lift && !prefs.reuse
        )
        recorder.check(
            "旧临时组偏好也无法绕过下线",
            !prefs.set(.batch, to: true) && !prefs.isOn(.batch)
        )

        prefs.turnEverythingOff()
        recorder.check(
            "关闭全部增强不残留开关状态",
            FlowFeature.allCases.allSatisfy { !prefs.isOn($0) }
        )
    }

    // MARK: - Action builder

    @MainActor
    // swiftlint:disable:next function_body_length
    private static func checkBuilder(_ recorder: FlowRecorder) {
        let code = "验证码 481920，详见 https://example.com 或 help@example.com"
        let actions = CaptureContextActionBuilder.build(
            hasTable: false,
            ocrText: code,
            barcodePayloads: []
        )
        recorder.check(
            "验证码动作优先于链接与邮箱",
            actions.first?.kind == .copyVerificationCode("481920")
        )
        recorder.check(
            "同一截图最多内联三个动作",
            CaptureContextActionBuilder.maximumInlineActions == 3
                && actions.count == 3
        )

        let table = CaptureContextActionBuilder.build(
            hasTable: true,
            ocrText: "https://example.com",
            barcodePayloads: []
        )
        recorder.check(
            "检测到表格版式时排在最前且默认锁定标记透传",
            table.first?.kind == .reviewTable && table.first?.isLocked == true
        )

        let lockedTableWithText = CaptureContextActionBuilder.build(
            hasTable: true,
            ocrText: "A paragraph worth copying from a screenshot.",
            barcodePayloads: []
        )
        recorder.check(
            "锁定表格占用列表时仍显式提供免费 Copy Text",
            lockedTableWithText.first?.kind == .reviewTable
                && lockedTableWithText.first?.isLocked == true
                && lockedTableWithText.contains {
                    if case .copyRecognizedText("A paragraph worth copying from a screenshot.") = $0.kind {
                        return !$0.isLocked
                    }
                    return false
                }
                && lockedTableWithText.count == 2
        )
        let authorizedTableWithText = CaptureContextActionBuilder.build(
            hasTable: true,
            ocrText: "A paragraph worth copying from a screenshot.",
            barcodePayloads: [],
            tableAvailable: true
        )
        recorder.check(
            "授权表格动作不锁定且不额外插入复制文字",
            authorizedTableWithText.first?.kind == .reviewTable
                && authorizedTableWithText.first?.isLocked == false
                && authorizedTableWithText.count == 1
        )

        let presenceRow = TableRowGroup(
            index: 0,
            rect: CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.1),
            cells: [
                TableTextLine(
                    text: "Price",
                    rect: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.1),
                    confidence: 99
                ),
                TableTextLine(
                    text: "Model",
                    rect: CGRect(x: 0.5, y: 0.1, width: 0.2, height: 0.1),
                    confidence: 99
                ),
            ]
        )
        recorder.check(
            "表格存在性使用纯布尔 helper 且空输入为假",
            TableLayout.hasTableLayout(from: [presenceRow])
                && !TableLayout.hasTableLayout(from: [])
        )

        let barcodeURL = "https://example.com"
        let barcode = CaptureContextActionBuilder.build(
            hasTable: false,
            ocrText: "链接：\(barcodeURL)",
            barcodePayloads: [.classify(barcodeURL, type: .qr)]
        )
        let linkCount = barcode.filter { action in
            switch action.kind {
            case .openURL, .openBarcodeURL: true
            default: false
            }
        }.count
        recorder.equal(
            "二维码链接与 OCR 链接去重",
            linkCount,
            1
        )

        let barcodeText = CaptureContextActionBuilder.build(
            hasTable: false,
            ocrText: "",
            barcodePayloads: [.classify("plain payload", type: .qr)]
        )
        recorder.check(
            "普通条码载荷只生成复制动作",
            barcodeText.count == 1 && barcodeText.first?.kind == .copyBarcodePayload("plain payload")
        )

        let contextual = CaptureContextActionBuilder.build(
            hasTable: false,
            ocrText: "OTP 4821 expires in 5 minutes",
            barcodePayloads: []
        )
        recorder.check(
            "上下文中的四位验证码可识别",
            contextual.first?.kind == .copyVerificationCode("4821")
        )

        let text = CaptureContextActionBuilder.build(
            hasTable: false,
            ocrText: "A paragraph worth copying from a screenshot.",
            barcodePayloads: []
        )
        recorder.check(
            "没有高优先级动作时提供复制文字兜底",
            text.count == 1 && text.first?.kind == .copyRecognizedText("A paragraph worth copying from a screenshot.")
        )
        recorder.check(
            "空内容或过短文字不显示任何额外动作",
            CaptureContextActionBuilder.build(hasTable: false, ocrText: "  ", barcodePayloads: []).isEmpty
                && CaptureContextActionBuilder.build(hasTable: false, ocrText: "OK", barcodePayloads: []).isEmpty
        )
        recorder.check(
            "动作 id、标题和图标完整且不重复",
            actions.count == Set(actions.map(\.id)).count
                && actions.allSatisfy { !$0.titleKey.isEmpty && !$0.symbolName.isEmpty }
        )

        let fixture = FlowTableAuthorizationFixture(authorized: true)
        let authorizedActions = CaptureContextActionBuilder.build(
            hasTable: true,
            ocrText: "https://example.com",
            barcodePayloads: [.classify("https://example.com", type: .qr)],
            tableAvailable: true
        )
        let lockedActions = CaptureContextActionBuilder.refreshedForTableAvailability(
            authorizedActions,
            tableAvailable: false
        )
        recorder.check(
            "授权转锁定只刷新表格动作元数据并保留其他动作",
            lockedActions.first?.kind == .reviewTable
                && lockedActions.first?.isLocked == true
                && lockedActions.first?.displaySymbolName == "lock.fill"
                && lockedActions.count == authorizedActions.count
                && lockedActions.dropFirst().map(\.id) == authorizedActions.dropFirst().map(\.id)
        )
        let unlockedActions = CaptureContextActionBuilder.refreshedForTableAvailability(
            lockedActions,
            tableAvailable: true
        )
        recorder.check(
            "锁定转授权刷新回解锁元数据",
            unlockedActions.first?.isLocked == false
                && unlockedActions.first?.displaySymbolName == "tablecells"
        )

        fixture.setAuthorized(false, reason: .subscriptionInactive)
        let liveLocked = TableAutomationGate(registry: fixture.registry).isAuthorized
        recorder.check(
            "实时锁定动作执行拒绝并显示锁定视图",
            !liveLocked
                && TableAutomationExecutionDecision.reviewTable(authorized: liveLocked)
                    == .showLockedView
        )
        fixture.setAuthorized(true)
        let liveUnlocked = TableAutomationGate(registry: fixture.registry).isAuthorized
        recorder.check(
            "实时解锁后陈旧锁定动作也可打开表格",
            liveUnlocked
                && TableAutomationExecutionDecision.reviewTable(authorized: liveUnlocked)
                    == .openTable
        )
    }

    // MARK: - Table clipboard formats

    private static func checkTableClipboard(_ recorder: FlowRecorder) {
        let columns = [
            TableColumn(name: "A&B", kind: .text, band: .init(start: 0.1, end: 0.5)),
            TableColumn(name: "Value", kind: .text, band: .init(start: 0.55, end: 0.9)),
        ]
        let row = [
            TableCellEvidence(
                memberIndex: 0,
                memberRevision: 1,
                rect: CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.1),
                original: "<x>&'\"",
                state: .text,
                confidence: 99
            ),
            TableCellEvidence(
                memberIndex: 0,
                memberRevision: 1,
                rect: CGRect(x: 0.55, y: 0.2, width: 0.3, height: 0.1),
                original: "=1+1",
                state: .text,
                confidence: 99
            ),
        ]
        let html = TableTransfer.html(
            columns: columns,
            rows: [row],
            strict: false,
            includeSource: false
        )
        recorder.check(
            "HTML 表格使用语义结构并转义单元格字符",
            html.contains("<table") && html.contains("<thead>")
                && html.contains("<th>A&amp;B</th>")
                && html.contains("<td>&lt;x&gt;&amp;&#39;&quot;</td>")
        )
        let tsv = TableTransfer.tsv(
            columns: columns,
            rows: [row],
            strict: false,
            includeSource: false
        )
        recorder.check(
            "TSV 作为纯文本降级仍存在且制表符分隔",
            tsv.text.components(separatedBy: "\n").count == 2
                && tsv.text.contains("\t") && tsv.text.contains("A&B")
        )
    }

    // MARK: - Direct table review board

    @MainActor
    private static func checkReviewBoardPath(_ recorder: FlowRecorder) async {
        let image: CGImage
        do {
            image = try FlowGroupC.makeTableFixture()
        } catch {
            recorder.check("合成表格图可创建", false, "\(error)")
            return
        }

        let lockedRegistry = PlusCapabilityRegistry()
        let locked = ReviewBoardModel(images: [image], onClose: {}, onEnd: nil, registry: lockedRegistry)
        locked.start()
        try? await Task.sleep(for: .milliseconds(150))
        recorder.check(
            "公开构建直达核对板默认锁定不扫描",
            locked.status == .locked && locked.template == nil && locked.makePayload() == nil
        )

        let authorization = FlowTableAuthorizationFixture(authorized: true)
        let direct = ReviewBoardModel(
            images: [image],
            onClose: {},
            onEnd: nil,
            registry: authorization.registry
        )
        recorder.check(
            "截图直达核对板不显示临时组结束入口",
            !direct.canEndGroup
        )
        direct.start()
        let ready = await FlowTableWait.forReady(direct, timeout: 20)
        if !ready {
            recorder.check("截图直达核对板可识别表格", false, "status=\(direct.status)")
            return
        }
        recorder.check(
            "截图直达核对板可识别出至少两列",
            (direct.template?.columns.count ?? 0) >= 2,
            "columns=\(direct.template?.columns.count ?? 0)"
        )
    }
}
