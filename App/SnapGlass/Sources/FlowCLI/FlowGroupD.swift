import Foundation
import HistoryCore
import LibraryCore
import SharedKit

/// Group D: folding and matching for local search, the opacity of a shard
/// identifier, and the encrypted derived store.
///
/// The vault is created over an explicit temporary base and key; neither `.shared`
/// nor the user's Application Support directory is reachable from here.
enum FlowGroupD {
    static func run(tempRoot: URL) async throws -> FlowGroupReport {
        let recorder = FlowRecorder(group: "d", title: "local search, derived scope, derived vault")
        checkSearch(recorder)
        checkTitles(recorder)
        try await checkScreenshotTitles(recorder)
        checkScope(recorder)
        let gate = DerivedWorkGate()
        await gate.setRecordingActive(true)
        recorder.check("录制时暂停本机派生", await gate.isPaused())
        await gate.setUserPriorityWork(true)
        await gate.setRecordingActive(false)
        let snapshot = await gate.snapshot()
        recorder.check("录制结束仍让位于前台任务", !snapshot.recordingActive && snapshot.userPriorityWork && snapshot.isPaused)
        let cancelled = Task {
            try await gate.perform { true }
        }
        cancelled.cancel()
        do {
            _ = try await cancelled.value
            recorder.check("取消不执行排队任务", false)
        } catch is CancellationError {
            recorder.check("取消后不占用派生任务槽", !(await gate.snapshot()).running)
        }
        try await checkVault(recorder, tempRoot: tempRoot)
        return recorder.report()
    }

    // MARK: - Search

    private static func checkTitles(_ recorder: FlowRecorder) {
        let segment = UUID()
        let topic = "新能源电池冬季续航实测报告"
        func unit(_ text: String, _ seconds: Double) -> DerivedTitleUnit {
            DerivedTitleUnit(text: text, segmentID: segment, role: "mixed", seconds: seconds)
        }
        let repeated = DerivedTitlePolicy.candidate(from: [unit(topic, 1), unit(topic, 8)])
        recorder.equal("同一时间桶内的重复内容只算一次", repeated?.support, 1)
        let adjacent = DerivedTitlePolicy.candidate(from: [unit(topic, 9.9), unit(topic, 10.1)])
        recorder.equal("跨桶但只隔 0.2 秒的证据不能算两次", adjacent?.support, 1)
        recorder.equal("单条证据不能自动命名", repeated?.isConfident, false)
        let strong = DerivedTitlePolicy.candidate(from: [unit(topic, 0), unit(topic, 11), unit(topic, 22)])
        recorder.equal("独立证据支持标题", strong?.isConfident, true)
        recorder.equal("标题保留证据位置", strong?.locators.map(\.seconds), [0, 11, 22])
        let tied = [0.0, 11, 22].map { unit(topic + "，动力电池高温快充实测报告", $0) }
        recorder.equal("同分候选不能擅自命名", DerivedTitlePolicy.candidate(from: tied)?.isConfident, false)
        for text in ["验证码 123456", "联系 qa@example.invalid", "https://private.invalid/session", "会议"] {
            let units = [0.0, 11, 22].map { unit(text, $0) }
            recorder.check("排除敏感或无信息标题：\(text)", DerivedTitlePolicy.candidate(from: units) == nil)
        }
        recorder.equal("标题清除方向符及路径分隔符", DerivedTitlePolicy.sanitize("研发\u{202E}/进展"), "研发 进展")
    }

    private static func checkScreenshotTitles(_ recorder: FlowRecorder) async throws {
        let processor = DerivedProcessor(gate: DerivedWorkGate())
        let topic = "新能源电池冬季续航实测报告"
        let lines = ["开场", "过程", "结论"].map { topic + "，" + $0 }.joined(separator: "\n")
        let enabled = DerivedConsentSnapshot(autoTitle: true, index: false, text: false, speech: false, visual: false)
        func derive(_ text: String, allowed: Bool = true) async throws -> DerivedRecord? {
            let shot = HistoryEntry(textContent: text, ocrConfidence: 0.98, captureMode: "area")
            let context = DerivedProcessor.Context(
                scopeID: DerivedScope.screenshots,
                consent: allowed ? enabled : .none,
                titleVersion: 2,
                sourceRevision: 1
            )
            return try await processor.process(item: .screenshot(shot), mode: .rebuild, context: context)
        }
        let result = try await derive(lines)
        recorder.equal("截图的三行独立证据支持同一主题", result?.title?.text, topic)
        recorder.equal("新标题版本递增", result?.title?.version, 3)
        recorder.check("当前策略生成的标题可以展示", result?.title?.isValid(under: enabled) == true)
        // The v1 auto-title-only snapshot used the FNV-1a epoch for "1:1".
        let legacy = DerivedStoredTitle(
            kind: .auto, text: "private.invalid", version: 1, generatedAt: Date(timeIntervalSince1970: 1_800_000_000),
            consentEpoch: 403_377_113, policyVersion: 1, locators: [])
        recorder.check("同一授权下不再展示旧策略从网址拆出的自动标题", !legacy.isValid(under: enabled))
        recorder.check("只开命名不保存截图正文", result?.passages.isEmpty == true)
        recorder.check("关闭命名不出标题", try await derive(lines, allowed: false) == nil)
        recorder.check("重复 OCR 行不冒充独立证据", try await derive([topic, topic, topic].joined(separator: "\n")) == nil)
        recorder.check("没有持久 OCR 正文不创建标题", try await derive("") == nil)
    }

    private static func checkSearch(_ recorder: FlowRecorder) {
        recorder.equal(
            "CJK 文本切成重叠双字组",
            DerivedText.tokens(of: "续航表现"),
            ["续航", "航表", "表现"]
        )
        recorder.equal("单字 CJK 保留原字", DerivedText.tokens(of: "表"), ["表"])
        recorder.equal("拉丁与数字串保持整体", DerivedText.tokens(of: "a12"), ["a12"])

        let query = DerivedQueryPlanner.plan("a12")
        let inside = DerivedText.normalize("model a120 review")
        let separate = DerivedText.normalize("model a12 review")
        recorder.check(
            "带数字的词不匹配更长的词",
            DerivedRanker.score(query, in: inside) == nil,
            "a12 must not match inside a120"
        )
        let separateScore = DerivedRanker.score(query, in: separate) ?? 0
        recorder.check(
            "带数字的词在独立出现时命中",
            separateScore > 0,
            "score=\(separateScore)"
        )

        let groups = DerivedText.tokenGroups(of: "电量")
        recorder.check(
            "同义组带上续航与电池",
            groups.first.map { $0.contains("续航") && $0.contains("电池") } ?? false,
            "\(groups)"
        )
        let synonymQuery = DerivedQueryPlanner.plan("电量")
        recorder.check(
            "同义词命中正文里的另一个说法",
            DerivedRanker.score(synonymQuery, in: DerivedText.normalize("这块手机续航表现一般")) != nil
        )
        recorder.check(
            "无同义词的拉丁词不会被动扩展",
            DerivedText.tokenGroups(of: "a12").first?.count == 1
        )
        recorder.check("纯标点查询计划为空", DerivedQueryPlanner.plan("——").isEmpty)
    }

    // MARK: - Scope

    private static func checkScope(_ recorder: FlowRecorder) {
        let entry = HistoryEntry(textContent: "截图文本", ocrConfidence: 0.9, captureMode: "area")
        recorder.equal(
            "截图共用一个 shard",
            DerivedScope.identifier(for: .screenshot(entry)),
            DerivedScope.screenshots
        )

        let sessionID = UUID()
        let roots = [URL(fileURLWithPath: "/Volumes/Alpha"), URL(fileURLWithPath: "/Volumes/Beta")]
        let forward = DerivedScope.identifier(for: .recording(makeGroup(sessionID: sessionID, roots: roots)))
        let reversed = DerivedScope.identifier(
            for: .recording(makeGroup(sessionID: sessionID, roots: roots.reversed())))
        recorder.equal("根目录顺序不影响 shard 标识", forward, reversed)
        recorder.check("shard 标识以 roots: 开头", forward.hasPrefix("roots:"))
        recorder.check("shard 标识不含用户路径", !forward.contains("/Volumes"), forward)
        recorder.equal("shard 标识长度固定为 6 + 24", forward.count, 30)

        let other = DerivedScope.identifier(
            for: .recording(makeGroup(sessionID: sessionID, roots: [URL(fileURLWithPath: "/Volumes/Gamma")]))
        )
        recorder.check("换一个根目录得到不同 shard", other != forward, "\(other) vs \(forward)")
        recorder.check(
            "标识在两次调用之间稳定",
            DerivedScope.identifier(for: .recording(makeGroup(sessionID: sessionID, roots: roots))) == forward
        )
    }

    private static func makeGroup(sessionID: UUID, roots: some Sequence<URL>) -> LibraryRecordingGroup {
        LibraryRecordingGroup(
            sessionID: sessionID,
            kind: .audio,
            layout: .mixed,
            title: "会议录音",
            startedAt: Date(timeIntervalSince1970: 1_800_000_000),
            duration: 84.2,
            byteSize: 1_024,
            segments: [],
            state: .complete,
            isFavourite: false,
            tags: [],
            note: nil,
            coverURL: nil,
            mediaURL: nil,
            roots: Array(roots)
        )
    }

    // MARK: - Vault

    private static func checkCachedSearch(
        _ recorder: FlowRecorder, vault: DerivedVault, record: DerivedRecord, consent: DerivedConsentSnapshot
    ) async {
        let index = DerivedIndex()
        let query = DerivedQueryPlanner.plan("续航")
        func entry(_ scope: String?) -> DerivedSearchEntry {
            DerivedSearchEntry(
                itemID: record.itemID, scopeID: scope, title: "标题", plainText: nil, date: record.updatedAt)
        }
        let current = entry(record.scopeID)
        let hits = await index.search(query: query, entries: [current], consent: consent, vault: vault)
        recorder.equal("冷查询从加密记录命中原片段", hits.first?.passage?.segmentID, record.passages.first?.segmentID)
        recorder.equal("命中保留原话", hits.first?.excerpt, "续航表现不错")
        let narrower = DerivedConsentSnapshot(autoTitle: true, index: true, text: false, speech: false, visual: false)
        recorder.check("撤销正文后不允许旧任务提交", !consent.permits(narrower))
        let hidden = await index.search(query: query, entries: [entry(nil)], consent: narrower, vault: vault)
        recorder.check("撤销正文权限后不命中热缓存", hidden.isEmpty)
        let changed = DerivedConsentSnapshot(autoTitle: false, index: true, text: true, speech: false, visual: false)
        let stale = await index.search(query: query, entries: [current], consent: changed, vault: vault)
        recorder.check("授权版本变化不复用旧正文", stale.isEmpty)
        let other = await index.search(query: query, entries: [entry("other")], consent: consent, vault: vault)
        recorder.check("同名异根不得复用原分片", other.isEmpty)
        let restored = await index.search(query: query, entries: [current], consent: consent, vault: vault)
        recorder.equal("原范围仍能命中", restored.count, 1)
        await index.remove([record.itemID])
        recorder.equal("删除前从缓存移除", await index.count, 0)
        let tombstones = DerivedTombstones()
        tombstones.seal([record.itemID])
        recorder.check("墓碑只拦截目标记录", tombstones.isSealed(record.itemID) && !tombstones.isSealed("other"))
        let titles = (0..<45).map { number in
            DerivedSearchEntry(
                itemID: "shot:\(number)", scopeID: nil, title: "续航", plainText: nil,
                date: Date(timeIntervalSince1970: Double(number)))
        }
        let ranked = await index.search(query: query, entries: titles, consent: narrower, vault: vault)
        recorder.equal("仅开索引可检索标题且限制 40 条", ranked.count, 40)
        recorder.equal("同分命中优先新条目", ranked.first?.itemID, "shot:44")
        let disabled = await index.search(query: query, entries: titles, consent: .none, vault: vault)
        recorder.check("关闭索引时不能返回标题", disabled.isEmpty)
        let clip = DerivedSearchEntry(
            itemID: "shot:1", scopeID: nil, title: nil, plainText: "续航表现不错", date: record.updatedAt)
        let screenshot = await index.search(query: query, entries: [clip], consent: narrower, vault: vault)
        recorder.equal("允许索引时可查询截图已授权的内存正文", screenshot.count, 1)
        let off = await index.search(query: query, entries: [clip], consent: .none, vault: vault)
        recorder.check("关闭索引不返回内存里的截图正文", off.isEmpty)
    }

    private static func checkVault(_ recorder: FlowRecorder, tempRoot: URL) async throws {
        let baseURL = tempRoot.appendingPathComponent("derived", isDirectory: true)
        let keyURL = tempRoot.appendingPathComponent("keys/derived-v1.key")

        let consent = DerivedConsentSnapshot(
            autoTitle: true,
            index: true,
            text: true,
            speech: false,
            visual: false
        )
        let scopeID = "roots:" + String(DerivedDigest.hex("/Volumes/Alpha").prefix(24))
        let itemID = "rec:" + UUID().uuidString
        recorder.check("测试用 consent 允许标题", consent.allowsTitle)
        recorder.check("测试用 consent 允许正文", consent.allowsPassageText)

        let record = makeRecord(itemID: itemID, scopeID: scopeID, consent: consent)
        let vault = DerivedVault(baseURL: baseURL, keyURL: keyURL)
        try await checkCommit(recorder, vault: vault, record: record, consent: consent)
        try await checkPersistence(recorder, record: record, consent: consent, baseURL: baseURL, keyURL: keyURL)
        await checkSealed(recorder, vault: vault, record: record, consent: consent)
    }

    private static func makeRecord(
        itemID: String, scopeID: String, consent: DerivedConsentSnapshot
    ) -> DerivedRecord {
        let title = DerivedStoredTitle(
            kind: .manual,
            text: "Q4 评审",
            version: 1,
            generatedAt: nil,
            consentEpoch: consent.epoch,
            policyVersion: DerivedPolicy.version,
            locators: []
        )
        return DerivedRecord(
            itemID: itemID,
            scopeID: scopeID,
            sourceRevision: 1,
            consentEpoch: consent.epoch,
            policyVersion: DerivedPolicy.version,
            updatedAt: Date(timeIntervalSince1970: 1_800_000_000),
            title: title,
            passages: [
                DerivedStoredPassage(
                    segmentID: UUID(),
                    role: MediaPassageRole.audioMixed,
                    seconds: 14.2,
                    text: "续航表现不错",
                    rect: nil
                )
            ],
            coverage: DerivedCoverage(state: .complete, processedUnits: 1, totalUnits: 1)
        )

    }

    private static func checkCommit(
        _ recorder: FlowRecorder, vault: DerivedVault, record: DerivedRecord, consent: DerivedConsentSnapshot
    ) async throws {
        let scopeID = record.scopeID
        let itemID = record.itemID
        let revision = try await vault.commitIfCurrent(
            key: DerivedWriteKey(
                scopeID: scopeID,
                itemID: itemID,
                sourceRevision: 1,
                titleVersion: 0,
                consentEpoch: consent.epoch,
                policyVersion: DerivedPolicy.version
            ),
            record: record
        )
        recorder.equal("首次提交得到 revision 1", revision.value, 1)

        let titles = try await vault.titles(scopeID: scopeID)
        recorder.equal("标题按 item 读回", titles[itemID]?.text, "Q4 评审")
        recorder.equal("标题类型读回", titles[itemID]?.kind, .manual)
        do {
            _ = try await vault.commitIfCurrent(
                key: .init(
                    scopeID: scopeID, itemID: itemID, sourceRevision: 1, titleVersion: 0,
                    consentEpoch: consent.epoch, policyVersion: consent.policyVersion), record: record)
            recorder.check("迟到的任务不能覆盖手写名", false)
        } catch let error as DerivedVaultError {
            recorder.equal("迟到的任务不能覆盖手写名", error, .staleTitle)
        }

        let records = await vault.records(scopeID: scopeID, itemIDs: [itemID], consent: consent)
        recorder.equal("正文读回", records[itemID]?.passages.first?.text, "续航表现不错")
        recorder.close("正文位置读回为文件时间", records[itemID]?.passages.first?.seconds ?? -1, 14.2)
        recorder.equal("覆盖状态读回", records[itemID]?.coverage.state, .complete)
        await checkCachedSearch(recorder, vault: vault, record: record, consent: consent)
    }

    private static func checkPersistence(
        _ recorder: FlowRecorder, record: DerivedRecord, consent: DerivedConsentSnapshot, baseURL: URL, keyURL: URL
    ) async throws {
        let scopeID = record.scopeID
        let itemID = record.itemID
        let wrongKeyURL = keyURL.deletingLastPathComponent().appendingPathComponent("other-v1.key")
        try await checkWrongKey(recorder, record: record, consent: consent, baseURL: baseURL, wrongKeyURL: wrongKeyURL)
        let files = FlowFiles.contents(of: baseURL)
        recorder.check("磁盘上确有加密文件", files.count >= 2, "\(files.count) files")
        let plaintext = Data("续航表现不错".utf8)
        recorder.check(
            "落盘内容里没有正文明文",
            files.allSatisfy { $0.bytes.range(of: plaintext) == nil },
            "files=\(files.map(\.url.lastPathComponent))"
        )
        let shard = String(DerivedDigest.hex(scopeID).prefix(24))
        recorder.check(
            "只有提交过的分片落盘，查询异根不创建文件",
            files.allSatisfy { $0.url.deletingLastPathComponent().lastPathComponent == shard })
        let coldVault = DerivedVault(baseURL: baseURL, keyURL: keyURL)
        let reopened = await coldVault.records(scopeID: scopeID, itemIDs: [itemID], consent: consent)
        recorder.equal("重启后能通过认证清单重读", reopened[itemID]?.sourceRevision, 1)
        await coldVault.dropPassages()
        let cleared = DerivedVault(baseURL: baseURL, keyURL: keyURL)
        let afterClear = await cleared.records(scopeID: scopeID, itemIDs: [itemID], consent: consent)
        recorder.check("清索引后重启不能复活旧正文", afterClear.isEmpty)
        recorder.equal("清索引不删手写名", try await cleared.titles(scopeID: scopeID)[itemID]?.text, "Q4 评审")

    }

    private static func checkSealed(
        _ recorder: FlowRecorder, vault: DerivedVault, record: DerivedRecord, consent: DerivedConsentSnapshot
    ) async {
        let scopeID = record.scopeID
        let itemID = record.itemID
        await vault.seal()
        recorder.equal("seal 后状态为已封存", await vault.sealedState(), true)
        do {
            _ = try await vault.titles(scopeID: scopeID)
            recorder.check("seal 后标题读取被拒绝", false, "read succeeded")
        } catch let error as DerivedVaultError {
            recorder.equal("seal 后标题读取被拒绝", error, .sealed)
        } catch {
            recorder.check("seal 后标题读取被拒绝", false, "unexpected \(error)")
        }
        let afterSeal = await vault.records(scopeID: scopeID, itemIDs: [itemID], consent: consent)
        recorder.check("seal 后不返回任何记录", afterSeal.isEmpty)
        do {
            _ = try await vault.storeTitle(
                scopeID: scopeID,
                itemID: itemID,
                title: DerivedStoredTitle(
                    kind: .manual,
                    text: "封存后改名",
                    version: 2,
                    generatedAt: nil,
                    consentEpoch: consent.epoch,
                    policyVersion: DerivedPolicy.version,
                    locators: []
                )
            )
            recorder.check("seal 后写入标题被拒绝", false, "write succeeded")
        } catch let error as DerivedVaultError {
            recorder.equal("seal 后写入标题被拒绝", error, .sealed)
        } catch {
            recorder.check("seal 后写入标题被拒绝", false, "unexpected \(error)")
        }

    }

    private static func checkWrongKey(
        _ recorder: FlowRecorder, record: DerivedRecord, consent: DerivedConsentSnapshot, baseURL: URL, wrongKeyURL: URL
    ) async throws {
        let scopeID = record.scopeID
        let itemID = record.itemID
        let unrelatedKey = try CryptoService(keyURL: wrongKeyURL)
        let sealedBox = try unrelatedKey.encrypt(Data("probe".utf8))
        recorder.check("错钥确实建立了一把不同的密钥", !sealedBox.isEmpty)
        let wrongVault = DerivedVault(baseURL: baseURL, keyURL: wrongKeyURL)
        do {
            _ = try await wrongVault.titles(scopeID: scopeID)
            recorder.check("错钥读取 manifest 失败", false, "read succeeded")
        } catch let error as DerivedVaultError {
            recorder.equal("错钥读取 manifest 失败", error, .corrupted)
        } catch {
            recorder.check("错钥读取 manifest 失败", false, "unexpected \(error)")
        }
        let wrongRecords = await wrongVault.records(scopeID: scopeID, itemIDs: [itemID], consent: consent)
        recorder.check("错钥不返回任何正文", wrongRecords.isEmpty)
    }
}
