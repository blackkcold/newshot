import AppKit
import BarcodeCore
import CaptureCore
import Combine
import PlusAPI
@preconcurrency import ScreenCaptureKit
import SharedKit
import SwiftUI

// MARK: - AreaTrackingView

// swiftlint:disable:next type_body_length
final class AreaTrackingView: NSView {
    var onSelectionComplete: ((AreaSelectionResult?) -> Void)?

    /// 选区只有「画」和「可调整的已选」两种进行态；动作栏常驻，
    /// 不再有单独冻结选区的确认态。
    enum Phase { case idle, drawing, selected }
    enum ResizeHandle: CaseIterable {
        case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left
    }
    enum DragAction {
        case resize(ResizeHandle, initial: CGRect, start: CGPoint)
        case move(initial: CGRect, start: CGPoint)
    }

    let style: CaptureSelectionStyle
    let purpose: AreaSelectionPurpose
    let overlayMode: CaptureOverlayMode
    let screen: NSScreen
    var capturedFrames: [CGDirectDisplayID: CGImage]
    private let onColorPicked: ((SampledColor) -> Void)?
    /// 重新截取选区（动作栏「重新识别」用）；`nil` 时只能读预截原图。
    let onRecaptureRegion: (@MainActor (CGRect) async -> CGImage?)?
    /// 本次选区会话的身份。
    let sessionID: UUID
    /// 会话内的确认代次。
    let generation: UInt64
    /// 是否允许「摘取 / 收一组」：偏好开启、非录屏、且不是复用会话。
    let allowsTransientCapture: Bool
    /// 复用的几何种子（只有复用会话有）。
    let reuseSeed: LiftSeed?
    /// 「本组第 N 张」这类提示文案。
    let reuseGroupLabel: String?
    var phase: Phase = .idle
    /// 起框点；复用扩展也会清空它。
    var startPoint: CGPoint?
    var selectionRect: CGRect = .zero
    var freeformPoints: [CGPoint] = []
    /// 当前拖动动作；复用扩展会设置与清空。
    var dragAction: DragAction?
    /// 在选区外按下时先记住旧选区；没拖出有效新框就原样恢复，
    /// 避免动作栏常驻后一次误点就把选区清掉。
    var pendingPreviousSelection: (rect: CGRect, freeform: [CGPoint])?
    /// 动作栏贴靠方向在拖拽期间锁定，避免跨过阈值时上下跳。
    var actionBarAbove = false
    /// 选区内容版本；重新框选或改变形状时递增，票号据此换代。
    var contentRevision: UInt64 = 0
    /// 预置空框只装一次；布局完成后才能做坐标变换。
    var didInstallReuseSeed = false
    var hoverPoint: CGPoint = .zero
    var hoverColor: SampledColor?
    /// 取色标签当前实际占用的矩形；夹取后可能翻到光标另一侧，
    /// 失效必须用这个矩形而不是光标附近的固定框。
    var hoverLabelRect: CGRect = .zero
    /// 当前悬停的缩放手柄；用于手柄高亮与方向光标。
    var hoveredHandle: ResizeHandle?
    /// Throttles per-pixel sampling so moving the pointer across a 5K overlay
    /// does not allocate a new 1×1 CGContext on every mouse event.
    private var lastHoverSampleTime: TimeInterval = 0
    private var trackingAreaReference: NSTrackingArea?
    private var clickDeferral = AreaSelectionClickDeferral()
    let actionBar = CaptureActionBarView(frame: .zero)
    var quickAnnotation = QuickAnnotationState()
    var isQuickMarkupExpanded = false
    var quickTextField: QuickTextInputField?
    var exactQuickTextPoint: CGPoint?
    /// 复用会话的专用小栏；普通选区与录屏选区都不显示。
    let reuseBar = ReuseActionBarView(frame: .zero)

    /// 选区条码识别的状态；变化时同步动作栏按钮与结果浮层。
    var scanState: ScanState = .idle {
        didSet {
            actionBar.setScanning(scanState.isScanning)
            refreshBarcodePanel()
        }
    }
    let barcodePanel = BarcodeResultPanel(frame: .zero)
    let barcodeEngine = VisionBarcodeEngine()
    var scanTask: Task<Void, Never>?
    var scanGeneration = 0
    /// Result-driven capture actions for the current frozen selection.
    var contextActions: [CaptureContextAction] = []
    var contextTask: Task<Void, Never>?
    var contextGeneration = 0
    private var contextCapabilityCancellable: AnyCancellable?

    init(
        frame frameRect: NSRect,
        style: CaptureSelectionStyle,
        purpose: AreaSelectionPurpose,
        overlayMode: CaptureOverlayMode,
        screen: NSScreen,
        capturedFrames: [CGDirectDisplayID: CGImage],
        onColorPicked: ((SampledColor) -> Void)?,
        onRecaptureRegion: (@MainActor (CGRect) async -> CGImage?)? = nil,
        sessionID: UUID = UUID(),
        generation: UInt64 = 0,
        allowsTransientCapture: Bool = false,
        reuseSeed: LiftSeed? = nil,
        reuseGroupLabel: String? = nil
    ) {
        self.style = style
        self.purpose = purpose
        self.overlayMode = overlayMode
        self.screen = screen
        self.capturedFrames = capturedFrames
        self.onColorPicked = onColorPicked
        self.onRecaptureRegion = onRecaptureRegion
        self.sessionID = sessionID
        self.generation = generation
        self.allowsTransientCapture = allowsTransientCapture
        self.reuseSeed = reuseSeed
        self.reuseGroupLabel = reuseGroupLabel
        super.init(frame: frameRect)

        actionBar.isHidden = true
        actionBar.allowsTransientActions = allowsTransientCapture && purpose == .capture
        // 浮层打开时 esc 只关浮层、↵ 复制识别内容；再按一次 esc 结束会话。
        actionBar.onCopy = { [weak self] in
            guard let self else { return }
            if self.copyFirstScanPayload() { return }
            self.completeSelection(action: .copy)
        }
        actionBar.onCopyOriginal = { [weak self] in self?.completeSelection(action: .copyOriginal) }
        actionBar.onEdit = { [weak self] in self?.completeSelection(action: .edit) }
        actionBar.onPin = { [weak self] in self?.completeSelection(action: .pin) }
        actionBar.onScan = { [weak self] in self?.scanSelectedRegion() }
        actionBar.onMockupCopy = { [weak self] in self?.completeSelection(action: .mockup) }
        actionBar.onMockupEdit = { [weak self] in self?.completeSelection(action: .mockupEdit) }
        actionBar.onLift = { [weak self] in self?.completeSelection(action: .lift) }
        actionBar.onCollectGroup = { [weak self] in self?.completeSelection(action: .collect) }
        actionBar.onAskSelection = { [weak self] in self?.completeSelection(action: .askOnly) }
        actionBar.onContextAction = { [weak self] action in
            self?.completeContextAction(action)
        }
        addSubview(actionBar)

        reuseBar.isHidden = true
        reuseBar.onRedraw = { [weak self] in self?.beginReuseRedraw() }
        reuseBar.onJoin = { [weak self] in self?.completeSelection(action: .collect) }
        reuseBar.onCancel = { [weak self] in self?.onSelectionComplete?(nil) }
        addSubview(reuseBar)

        configureBarcodePanel()
        configureQuickAnnotationBar()
        contextCapabilityCancellable = PlusCapabilityRegistry.shared.objectWillChange.sink { [weak self] _ in
            Task { @MainActor [weak self] in
                await Task.yield()
                self?.refreshContextTableAvailability()
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func layout() {
        super.layout()
        positionActionBar()
        positionReuseBar()
        positionBarcodePanel()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        installReuseSeedIfNeeded()
        window?.makeFirstResponder(self)
        hoverPoint = window?.mouseLocationOutsideOfEventStream ?? .zero
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingAreaReference { removeTrackingArea(trackingAreaReference) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .cursorUpdate, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaReference = area
    }

    /// All visible floating chrome surfaces in view coordinates. Pointer
    /// feedback is suppressed on every one of them.
    var overlayChromeFrames: [CGRect] {
        var frames: [CGRect] = []
        if !actionBar.isHidden { frames.append(actionBar.frame) }
        if !barcodePanel.isHidden { frames.append(barcodePanel.frame) }
        if let quickTextField { frames.append(quickTextField.frame) }
        if !reuseBar.isHidden { frames.append(reuseBar.frame) }
        return frames
    }

    func overlayPointerPolicy() -> CaptureOverlayPointerPolicy {
        CaptureOverlayPointerPolicy(
            bounds: bounds,
            selection: selectionRect,
            chromeFrames: overlayChromeFrames,
            isMarkupTool: quickAnnotation.tool != .select
        )
    }

    override func cursorUpdate(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        applyOverlayCursor(at: point)
    }

    private func applyOverlayCursor(at point: CGPoint) {
        let handle: ResizeHandle? =
            (phase == .selected && style == .rectangle) ? hitHandle(at: point) : nil
        let decision = overlayPointerPolicy().decision(at: point, handleHit: handle != nil)
        if decision.zone == .chrome {
            NSCursor.arrow.set()
            return
        }
        guard phase == .selected, style == .rectangle else {
            NSCursor.crosshair.set()
            return
        }
        if let handle {
            handle.cursor.set()
        } else if decision.zone == .selection {
            switch decision.cursor {
            case .crosshair: NSCursor.crosshair.set()
            case .openHand: NSCursor.openHand.set()
            case .arrow: NSCursor.arrow.set()
            case .resize: NSCursor.arrow.set()
            }
        } else {
            NSCursor.crosshair.set()
        }
    }

    /// Accepts pre-captured frames that finished after the overlay appeared.
    func updateCapturedFrames(_ frames: [CGDirectDisplayID: CGImage]) {
        capturedFrames = frames
        if hoverColor == nil {
            hoverColor = sampleColor(at: hoverPoint)
            updateHoverLabelRect()
        }
        needsDisplay = true
    }

    override func mouseMoved(with event: NSEvent) {
        let previousPoint = hoverPoint
        let previousLabelRect = hoverLabelRect
        let point = convert(event.locationInWindow, from: nil)
        let handle: ResizeHandle? =
            (phase == .selected && style == .rectangle) ? hitHandle(at: point) : nil
        let decision = overlayPointerPolicy().decision(at: point, handleHit: handle != nil)
        let wasChrome = overlayPointerPolicy().isChrome(at: previousPoint)
        hoverPoint = point

        if decision.zone == .chrome {
            // Panel chrome owns the pointer: no crosshair, no color label, no
            // handle highlight, arrow cursor only.
            if hoverColor != nil { hoverColor = nil }
            if hoveredHandle != nil {
                hoveredHandle = nil
                setNeedsDisplay(selectionRect.insetBy(dx: -20, dy: -20))
            }
            updateHoverLabelRect()
            NSCursor.arrow.set()
        } else {
            let now = ProcessInfo.processInfo.systemUptime
            if purpose != .reuseSelection {
                if wasChrome || now - lastHoverSampleTime >= 1.0 / 30.0 {
                    lastHoverSampleTime = now
                    hoverColor = sampleColor(at: point)
                }
            } else if hoverColor != nil {
                hoverColor = nil
            }
            updateHoverLabelRect()

            if phase == .selected, style == .rectangle {
                if handle != hoveredHandle {
                    hoveredHandle = handle
                    setNeedsDisplay(selectionRect.insetBy(dx: -20, dy: -20))
                }
                applyOverlayCursor(at: point)
            } else {
                if hoveredHandle != nil {
                    hoveredHandle = nil
                }
                if wasChrome { applyOverlayCursor(at: point) }
            }
        }

        // Only the crosshair and the color label follow the pointer. Repainting
        // their union keeps AppKit from invalidating the whole 5K overlay; when
        // entering chrome the previous crosshair/label area is included to clear it.
        let dirty =
            crosshairInvalidationRect(for: previousPoint)
            .union(crosshairInvalidationRect(for: point))
            .union(previousLabelRect)
            .union(hoverLabelRect)
            .insetBy(dx: -4, dy: -4)
        setNeedsDisplay(dirty)
    }

    /// Crosshair 的包围盒。标签单独用实际矩形，因为它会被夹取到边缘另一侧。
    private func crosshairInvalidationRect(for point: CGPoint) -> CGRect {
        CGRect(x: point.x - 24, y: point.y - 24, width: 48, height: 48)
    }

    /// 标签尺寸只随色值文本变化；位置每次都跟着光标重算。
    private func updateHoverLabelRect() {
        guard let hoverColor else {
            hoverLabelRect = .zero
            return
        }
        let hexSize = AreaHoverLabelMetrics.hexSize(for: hoverColor.hexString)
        let rgbSize = AreaHoverLabelMetrics.rgbSize(for: hoverColor.rgbString)
        let size = CGSize(
            width: 10 + 5 + max(hexSize.width, rgbSize.width) + 6 * 2,
            height: max(hexSize.height, rgbSize.height) * 2 + 8
        )
        hoverLabelRect = LabelPlacement.rect(
            size: size,
            near: hoverPoint,
            offset: CGSize(width: 16, height: 16),
            inside: bounds
        )
    }

    // swiftlint:disable:next cyclomatic_complexity
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        hoverPoint = point
        clickDeferral.cancel()

        if !reuseBar.isHidden, reuseBar.frame.contains(point) {
            // Resolve on mouseUp: closing the overlay during mouseDown leaks
            // the release to the app underneath and starts capture mid-press.
            if let button = reuseBar.hitButton(at: reuseBar.convert(point, from: self)) {
                clickDeferral.deferClick(
                    .reuseBar,
                    targetFrame: button.convert(button.bounds, to: self)
                )
            }
            return
        }

        if purpose == .reuseSelection {
            handleReuseMouseDown(at: point)
            return
        }

        if phase == .selected {
            if !actionBar.isHidden, actionBar.frame.contains(point) {
                // 事件偶尔会绕过按钮落到遮罩；按坐标补派也要等到鼠标抬起，
                // 既保持与 NSButton 相同的点击语义，也不在按住鼠标时取帧。
                if let button = actionBar.hitButton(at: actionBar.convert(point, from: self)) {
                    clickDeferral.deferClick(
                        .actionBar,
                        targetFrame: button.convert(button.bounds, to: self)
                    )
                }
                return
            }
            // 卡片内的点击永远不算「点空白」：事件偶尔会绕过控件落到这里，
            // 按坐标补派一次，避免一次正文点击把结果浮层整个关掉。
            if !barcodePanel.isHidden, barcodePanel.frame.contains(point) {
                if let frame = barcodePanel.fallbackHitFrame(
                    at: barcodePanel.convert(point, from: self)
                ) {
                    clickDeferral.deferClick(
                        .barcodePanel,
                        targetFrame: barcodePanel.convert(frame, to: self)
                    )
                }
                return
            }
            // 点空白先收浮层，动作栏与选区留在原处。
            if dismissBarcodePanel() {
                needsDisplay = true
                return
            }
            if beginQuickAnnotationIfNeeded(at: point) { return }
            // 双击保留为「复制」快捷路径；手柄上的双击不触发，避免误判。
            if event.clickCount == 2, style == .rectangle,
                selectionRect.contains(point), hitHandle(at: point) == nil
            {
                clickDeferral.deferClick(.doubleClickCopy, targetFrame: selectionRect)
                return
            }
            if style == .rectangle {
                if let handle = hitHandle(at: point) {
                    dragAction = .resize(handle, initial: selectionRect, start: point)
                    return
                }
                if selectionRect.contains(point) {
                    dragAction = .move(initial: selectionRect, start: point)
                    NSCursor.closedHand.set()
                    return
                }
            }
            beginNewSelection(at: point)
            return
        }

        beginNewSelection(at: point)
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        hoverPoint = point

        if quickAnnotation.dragStart != nil {
            dragQuickAnnotation(to: point)
            return
        }
        if let dragAction {
            updateAdjustedSelection(action: dragAction, current: point)
            // 选区一变，已有的条码结果就失效了。
            if dismissBarcodePanel() { needsDisplay = true }
            positionActiveBar(keepingSide: true)
        } else if phase == .drawing {
            if style == .freeform {
                if let last = freeformPoints.last, hypot(point.x - last.x, point.y - last.y) >= 2 {
                    freeformPoints.append(point.clamped(to: bounds))
                    selectionRect = boundingRect(for: freeformPoints)
                }
            } else if let startPoint {
                selectionRect = CGRect(spanning: startPoint, and: point.clamped(to: bounds))
            }
        } else {
            return
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let deferred = clickDeferral.resolve(point: point) {
            dragAction = nil
            startPoint = nil
            needsDisplay = true
            switch deferred {
            case .actionBar:
                _ = actionBar.performAction(at: actionBar.convert(point, from: self))
            case .reuseBar:
                _ = reuseBar.performAction(at: reuseBar.convert(point, from: self))
            case .barcodePanel:
                _ = barcodePanel.handleClick(at: barcodePanel.convert(point, from: self))
            case .doubleClickCopy:
                completeSelection(action: .copy)
            }
            return
        }

        defer {
            dragAction = nil
            startPoint = nil
            needsDisplay = true
        }

        if quickAnnotation.dragStart != nil {
            finishQuickAnnotation(at: point)
            return
        }

        if dragAction != nil {
            // 结束移动/缩放：动作栏重新选边贴靠，光标回到手柄/框内语义。
            finishAdjustingSelection()
            cursorUpdate(with: event)
            return
        }

        guard phase == .drawing else { return }

        if style == .freeform {
            guard freeformPoints.count >= 3 else {
                discardIncompleteDrawing()
                return
            }
            selectionRect = boundingRect(for: freeformPoints)
        }

        guard selectionRect.width > 5, selectionRect.height > 5 else {
            discardIncompleteDrawing()
            return
        }

        pendingPreviousSelection = nil
        if purpose == .recordingRegion {
            onSelectionComplete?(makeRecordingRegionResult())
            return
        }
        phase = .selected
        contentRevision += 1
        showActionBar()
    }

    /// 结束一次移动/缩放。
    private func finishAdjustingSelection() {
        positionActiveBar()
        contentRevision += 1
        if purpose == .capture {
            startContextDetection()
            return
        }
        guard purpose == .reuseSelection else { return }
        syncReuseBarAvailability()
    }

    /// 松手时没画成有效框：恢复旧框，或退回待画。
    private func discardIncompleteDrawing() {
        if purpose == .reuseSelection {
            // 复用会话只保留既有框；没有旧框就停在待画，不改成普通截图。
            if !restorePendingSelection() { syncReuseBarAvailability() }
            return
        }
        // 在已有选区外点了一下但没拖出新框：恢复原选区，不当作取消。
        if restorePendingSelection() { return }
        if onColorPicked != nil {
            pickColorAndFinish(at: hoverPoint)
        } else {
            resetSelection()
        }
    }

    /// 从「已选」状态在空白处重新起框；先记住旧框，空点一下可恢复。
    func beginNewSelection(at point: CGPoint) {
        pendingPreviousSelection =
            selectionRect.isEmpty || onColorPicked != nil
            ? nil
            : (selectionRect, freeformPoints)
        phase = .drawing
        startPoint = point
        selectionRect = .zero
        freeformPoints = style == .freeform ? [point] : []
        dragAction = nil
        hoveredHandle = nil
        contentRevision += 1
        cancelContextDetection()
        cancelQuickAnnotationEditing()
        isQuickMarkupExpanded = false
        actionBar.isHidden = true
        if purpose == .reuseSelection {
            // 专用小栏留在原处，但在新框画成之前不能「加入本组」。
            reuseBar.canJoin = false
            positionReuseBar()
        }
        needsDisplay = true
    }

    @discardableResult
    private func restorePendingSelection() -> Bool {
        guard onColorPicked == nil, let pending = pendingPreviousSelection else { return false }
        pendingPreviousSelection = nil
        selectionRect = pending.rect
        freeformPoints = pending.freeform
        phase = .selected
        showActionBar()
        return true
    }

    private func pickColorAndFinish(at point: CGPoint) {
        guard let color = sampleColor(at: point) else {
            resetSelection()
            return
        }
        onColorPicked?(color)
        onSelectionComplete?(nil)
    }

    /// Catches the pin shortcut when the event carries key-equivalent modifiers
    /// (⌘ / ⌃ / ⌥), which AppKit resolves before dispatching `keyDown`.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard purpose != .reuseSelection else { return super.performKeyEquivalent(with: event) }
        if handleScanCommand(event) { return true }
        if event.modifierFlags.contains(.command),
            event.charactersIgnoringModifiers?.lowercased() == "z",
            phase == .selected,
            quickTextField == nil
        {
            if event.modifierFlags.contains(.shift) {
                redoQuickAnnotation()
            } else {
                undoQuickAnnotation()
            }
            return true
        }
        guard PinSelectionShortcut.matches(event: event), isPinShortcutPhase else {
            return super.performKeyEquivalent(with: event)
        }
        performPinShortcut()
        return true
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53:
            handleEscapeKey()
        case 36, 76:
            handleReturnKey()
        case 48:
            if handleTabKey(event) { return }
            super.keyDown(with: event)
        case 123, 124, 125, 126:
            if nudgeSelection(with: event) { return }
            super.keyDown(with: event)
        default:
            handleDefaultKey(event)
        }
    }
}

// MARK: - Selection confirmation

extension AreaTrackingView {
    /// 松手即出栏；动作栏与手柄同时在线，不再有单独的确认态。
    private func showActionBar() {
        guard phase == .selected,
            selectionRect.width > 5,
            selectionRect.height > 5
        else { return }
        hoveredHandle = nil

        if purpose == .reuseSelection {
            reuseBar.isHidden = false
            reuseBar.canJoin = true
            if reuseBar.hint == nil {
                reuseBar.hint = reuseGroupLabel
            }
            positionReuseBar()
            window?.makeFirstResponder(self)
            needsDisplay = true
            return
        }

        guard purpose == .capture else { return }
        actionBar.isHidden = false
        actionBar.updatePinShortcutHint()
        refreshQuickAnnotationBar()
        positionActionBar()
        startContextDetection()
        // 方向键微调依赖 overlay 保持 first responder；不把焦点交给按钮。
        window?.makeFirstResponder(self)
        needsDisplay = true
    }

    func completeSelection(action: AreaCaptureAction) {
        guard purpose == .capture || purpose == .reuseSelection,
            phase == .selected,
            selectionRect.width > 5,
            selectionRect.height > 5
        else { return }

        if purpose == .reuseSelection {
            // 复用会话只有一条出口：明确「加入本组」。Return、双击、普通发布都不派发。
            guard action == .collect else { return }
        } else if action.transientIntent != nil, !allowsTransientCapture {
            return
        }

        dismissBarcodePanel()
        commitQuickTextIfNeeded()
        let result = makeSelectionResult(action: action, contextActions: contextActions)
        cancelContextDetection()
        onSelectionComplete?(result)
    }

    /// 同时产出 Quartz 选区矩形（截图用）与 AppKit 点矩形（置顶面板用）。
    func makeSelectionResult(
        action: AreaCaptureAction,
        contextAction: CaptureContextAction? = nil,
        contextActions: [CaptureContextAction] = []
    ) -> AreaSelectionResult {
        let normalizedPath = currentNormalizedSelectionPath()
        let rects = selectionRects()
        let displayID =
            screen.deviceDescription[
                NSDeviceDescriptionKey("NSScreenNumber")
            ] as? CGDirectDisplayID
        // 票号绑定本次会话、当前代次与屏幕几何；取图侧据此拒绝迟到的成片。
        let ticket = displayID.map { displayID in
            SelectionTicket(
                sessionID: sessionID,
                displayID: displayID,
                generation: action.transientIntent == nil
                    ? generation
                    : TransientCaptureCoordinator.shared.nextGeneration(),
                geometryRevision: DisplayGeometry.currentRevision(),
                contentRevision: contentRevision
            )
        }
        return .capture(
            AreaCaptureSelectionResult(
                screenRect: rects.quartz,
                appKitRect: rects.appKit,
                displayID: displayID,
                normalizedPath: normalizedPath,
                action: action,
                ticket: ticket,
                contextAction: contextAction,
                contextActions: contextActions,
                annotations: quickAnnotation.nodes
            ))
    }

    private func makeRecordingRegionResult() -> AreaSelectionResult? {
        guard
            let displayID = screen.deviceDescription[
                NSDeviceDescriptionKey("NSScreenNumber")
            ] as? CGDirectDisplayID
        else {
            return nil
        }
        return .recordingRegion(
            RecordingRegionSelectionResult(
                displayID: displayID,
                quartzRect: selectionRects().quartz
            )
        )
    }
}

extension AreaTrackingView.ResizeHandle {
    /// 八方向手柄对应的系统光标（对角线在 macOS 15 以下退回十字）。
    var cursor: NSCursor {
        switch self {
        case .left, .right: return NSCursor.resizeLeftRight
        case .top, .bottom: return NSCursor.resizeUpDown
        case .topLeft, .bottomRight:
            if #available(macOS 15.0, *) {
                return NSCursor.frameResize(position: .topLeft, directions: .all)
            }
            return .crosshair
        case .topRight, .bottomLeft:
            if #available(macOS 15.0, *) {
                return NSCursor.frameResize(position: .topRight, directions: .all)
            }
            return .crosshair
        }
    }
}
