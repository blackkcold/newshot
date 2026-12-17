import AppKit
import CaptureCore
import SharedKit

// MARK: - AreaTrackingView 复用选区

/// 「再摘同处」会话的全部界面逻辑。
///
/// 这个会话只有实时透明框、一条专用小栏和几何复用：不预截、不取色、不扫码、
/// 不置顶、双击不复制、Return 不派发。装框时做 Quartz → 本地变换并反向核验，
/// 失配就要求重新框选，绝不改走普通截图。
extension AreaTrackingView {
    /// 复用会话小栏贴靠；没有选区时居中，保证「重新框选」始终可达。
    func positionReuseBar() {
        guard !reuseBar.isHidden else { return }
        let fitting = reuseBar.fittingSize
        let maxWidth = max(0, bounds.width - DS.Space.s16)
        let size = CGSize(
            width: min(max(fitting.width, 248), maxWidth),
            height: max(fitting.height, 44)
        )
        guard size.width > 0, size.height > 0 else { return }

        let inset = DS.Space.s8
        let gap = DS.Space.s12
        let originY: CGFloat
        if selectionRect.isEmpty {
            originY = bounds.midY - size.height / 2
        } else {
            let belowFits = selectionRect.minY - size.height - gap >= bounds.minY + inset
            let aboveFits = selectionRect.maxY + gap + size.height <= bounds.maxY - inset
            if belowFits {
                originY = selectionRect.minY - size.height - gap
            } else if aboveFits {
                originY = selectionRect.maxY + gap
            } else {
                originY = bounds.midY - size.height / 2
            }
        }
        let originX = min(
            max(selectionRect.midX - size.width / 2, bounds.minX + inset),
            max(bounds.minX + inset, bounds.maxX - size.width - inset)
        )
        let originYClamped = min(
            max(originY, bounds.minY + inset),
            max(bounds.minY + inset, bounds.maxY - size.height - inset)
        )
        reuseBar.frame = CGRect(origin: CGPoint(x: originX, y: originYClamped), size: size)
    }

    /// 把预置空框装进遮罩；只在布局完成后做一次变换并反向核验。
    func installReuseSeedIfNeeded() {
        guard purpose == .reuseSelection, !didInstallReuseSeed else { return }
        guard bounds.width > 0, bounds.height > 0 else { return }
        didInstallReuseSeed = true
        reuseBar.isHidden = false

        guard let seed = reuseSeed,
            let installedRect = localRect(forQuartz: seed.rect, on: seed.displayFrame)
        else {
            // 屏不在、几何变了或框已不在可见范围：明确请用户重框，不改走普通截图。
            phase = .idle
            selectionRect = .zero
            freeformPoints = []
            reuseBar.canJoin = false
            reuseBar.hint = AppLocalization.string("The screen layout changed. Draw the area again.")
            positionReuseBar()
            needsDisplay = true
            return
        }

        pendingPreviousSelection = nil
        dragAction = nil
        hoveredHandle = nil
        startPoint = nil
        freeformPoints = []
        selectionRect = installedRect
        phase = .selected
        contentRevision = 1
        reuseBar.canJoin = true
        reuseBar.hint = reuseGroupLabel ?? AppLocalization.string("Reuse this area")
        positionReuseBar()
        needsDisplay = true
    }

    /// Quartz 全局矩形 → 遮罩本地矩形，并反向核验。
    ///
    /// 只装框，不装内容，也不调用预截：屏幕现在已经变了，下一张必须由用户确认后再取。
    private func localRect(forQuartz quartzRect: CGRect, on displayFrame: CGRect) -> CGRect? {
        guard let window,
            let displayID = screen.deviceDescription[
                NSDeviceDescriptionKey("NSScreenNumber")
            ] as? CGDirectDisplayID
        else { return nil }
        let currentFrame = CGDisplayBounds(displayID)
        guard currentFrame == displayFrame,
            currentFrame.insetBy(dx: -1, dy: -1).contains(quartzRect),
            quartzRect.width > 5,
            quartzRect.height > 5
        else { return nil }

        let localX = quartzRect.minX - currentFrame.minX
        let localTop = quartzRect.minY - currentFrame.minY
        let appKitRect = CGRect(
            x: screen.frame.minX + localX,
            y: screen.frame.maxY - localTop - quartzRect.height,
            width: quartzRect.width,
            height: quartzRect.height
        )
        let viewRect = convert(window.convertFromScreen(appKitRect), from: nil)
        guard bounds.insetBy(dx: -1, dy: -1).contains(viewRect) else { return nil }

        // 反向核验：装进去的框必须映射回同一个 Quartz 矩形，否则宁可让用户重框。
        let previous = selectionRect
        selectionRect = viewRect
        let roundTrip = selectionRects().quartz
        selectionRect = previous
        guard abs(roundTrip.minX - quartzRect.minX) <= 1.5,
            abs(roundTrip.minY - quartzRect.minY) <= 1.5,
            abs(roundTrip.width - quartzRect.width) <= 1.5,
            abs(roundTrip.height - quartzRect.height) <= 1.5
        else { return nil }
        return viewRect
    }

    /// 复用会话的按下处理：只允许调整既有框，或在重框状态下画新框。
    func handleReuseMouseDown(at point: CGPoint) {
        if phase == .selected, style == .rectangle {
            if let handle = hitHandle(at: point) {
                dragAction = .resize(handle, initial: selectionRect, start: point)
                return
            }
            if selectionRect.contains(point) {
                dragAction = .move(initial: selectionRect, start: point)
                NSCursor.closedHand.set()
                return
            }
            // 空点保留框：不取消、不清空，避免一次误点丢掉复用区域。
            return
        }
        beginNewSelection(at: point)
    }

    /// 「重新框选」：清掉旧框回到待画，但不出普通动作栏。
    func beginReuseRedraw() {
        guard purpose == .reuseSelection else { return }
        pendingPreviousSelection = nil
        contentRevision += 1
        phase = .idle
        selectionRect = .zero
        freeformPoints = []
        dragAction = nil
        hoveredHandle = nil
        reuseBar.hint = AppLocalization.string("Draw the area again")
        reuseBar.canJoin = false
        positionReuseBar()
        needsDisplay = true
        window?.makeFirstResponder(self)
    }

    /// 同步复用小栏的可用状态与文案。
    func syncReuseBarAvailability() {
        guard purpose == .reuseSelection else { return }
        reuseBar.isHidden = false
        let hasBox = phase == .selected && selectionRect.width > 5 && selectionRect.height > 5
        reuseBar.canJoin = hasBox
        if !hasBox {
            reuseBar.hint = AppLocalization.string("Draw the area again")
        }
        positionReuseBar()
    }
}
