import Foundation

// MARK: - 录屏期间的表面抑制

/// 录屏期间把临时表面整体收起。
///
/// 首版策略：录屏中不展示手边卡、本组条与核对板。停止且抑制解除后只恢复
/// 非敏感计数，由用户手动展开——这里只负责把「收起 / 恢复」做对，不替用户
/// 决定要不要再看。
@MainActor
final class TransientRecordingSuppression {
    /// 进程内共享实例。
    static let shared = TransientRecordingSuppression()

    private var isSuppressed = false

    private init() {}

    /// 当前是否因为录屏而收起临时表面。
    var isActive: Bool { isSuppressed }

    /// 按录屏状态切换抑制；重复调用不会重复压栈。
    func update(isRecording: Bool) {
        guard isRecording != isSuppressed else { return }
        isSuppressed = isRecording
        if isRecording {
            LiftWorkspace.shared.suppress()
        } else {
            LiftWorkspace.shared.resume()
        }
    }
}
