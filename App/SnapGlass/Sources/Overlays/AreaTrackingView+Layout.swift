import AppKit
import CaptureCore
import SharedKit

// MARK: - AreaTrackingView 动作栏定位与手柄

/// 动作栏定位、选区手柄命中与移动/缩放数学。
///
/// 这些都只在遮罩内部使用：定位按 `LiftActionBarLayout` 的纯值结果设置 frame，
/// 手柄数学只改 `selectionRect`，不碰任何发布路径。
extension AreaTrackingView {
    func positionActionBar(keepingSide: Bool = false) {
        guard !actionBar.isHidden, !selectionRect.isEmpty else { return }
        actionBar.layoutSubtreeIfNeeded()
        let result = CaptureChromeLayout.resolve(
            CaptureChromeLayoutInput(
                bounds: bounds,
                selection: selectionRect,
                dockSize: actionBar.dockFittingSize,
                barcodeSize: barcodePanel.isHidden ? nil : barcodePanel.preferredSize
            )
        )
        actionBar.setCompact(result.dockCompact)
        // Lift UI is retired; never inline the transient lift button.
        actionBar.showsLiftInline = false
        actionBar.frame = result.dockFrame
        actionBarAbove = result.dockSide == .above || result.dockSide == .topEdge
        if let barcodeFrame = result.barcodeFrame, !barcodePanel.isHidden {
            barcodePanel.frame = barcodeFrame
        }
    }

    /// 按当前会话类型重排动作栏。
    func positionActiveBar(keepingSide: Bool = false) {
        if purpose == .reuseSelection {
            positionReuseBar()
        } else {
            positionActionBar(keepingSide: keepingSide)
        }
    }

    func resetSelection() {
        pendingPreviousSelection = nil
        dismissBarcodePanel()
        cancelContextDetection()
        cancelQuickAnnotationEditing()
        isQuickMarkupExpanded = false
        actionBar.updateQuickAnnotation(state: quickAnnotation, expanded: false)
        actionBar.isHidden = true
        hoveredHandle = nil
        phase = .idle
        selectionRect = .zero
        freeformPoints = []
        if purpose == .reuseSelection {
            syncReuseBarAvailability()
        }
    }

    func hitHandle(at point: CGPoint) -> ResizeHandle? {
        handlePoints().first { _, center in
            CGRect(
                x: center.x - DS.Hit.handle / 2,
                y: center.y - DS.Hit.handle / 2,
                width: DS.Hit.handle,
                height: DS.Hit.handle
            ).contains(point)
        }?.key
    }

    func updateAdjustedSelection(action: DragAction, current: CGPoint) {
        switch action {
        case .move(let initial, let start):
            let deltaX = min(max(current.x - start.x, bounds.minX - initial.minX), bounds.maxX - initial.maxX)
            let deltaY = min(max(current.y - start.y, bounds.minY - initial.minY), bounds.maxY - initial.maxY)
            selectionRect = initial.offsetBy(dx: deltaX, dy: deltaY)
        case .resize(let handle, let initial, _):
            var minX = initial.minX
            var maxX = initial.maxX
            var minY = initial.minY
            var maxY = initial.maxY
            let point = current.clamped(to: bounds)
            if [.topLeft, .left, .bottomLeft].contains(handle) { minX = min(point.x, maxX - 5) }
            if [.topRight, .right, .bottomRight].contains(handle) { maxX = max(point.x, minX + 5) }
            if [.bottomLeft, .bottom, .bottomRight].contains(handle) { minY = min(point.y, maxY - 5) }
            if [.topLeft, .top, .topRight].contains(handle) { maxY = max(point.y, minY + 5) }
            selectionRect = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        }
    }
}
