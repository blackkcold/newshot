import AppKit
import CaptureCore
import SharedKit

// MARK: - AreaTrackingView 几何与键盘

/// 选区几何、坐标映射与键盘归属。
///
/// 按键由「当前确实有焦点的表面」解释：遮罩本身负责方向键微调与 Esc/Return，
/// 焦点在动作栏按钮上时交给按钮。复用会话只保留方向键、Tab 与 Esc。
extension AreaTrackingView {
    func boundingRect(for points: [CGPoint]) -> CGRect {
        guard let first = points.first else { return .zero }
        return points.dropFirst().reduce(CGRect(origin: first, size: .zero)) { rect, point in
            rect.union(CGRect(origin: point, size: .zero))
        }
    }

    /// 将当前选区同时映射为 AppKit 全局点矩形与 Quartz 全局矩形。
    ///
    /// AppKit 矩形直接透传用于置顶面板（面板 frame 即 AppKit 点坐标），
    /// Quartz 矩形仅用于截图裁剪路径。
    func selectionRects() -> (appKit: CGRect, quartz: CGRect) {
        guard let window else { return (selectionRect, selectionRect) }
        let windowRect = convert(selectionRect, to: nil)
        let appKitRect = window.convertToScreen(windowRect)
        let center = CGPoint(x: appKitRect.midX, y: appKitRect.midY)
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }),
            let displayID = screen.deviceDescription[
                NSDeviceDescriptionKey("NSScreenNumber")
            ] as? CGDirectDisplayID
        else {
            return (appKitRect, appKitRect)
        }

        let quartz =
            ScreenCoordinateGeometry.quartzRect(
                from: appKitRect,
                appKitScreenFrame: screen.frame,
                quartzScreenFrame: CGDisplayBounds(displayID)
            ) ?? appKitRect
        return (appKitRect, quartz)
    }

    func freeformPath() -> CGPath {
        let path = CGMutablePath()
        guard let first = freeformPoints.first else { return path }
        path.move(to: first)
        for point in freeformPoints.dropFirst() { path.addLine(to: point) }
        if phase == .selected { path.closeSubpath() }
        return path
    }

    func handlePoints() -> [ResizeHandle: CGPoint] {
        [
            .topLeft: CGPoint(x: selectionRect.minX, y: selectionRect.maxY),
            .top: CGPoint(x: selectionRect.midX, y: selectionRect.maxY),
            .topRight: CGPoint(x: selectionRect.maxX, y: selectionRect.maxY),
            .right: CGPoint(x: selectionRect.maxX, y: selectionRect.midY),
            .bottomRight: CGPoint(x: selectionRect.maxX, y: selectionRect.minY),
            .bottom: CGPoint(x: selectionRect.midX, y: selectionRect.minY),
            .bottomLeft: CGPoint(x: selectionRect.minX, y: selectionRect.minY),
            .left: CGPoint(x: selectionRect.minX, y: selectionRect.midY),
        ]
    }

    func handleEscapeKey() {
        // 焦点在按钮上时，Esc 先把键盘交还选区，再收浮层，最后才结束会话。
        if purpose == .reuseSelection {
            if reuseBar.hasKeyFocusInside {
                window?.makeFirstResponder(self)
                return
            }
            // 取消只退出这次复用，已收下的组员原样保留。
            onSelectionComplete?(nil)
            return
        }
        if cancelQuickAnnotationEditing() { return }
        if actionBar.hasKeyFocusInside {
            window?.makeFirstResponder(self)
            return
        }
        if dismissBarcodePanel() { return }
        onSelectionComplete?(nil)
    }

    func handleReturnKey() {
        // 复用会话里 Return 不派发：只有明确点「加入本组」才取图。
        guard purpose != .reuseSelection else { return }
        guard phase == .selected else { return }
        if copyFirstScanPayload() { return }
        completeSelection(action: .copy)
    }

    /// Tab 进入动作栏按钮序列；只在扩展开启、无结果浮层、非拖动时生效。
    func handleTabKey(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return false }
        let backwards = event.modifierFlags.contains(.shift)

        if purpose == .reuseSelection {
            guard !reuseBar.isHidden, phase == .selected || !selectionRect.isEmpty else { return false }
            let buttons = reuseBar.keyNavigableButtons
            guard !buttons.isEmpty else { return false }
            return reuseBar.focusButton(at: backwards ? buttons.count - 1 : 0)
        }

        guard phase == .selected,
            !actionBar.isHidden,
            barcodePanel.isHidden,
            dragAction == nil
        else { return false }
        let buttons = actionBar.keyNavigableButtons
        guard !buttons.isEmpty else { return false }
        return actionBar.focusButton(at: backwards ? buttons.count - 1 : 0)
    }

    func handleDefaultKey(_ event: NSEvent) {
        guard purpose != .reuseSelection else {
            super.keyDown(with: event)
            return
        }
        if handleScanShortcut(event) { return }
        if PinSelectionShortcut.matches(event: event), isPinShortcutPhase {
            performPinShortcut()
            return
        }
        if phase == .selected,
            event.modifierFlags.isDisjoint(with: [.command, .control, .option]),
            let character = event.charactersIgnoringModifiers?.lowercased()
        {
            if character == "e" {
                completeSelection(action: .edit)
                return
            }
            if character == "b" {
                completeSelection(action: .mockup)
                return
            }
        }
        super.keyDown(with: event)
    }

    /// Moves the rectangle selection with the arrow keys (1 pt, 10 pt with
    /// Shift). Returns false when the event should fall through to AppKit.
    func nudgeSelection(with event: NSEvent) -> Bool {
        guard style == .rectangle, phase == .selected, !selectionRect.isEmpty else {
            return false
        }
        let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
        let deltaX: CGFloat = event.keyCode == 123 ? -step : event.keyCode == 124 ? step : 0
        let deltaY: CGFloat = event.keyCode == 125 ? -step : event.keyCode == 126 ? step : 0
        let maxX = max(bounds.minX, bounds.maxX - selectionRect.width)
        let maxY = max(bounds.minY, bounds.maxY - selectionRect.height)
        selectionRect.origin.x = min(max(selectionRect.origin.x + deltaX, bounds.minX), maxX)
        selectionRect.origin.y = min(max(selectionRect.origin.y + deltaY, bounds.minY), maxY)
        positionActiveBar()
        needsDisplay = true
        return true
    }
}
