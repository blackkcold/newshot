// swiftlint:disable file_length type_body_length
import AnnotationCore
import AppKit
import BarcodeCore
import CoreGraphics
import Foundation

/// Group I: capture dock layout and pointer policy, quick annotations,
/// inline table projection/copy, real table recognition and editor chrome.
/// Pure logic and in-memory fixtures only; no screen, TCC or network access.
enum FlowGroupI {
    @MainActor
    static func run(tempRoot: URL) async throws -> FlowGroupReport {
        let recorder = FlowRecorder(group: "i", title: "capture dock, annotations and inline table")
        checkQuickAnnotation(recorder)
        checkChromeLayout(recorder)
        checkPointerPolicy(recorder)
        checkEditorAndScan(recorder)
        checkTableProjection(recorder)
        await checkTableRecognition(recorder, tempRoot: tempRoot)
        return recorder.report()
    }

    // MARK: - Quick annotations

    @MainActor
    // swiftlint:disable:next function_body_length
    private static func checkQuickAnnotation(_ recorder: FlowRecorder) {
        let selection = CGRect(x: 100, y: 50, width: 200, height: 100)
        let point = QuickAnnotationGeometry.normalizedPoint(CGPoint(x: 200, y: 100), in: selection)
        recorder.check("标注坐标归一化到选区", abs(point.x - 0.5) < 1e-6 && abs(point.y - 0.5) < 1e-6)
        let clamped = QuickAnnotationGeometry.normalizedPoint(CGPoint(x: 50, y: 500), in: selection)
        recorder.check("标注坐标会夹取到 0...1", clamped == CGPoint(x: 0, y: 1))
        let rect = QuickAnnotationGeometry.normalizedRect(
            from: CGPoint(x: 0.8, y: 0.7),
            to: CGPoint(x: 0.2, y: 0.1)
        )
        recorder.check(
            "反向拖拽归一化矩形",
            abs(rect.minX - 0.2) < 1e-6 && abs(rect.minY - 0.1) < 1e-6
                && abs(rect.width - 0.6) < 1e-6 && abs(rect.height - 0.6) < 1e-6
        )

        let color = CGColor(red: 0.9, green: 0.2, blue: 0.2, alpha: 1)
        let start = CGPoint(x: 0.1, y: 0.2)
        let current = CGPoint(x: 0.8, y: 0.7)
        let arrow = QuickAnnotationGeometry.makeNode(
            tool: .arrow, color: color, lineWidth: 4, start: start, current: current
        )
        recorder.check(
            "箭头节点带实心箭头与两点",
            arrow?.tool == .arrow && arrow?.arrowStyle == .filled && arrow?.points == [start, current]
        )
        let rectNode = QuickAnnotationGeometry.makeNode(
            tool: .rect, color: color, lineWidth: 4, start: start, current: current
        )
        recorder.check("矩形节点使用 AnnotationCore schema", rectNode?.tool == .rect && rectNode?.points == [start, current])
        let ellipse = QuickAnnotationGeometry.makeNode(
            tool: .ellipse, color: color, lineWidth: 4, start: start, current: current
        )
        let ellipsePoints = ellipse?.points ?? []
        let ellipseClosed =
            ellipsePoints.count == 41
            && abs((ellipsePoints.first?.x ?? 99) - (ellipsePoints.last?.x ?? -99)) < 1e-6
            && abs((ellipsePoints.first?.y ?? 99) - (ellipsePoints.last?.y ?? -99)) < 1e-6
        recorder.check(
            "椭圆编码为闭合 pen 节点",
            ellipse?.tool == .pen && ellipseClosed
        )
        var penState = QuickAnnotationState()
        penState.tool = .pen
        let penStart = CGPoint(x: 0.2, y: 0.2)
        let penDrag = [CGPoint(x: 0.2, y: 0.2), CGPoint(x: 0.4, y: 0.3)]
        let pen = QuickAnnotationGeometry.makeNode(
            tool: .pen,
            color: color,
            lineWidth: 4,
            start: penStart,
            current: CGPoint(x: 0.6, y: 0.5),
            dragPoints: penDrag
        )
        recorder.check(
            "画笔节点保留拖拽轨迹并追加当前点",
            pen?.tool == .pen && pen?.points.count == 3 && pen?.points.last == CGPoint(x: 0.6, y: 0.5)
        )
        let highlight = QuickAnnotationGeometry.makeNode(
            tool: .highlight, color: color, lineWidth: 4, start: start, current: current
        )
        let highlightRect = highlight?.normalizedRect ?? .zero
        let highlightOpacity = highlight?.opacity ?? 0
        recorder.check(
            "高亮节点使用归一化矩形与半透明",
            highlight?.tool == .highlight
                && abs(highlightRect.minX - 0.1) < 1e-6
                && abs(highlightRect.minY - 0.2) < 1e-6
                && abs(highlightRect.width - 0.7) < 1e-6
                && abs(highlightRect.height - 0.5) < 1e-6
                && abs(highlightOpacity - 0.35) < 1e-6
        )
        let text = AnnotationNode(
            tool: .text,
            color: color,
            lineWidth: 4,
            opacity: 1,
            points: [start],
            text: "hello",
            fontName: "Helvetica",
            fontSize: 14,
            textAlignment: .leading,
            normalizedRect: .zero
        )
        recorder.check("文本节点有意义几何", QuickAnnotationGeometry.hasMeaningfulGeometry(text))
        let tiny = QuickAnnotationGeometry.makeNode(
            tool: .arrow,
            color: color,
            lineWidth: 4,
            start: start,
            current: CGPoint(x: 0.1001, y: 0.2001)
        )
        recorder.check("极小拖动不会生成有效图形", tiny.map { !QuickAnnotationGeometry.hasMeaningfulGeometry($0) } ?? true)

        guard let arrow, let rectNode, let ellipse, let highlight else {
            recorder.check("快速标注节点生成成功", false)
            return
        }
        var state = QuickAnnotationState()
        state.commit(arrow)
        state.commit(rectNode)
        recorder.check("撤销栈记录提交", state.canUndo && state.nodes.count == 2)
        state.undo()
        recorder.check("撤销恢复上一步", state.nodes.count == 1 && state.canRedo)
        state.redo()
        recorder.check("重做恢复节点", state.nodes.count == 2 && !state.canRedo)
        state.undo()
        state.commit(ellipse)
        recorder.check("新提交清空重做栈", !state.canRedo && state.nodes.count == 2)
        let originalColorIndex = state.colorIndex
        state.cycleColor()
        state.cycleWidth()
        recorder.check("颜色与粗细循环切换", state.colorIndex != originalColorIndex && state.widthTitle == "L")

        var limitState = QuickAnnotationState()
        for _ in 0...QuickAnnotationState.undoLimit + 2 {
            limitState.commit(arrow)
        }
        recorder.check(
            "撤销栈上限为 %d",
            limitState.undoStack.count == QuickAnnotationState.undoLimit,
            "count=\(limitState.undoStack.count)"
        )

        let scaled = QuickAnnotationGeometry.scaled(
            [arrow],
            from: CGSize(width: 100, height: 50),
            to: CGSize(width: 200, height: 100)
        )
        recorder.check("标注缩放按像素比例调整线宽", abs((scaled.first?.lineWidth ?? 0) - 8) < 1e-6)
        let nonUniform = QuickAnnotationGeometry.scaled(
            [arrow],
            from: CGSize(width: 100, height: 100),
            to: CGSize(width: 200, height: 100)
        )
        recorder.check(
            "非等比缩放按平均比例调整线宽",
            abs((nonUniform.first?.lineWidth ?? 0) - 6) < 1e-6
        )

        // Rendering onto the same image proves the quick-annotation schema is
        // accepted by the real AnnotationCore renderer without changing size.
        guard let base = FlowTestImages.make(width: 240, height: 140, tint: 0x30) else {
            recorder.check("标注渲染测试图可创建", false)
            return
        }
        var document = AnnotationDocument(baseImage: base)
        document.nodes = [arrow, rectNode, ellipse, highlight]
        do {
            let rendered = try Renderer().render(document)
            let before = rgbaData(base)
            let after = rgbaData(rendered)
            recorder.check(
                "AnnotationCore 可渲染快速标注且保持尺寸",
                rendered.width == base.width && rendered.height == base.height
            )
            recorder.check(
                "快速标注合成后像素发生变化且原图不被改写",
                before != nil && after != nil && before != after && rgbaData(base) == before
            )
        } catch {
            recorder.check("AnnotationCore 可渲染快速标注", false, "\(error)")
        }
    }

    // MARK: - Chrome layout

    // swiftlint:disable:next function_body_length
    private static func checkChromeLayout(_ recorder: FlowRecorder) {
        let bounds = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let safe = bounds.insetBy(dx: 8, dy: 8)
        let selections: [(String, CGSize)] = [
            ("60×40", CGSize(width: 60, height: 40)),
            ("100×80", CGSize(width: 100, height: 80)),
            ("160×90", CGSize(width: 160, height: 90)),
            ("260×140", CGSize(width: 260, height: 140)),
            ("420×240", CGSize(width: 420, height: 240)),
        ]
        let dockSizes = [
            ("折叠", CGSize(width: 400, height: 44)),
            ("展开", CGSize(width: 520, height: 88)),
        ]
        var cleanLayout = true
        var cleanBarcode = true
        var detail = ""
        for (selectionName, selectionSize) in selections {
            let selection = CGRect(
                x: bounds.midX - selectionSize.width / 2,
                y: bounds.midY - selectionSize.height / 2,
                width: selectionSize.width,
                height: selectionSize.height
            )
            for (dockName, dockSize) in dockSizes {
                let result = CaptureChromeLayout.resolve(
                    CaptureChromeLayoutInput(
                        bounds: bounds,
                        selection: selection,
                        dockSize: dockSize,
                        barcodeSize: CGSize(width: 360, height: 160)
                    )
                )
                let insideDock = safe.insetBy(dx: -0.01, dy: -0.01).contains(result.dockFrame)
                if !insideDock || result.dockOverlapsSelection || result.dockCompact {
                    cleanLayout = false
                    detail =
                        "\(selectionName)/\(dockName)/dock=\(result.dockFrame)"
                        + " compact=\(result.dockCompact)"
                        + " overlap=\(result.dockOverlapsSelection)"
                }
                if let barcode = result.barcodeFrame {
                    let insideBarcode = safe.insetBy(dx: -0.01, dy: -0.01).contains(barcode)
                    if !insideBarcode || result.barcodeOverlapsDock || result.barcodeOverlapsSelection {
                        cleanBarcode = false
                        detail =
                            "\(selectionName)/\(dockName)/barcode=\(barcode)"
                            + " overlapDock=\(result.barcodeOverlapsDock)"
                            + " overlapSelection=\(result.barcodeOverlapsSelection)"
                    }
                } else {
                    cleanBarcode = false
                    detail = "\(selectionName)/\(dockName)/no barcode frame"
                }
            }
        }
        recorder.check("小选区到常规选区的 Dock 都在安全区内且不压选区", cleanLayout, detail)
        recorder.check("条码结果面板与 Dock、选区都不重叠", cleanBarcode, detail)

        let nearBottom = CGRect(x: 30, y: 20, width: 160, height: 70)
        let aboveResult = CaptureChromeLayout.resolve(
            CaptureChromeLayoutInput(
                bounds: bounds,
                selection: nearBottom,
                dockSize: CGSize(width: 400, height: 44)
            )
        )
        recorder.check(
            "贴近底部的小选区会把 Dock 翻到上方",
            aboveResult.dockSide == .above && !aboveResult.dockOverlapsSelection
                && safe.contains(aboveResult.dockFrame)
        )
        let nearTop = CGRect(x: 30, y: 810, width: 160, height: 70)
        let belowResult = CaptureChromeLayout.resolve(
            CaptureChromeLayoutInput(
                bounds: bounds,
                selection: nearTop,
                dockSize: CGSize(width: 400, height: 44)
            )
        )
        recorder.check(
            "贴近顶部的小选区会把 Dock 放到下方",
            belowResult.dockSide == .below && !belowResult.dockOverlapsSelection
        )
        let narrow = CaptureChromeLayout.resolve(
            CaptureChromeLayoutInput(
                bounds: CGRect(x: 0, y: 0, width: 320, height: 500),
                selection: CGRect(x: 90, y: 200, width: 140, height: 70),
                dockSize: CGSize(width: 500, height: 44)
            )
        )
        recorder.check(
            "超宽窗口切换紧凑模式并夹取到安全区",
            narrow.dockCompact
                && narrow.dockFrame.width <= 304.01
                && narrow.dockFrame.minX >= 8 - 0.01
                && narrow.dockFrame.maxX <= 312 + 0.01
        )

        let inlinePlacement = InlineTablePanelPlacement.resolve(
            InlineTablePanelPlacement.Input(
                anchorRect: CGRect(x: 200, y: 700, width: 300, height: 120),
                visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 900)
            )
        )
        recorder.check(
            "表格卡片在原截图位置附近展开并保持最小尺寸",
            inlinePlacement.frame.width >= 500
                && inlinePlacement.frame.height >= 310
                && inlinePlacement.frame.maxX <= 1440 - 16 + 0.01
                && inlinePlacement.frame.maxY <= 900 - 16 + 0.01
        )
        let edgePlacement = InlineTablePanelPlacement.resolve(
            InlineTablePanelPlacement.Input(
                anchorRect: CGRect(x: 1350, y: 20, width: 80, height: 40),
                visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 900)
            )
        )
        recorder.check(
            "贴边表格卡片会夹取回可见区域",
            edgePlacement.frame.minX >= 16 - 0.01
                && edgePlacement.frame.minY >= 16 - 0.01
                && edgePlacement.frame.maxX <= 1440 - 16 + 0.01
                && edgePlacement.frame.maxY <= 900 - 16 + 0.01
        )
    }

    // MARK: - Pointer policy

    private static func checkPointerPolicy(_ recorder: FlowRecorder) {
        let bounds = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let selection = CGRect(x: 200, y: 300, width: 300, height: 150)
        let dock = CGRect(x: 180, y: 240, width: 340, height: 44)
        let barcode = CGRect(x: 180, y: 140, width: 340, height: 80)
        let policy = CaptureOverlayPointerPolicy(
            bounds: bounds,
            selection: selection,
            chromeFrames: [dock, barcode],
            isMarkupTool: false
        )
        let overDock = policy.decision(at: CGPoint(x: dock.midX, y: dock.midY))
        recorder.check(
            "指针在 Dock 上：箭头、不画十字、不画取色标签、不起新选区",
            overDock.zone == .chrome && overDock.cursor == .arrow
                && !overDock.drawsCrosshair && !overDock.drawsColorLabel
                && !overDock.allowsNewSelection && !overDock.highlightsHandle
        )
        let overBarcode = policy.decision(at: CGPoint(x: barcode.midX, y: barcode.midY))
        recorder.check("指针在条码面板上同样视为 chrome", overBarcode.zone == .chrome && overBarcode.cursor == .arrow)
        let insideSelection = policy.decision(at: CGPoint(x: 250, y: 350))
        recorder.check(
            "指针在选区内保持可操作语义",
            insideSelection.zone == .selection && insideSelection.cursor == .openHand
                && insideSelection.drawsCrosshair && insideSelection.drawsColorLabel
                && insideSelection.allowsNewSelection
        )
        let markupPolicy = CaptureOverlayPointerPolicy(
            bounds: bounds,
            selection: selection,
            chromeFrames: [dock],
            isMarkupTool: true
        )
        recorder.check(
            "标注工具下选区内部是十字光标",
            markupPolicy.decision(at: CGPoint(x: 250, y: 350)).cursor == .crosshair
        )
        let handleDecision = policy.decision(at: CGPoint(x: 250, y: 350), handleHit: true)
        recorder.check(
            "手柄命中优先于选区内部",
            handleDecision.zone == .selectionHandle && handleDecision.highlightsHandle
                && handleDecision.cursor == .resize && !handleDecision.drawsCrosshair
        )
        let outside = policy.decision(at: CGPoint(x: 50, y: 50))
        recorder.check(
            "选区外允许重新框选",
            outside.zone == .outside && outside.cursor == .crosshair
                && outside.drawsCrosshair && outside.allowsNewSelection
        )
        let overlappingPolicy = CaptureOverlayPointerPolicy(
            bounds: bounds,
            selection: selection,
            chromeFrames: [CGRect(x: 200, y: 300, width: 100, height: 40)],
            isMarkupTool: true
        )
        let overlap = overlappingPolicy.decision(at: CGPoint(x: 240, y: 320))
        recorder.check(
            "chrome 覆盖选区时指针策略始终优先 chrome",
            overlap.zone == .chrome && !overlap.drawsCrosshair && overlap.cursor == .arrow
        )
        recorder.check(
            "chrome 矩形命中判断正确",
            policy.isChrome(at: CGPoint(x: dock.midX, y: dock.midY))
                && !policy.isChrome(at: CGPoint(x: 400, y: 500)))
    }

    // MARK: - Editor / automatic scan

    private static func checkEditorAndScan(_ recorder: FlowRecorder) {
        recorder.check(
            "检查器仅在固定、选中节点、非选择工具或输入文字时出现",
            EditorInspectorRule.shouldShow(
                isPinned: false, hasSelectedNode: false, isSelectTool: true, isEnteringText: false
            ) == false
                && EditorInspectorRule.shouldShow(
                    isPinned: true, hasSelectedNode: false, isSelectTool: true, isEnteringText: false
                )
                && EditorInspectorRule.shouldShow(
                    isPinned: false, hasSelectedNode: false, isSelectTool: false, isEnteringText: false
                )
                && EditorInspectorRule.shouldShow(
                    isPinned: false, hasSelectedNode: false, isSelectTool: true, isEnteringText: true
                )
                && EditorInspectorRule.shouldShow(
                    isPinned: false, hasSelectedNode: true, isSelectTool: true, isEnteringText: false
                )
        )

        let url = "https://example.com/scan"
        let actions = CaptureContextActionBuilder.build(
            hasTable: false,
            ocrText: "",
            barcodePayloads: [.classify(url, type: .qr)]
        )
        let hasOpen = actions.contains { action in
            if case .openBarcodeURL(let found) = action.kind { return found.absoluteString == url }
            return false
        }
        let hasCopy = actions.contains { action in
            if case .copyBarcodePayload(let text) = action.kind { return text == url }
            return false
        }
        let exampleURL = URL(string: url)
        let firstKind = actions.first?.kind
        let firstIsOpen =
            if let exampleURL, case .openBarcodeURL(let found) = firstKind {
                found == exampleURL
            } else {
                false
            }
        recorder.check(
            "二维码自动识别同时产出打开链接与复制内容动作",
            hasOpen && hasCopy && firstIsOpen
        )
        let mixed = CaptureContextActionBuilder.build(
            hasTable: true,
            ocrText: "验证码 123456",
            barcodePayloads: [.classify("plain", type: .qr)],
            tableAvailable: true
        )
        recorder.check(
            "自动识别合并表格/验证码/条码结果并保持优先级",
            mixed.first?.kind == .reviewTable
                && mixed.first?.isLocked == false
                && mixed.contains {
                    if case .copyBarcodePayload("plain") = $0.kind { return true } else { return false }
                }
                && mixed.count <= CaptureContextActionBuilder.maximumInlineActions + 1
        )
        let lockedMixed = CaptureContextActionBuilder.build(
            hasTable: true,
            ocrText: "A paragraph worth copying from a screenshot.",
            barcodePayloads: [.classify("plain", type: .qr)]
        )
        recorder.check(
            "锁定表格动作仍保留免费复制文字",
            lockedMixed.first?.kind == .reviewTable
                && lockedMixed.first?.isLocked == true
                && lockedMixed.contains {
                    if case .copyRecognizedText = $0.kind { return true } else { return false }
                }
        )
    }

    // MARK: - Table projection / copy

    @MainActor
    // swiftlint:disable:next function_body_length
    private static func checkTableProjection(_ recorder: FlowRecorder) {
        let columns = [
            TableColumn(name: "Price", kind: .number(unit: "元"), band: TableColumnBand(start: 0.05, end: 0.35)),
            TableColumn(name: "Model", kind: .text, band: TableColumnBand(start: 0.4, end: 0.65)),
            TableColumn(name: "Note", kind: .text, band: TableColumnBand(start: 0.7, end: 0.95)),
        ]
        let valueCell = TableCellEvidence(
            memberIndex: 1,
            memberRevision: 2,
            rect: CGRect(x: 0.05, y: 0.3, width: 0.2, height: 0.08),
            original: "5999",
            state: .value(Decimal(5999)),
            confidence: 98
        )
        let convertedCell = TableCellEvidence(
            memberIndex: 1,
            memberRevision: 2,
            rect: CGRect(x: 0.05, y: 0.45, width: 0.2, height: 0.08),
            original: "720 min",
            state: .converted(
                value: Decimal(12),
                from: Decimal(720),
                operand: Decimal(60),
                fromUnit: "min",
                toUnit: "h",
                operation: .divide
            ),
            confidence: 95
        )
        let mergedCell = TableCellEvidence(
            memberIndex: 1,
            memberRevision: 2,
            rect: CGRect(x: 0.4, y: 0.3, width: 0.2, height: 0.08),
            original: "A12",
            state: .needsReview(.mergedCell),
            confidence: 90
        )
        let missingCell = TableCellEvidence(
            memberIndex: 1,
            memberRevision: 2,
            rect: CGRect(x: 0.7, y: 0.3, width: 0.2, height: 0.08),
            original: "",
            state: .missing,
            confidence: 0
        )
        let textCell = TableCellEvidence(
            memberIndex: 1,
            memberRevision: 2,
            rect: CGRect(x: 0.4, y: 0.45, width: 0.2, height: 0.08),
            original: "<x>&'\"",
            state: .text,
            confidence: 97
        )
        let formulaCell = TableCellEvidence(
            memberIndex: 1,
            memberRevision: 2,
            rect: CGRect(x: 0.7, y: 0.45, width: 0.2, height: 0.08),
            original: "=1+1",
            state: .text,
            confidence: 97
        )
        let rows = [
            TableReviewRow(
                id: UUID(),
                memberIndex: 1,
                rowRect: CGRect(x: 0.05, y: 0.3, width: 0.9, height: 0.08),
                cells: [valueCell, mergedCell, missingCell]
            ),
            TableReviewRow(
                id: UUID(),
                memberIndex: 1,
                rowRect: CGRect(x: 0.05, y: 0.45, width: 0.9, height: 0.08),
                cells: [convertedCell, textCell, formulaCell]
            ),
        ]
        guard
            let snapshot = TableEditorProjection.snapshot(
                columns: columns,
                rows: rows,
                unresolvedCount: nil,
                isStrict: true,
                includeSource: true
            )
        else {
            recorder.check("表格展示投影可生成", false)
            return
        }
        recorder.check("表格投影列数与模型一致", snapshot.columnCount == 3 && snapshot.rowCount == 2)
        recorder.check(
            "表格投影来源编号使用 memberIndex + 1",
            snapshot.rows.allSatisfy { $0.sourceNumber == 2 && $0.memberIndex == 1 }
        )
        recorder.check(
            "表格投影保留格式化值、换算展示与原始编辑文本",
            snapshot.cell(atRow: 0, column: 0)?.displayText == "5999"
                && snapshot.cell(atRow: 1, column: 0)?.displayText.contains("12 h") == true
                && snapshot.cell(atRow: 1, column: 0)?.editText == "720 min"
        )
        recorder.check(
            "缺失格显示破折号且疑点格保留 issue",
            snapshot.cell(atRow: 0, column: 2)?.displayText == "—"
                && snapshot.cell(atRow: 0, column: 2)?.isMissing == true
                && snapshot.cell(atRow: 0, column: 1)?.issue == .mergedCell
                && snapshot.cell(atRow: 1, column: 0)?.isConverted == true
        )
        recorder.check(
            "表格投影疑点数覆盖缺失格与疑点格",
            snapshot.unresolvedCount == 2,
            "unresolved=\(snapshot.unresolvedCount)"
        )
        recorder.check(
            "表格列宽在 88...220 且表头/数据共享同一宽度",
            snapshot.columns.allSatisfy {
                $0.width >= TableGridLayout.minimumColumnWidth
                    && $0.width <= TableGridLayout.maximumColumnWidth
            }
        )
        recorder.check(
            "CJK 列宽计算比 ASCII 宽",
            TableGridLayout.displayUnits("价格") == 4
                && TableGridLayout.columnWidth(header: "价格", unitSymbol: nil, cellTexts: [])
                    >= TableGridLayout.columnWidth(header: "A", unitSymbol: nil, cellTexts: [])
        )

        let allRows = [[valueCell, mergedCell, missingCell], [convertedCell, textCell, formulaCell]]
        let payload = TableTransfer.payload(
            columns: columns,
            rows: allRows,
            strict: true,
            includeSource: true
        )
        let sourceHeader = AppLocalization.string("Source")
        recorder.check(
            "表格复制同时生成 HTML 语义表格与 TSV",
            payload.html.contains("<table") && payload.html.contains("<thead>")
                && payload.tsv.text.contains("\t") && payload.tsv.text.contains(sourceHeader)
        )
        recorder.check(
            "严格模式 HTML 与 TSV 一致留空未确认/缺失格并保留行",
            payload.tsv.rowCount == 2 && payload.tsv.columnCount == 4
                && payload.tsv.emptyCells == 2
                && payload.html.contains("<td></td>")
                && payload.tsv.warnings.contains(.unverifiedCells(1))
        )
        recorder.check(
            "HTML 对单元格字符转义，公式前缀在 HTML 也被保护",
            payload.html.contains("&lt;x&gt;&amp;&#39;&quot;")
                && payload.html.contains("&#39;=1+1")
                && !payload.html.contains("<x>")
        )
        let loose = TableTransfer.payload(
            columns: columns,
            rows: allRows,
            strict: false,
            includeSource: true
        )
        recorder.check(
            "非严格模式保留待确认值，HTML 与 TSV 同源",
            loose.tsv.text.contains("A12") && loose.html.contains("A12")
                && loose.tsv.warnings.contains(.formulaEscaped(1))
        )
        let noSource = TableTransfer.payload(
            columns: columns,
            rows: allRows,
            strict: false,
            includeSource: false
        )
        recorder.check(
            "Include source 关闭时 HTML 与 TSV 都不带来源列",
            noSource.tsv.columnCount == 3
                && !noSource.tsv.text.hasPrefix(sourceHeader)
                && !noSource.html.contains("<th>\(sourceHeader)</th>")
        )

        // Named private pasteboard: verify both pasteboard flavors without
        // touching the user's real clipboard.
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("SnapGlassFlowCLI-\(UUID().uuidString)"))
        let wrote = TableTransfer.copy(payload, pasteboard: pasteboard)
        let types = pasteboard.types ?? []
        let readBack = pasteboard.string(forType: .string)
        let htmlBack = pasteboard.data(forType: .html).flatMap { String(data: $0, encoding: .utf8) }
        recorder.check(
            "剪贴板同时写入 HTML 与 UTF-8 纯文本 flavor",
            wrote && types.contains(.html) && types.contains(.string)
        )
        recorder.check(
            "私有粘贴板读回内容与载荷一致",
            readBack == payload.tsv.text && htmlBack == payload.html
        )
        pasteboard.clearContents()

        let range = TableEditorSelection.clampedRange(
            anchorRow: 1,
            anchorColumn: 2,
            focusRow: 0,
            focusColumn: 1,
            rowCount: 2,
            columnCount: 3
        )
        let slice = range.map {
            TableEditorSelection.slice(
                columns: columns,
                rows: allRows,
                rowRange: $0.rows,
                columnRange: $0.columns
            )
        }
        recorder.check(
            "范围选区反向拖拽会夹取并切出对应子矩阵",
            range?.rows == 0...1 && range?.columns == 1...2
                && slice?.columns.count == 2
                && slice?.rows.count == 2
                && slice?.rows[0][0].original == "A12"
        )
        let clamped = TableEditorSelection.clampedRange(
            anchorRow: 9, anchorColumn: 9, focusRow: 8, focusColumn: 8, rowCount: 2, columnCount: 3
        )
        recorder.check(
            "越界选区夹取到合法范围",
            clamped?.rows == 1...1 && clamped?.columns == 2...2
        )
        recorder.check(
            "空表不会产生选区",
            TableEditorSelection.clampedRange(
                anchorRow: 0, anchorColumn: 0, focusRow: 0, focusColumn: 0, rowCount: 0, columnCount: 0
            ) == nil
        )
    }

    // MARK: - Real table recognition

    @MainActor
    // swiftlint:disable:next function_body_length
    private static func checkTableRecognition(_ recorder: FlowRecorder, tempRoot: URL) async {
        // Pure TableLayout checks: unmatched rows are preserved and a title/meta
        // row that includes a number does not steal the header.
        let headerY = 0.10
        let dataY = 0.30
        let unmatchedY = 0.50
        // swiftlint:disable:next identifier_name
        func cell(_ text: String, x: CGFloat, y: CGFloat, width: CGFloat = 0.2) -> TableTextLine {
            TableTextLine(
                text: text,
                rect: CGRect(x: x, y: y, width: width, height: 0.06),
                confidence: 98
            )
        }
        let titleRow = TableRowGroup(
            index: 0,
            rect: CGRect(x: 0.1, y: 0.02, width: 0.8, height: 0.06),
            cells: [cell("Report", x: 0.1, y: 0.02), cell("2026", x: 0.4, y: 0.02)]
        )
        let headerRow = TableRowGroup(
            index: 1,
            rect: CGRect(x: 0.1, y: headerY, width: 0.8, height: 0.06),
            cells: [
                cell("Price", x: 0.12, y: headerY),
                cell("Model", x: 0.42, y: headerY),
                cell("Note", x: 0.72, y: headerY),
            ]
        )
        let dataRow = TableRowGroup(
            index: 2,
            rect: CGRect(x: 0.1, y: dataY, width: 0.8, height: 0.06),
            cells: [
                cell("5999", x: 0.12, y: dataY),
                cell("A12", x: 0.42, y: dataY),
                cell("ok", x: 0.72, y: dataY),
            ]
        )
        let unmatchedRow = TableRowGroup(
            index: 3,
            rect: CGRect(x: 0.96, y: unmatchedY, width: 0.03, height: 0.06),
            cells: [cell("~", x: 0.96, y: unmatchedY, width: 0.03)]
        )
        let rows = [titleRow, headerRow, dataRow, unmatchedRow]
        if let template = TableLayout.makeTemplate(from: rows, imageSize: CGSize(width: 900, height: 300)) {
            recorder.check(
                "含数字的标题行不会抢占表头",
                template.columns.map(\.name) == ["Price", "Model", "Note"],
                "names=\(template.columns.map(\.name))"
            )
            let extracted = TableLayout.extractRows(
                from: rows,
                template: template,
                memberIndex: 0,
                revision: 1
            )
            recorder.check(
                "未匹配任何列的数据行仍保留为缺失行并计入告警",
                extracted.rows.count == 2
                    && extracted.warnings.contains {
                        if case .unmatchedCells = $0 { return true } else { return false }
                    },
                "rows=\(extracted.rows.count) warnings=\(extracted.warnings)"
            )
            if let last = extracted.rows.last {
                recorder.check(
                    "保留的未匹配行每格标为缺失",
                    last.allSatisfy(\.isMissing),
                    "states=\(last.map { $0.isMissing })"
                )
            }
        } else {
            recorder.check("合成表格行可建立模板", false)
        }

        // Real OCR fixture through ReviewBoardModel.
        let image: CGImage
        do {
            image = try FlowGroupC.makeTableFixture()
        } catch {
            recorder.check("真实表格 fixture 可创建", false, "\(error)")
            return
        }
        let authorization = FlowTableAuthorizationFixture(authorized: true)
        let model = ReviewBoardModel(
            images: [image],
            onClose: {},
            onEnd: nil,
            registry: authorization.registry
        )
        model.start()
        let ready = await FlowTableWait.forReady(model, timeout: 25)
        guard ready, let template = model.template else {
            recorder.check("真实 OCR 表格识别成功", false, "status=\(model.status)")
            return
        }
        recorder.check(
            "真实 OCR 识别出精确三列表头",
            template.columns.map(\.name) == ["Price", "Model", "Note"],
            "names=\(template.columns.map(\.name))"
        )
        let recognizedRows = model.rows.map { $0.cells.map(\.original) }
        let rowsMatch =
            model.rows.count == 2
            && model.rows.allSatisfy { $0.cells.count == 3 }
            && recognizedRows[0][0] == "5999"
            && recognizedRows[0][1] == "A12"
            && recognizedRows[1][0] == "4999"
            && recognizedRows[1][1] == "A13"
            && recognizedRows[0][2].uppercased() == "OK"
            && recognizedRows[1][2].uppercased() == "OK"
        recorder.check(
            "真实 OCR 识别出行数与每格内容",
            rowsMatch,
            "rows=\(recognizedRows)"
        )
        guard let snapshot = TableEditorProjection.snapshot(model: model) else {
            recorder.check("真实 OCR 模型可生成展示投影", false)
            return
        }
        recorder.check(
            "真实 OCR 模型投影来源与单元格一致",
            snapshot.rowCount == 2
                && snapshot.columnCount == 3
                && snapshot.rows.allSatisfy { $0.sourceNumber == 1 }
                && snapshot.cell(atRow: 0, column: 0)?.displayText == "5999"
                && snapshot.cell(atRow: 1, column: 1)?.displayText == "A13"
                && snapshot.unresolvedCount == model.doubts.count,
            "snapshot rows=\(snapshot.rows.map { $0.cells.map(\.displayText) }) doubts=\(snapshot.unresolvedCount)"
        )
        // Keep a small JSON artifact under the CLI temp root for human review.
        let artifact = tempRoot.appendingPathComponent("table-recognition.json")
        let artifactJSON = """
            {"columns":\(template.columns.map(\.name)),"rows":\(model.rows.map { $0.cells.map(\.original) })}
            """
        try? artifactJSON.write(to: artifact, atomically: true, encoding: .utf8)
    }

    // MARK: - Helpers

    private static func rgbaData(_ image: CGImage) -> Data? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0,
            let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let pointer = context.data else { return nil }
        return Data(bytes: pointer, count: context.bytesPerRow * height)
    }
}
// swiftlint:enable file_length type_body_length
