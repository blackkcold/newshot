import CoreGraphics

/// 一个必须等到鼠标抬起才允许执行的选区点击类型。
///
/// 动作栏/复用小栏/条码结果浮层的兜底命中、以及选中态双击复制都不能在 `mouseDown`
/// 时同步取图：否则鼠标仍按着就开始采样，而且遮罩会在 `mouseUp` 之前关闭，
/// 把松开事件漏给下方 App。
enum AreaSelectionDeferredClickKind: Equatable, Sendable {
    case actionBar
    case annotationBar
    case reuseBar
    case barcodePanel
    case doubleClickCopy
}

/// 一次延迟点击及其按下时命中的具体目标。
///
/// `targetFrame` 使用 `AreaTrackingView` 的本地坐标，限制在一个按钮、一个文本字段
/// 或当前选区上，避免移出原控件后在另一个按钮上抬起时误触。
struct AreaSelectionDeferredClick: Equatable, Sendable {
    let kind: AreaSelectionDeferredClickKind
    let targetFrame: CGRect
}

/// 选区点击延迟判定。
///
/// `mouseDown` 只登记意图；`mouseUp` 仅在仍位于按下时的同一目标内解析一次并清空；
/// 轻微手抖仍算点击，移出目标或取消则放弃，保证每次按下最多触发一个动作。
struct AreaSelectionClickDeferral: Equatable, Sendable {
    private(set) var pending: AreaSelectionDeferredClick?

    /// 登记一个等待鼠标抬起的点击。
    mutating func deferClick(
        _ kind: AreaSelectionDeferredClickKind,
        targetFrame: CGRect
    ) {
        pending = AreaSelectionDeferredClick(kind: kind, targetFrame: targetFrame)
    }

    /// 关闭会话或明确取消时清空待执行点击。
    mutating func cancel() {
        pending = nil
    }

    /// 在 `mouseUp` 时解析点击；只有仍落在同一目标内才返回，并始终清空挂起状态。
    mutating func resolve(point: CGPoint) -> AreaSelectionDeferredClickKind? {
        guard let pending else { return nil }
        self.pending = nil
        return pending.targetFrame.contains(point) ? pending.kind : nil
    }
}
