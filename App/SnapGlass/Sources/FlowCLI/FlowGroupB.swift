import CoreGraphics
import Foundation

/// Group B: the temporary group's slot, byte and pixel budget.
///
/// The 16 Mpx per-member ceiling and the working-set ceiling are separate guards,
/// so each is asserted on its own state instead of reading one as the other.
enum FlowGroupB {
    @MainActor
    static func run(tempRoot: URL) throws -> FlowGroupReport {
        let recorder = FlowRecorder(group: "b", title: "lift collection budget and expiry")
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        try checkMemberSlots(recorder, now: now)
        try checkReuse(recorder, now: now)
        checkPixelCeiling(recorder)
        checkByteCeilings(recorder)
        checkRelease(recorder)
        checkWorkingSet(recorder)
        checkExpiry(recorder, now: now)
        return recorder.report()
    }

    @MainActor
    private static func checkReuse(_ recorder: FlowRecorder, now: Date) throws {
        let image = try FlowTestImages.require(width: 48, height: 48)
        func seed(_ offset: CGFloat) -> LiftSeed {
            LiftSeed(
                displayID: 8, displayFrame: CGRect(x: 0, y: 0, width: 800, height: 800),
                pixelSize: CGSize(width: 1600, height: 1600), rect: CGRect(x: offset, y: 50, width: 24, height: 24),
                rotation: 0)
        }
        let model = LiftCollectionModel(now: now, seed: nil, onReuse: { _ in })
        func add(_ offset: CGFloat) -> LiftCollectionState.InsertionFailure? {
            model.insert(image: image, seed: seed(offset), source: .transient(UUID()), now: now)
        }
        recorder.check("同一图片的两次明确动作可以收组", add(10) == nil && add(20) == nil && model.count == 2)
        recorder.equal("再摘使用最近一次确认的几何", model.seed, seed(20))
        model.setMemoryConstrained(true)
        recorder.equal("内存受限时拒绝新成员", add(30), .workingSet)
        recorder.equal("失败不改变再摘框", model.seed, seed(20))
        model.undoLastJoin(now: now.addingTimeInterval(9))
        recorder.equal("撤销后只保留第一张的框", model.seed, seed(10))
        model.setMemoryConstrained(false)
        _ = add(40)
        model.undoLastJoin(now: now.addingTimeInterval(10))
        recorder.equal("十秒边界撤销已失效", model.count, 2)
        model.trimThumbnails()
        _ = model.removeNewest(now: now.addingTimeInterval(11))
        recorder.check("内存警告后删除成员不会复活旧缩略图", model.members.first?.thumbnail == nil)
        model.touch(now: now.addingTimeInterval(890))
        recorder.equal("操作中不按创建后十五分钟误清组", model.evaluate(now: now.addingTimeInterval(901)), .none)
        recorder.equal("操作重置空闲倒计时", model.remainingSeconds, 889)
        model.touch(now: now.addingTimeInterval(3599))
        recorder.equal("操作不延长一小时硬上限", model.evaluate(now: now.addingTimeInterval(3600)), .expire)
        model.invalidateAll(now: now)
        recorder.check("失效后无法交付成员图", model.hasMissingMember && model.memberImages.isEmpty)
        recorder.check("无有效成员不再保留复用框", model.seed == nil)
    }

    // MARK: - Slots

    private static func checkMemberSlots(_ recorder: FlowRecorder, now: Date) throws {
        var state = LiftCollectionState(createdAt: now, lastActivity: now)
        var inserted = 0
        var failureNote = "none"
        for index in 0..<8 {
            let image = try FlowTestImages.require(width: 100, height: 100, tint: UInt8(20 * (index + 1)))
            let identifier = UUID()
            let reservation = LiftBudget.Reservation(
                encodedBytes: 1_000,
                thumbnailBytes: 100,
                pixelCount: LiftBudget.pixelCount(of: image)
            )
            if let failure = state.reserve(reservation, for: identifier) {
                failureNote = "reserve #\(index + 1) refused with \(failure)"
                break
            }
            let member = LiftMember(
                id: identifier,
                source: .transient(UUID()),
                seed: nil,
                image: image,
                thumbnail: nil,
                encodedBytes: reservation.encodedBytes,
                thumbnailBytes: reservation.thumbnailBytes,
                addedAt: now
            )
            if let failure = state.commit(member) {
                failureNote = "commit #\(index + 1) refused with \(failure)"
                break
            }
            inserted += 1
        }
        recorder.check(
            "8 张真实位图全部写入临时组",
            inserted == 8 && state.memberCount == 8,
            failureNote
        )
        recorder.equal("8 张后编码字节累计", state.encodedBytes, 8_000)
        recorder.equal("8 张后缩略图字节累计", state.thumbnailBytes, 800)
        recorder.equal("8 张后像素累计", state.pixelCount, 80_000)

        let ninth = LiftBudget.Reservation(encodedBytes: 1_000, thumbnailBytes: 100, pixelCount: 10_000)
        recorder.equal(
            "第 9 张返回 .full 且不改变计数",
            state.reserve(ninth, for: UUID()),
            .full
        )
        recorder.equal("第 9 张被拒后成员数仍为 8", state.memberCount, 8)
        recorder.equal("第 9 张被拒后字节数不变", state.encodedBytes, 8_000)
        state.trimThumbnails()
        state.trimThumbnails()
        recorder.equal("重复释放缩略图仅归还一次预算", state.thumbnailBytes, 0)
        recorder.equal("释放缩略图保留原图预算", state.encodedBytes, 8_000)
        guard let first = state.members.first else { throw FlowCLIError.setup("group member") }
        state.invalidate(source: first.source)
        recorder.equal("来源撤销后只失效对应成员", state.members.filter(\.isValid).count, 7)
        recorder.equal("来源撤销不改变序号", state.members.first?.id, first.id)
        state.invalidateAll()
        recorder.check("清组后不可继续交付旧像素", state.members.allSatisfy { !$0.isValid && $0.thumbnail == nil })

        try checkRejectedCommits(recorder, now: now)
    }

    private static func checkRejectedCommits(_ recorder: FlowRecorder, now: Date) throws {
        var empty = LiftCollectionState(createdAt: now, lastActivity: now)
        let orphan = LiftMember(
            id: UUID(),
            source: .shelf(UUID()),
            seed: nil,
            image: try FlowTestImages.require(width: 8, height: 8),
            thumbnail: nil,
            encodedBytes: 1,
            thumbnailBytes: 1,
            addedAt: now
        )
        recorder.equal("未预留直接提交返回 .duplicate", empty.commit(orphan), .duplicate)
        recorder.check("未预留的提交不留下成员", empty.memberCount == 0)

        // A mismatched commit keeps its reservation, so the caller's release still
        // returns the budget instead of charging the group for a member nobody got.
        var mismatched = LiftCollectionState(createdAt: now, lastActivity: now)
        let reservedID = UUID()
        _ = mismatched.reserve(
            LiftBudget.Reservation(encodedBytes: 4_096, thumbnailBytes: 512, pixelCount: 100),
            for: reservedID
        )
        let wrongMember = LiftMember(
            id: reservedID,
            source: .shelf(UUID()),
            seed: nil,
            image: try FlowTestImages.require(width: 10, height: 10),
            thumbnail: nil,
            encodedBytes: 1,
            thumbnailBytes: 1,
            addedAt: now
        )
        recorder.equal("计数不匹配的提交被拒绝", mismatched.commit(wrongMember), .duplicate)
        recorder.equal("被拒后预留仍然保留", mismatched.reservedCount, 1)
        recorder.equal("被拒后编码字节仍由预留占用", mismatched.encodedBytes, 4_096)
        recorder.equal("被拒后缩略图字节仍由预留占用", mismatched.thumbnailBytes, 512)
        recorder.equal("被拒后像素仍由预留占用", mismatched.pixelCount, 100)
        recorder.check("被拒后没有成员写入", mismatched.memberCount == 0)

        mismatched.release(memberID: reservedID)
        recorder.equal("调用方 release 后编码字节归还", mismatched.encodedBytes, 0)
        recorder.equal("调用方 release 后缩略图字节归还", mismatched.thumbnailBytes, 0)
        recorder.equal("调用方 release 后像素归还", mismatched.pixelCount, 0)
        recorder.equal("调用方 release 后预留数归零", mismatched.reservedCount, 0)
        recorder.check("调用方 release 后组为空", mismatched.isEmpty)
    }

    // MARK: - Pixel ceiling

    private static func checkPixelCeiling(_ recorder: FlowRecorder) {
        var state = LiftCollectionState(createdAt: Date(), lastActivity: Date())
        recorder.equal(
            "单张正好 16 Mpx 可预留",
            state.reserve(
                LiftBudget.Reservation(encodedBytes: 10, thumbnailBytes: 10, pixelCount: 16_000_000),
                for: UUID()
            ),
            nil
        )
        recorder.equal(
            "单张 16 Mpx + 1 返回 .pixels",
            state.reserve(
                LiftBudget.Reservation(encodedBytes: 10, thumbnailBytes: 10, pixelCount: 16_000_001),
                for: UUID()
            ),
            .pixels
        )
        recorder.equal("像素上限拒绝不计入累计", state.pixelCount, 16_000_000)
    }

    // MARK: - Byte ceilings

    private static func checkByteCeilings(_ recorder: FlowRecorder) {
        var encodedState = LiftCollectionState(createdAt: Date(), lastActivity: Date())
        recorder.equal(
            "编码字节正好 64 MiB 可预留",
            encodedState.reserve(
                LiftBudget.Reservation(
                    encodedBytes: LiftBudget.maximumEncodedBytes,
                    thumbnailBytes: 0,
                    pixelCount: 10
                ),
                for: UUID()
            ),
            nil
        )
        recorder.equal(
            "编码字节超过 64 MiB 返回 .encodedBytes",
            encodedState.reserve(
                LiftBudget.Reservation(
                    encodedBytes: LiftBudget.maximumEncodedBytes + 1,
                    thumbnailBytes: 0,
                    pixelCount: 10
                ),
                for: UUID()
            ),
            .encodedBytes
        )

        var thumbnailState = LiftCollectionState(createdAt: Date(), lastActivity: Date())
        recorder.equal(
            "缩略图字节正好 8 MiB 可预留",
            thumbnailState.reserve(
                LiftBudget.Reservation(
                    encodedBytes: 10,
                    thumbnailBytes: LiftBudget.maximumThumbnailBytes,
                    pixelCount: 10
                ),
                for: UUID()
            ),
            nil
        )
        recorder.equal(
            "缩略图字节超过 8 MiB 返回 .thumbnailBytes",
            thumbnailState.reserve(
                LiftBudget.Reservation(encodedBytes: 10, thumbnailBytes: 1, pixelCount: 10),
                for: UUID()
            ),
            .thumbnailBytes
        )
    }

    // MARK: - Release

    private static func checkRelease(_ recorder: FlowRecorder) {
        var state = LiftCollectionState(createdAt: Date(), lastActivity: Date())
        let identifier = UUID()
        let reservation = LiftBudget.Reservation(
            encodedBytes: 4_096,
            thumbnailBytes: 512,
            pixelCount: 100
        )
        _ = state.reserve(reservation, for: identifier)
        recorder.equal("预留后编码字节计入", state.encodedBytes, 4_096)
        recorder.equal("预留后缩略图字节计入", state.thumbnailBytes, 512)
        recorder.equal("预留后像素计入", state.pixelCount, 100)
        recorder.equal("预留后计入预留数", state.reservedCount, 1)

        state.release(memberID: identifier)
        recorder.equal("释放后编码字节归还", state.encodedBytes, 0)
        recorder.equal("释放后缩略图字节归还", state.thumbnailBytes, 0)
        recorder.equal("释放后像素归还", state.pixelCount, 0)
        recorder.equal("释放后预留数归零", state.reservedCount, 0)
        recorder.check("释放后临时组为空", state.isEmpty)

        state.release(memberID: identifier)
        recorder.equal("重复释放不会把计数减成负数", state.encodedBytes, 0)
    }

    // MARK: - Working set

    private static func checkWorkingSet(_ recorder: FlowRecorder) {
        var state = LiftCollectionState(createdAt: Date(), lastActivity: Date())
        let member = LiftBudget.Reservation(
            encodedBytes: 10,
            thumbnailBytes: 10,
            pixelCount: 16_000_000
        )
        recorder.equal("工作集第 1 张 16 Mpx 可预留", state.reserve(member, for: UUID()), nil)
        recorder.equal("工作集第 2 张 16 Mpx 可预留", state.reserve(member, for: UUID()), nil)
        recorder.equal(
            "工作集第 3 张返回 .workingSet（每张都没超过单张上限）",
            state.reserve(member, for: UUID()),
            .workingSet
        )
        recorder.equal("工作集拒绝后像素累计停在 32 Mpx", state.pixelCount, 32_000_000)
    }

    // MARK: - Expiry

    private static func checkExpiry(_ recorder: FlowRecorder, now: Date) {
        let state = LiftCollectionState(createdAt: now, lastActivity: now)
        recorder.equal("组在 60 秒仍活动", state.phase(now: now.addingTimeInterval(60)), .active)
        recorder.equal(
            "组在 840 秒进入即将到期",
            state.phase(now: now.addingTimeInterval(840)),
            .expiringSoon
        )
        recorder.equal(
            "组在 900 秒到期",
            state.phase(now: now.addingTimeInterval(900)),
            .expired
        )
        recorder.equal(
            "组在 840 秒时剩余 60 秒",
            state.secondsUntilExpiry(now: now.addingTimeInterval(840)),
            60
        )
    }
}
