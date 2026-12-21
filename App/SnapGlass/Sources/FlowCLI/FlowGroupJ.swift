// swiftlint:disable type_body_length function_body_length file_length
// swiftlint:disable function_parameter_count identifier_name line_length
import AppKit
import CoreGraphics
import CoreText
import Foundation
import OCRCore
import PlusAPI
import SharedKit

/// Group J: realistic rendered table screenshot, ruled-grid structure engine,
/// logical cell spans/multiline/empty cells, review projection and clipboard
/// payloads, and local table engine preference resolution.
enum FlowGroupJ {
    @MainActor
    static func run(tempRoot: URL) async throws -> FlowGroupReport {
        let recorder = FlowRecorder(
            group: "j",
            title: "table structure, realistic screenshot fixture and engine preferences"
        )
        checkSpanProjectionAndPayloads(recorder)
        checkReviewAdapterConfidenceAndMergedKind(recorder)
        checkPreferences(recorder)
        checkOfflineSettingsStatus(recorder)
        await checkRealisticTableFixture(recorder, tempRoot: tempRoot)
        await checkLegacyPriceFixture(recorder)
        return recorder.report()
    }

    // MARK: - Pure span projection, layout and clipboard

    private static func checkSpanProjectionAndPayloads(_ recorder: FlowRecorder) {
        let columns = [
            TableColumn(name: "A", kind: .text, band: TableColumnBand(start: 0, end: 0.34)),
            TableColumn(name: "B", kind: .text, band: TableColumnBand(start: 0.34, end: 0.67)),
            TableColumn(name: "C", kind: .text, band: TableColumnBand(start: 0.67, end: 1)),
        ]
        let anchorID = UUID()
        let merged = TableCellEvidence(
            id: anchorID,
            memberIndex: 0,
            memberRevision: 1,
            rect: CGRect(x: 0, y: 0, width: 0.67, height: 0.5),
            original: "3月-年会\n第二行",
            state: .text,
            confidence: 96,
            rowSpan: 2,
            colSpan: 2
        )
        let coveredRight = TableCellEvidence(
            memberIndex: 0,
            memberRevision: 1,
            rect: merged.rect,
            original: "",
            state: .missing,
            confidence: 0,
            isCoveredByMerge: true,
            anchorCellID: anchorID
        )
        let coveredBelow = TableCellEvidence(
            memberIndex: 0,
            memberRevision: 1,
            rect: merged.rect,
            original: "",
            state: .missing,
            confidence: 0,
            isCoveredByMerge: true,
            anchorCellID: anchorID
        )
        let explicitEmpty = TableCellEvidence(
            memberIndex: 0,
            memberRevision: 1,
            rect: CGRect(x: 0.67, y: 0, width: 0.33, height: 0.5),
            original: "",
            state: .missing,
            confidence: 100,
            isExplicitlyEmpty: true
        )
        let urlCell = TableCellEvidence(
            memberIndex: 0,
            memberRevision: 1,
            rect: CGRect(x: 0.67, y: 0.5, width: 0.33, height: 0.5),
            original: "标题\nhttps://example.com/a?b=1",
            state: .text,
            confidence: 90,
            lineRects: [
                CGRect(x: 0.68, y: 0.52, width: 0.2, height: 0.04),
                CGRect(x: 0.68, y: 0.58, width: 0.3, height: 0.04),
            ]
        )
        let rows = [
            TableReviewRow(
                id: UUID(),
                memberIndex: 0,
                rowRect: CGRect(x: 0, y: 0, width: 1, height: 0.5),
                cells: [merged, coveredRight, explicitEmpty]
            ),
            TableReviewRow(
                id: UUID(),
                memberIndex: 0,
                rowRect: CGRect(x: 0, y: 0.5, width: 1, height: 0.5),
                cells: [coveredBelow, coveredBelow, urlCell]
            ),
        ]

        guard
            let snapshot = TableEditorProjection.snapshot(
                columns: columns,
                rows: rows,
                isStrict: true,
                includeSource: true
            )
        else {
            recorder.check("合并格/多行格投影可生成", false)
            return
        }
        recorder.check(
            "投影保留合并跨度、覆盖占位与真空格而不计入疑点",
            snapshot.cell(atRow: 0, column: 0)?.rowSpan == 2
                && snapshot.cell(atRow: 0, column: 0)?.colSpan == 2
                && snapshot.cell(atRow: 0, column: 1)?.isCovered == true
                && snapshot.cell(atRow: 0, column: 2)?.isExplicitlyEmpty == true
                && snapshot.cell(atRow: 0, column: 2)?.isMissing == false
                && snapshot.unresolvedCount == 0,
            "unresolved=\(snapshot.unresolvedCount)"
        )
        let frame = TableGridLayoutEngine.frame(for: snapshot)
        guard
            let mergedFrame = frame.cells.first(where: { $0.cellID == anchorID }),
            let urlFrame = frame.cells.first(where: { $0.cellID == urlCell.id })
        else {
            recorder.check("合并格布局框可生成", false)
            return
        }
        recorder.check(
            "合并格布局框覆盖跨列宽与跨行高，多行格行高大于单行",
            frame.cells.count == 3
                && mergedFrame.rowSpan == 2 && mergedFrame.colSpan == 2
                && mergedFrame.width >= frame.columnWidths[0] + frame.columnWidths[1] - 0.01
                && mergedFrame.height >= frame.rowHeights[0] + frame.rowHeights[1] - 0.01
                && urlFrame.height > TableGridLayout.rowHeight,
            "frames=\(frame.cells.count) heights=\(frame.rowHeights)"
        )
        let expanded = TableEditorSelection.expandedRange(
            anchorRow: 1,
            anchorColumn: 1,
            focusRow: 1,
            focusColumn: 1,
            snapshot: snapshot
        )
        recorder.check(
            "选区碰到合并格覆盖槽时扩展到完整合并格",
            expanded?.rows == 0...1 && expanded?.columns == 0...1,
            "range=\(String(describing: expanded))"
        )

        let payload = TableTransfer.payload(
            columns: columns,
            rows: rows,
            strict: true,
            includeSource: true
        )
        recorder.check(
            "表格复制 HTML 输出 rowspan/colspan 与格内 <br>，TSV 保持行列",
            payload.html.contains("rowspan=\"2\" colspan=\"2\"")
                && payload.html.contains("<br>")
                && !payload.html.contains("<td></td><td></td><td></td>")
                && payload.tsv.rowCount == 2
                && payload.tsv.columnCount == 4
                && payload.tsv.emptyCells == 1
                && !payload.tsv.warnings.contains {
                    if case .unverifiedCells = $0 { return true } else { return false }
                },
            "tsv rows=\(payload.tsv.rowCount) cols=\(payload.tsv.columnCount) empty=\(payload.tsv.emptyCells)"
        )
        let selection = TableTransfer.payload(
            columns: Array(columns[0...1]),
            rows: [
                TableReviewRow(
                    id: UUID(),
                    memberIndex: 0,
                    rowRect: rows[0].rowRect,
                    cells: Array(rows[0].cells[0...1])
                )
            ],
            strict: true,
            includeSource: true
        )
        recorder.check(
            "选区复制在裁剪列后仍保留合并格跨度属性",
            selection.tsv.rowCount == 1 && selection.tsv.columnCount == 3
                && selection.html.contains("rowspan=\"2\" colspan=\"2\"")
        )
    }

    // MARK: - Review adapter confidence, dedupe and strict export

    private static func checkReviewAdapterConfidenceAndMergedKind(_ recorder: FlowRecorder) {
        // Column 0 has a 3-row merged numeric anchor followed by two text cells:
        // counting covered rows would give 3/5 numeric ratio and misclassify it.
        let bandWidth = 0.5
        let rowHeight = 0.2
        var cells: [TableStructureCell] = [
            TableStructureCell(
                row: 0,
                column: 0,
                rowSpan: 3,
                colSpan: 1,
                rect: CGRect(x: 0, y: 0, width: bandWidth, height: rowHeight * 3),
                text: "100",
                confidence: 90
            ),
            TableStructureCell(
                row: 3, column: 0,
                rect: CGRect(x: 0, y: rowHeight * 3, width: bandWidth, height: rowHeight),
                text: "N/A",
                confidence: 90
            ),
            TableStructureCell(
                row: 4, column: 0,
                rect: CGRect(x: 0, y: rowHeight * 4, width: bandWidth, height: rowHeight),
                text: "N/A",
                confidence: 90
            ),
        ]
        for row in 0..<5 {
            let lowConfidence = row == 3
            cells.append(
                TableStructureCell(
                    row: row,
                    column: 1,
                    rect: CGRect(
                        x: bandWidth,
                        y: rowHeight * Double(row),
                        width: bandWidth,
                        height: rowHeight
                    ),
                    text: lowConfidence ? "低置信" : "说明",
                    confidence: lowConfidence ? 35 : 90
                )
            )
        }
        let structure = TableStructure(
            rowCount: 5,
            columnCount: 2,
            cells: cells,
            headerRowIndex: nil,
            columnEdges: [0, 0.5, 1],
            rowEdges: [0, 0.2, 0.4, 0.6, 0.8, 1],
            engine: .ruledGrid,
            warnings: [.lowConfidence]
        )
        guard let build = TableStructureReviewAdapter.build(structures: [structure]) else {
            recorder.check("复核适配器可构建低置信与合并格结构", false)
            return
        }
        let low = build.rows[3].cells[1]
        let warningCount: Int? = build.members.first?.warnings.compactMap { warning in
            if case .lowConfidenceCells(let count) = warning { return count }
            return nil
        }.first
        let payload = TableTransfer.payload(
            columns: build.template.columns,
            rows: build.rows,
            strict: true,
            includeSource: false
        )
        let unverified: Int? = payload.tsv.warnings.compactMap { warning in
            if case .unverifiedCells(let count) = warning { return count }
            return nil
        }.first
        recorder.check(
            "合并格只计一次列类型；低置信文本进入待核对且严格导出留空",
            build.template.columns[0].kind == .text
                && build.template.columns[1].kind == .text
                && build.rows[1].cells[0].isCoveredByMerge
                && low.state == .needsReview(.lowConfidence(35))
                && !low.isVerified
                && warningCount == 1
                && unverified == 1
                && payload.tsv.rowCount == 5 && payload.tsv.columnCount == 2,
            "kind0=\(build.template.columns[0].kind) kind1=\(build.template.columns[1].kind) state=\(low.state) warn=\(String(describing: warningCount)) unverified=\(String(describing: unverified))"
        )

        // Rows fully covered by an earlier rowspan must still emit a <tr> when
        // the source column is hidden, keeping HTML rows aligned with TSV.
        let column = TableColumn(
            name: "A",
            kind: .text,
            band: TableColumnBand(start: 0, end: 1)
        )
        let anchorID = UUID()
        let anchor = TableCellEvidence(
            id: anchorID,
            memberIndex: 0,
            memberRevision: 1,
            rect: CGRect(x: 0, y: 0, width: 1, height: 1),
            original: "合并",
            state: .text,
            confidence: 90,
            rowSpan: 2
        )
        let covered = TableCellEvidence(
            memberIndex: 0,
            memberRevision: 1,
            rect: anchor.rect,
            original: "",
            state: .missing,
            confidence: 0,
            isCoveredByMerge: true,
            anchorCellID: anchorID
        )
        let mergedRows = [
            TableReviewRow(
                id: UUID(), memberIndex: 0,
                rowRect: CGRect(x: 0, y: 0, width: 1, height: 0.5),
                cells: [anchor]
            ),
            TableReviewRow(
                id: UUID(), memberIndex: 0,
                rowRect: CGRect(x: 0, y: 0.5, width: 1, height: 0.5),
                cells: [covered]
            ),
        ]
        let html = TableTransfer.html(
            columns: [column],
            rows: mergedRows,
            strict: true,
            includeSource: false
        )
        recorder.check(
            "rowspan 覆盖整行时 HTML 仍输出占位 <tr> 与 TSV 行数一致",
            html.contains("<tbody><tr><td rowspan=\"2\">合并</td></tr><tr></tr></tbody>")
                && TableTransfer.tsv(columns: [column], rows: mergedRows, strict: true, includeSource: false).rowCount
                    == 2,
            "html=\(html.suffix(140))"
        )
    }

    // MARK: - Preferences

    private static func checkPreferences(_ recorder: FlowRecorder) {
        let suite = "SnapGlassFlowCLI.TableEngine-\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite) else {
            recorder.check("表格识别引擎偏好命名空间可创建", false)
            return
        }
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        let initial = TableRecognitionPreferences.selection(defaults: defaults)
        recorder.check(
            "表格识别引擎默认自动且只列出真实可用引擎",
            initial.selectedRawValue == TableStructureEngineID.automatic.rawValue
                && initial.choices.first?.rawValue == "automatic"
                && initial.choices.contains { $0.rawValue == "ruledGrid" }
                && !initial.choices.contains { $0.rawValue.hasPrefix("offline:") }
        )
        defaults.set("unknown-engine", forKey: SharedKit.PreferenceKeys.tableRecognitionEngine)
        recorder.check(
            "未知/不可用引擎偏好自动回退 automatic",
            TableRecognitionPreferences.selection(defaults: defaults).selectedRawValue
                == TableStructureEngineID.automatic.rawValue
        )
        TableRecognitionPreferences.set("ruledGrid", defaults: defaults)
        recorder.check(
            "有效引擎选择会持久化",
            defaults.string(forKey: SharedKit.PreferenceKeys.tableRecognitionEngine) == "ruledGrid"
        )
        TableRecognitionPreferences.set("offline:not-installed", defaults: defaults)
        recorder.check(
            "未安装离线模型不能被持久化为可用选项",
            defaults.string(forKey: SharedKit.PreferenceKeys.tableRecognitionEngine)
                == TableStructureEngineID.automatic.rawValue
        )

        let choices = TableRecognitionPreferences.catalog().choices()
        defaults.set("unknown-engine", forKey: SharedKit.PreferenceKeys.tableRecognitionEngine)
        func reconcileCard(authorized: Bool) {
            let current =
                defaults.string(forKey: SharedKit.PreferenceKeys.tableRecognitionEngine)
                ?? "automatic"
            if let value = TableEnginePreferenceGate.reconciledValue(
                engineRawValue: current,
                choices: choices,
                authorized: authorized
            ) {
                defaults.set(value, forKey: SharedKit.PreferenceKeys.tableRecognitionEngine)
            }
        }
        reconcileCard(authorized: false)
        recorder.check(
            "锁定态卡片不写入或归一化表格引擎偏好",
            TableEnginePreferenceGate.reconciledValue(
                engineRawValue: "unknown-engine",
                choices: choices,
                authorized: false
            ) == nil
                && TableEnginePreferenceGate.acceptedSelection(
                    "ruledGrid",
                    choices: choices,
                    authorized: false
                ) == nil
                && defaults.string(forKey: SharedKit.PreferenceKeys.tableRecognitionEngine)
                    == "unknown-engine"
        )
        reconcileCard(authorized: true)
        recorder.check(
            "授权态卡片归一化并接受有效引擎选择",
            defaults.string(forKey: SharedKit.PreferenceKeys.tableRecognitionEngine)
                == TableStructureEngineID.automatic.rawValue
                && TableEnginePreferenceGate.reconciledValue(
                    engineRawValue: "ruledGrid",
                    choices: choices,
                    authorized: true
                ) == nil
                && TableEnginePreferenceGate.acceptedSelection(
                    "ruledGrid",
                    choices: choices,
                    authorized: true
                ) == "ruledGrid"
        )
    }

    // MARK: - Settings offline status

    private static func checkOfflineSettingsStatus(_ recorder: FlowRecorder) {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let online = PlusCapabilityStatus(state: .authorized)
        recorder.check(
            "在线授权映射为普通授权状态",
            TableAutomationSettingsStatus.resolve(status: online, now: now) == .authorizedOnline
        )

        let offlineRemaining = PlusCapabilityStatus(
            state: .authorized,
            reason: .offlineGrace,
            remaining: 90_061
        )
        let offlineByRemaining = TableAutomationSettingsStatus.resolve(
            status: offlineRemaining,
            now: now
        )
        recorder.check(
            "离线宽限授权按剩余秒数格式化为天/小时",
            offlineByRemaining
                == .authorizedOfflineGrace(.duration([.days(1), .hours(1)]))
                && offlineByRemaining.isAuthorized
        )
        let offlineByExpiry = TableAutomationSettingsStatus.resolve(
            status: PlusCapabilityStatus(
                state: .authorized,
                reason: .offlineGrace,
                expiresAt: now.addingTimeInterval(7_200)
            ),
            now: now
        )
        recorder.check(
            "离线宽限授权无 remaining 时按 expiresAt 计算",
            offlineByExpiry == .authorizedOfflineGrace(.duration([.hours(2)]))
        )
        recorder.check(
            "离线宽限剩余不足一分钟与到期边界",
            TableAutomationSettingsStatus.resolve(
                status: PlusCapabilityStatus(
                    state: .authorized,
                    reason: .offlineGrace,
                    remaining: 30
                ),
                now: now
            ) == .authorizedOfflineGrace(.lessThanMinute)
                && TableAutomationSettingsStatus.resolve(
                    status: PlusCapabilityStatus(
                        state: .authorized,
                        reason: .offlineGrace,
                        remaining: 0
                    ),
                    now: now
                ) == .authorizedOfflineGrace(.expired)
                && TableAutomationSettingsStatus.resolve(
                    status: PlusCapabilityStatus(
                        state: .authorized,
                        reason: .offlineGrace
                    ),
                    now: now
                ) == .authorizedOfflineGrace(.unknown)
        )

        let expired = PlusCapabilityStatus(state: .locked, reason: .offlineExpired)
        recorder.check(
            "离线宽限到期锁定映射专用状态且不允许选择引擎",
            TableAutomationSettingsStatus.resolve(status: expired, now: now)
                == .lockedOfflineExpired
                && !TableAutomationSettingsStatus.resolve(status: expired, now: now).isAuthorized
                && TableAutomationCopy.lockedMessageKey(for: expired)
                    == "The offline grace period has ended. Reconnect to restore table automation."
        )
        let lockedOffline = PlusCapabilityStatus(
            state: .locked,
            reason: .offlineGrace,
            remaining: 3_600
        )
        recorder.check(
            "锁定态 offlineGrace 保留离线锁定类别与剩余时间",
            TableAutomationSettingsStatus.resolve(status: lockedOffline, now: now)
                == .lockedOffline(.duration([.hours(1)]))
                && TableAutomationSettingsStatus.resolve(status: lockedOffline, now: now)
                    .isAuthorized == false
        )
        recorder.check(
            "其他锁定与不可用状态保持独立类别",
            TableAutomationSettingsStatus.resolve(
                status: PlusCapabilityStatus(state: .locked, reason: .subscriptionInactive),
                now: now
            ) == .locked
                && TableAutomationSettingsStatus.resolve(
                    status: PlusCapabilityStatus.unavailableInThisBuild,
                    now: now
                ) == .unavailable
        )
    }

    // MARK: - Realistic rendered screenshot

    @MainActor
    private static func checkRealisticTableFixture(_ recorder: FlowRecorder, tempRoot: URL) async {
        let image: CGImage
        do {
            image = try makeRealisticTableFixture()
        } catch {
            recorder.check("真实表格截图 fixture 可创建", false, "\(error)")
            return
        }
        recorder.check(
            "真实表格截图被轻量网格检测识别为有线表格",
            TableStructureDetection.hasRuledTable(in: image)
        )
        let options = TableRecognitionOptions(
            languages: ["zh-Hans", "en-US"],
            preserveLayout: true
        )
        do {
            let ruled = try await RuledGridTableStructureEngine().recognizeTable(
                in: image,
                options: options
            )
            let merged = ruled.cell(coveringRow: 2, column: 0)
            let urlCell = ruled.cell(coveringRow: 2, column: 2)
            let emptyCells = ruled.cells.filter(\.isExplicitlyEmpty).count
            recorder.check(
                "真实表格结构为 5×3，A1:A4 合并 4 行，空单元格保留为空",
                ruled.isValid && ruled.rowCount == 5 && ruled.columnCount == 3
                    && ruled.cells.count == 12
                    && ruled.headerRowIndex == nil
                    && merged?.rowSpan == 4 && merged?.colSpan == 1
                    && merged?.text.contains("3月-年会") == true
                    && emptyCells == 5
                    && ruled.warnings.contains(.truncatedBottom),
                "rows=\(ruled.rowCount) cols=\(ruled.columnCount) cells=\(ruled.cells.count) empty=\(emptyCells)"
            )
            let urlLines = urlCell?.text.split(separator: "\n", omittingEmptySubsequences: false) ?? []
            let url = urlLines.last.map(String.init) ?? ""
            recorder.check(
                "自动换行 URL 留在同一单元格并还原为单个逻辑行",
                urlLines.count == 2
                    && url.contains("https://bpm.example.com/")
                    && url.count > 600
                    && !url.contains(" ")
                    && !url.contains("\n"),
                "lines=\(urlLines.count) urlLen=\(url.count)"
            )
            let automatic = try await AutomaticTableStructureEngine().recognizeTable(
                in: image,
                options: options
            )
            recorder.check(
                "自动模式对有线表格直接使用本机线网引擎，避免错误换行",
                automatic.isValid && automatic.engine.id == TableStructureEngineID.ruledGrid.rawValue
                    && automatic.rowCount == 5 && automatic.columnCount == 3
            )

            let lockedModel = ReviewBoardModel(
                images: [image],
                onClose: {},
                registry: PlusCapabilityRegistry()
            )
            lockedModel.start()
            recorder.check(
                "真实表格 fixture 在默认锁定注册表下不扫描不导出",
                lockedModel.status == .locked && lockedModel.template == nil
                    && lockedModel.makePayload() == nil
            )

            let authorization = FlowTableAuthorizationFixture(authorized: true)
            let model = ReviewBoardModel(
                images: [image],
                onClose: {},
                engine: RuledGridTableStructureEngine(),
                registry: authorization.registry
            )
            model.start()
            let ready = await FlowTableWait.forReady(model, timeout: 30)
            guard ready, case .ready = model.status, let template = model.template else {
                recorder.check("真实表格通过核对板模型识别", false, "status=\(model.status)")
                return
            }
            let mergedEvidence = model.rows.first?.cells.first
            let coveredEvidence = model.rows.dropFirst().first?.cells.first
            recorder.check(
                "核对板模型保留 5 行 3 列、合并格跨度与覆盖占位，空单元格不告警",
                template.columns.count == 3 && model.rows.count == 5
                    && model.members.first?.headerFound == false
                    && mergedEvidence?.rowSpan == 4 && mergedEvidence?.colSpan == 1
                    && coveredEvidence?.isCoveredByMerge == true
                    && model.rows[0].cells[2].isExplicitlyEmpty == true
                    && model.rows[0].cells[2].isMissing == false
                    && model.rows[0].cells[2].displayText.isEmpty
                    && model.doubts.isEmpty,
                "columns=\(template.columns.count) rows=\(model.rows.count) doubts=\(model.doubts.count) dump=\(model.rows.prefix(2).map { $0.cells.map { "\($0.original.prefix(8))|m\($0.isMissing)|e\($0.isExplicitlyEmpty)|c\($0.isCoveredByMerge)|i\(String(describing: $0.issue))" }.joined(separator: ";") }.joined(separator: " / "))"
            )
            if let selection = model.makeSelectionPayload(rowRange: 1...1, columnRange: 0...0) {
                recorder.check(
                    "程序化选区命中覆盖槽时自动扩展到完整合并格",
                    selection.tsv.rowCount == 4 && selection.tsv.columnCount == 2
                        && selection.html.contains("rowspan=\"4\""),
                    "rows=\(selection.tsv.rowCount) cols=\(selection.tsv.columnCount)"
                )
            } else {
                recorder.check("程序化选区命中覆盖槽时自动扩展到完整合并格", false)
            }
            if let snapshot = TableEditorProjection.snapshot(model: model) {
                let frame = TableGridLayoutEngine.frame(for: snapshot)
                recorder.check(
                    "核对板投影保留合并格与多行行高",
                    snapshot.rowCount == 5 && snapshot.columnCount == 3
                        && snapshot.cell(atRow: 0, column: 0)?.rowSpan == 4
                        && snapshot.cell(atRow: 1, column: 0)?.isCovered == true
                        && snapshot.cell(atRow: 0, column: 2)?.isExplicitlyEmpty == true
                        && frame.cells.count == 12
                        && frame.rowHeights.contains { $0 > TableGridLayout.rowHeight }
                )
            } else {
                recorder.check("核对板投影保留合并格与多行行高", false)
            }
            if let payload = model.makePayload() {
                recorder.check(
                    "真实表格复制载荷包含 rowspan、格内换行与五行来源",
                    payload.html.contains("rowspan=\"4\"")
                        && payload.html.contains("<br>")
                        && payload.tsv.rowCount == 5
                        && payload.tsv.columnCount == 4
                        && payload.tsv.text.contains("https://bpm.example.com/"),
                    "tsv rows=\(payload.tsv.rowCount) cols=\(payload.tsv.columnCount)"
                )
            } else {
                recorder.check("真实表格复制载荷包含 rowspan、格内换行与五行来源", false)
            }
            let artifact = """
                {"engine":"\(ruled.engine.id)","rows":\(ruled.rowCount),"columns":\(ruled.columnCount),"cells":\(ruled.cells.count),"urlLength":\(url.count)}
                """
            try? artifact.write(
                to: tempRoot.appendingPathComponent("table-structure-recognition.json"),
                atomically: true,
                encoding: .utf8
            )
        } catch {
            recorder.check("真实表格通过结构识别与核对板全链路", false, "\(error)")
        }
    }

    @MainActor
    private static func checkLegacyPriceFixture(_ recorder: FlowRecorder) async {
        let image: CGImage
        do {
            image = try FlowGroupC.makeTableFixture()
        } catch {
            recorder.check("旧 Price/Model/Note fixture 可创建", false, "\(error)")
            return
        }
        let authorization = FlowTableAuthorizationFixture(authorized: true)
        let model = ReviewBoardModel(
            images: [image],
            onClose: {},
            engine: BorderlessTableStructureEngine(),
            registry: authorization.registry
        )
        model.start()
        let ready = await FlowTableWait.forReady(model, timeout: 25)
        guard ready, case .ready = model.status, let template = model.template else {
            recorder.check("无框回退保持 Price/Model/Note 旧表格回归", false, "\(model.status)")
            return
        }
        let cells = model.rows.map { $0.cells.map(\.original) }
        recorder.check(
            "无框回退保持 Price/Model/Note 旧表格回归",
            template.headerNames == ["Price", "Model", "Note"]
                && model.rows.count == 2 && model.rows.allSatisfy { $0.cells.count == 3 }
                && cells.first?[0] == "5999" && cells.first?[1] == "A12"
                && cells.last?[0] == "4999" && cells.last?[1] == "A13",
            "names=\(template.headerNames) rows=\(cells)"
        )
    }

    // MARK: - CoreGraphics realistic table rendering

    private static let fixtureWidth = 2000
    private static let fixtureHeight = 588
    private static let fixtureColumns: [CGFloat] = [3, 353, 969, 1996]
    private static let fixtureRows: [CGFloat] = [0, 102, 183, 389, 489]

    private static func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
        CGColor(red: r, green: g, blue: b, alpha: 1)
    }

    private static func topRect(_ x: CGFloat, _ top: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
        CGRect(x: x, y: CGFloat(fixtureHeight) - top - height, width: width, height: height)
    }

    private static func fillTopLine(
        _ context: CGContext,
        y: CGFloat,
        x0: CGFloat,
        x1: CGFloat,
        color: CGColor,
        thickness: CGFloat = 1
    ) {
        context.setFillColor(color)
        context.fill(topRect(x0, y, x1 - x0, thickness))
    }

    private static func fillTopVertical(
        _ context: CGContext,
        x: CGFloat,
        y0: CGFloat,
        y1: CGFloat,
        color: CGColor,
        thickness: CGFloat = 1
    ) {
        context.setFillColor(color)
        context.fill(topRect(x, y0, thickness, y1 - y0))
    }

    private static func font(_ name: String, size: CGFloat) -> CTFont {
        CTFontCreateWithName(name as CFString, size, nil)
    }

    private static func drawTopText(
        _ context: CGContext,
        _ text: String,
        x: CGFloat,
        top: CGFloat,
        font: CTFont,
        color: CGColor
    ) {
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        ]
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: text, attributes: attributes)
        )
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        CTLineGetTypographicBounds(line, &ascent, &descent, &leading)
        context.textPosition = CGPoint(
            x: x,
            y: CGFloat(fixtureHeight) - top - ascent
        )
        CTLineDraw(line, context)
    }

    private static func drawWrappedText(
        _ context: CGContext,
        _ text: String,
        x: CGFloat,
        top: CGFloat,
        width: CGFloat,
        lineHeight: CGFloat,
        font: CTFont,
        color: CGColor
    ) {
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        ]
        let attributed = NSAttributedString(string: text, attributes: attributes)
        let typesetter = CTTypesetterCreateWithAttributedString(attributed)
        var start = 0
        var lineIndex = 0
        while start < attributed.length, lineIndex < 10 {
            let count = CTTypesetterSuggestLineBreak(typesetter, start, Double(width))
            guard count > 0 else { break }
            let line = CTTypesetterCreateLine(
                typesetter,
                CFRange(location: start, length: count)
            )
            var ascent: CGFloat = 0
            var descent: CGFloat = 0
            var leading: CGFloat = 0
            CTLineGetTypographicBounds(line, &ascent, &descent, &leading)
            context.textPosition = CGPoint(
                x: x,
                y: CGFloat(fixtureHeight) - (top + CGFloat(lineIndex) * lineHeight) - ascent
            )
            CTLineDraw(line, context)
            start += count
            lineIndex += 1
        }
    }

    private static func drawCellLines(
        _ context: CGContext,
        lines: [(String, Bool)],
        x: CGFloat,
        top: CGFloat,
        lineHeight: CGFloat,
        regular: CTFont,
        bold: CTFont,
        color: CGColor
    ) {
        for (index, line) in lines.enumerated() {
            drawTopText(
                context,
                line.0,
                x: x,
                top: top + CGFloat(index) * lineHeight,
                font: line.1 ? bold : regular,
                color: color
            )
        }
    }

    static func makeRealisticTableFixture() throws -> CGImage {
        let width = fixtureWidth
        let height = fixtureHeight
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
        else { throw FlowCLIError.setup("cannot create realistic table fixture bitmap") }
        context.setFillColor(color(1, 1, 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))

        let black = color(0, 0, 0)
        let green = color(0.12, 0.65, 0.23)
        let x0 = fixtureColumns[0]
        let x1 = fixtureColumns[1]
        let x2 = fixtureColumns[2]
        let x3 = fixtureColumns[3]
        let y0 = fixtureRows[0]
        let y1 = fixtureRows[1]
        let y2 = fixtureRows[2]
        let y3 = fixtureRows[3]
        let y4 = fixtureRows[4]

        // Ruled grid: left A1:A4 merged, bottom cropped, right row3 selected.
        fillTopLine(context, y: y0, x0: x0, x1: x3, color: black)
        fillTopLine(context, y: y1, x0: x1, x1: x3, color: black)
        fillTopLine(context, y: y2, x0: x1, x1: x3, color: black)
        fillTopLine(context, y: y3, x0: x1, x1: x2, color: black)
        fillTopLine(context, y: y3, x0: x2, x1: x3, color: green, thickness: 2)
        fillTopLine(context, y: y4, x0: x0, x1: x2, color: black)
        fillTopLine(context, y: y4, x0: x2, x1: x3, color: green, thickness: 2)
        fillTopVertical(context, x: x0, y0: y0, y1: CGFloat(height), color: black)
        fillTopVertical(context, x: x1, y0: y0, y1: CGFloat(height), color: black)
        fillTopVertical(context, x: x2, y0: y0, y1: y3, color: black)
        fillTopVertical(context, x: x2, y0: y3, y1: y4, color: green, thickness: 2)
        fillTopVertical(context, x: x2, y0: y4 + 1, y1: CGFloat(height), color: black)
        fillTopVertical(context, x: x3 - 1, y0: y0, y1: y3, color: black)
        fillTopVertical(context, x: x3 - 2, y0: y3, y1: y4, color: green, thickness: 2)
        fillTopVertical(context, x: x3 - 1, y0: y4 + 1, y1: CGFloat(height), color: black)

        let regular = font("PingFangSC-Regular", size: 15.5)
        let bold = font("PingFangSC-Semibold", size: 15.5)
        drawTopText(
            context,
            "3月-年会",
            x: x0 + 3,
            top: 232,
            font: regular,
            color: black
        )

        drawCellLines(
            context,
            lines: [
                ("1.官方文件", true),
                ("1）博鳌亚洲论坛2023年年会日程（样例）.pdf", false),
                ("2）【0327中文】2023年年会部分确认嘉宾名单.pdf", false),
                ("3）博鳌亚洲论坛2023年年会28-30日晚宴流程方案.pdf", false),
            ],
            x: x1 + 2,
            top: y0 + 3,
            lineHeight: 21.5,
            regular: regular,
            bold: bold,
            color: black
        )
        drawCellLines(
            context,
            lines: [
                ("2.高管发言", true),
                ("1）【0313V2】加强数据安全.docx", false),
                ("2）Briefing Book_2023论坛_嘉宾_0317.docx", false),
            ],
            x: x1 + 2,
            top: y1 + 3,
            lineHeight: 21.5,
            regular: regular,
            bold: bold,
            color: black
        )
        drawCellLines(
            context,
            lines: [
                ("3.现场执行", true),
                ("1）0.参会名单及酒店预定", false),
                ("1）论坛合作规划_0210 FINAL.pdf", false),
                ("2）秘书长与vivo会见方案_0310FINAL.docx", false),
                ("3）【PC2256】论坛现场执行细节对齐.pdf：含参会须知、酒店、用车、餐饮及", false),
                ("现场执行分工等一切细节", false),
                ("4）【官方新闻稿】vivo作为战略合作伙伴再次亮相论坛，向世界展现科技企业应有风范", false),
                ("0330.docx", false),
            ],
            x: x1 + 2,
            top: y2 + 3,
            lineHeight: 21.2,
            regular: regular,
            bold: bold,
            color: black
        )
        drawCellLines(
            context,
            lines: [
                ("4.现场品牌露出", true),
                ("1）2023年年会vivo报名须知、资料清单.pdf", false),
                ("2）vivo-2023论坛现场物料设计方案-0309.pdf", false),
            ],
            x: x1 + 2,
            top: y3 + 3,
            lineHeight: 21.5,
            regular: regular,
            bold: bold,
            color: black
        )
        drawCellLines(
            context,
            lines: [
                ("1.官方文件", true),
                ("1）BFA-国际科创会议题方案（带嘉宾）9.17（1）", false),
                ("2）【0914】ISTIF第三届大会重要嘉宾名单（1）", false),
                ("3）ISTIF开幕式暨全体大会初步方案-（9.15）", false),
            ],
            x: x1 + 2,
            top: y4 + 4,
            lineHeight: 21.2,
            regular: regular,
            bold: bold,
            color: black
        )

        drawCellLines(
            context,
            lines: [("【PC2256】论坛现场执行细节对齐BPM：", true)],
            x: x2 + 4,
            top: y2 + 3,
            lineHeight: 21.5,
            regular: regular,
            bold: bold,
            color: black
        )
        let url =
            "https://bpm.example.com/GGXZ/HYJY00/Index_V5?Message="
            + "wVz6Vc59L3q4xM2ObjK3Xyf%2ARUbNRC328yjoUvWismt57H8fXbp5YA1S_pw90"
            + "yKy67nmw9bgw_d9RnADXJh7ZsQmTND9dswAUC30r4rwAz6butAjGFPZhUWoavO7OruuwOzCIFtHRXF6MohiOEBQbc3029zR_tnOvPNJctdL"
            + "LDLtUokI3_tEMCsArUH_W7L29Y%2A2rHLiFjLkXcpLC1Ri3HD_5ri9UVCzEjcFfr5ETHFVxX5Jvi_HcbIR3rTCpLWS5xRrWTb5s9UCaioZWmM70d"
            + "wzuXMi6WjOHQeSJsXfc_gcpSlgipncwM3K%2AclU5oleCoHY%2AWYdYTZUDE%2AGu8DdhgvbQQ_3VYOwR8HnLNB_eYgfEGRKMIBbafGly"
            + "2MjqnCVPFzx%2AA_dJPXxqePma%2A73gNR_CezJ97zh4ECMCkSrB95pwBPEy7b%2AnkcvzrgIfI2RUX5H35dndzkDfZKYtrx2xnlq6XRjA10He"
            + "qVSVWcf2MGiwSeQ4rmOKLtUsPhBn9y9X%2AJhLr4Ecb3wG2b88Q03S5XxAjXmHjQGDOURoYXQQqmoE8UbXsDVF6UgXk22YIrtm1L5t7fkde"
            + "uaFRF4XCoDTwENRJbcoIN2DHaJ90"
        drawWrappedText(
            context,
            url,
            x: x2 + 4,
            top: y2 + 27,
            width: x3 - x2 - 14,
            lineHeight: 19.5,
            font: regular,
            color: black
        )

        guard let image = context.makeImage() else {
            throw FlowCLIError.setup("cannot render realistic table fixture")
        }
        return image
    }
}
// swiftlint:enable type_body_length function_body_length function_parameter_count identifier_name line_length
