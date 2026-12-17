import CoreGraphics
import Foundation

/// Group A: the transient capture path that must never publish the wrong pixels,
/// the lift card deadlines, and the one-shot capture coordinator.
enum FlowGroupA {
    @MainActor
    static func run(tempRoot: URL) async throws -> FlowGroupReport {
        let recorder = FlowRecorder(
            group: "a",
            title: "transient payload, lift card deadlines, capture coordinator"
        )
        try checkPayload(recorder)
        try checkParts(recorder)
        try await checkPicker(recorder)
        try checkCoordinator(recorder)
        try checkSupersededSession(recorder)
        try await checkCardHandoff(recorder)
        try checkCardDeadlines(recorder)
        return recorder.report()
    }

    // MARK: - Safe payload

    /// A frozen 200x100 frame of a 100x50 pt display: exactly 2 device pixels per point.
    private static func checkPayload(_ recorder: FlowRecorder) throws {
        let frozen = try FlowTestImages.require(width: 200, height: 100)
        let display = CGRect(x: 0, y: 0, width: 100, height: 50)

        let integral = try SafePayloadBuilder.payload(
            fromFrozenFrame: frozen,
            quartzRect: CGRect(x: 10, y: 10, width: 20, height: 10),
            displayFrame: display,
            normalizedPath: nil
        )
        recorder.equal("2x 缩放下 20x10 pt 选区裁成 40x20 px", integral.width, 40)
        recorder.equal("裁切高度按像素换算", integral.height, 20)
        recorder.check(
            "成片拥有独立像素缓冲，不与冻结帧共享",
            integral.dataProvider !== frozen.dataProvider,
            "shared provider would let a later frame overwrite the payload"
        )

        let fractional = try SafePayloadBuilder.payload(
            fromFrozenFrame: frozen,
            quartzRect: CGRect(x: 10.3, y: 10.6, width: 20.4, height: 9.4),
            displayFrame: display,
            normalizedPath: nil
        )
        recorder.equal("分数坐标向下取整起点后宽度向上取整", fractional.width, 41)
        recorder.equal("分数坐标高度向上取整", fractional.height, 19)

        recorder.failure(
            "选区越过显示器边界被拒绝",
            TransientCaptureError.selectionOutsideDisplay
        ) {
            _ = try SafePayloadBuilder.payload(
                fromFrozenFrame: frozen,
                quartzRect: CGRect(x: 95, y: 10, width: 20, height: 10),
                displayFrame: display,
                normalizedPath: nil
            )
        }

        recorder.failure(
            "小于 0.5 pt 的选区被拒绝",
            TransientCaptureError.selectionTooSmall
        ) {
            _ = try SafePayloadBuilder.payload(
                fromFrozenFrame: frozen,
                quartzRect: CGRect(x: 10, y: 10, width: 0.4, height: 10),
                displayFrame: display,
                normalizedPath: nil
            )
        }
    }

    // MARK: - Coordinator

    @MainActor
    private static func checkCoordinator(_ recorder: FlowRecorder) throws {
        let coordinator = TransientCaptureCoordinator.shared
        coordinator.reset()
        defer { coordinator.reset() }

        let sessionID = coordinator.beginSession()
        let generation = coordinator.nextGeneration()
        let ticket = SelectionTicket(
            sessionID: sessionID,
            displayID: 1,
            generation: generation,
            geometryRevision: 7,
            contentRevision: 1
        )

        guard let first = coordinator.claim(ticket, intent: .lift) else {
            throw FlowCLIError.setup("first claim of a fresh ticket was refused")
        }
        recorder.check(
            "新代次首次 claim 获准",
            first.ticket == ticket,
            "ticket \(generation)"
        )
        recorder.check(
            "在途期间重复 claim 被拒绝",
            coordinator.claim(ticket, intent: .lift) == nil,
            "a double confirm must not produce two cards"
        )

        coordinator.release(first)
        recorder.check("释放后不再处于取图状态", !coordinator.isCapturingTransient)
        guard let second = coordinator.claim(ticket, intent: .lift) else {
            throw FlowCLIError.setup("re-claim after release failed")
        }
        recorder.check("失败释放后同一票号可以重试", second.ticket == ticket)

        coordinator.markInstalled(second)
        recorder.check(
            "安装后同一代次不再获准",
            coordinator.claim(ticket, intent: .lift) == nil
        )

        let sameGeneration = SelectionTicket(
            sessionID: sessionID,
            displayID: 1,
            generation: generation,
            geometryRevision: 7,
            contentRevision: 2
        )
        recorder.check(
            "同代次但内容版本更新的票号也被拒绝",
            coordinator.claim(sameGeneration, intent: .collect) == nil,
            "one confirmation installs once; the next capture asks for a new generation"
        )

        try checkNextGeneration(recorder, previous: sameGeneration)
    }

    @MainActor
    private static func checkNextGeneration(_ recorder: FlowRecorder, previous: SelectionTicket) throws {
        let coordinator = TransientCaptureCoordinator.shared
        let sessionID = previous.sessionID
        let nextGeneration = coordinator.nextGeneration()
        let fresh = SelectionTicket(
            sessionID: sessionID,
            displayID: 1,
            generation: nextGeneration,
            geometryRevision: 7,
            contentRevision: 2
        )
        guard let current = coordinator.claim(fresh, intent: .collect) else {
            throw FlowCLIError.setup("a new generation was refused")
        }
        recorder.check("新代次 claim 获准", current.ticket == fresh, "ticket \(nextGeneration)")
        recorder.check(
            "旧代次在新代次获准后被拒绝",
            coordinator.claim(previous, intent: .lift) == nil
        )
        recorder.check(
            "在途票号仍是当前票号",
            coordinator.isStillCurrent(current)
        )
        coordinator.release(current)

        coordinator.endSession(sessionID)
        let afterEnd = SelectionTicket(
            sessionID: sessionID,
            displayID: 1,
            generation: nextGeneration,
            geometryRevision: 7,
            contentRevision: 3
        )
        recorder.check(
            "会话结束后 claim 被拒绝",
            coordinator.claim(afterEnd, intent: .lift) == nil
        )
        recorder.check(
            "会话结束后票号不再有效",
            !coordinator.isStillCurrent(current)
        )
    }

    @MainActor
    private static func checkSupersededSession(_ recorder: FlowRecorder) throws {
        let coordinator = TransientCaptureCoordinator.shared
        coordinator.reset()
        defer { coordinator.reset() }
        func ticket(_ session: UUID) -> SelectionTicket {
            SelectionTicket(
                sessionID: session, displayID: 1, generation: coordinator.nextGeneration(),
                geometryRevision: 1, contentRevision: 1)
        }
        let previous = ticket(coordinator.beginSession())
        guard let old = coordinator.claim(previous, intent: .lift) else { throw FlowCLIError.setup("old session") }
        coordinator.release(old)
        recorder.check("放弃的票号不能交付迟到的像素", !coordinator.isStillCurrent(old))
        guard let retry = coordinator.claim(previous, intent: .lift) else { throw FlowCLIError.setup("retry") }
        recorder.check("同票重试只允许新尝试交付", !coordinator.isStillCurrent(old) && coordinator.isStillCurrent(retry))
        coordinator.release(old)
        recorder.check("同票重试时迟到的旧释放不解除新锁", coordinator.isCapturingTransient)
        let latest = ticket(coordinator.beginSession())
        recorder.check("新会话取代旧会话后旧票立即失效", !coordinator.isStillCurrent(retry))
        let current = coordinator.claim(latest, intent: .collect)
        recorder.check("新会话能立即确认，不被旧会话卡住", current != nil)
        coordinator.endSession(previous.sessionID)
        coordinator.markInstalled(retry)
        recorder.check("迟到的安装回调不能重新激活旧会话", !coordinator.isCurrentSession(previous.sessionID))
        recorder.check("迟到的回调不影响新票号", current.map { coordinator.isStillCurrent($0) } == true)
        coordinator.endSession(latest.sessionID)
        recorder.check("结束当前会话解除取图锁", !coordinator.isCapturingTransient)
    }

    @MainActor
    private static func checkCardHandoff(_ recorder: FlowRecorder) async throws {
        let now = Date()
        let image = try FlowGroupC.makeTableFixture()
        let card = LiftCardModel(source: .transient(UUID()), image: image, seed: nil, now: now)
        recorder.check("编码未完成不拖出、不复制", !card.canDrag && !card.canCopy)
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(10))
        while card.visiblePayload == nil && card.contentFailure == nil && clock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        guard let png = card.visiblePayload?.pngData else { throw FlowCLIError.setup("card PNG") }
        recorder.check("原图准备完成后可以拖出和复制", card.canDrag && card.canCopy)
        recorder.check("拖出原图字节对应当前卡片", png == LiftImageCodec.pngData(image))
        card.setDragging(true, now: now)
        recorder.check("拖动中不允许重复起拖", !card.canDrag)
        card.fold(now: now)
        recorder.check("拖动中不折回", !card.isFolded)
        card.setDragging(false, now: now)
        card.fold(now: now)
        recorder.check("折回后不能拖出", !card.canDrag)
        card.unfold(now: now)
        recorder.check("展开后仍能交付同一张图", card.canDrag && card.visiblePayload?.pngData == png)
        card.select(.text)
        let textDeadline = clock.now.advanced(by: .seconds(20))
        while card.isBusy && clock.now < textDeadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        recorder.check("卡片文字识别得到合成图价格", card.visiblePayload?.text?.contains("5999") == true)
        recorder.check("文字只交付文本，不夹带原图", card.canCopy && card.visiblePayload?.pngData == nil)
        card.select(.original)
        recorder.check("切回原图恢复同一份 PNG", card.visiblePayload?.pngData == png)
        card.close()
        recorder.check("关闭卡片撤回所有可交付内容", !card.canDrag && !card.canCopy && card.payloads.isEmpty)
    }

    // MARK: - Card deadlines

    @MainActor
    private static func checkCardDeadlines(_ recorder: FlowRecorder) throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let image = try FlowTestImages.require(width: 40, height: 30)

        let folding = LiftCardModel(
            source: .transient(UUID()),
            image: image,
            seed: nil,
            now: now
        )
        recorder.equal(
            "指针离开 9 秒时卡片不折回",
            folding.evaluate(now: now.addingTimeInterval(9)),
            LiftCardEvent.none
        )
        recorder.equal(
            "指针离开 10 秒时卡片折回",
            folding.evaluate(now: now.addingTimeInterval(10)),
            LiftCardEvent.fold
        )
        recorder.check("折回后状态为已折叠", folding.isFolded)
        recorder.equal(
            "已折叠的卡片不再重复折回",
            folding.evaluate(now: now.addingTimeInterval(11)),
            LiftCardEvent.none
        )

        checkExpiry(recorder, image: image, now: now)
    }

    @MainActor
    private static func checkExpiry(_ recorder: FlowRecorder, image: CGImage, now: Date) {
        let idle = LiftCardModel(
            source: .transient(UUID()),
            image: image,
            seed: nil,
            now: now
        )
        idle.setPointerInside(true, now: now)
        recorder.equal(
            "空闲 800 秒仍为活动状态",
            idle.evaluate(now: now.addingTimeInterval(800)),
            LiftCardEvent.none
        )
        recorder.equal("空闲 800 秒的到期阶段", idle.expiry, LiftExpiryPhase.active)
        recorder.equal(
            "空闲 899 秒仍不清理",
            idle.evaluate(now: now.addingTimeInterval(899)),
            LiftCardEvent.none
        )
        recorder.equal("空闲 899 秒进入即将到期", idle.expiry, LiftExpiryPhase.expiringSoon)
        recorder.equal(
            "空闲 900 秒即到期清理",
            idle.evaluate(now: now.addingTimeInterval(900)),
            LiftCardEvent.expire
        )
        recorder.equal("空闲到期后的阶段", idle.expiry, LiftExpiryPhase.expired)

        let hard = LiftCardModel(
            source: .transient(UUID()),
            image: image,
            seed: nil,
            now: now
        )
        for step in 1...11 {
            let moment = now.addingTimeInterval(300 * Double(step))
            hard.touch(now: moment)
            _ = hard.evaluate(now: moment)
        }
        recorder.equal(
            "持续交互 3305 秒时仍可显示但已提示",
            hard.evaluate(now: now.addingTimeInterval(3305)),
            LiftCardEvent.none
        )
        recorder.equal("持续交互 3305 秒进入即将到期", hard.expiry, LiftExpiryPhase.expiringSoon)
        recorder.equal(
            "创建满 3600 秒后即使持续交互也到期",
            hard.evaluate(now: now.addingTimeInterval(3600)),
            LiftCardEvent.expire
        )
        recorder.equal("硬上限到期后的阶段", hard.expiry, LiftExpiryPhase.expired)
        recorder.close(
            "剩余秒数取两个截止时间中较小者",
            Double(
                LiftLifecyclePolicy.secondsRemaining(
                    createdAt: hard.createdAt,
                    lastActivity: hard.lastActivity,
                    now: now.addingTimeInterval(3500)
                )
            ),
            100
        )
    }
}
