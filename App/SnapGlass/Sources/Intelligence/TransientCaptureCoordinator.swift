import Foundation

// MARK: - 临时取图会话

/// 临时路径的唯一状态机。
///
/// 负责三件容易做错的事：一次确认只允许一次成片、迟到的代次不得覆盖新结果、
/// 同一张图不会因为鼠标双击加回车被派发两次。像素、文字与路径都不进这里。
@MainActor
final class TransientCaptureCoordinator {
    /// 进程内唯一实例：截图入口与表面宿主共享同一份代次记录。
    static let shared = TransientCaptureCoordinator()

    /// 一次已获准开始的临时取图。
    struct Claim: Equatable {
        /// 旧尝试的释放或安装回调不能操作同一票号的新尝试。
        let attemptID = UUID()
        /// 本次确认的票号。
        let ticket: SelectionTicket
        /// 确认去向。
        let intent: TransientIntent
    }

    private var activeSessions: [UUID: UInt64] = [:]
    private var installedContentRevisions: [UUID: UInt64] = [:]
    private var inFlight: Claim?
    private var installed: Set<InstalledKey> = []
    private var lastGeneration: UInt64 = 0

    private struct InstalledKey: Hashable {
        let sessionID: UUID
        let generation: UInt64
    }

    private init() {}

    // MARK: 会话

    /// 开始一次选区会话；同一时刻只保留一个前台会话。
    @discardableResult
    func beginSession(id: UUID = UUID()) -> UUID {
        reset()
        activeSessions[id] = 0
        return id
    }

    /// 结束会话；属于它的在途确认一并作废。
    func endSession(_ sessionID: UUID) {
        activeSessions.removeValue(forKey: sessionID)
        if inFlight?.ticket.sessionID == sessionID {
            inFlight = nil
        }
    }

    /// 会话是否仍是前台会话。
    func isCurrentSession(_ sessionID: UUID) -> Bool {
        activeSessions[sessionID] != nil
    }

    /// 分配一个单调递增的确认代次。
    func nextGeneration() -> UInt64 {
        lastGeneration += 1
        return lastGeneration
    }

    // MARK: 确认

    /// 申请一次成片权。
    ///
    /// - Returns: 获准时返回凭据；已在取图、会话已结束、代次过期或该代次
    ///   已经安装过时返回 `nil`。调用方拿到 `nil` 必须静默返回，不重试。
    func claim(_ ticket: SelectionTicket, intent: TransientIntent) -> Claim? {
        guard inFlight == nil else { return nil }
        guard let accepted = activeSessions[ticket.sessionID], ticket.generation > accepted else {
            return nil
        }
        guard !installed.contains(InstalledKey(sessionID: ticket.sessionID, generation: ticket.generation))
        else { return nil }
        // 同一块选区只允许装一次：双击加回车不会变成两张卡。
        guard ticket.contentRevision > (installedContentRevisions[ticket.sessionID] ?? 0) else {
            return nil
        }
        let claim = Claim(ticket: ticket, intent: intent)
        inFlight = claim
        return claim
    }

    /// 放弃一次成片权（失败、取消或被新代次顶掉）。
    func release(_ claim: Claim) {
        if inFlight == claim {
            inFlight = nil
        }
    }

    /// 标记该代次已经安装到表面。
    ///
    /// 只有安装成功后才调用：安装前的失败仍允许同一会话重新框选再取。
    func markInstalled(_ claim: Claim) {
        guard isStillCurrent(claim) else { return }
        installed.insert(
            InstalledKey(sessionID: claim.ticket.sessionID, generation: claim.ticket.generation)
        )
        activeSessions[claim.ticket.sessionID] = claim.ticket.generation
        let previous = installedContentRevisions[claim.ticket.sessionID] ?? 0
        installedContentRevisions[claim.ticket.sessionID] = max(previous, claim.ticket.contentRevision)
        inFlight = nil
    }

    /// 异步等待后只有当前会话中仍在取图的这一次尝试可以交付。
    func isStillCurrent(_ claim: Claim) -> Bool {
        inFlight == claim && isCurrentSession(claim.ticket.sessionID)
    }

    /// 当前是否有一次确认正在取图。
    var isCapturingTransient: Bool { inFlight != nil }

    /// 清空全部状态（锁屏、退出、撤权时调用）。
    func reset() {
        activeSessions.removeAll()
        installedContentRevisions.removeAll()
        installed.removeAll()
        inFlight = nil
    }
}
