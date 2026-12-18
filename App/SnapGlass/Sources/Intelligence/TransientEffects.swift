import Foundation

// MARK: - 普通路径的副作用账本

/// 普通截图会产生的可观察副作用种类。
///
/// 记的是「发生过什么」，不是内容：没有像素、没有文字、没有路径、没有窗口名，
/// 所以可以安全地留在日志与测试断言里。
enum CaptureEffect: String, CaseIterable, Sendable {
    /// 写入会话内截图架。
    case shelf
    /// 触发发布回调（引导链、埋点开关）。
    case publish
    /// 写普通剪贴板。
    case clipboard
    /// 打开标注编辑器。
    case editor
    /// 置顶浮窗。
    case pin
    /// 写本地历史。
    case history
    /// 自动 OCR 或条码识别。
    case ocr
    /// 弹出叠加表面（选区遮罩、结果浮层）。
    case overlay
    /// 写文件（另存、导出）。
    case file
    /// 发起网络请求。
    case network
}

/// 一条副作用记录。
struct CaptureEffectEvent: Equatable, Sendable {
    /// 副作用种类。
    let kind: CaptureEffect
    /// 所属发布代次。
    let generation: UInt64
    /// 从该代次开始到本条记录的耗时（秒）。
    let elapsed: TimeInterval
}

/// 副作用账本。
///
/// 临时意图（摘取 / 收组 / 问选区）必须在这本账上留下 **0** 条记录；
/// 普通路径的既有行为则必须逐项保持原样。开关关闭时，序列与基线一致。
@MainActor
final class CaptureEffectRecorder {
    /// 进程内共享账本。
    static let shared = CaptureEffectRecorder()

    private var events: [CaptureEffectEvent] = []
    private var generation: UInt64 = 0
    private var generationStartedAt = ProcessInfo.processInfo.systemUptime
    private var lastElapsed: TimeInterval = 0

    /// 测试替身可接在这里观察事件；生产环境默认不做任何事。
    var sink: ((CaptureEffectEvent) -> Void)?

    private init() {}

    /// 当前的发布代次。
    var currentGeneration: UInt64 { generation }

    /// 开启一个新的发布代次，返回其编号。
    @discardableResult
    func beginGeneration() -> UInt64 {
        generation += 1
        generationStartedAt = ProcessInfo.processInfo.systemUptime
        lastElapsed = 0
        return generation
    }

    /// 记录一次副作用。
    func record(_ kind: CaptureEffect) {
        let now = ProcessInfo.processInfo.systemUptime
        // 只保留单调递增的耗时，避免系统时钟回拨让顺序看起来是负的。
        let elapsed = max(lastElapsed, now - generationStartedAt)
        lastElapsed = elapsed
        let event = CaptureEffectEvent(kind: kind, generation: generation, elapsed: elapsed)
        events.append(event)
        sink?(event)
    }

    /// 某个代次内的全部事件，按发生顺序。
    func events(for generation: UInt64) -> [CaptureEffectEvent] {
        events.filter { $0.generation == generation }
    }

    /// 清空账本（测试或锁屏清理时调用）。
    func reset() {
        events.removeAll()
        lastElapsed = 0
        generationStartedAt = ProcessInfo.processInfo.systemUptime
    }
}
