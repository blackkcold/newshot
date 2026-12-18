import AnnotationCore
import AppKit
import CaptureCore
import SharedKit

enum AreaCaptureAction {
    case copy
    case copyOriginal
    case edit
    case pin
    case mockup
    case mockupEdit
    /// 摘取：临时使用本次选区，关闭后不保留。
    case lift
    /// 收一组：确认摘取并直接加入当前临时组。
    case collect
    /// 问选区：只用于一次提问，不产出可拖动的原图。
    case askOnly
    /// 截图时由本地识别结果生成的上下文动作（payload 在 result.contextAction）。
    case context

    /// 对应的临时意图；普通动作返回 `nil`。
    var transientIntent: TransientIntent? {
        switch self {
        case .lift: .lift
        case .collect: .collect
        case .askOnly: .askOnly
        case .copy, .copyOriginal, .edit, .pin, .mockup, .mockupEdit, .context: nil
        }
    }
}

enum AreaSelectionPurpose: Equatable {
    case capture
    case recordingRegion
    /// 「再摘同处」：装预置空框，只显示实时透明框，不预截、不取色。
    case reuseSelection
}

struct AreaCaptureSelectionResult {
    let screenRect: CGRect
    let appKitRect: CGRect
    let displayID: CGDirectDisplayID?
    let normalizedPath: [CGPoint]?
    let action: AreaCaptureAction
    /// 本次确认的票号；临时意图靠它复核代次，普通路径可为 `nil`。
    let ticket: SelectionTicket?
    /// 当 action == .context 时点击的那一个动作。
    var contextAction: CaptureContextAction? = nil
    /// 识别已完成、随基础动作一并带入落点表面的动作组。
    var contextActions: [CaptureContextAction] = []
    /// 截图时快速标注的节点（归一化坐标，线宽/字号在选区点坐标中计量）。
    var annotations: [AnnotationNode] = []

    var isFreeform: Bool { normalizedPath != nil }
}

struct RecordingRegionSelectionResult {
    let displayID: CGDirectDisplayID
    let quartzRect: CGRect
}

enum AreaSelectionResult {
    case capture(AreaCaptureSelectionResult)
    case recordingRegion(RecordingRegionSelectionResult)
}

@MainActor
private final class AreaSelectionSession {
    private static var retainedSessions: [AreaSelectionSession] = []
    private let purpose: AreaSelectionPurpose
    private let sessionID: UUID
    private let generation: UInt64
    private let allowsTransientCapture: Bool
    private let reuseSeed: LiftSeed?
    private let reuseGroupLabel: String?
    private let onComplete: (AreaSelectionResult?) -> Void
    private var panels: [AreaSelectionPanel] = []
    private var didFinish = false
    private var capturedFrames: [CGDirectDisplayID: CGImage] = [:]
    private var watchdog: Task<Void, Never>?
    private var escapeMonitor: Any?

    static func show(
        style: CaptureSelectionStyle,
        purpose: AreaSelectionPurpose = .capture,
        on screen: NSScreen? = nil,
        overlayMode: CaptureOverlayMode = .live,
        capturedFrames: [CGDirectDisplayID: CGImage] = [:],
        onColorPicked: ((SampledColor) -> Void)? = nil,
        onRecaptureRegion: (@MainActor (CGRect) async -> CGImage?)? = nil,
        sessionID: UUID = UUID(),
        generation: UInt64 = 0,
        allowsTransientCapture: Bool = false,
        reuseSeed: LiftSeed? = nil,
        reuseGroupLabel: String? = nil,
        onComplete: @escaping (AreaSelectionResult?) -> Void
    ) {
        let screens = screen.map { [$0] } ?? NSScreen.screens
        guard !screens.isEmpty else {
            onComplete(nil)
            return
        }
        let effectiveStyle: CaptureSelectionStyle =
            purpose == .recordingRegion || purpose == .reuseSelection ? .rectangle : style
        let effectiveOverlayMode: CaptureOverlayMode =
            purpose == .recordingRegion || purpose == .reuseSelection ? .live : overlayMode
        let session = AreaSelectionSession(
            purpose: purpose,
            sessionID: sessionID,
            generation: generation,
            allowsTransientCapture: allowsTransientCapture,
            reuseSeed: reuseSeed,
            reuseGroupLabel: reuseGroupLabel,
            onComplete: onComplete
        )
        session.capturedFrames = capturedFrames
        retainedSessions.append(session)
        session.present(
            on: screens,
            style: effectiveStyle,
            overlayMode: effectiveOverlayMode,
            onColorPicked: onColorPicked,
            onRecaptureRegion: onRecaptureRegion
        )
        session.installSafetyNets()
    }

    /// 选区遮罩不是 key window 时收不到 `keyDown`：系统弹窗、切换 Space、
    /// 合盖唤醒都会让 Esc 失效，而外层 `withCheckedContinuation` 只依赖
    /// 这一次回调，`isCapturing` 会永久停在 true，之后所有截图热键都被
    /// 静默吞掉。这里补两条兜底：失去 key 时的本地 Esc 监听，以及有界超时。
    ///
    /// 遮罩仍持有键盘时不动手，保留「关浮层 → 回调整 → 取消」的原有层级。
    private func installSafetyNets() {
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // `NSEvent` 不是 Sendable：只把 keyCode 带进主 actor 闭包，
            // 事件对象本身留在监听的调用线程上。
            let keyCode = event.keyCode
            let consumed = MainActor.assumeIsolated { () -> Bool in
                guard let self, !self.didFinish, keyCode == 53 else { return false }
                if let keyWindow = NSApp.keyWindow,
                    self.panels.contains(where: { $0 === keyWindow })
                {
                    return false
                }
                self.finish(with: nil)
                return true
            }
            return consumed ? nil : event
        }
        watchdog = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(300))
            guard !Task.isCancelled, let self, !self.didFinish else { return }
            self.finish(with: nil)
        }
    }

    private init(
        purpose: AreaSelectionPurpose,
        sessionID: UUID,
        generation: UInt64,
        allowsTransientCapture: Bool,
        reuseSeed: LiftSeed?,
        reuseGroupLabel: String?,
        onComplete: @escaping (AreaSelectionResult?) -> Void
    ) {
        self.purpose = purpose
        self.sessionID = sessionID
        self.generation = generation
        self.allowsTransientCapture = allowsTransientCapture
        self.reuseSeed = reuseSeed
        self.reuseGroupLabel = reuseGroupLabel
        self.onComplete = onComplete
    }

    private func present(
        on screens: [NSScreen],
        style: CaptureSelectionStyle,
        overlayMode: CaptureOverlayMode,
        onColorPicked: ((SampledColor) -> Void)?,
        onRecaptureRegion: (@MainActor (CGRect) async -> CGImage?)?
    ) {
        panels = screens.map { screen in
            let displayID =
                screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]
                as? CGDirectDisplayID
            // 预置空框只装在目标屏上；其余屏不显示旧框，也不假装选中。
            let seed = reuseSeed.flatMap { seed in
                displayID == seed.displayID ? seed : nil
            }
            return AreaSelectionPanel(
                screen: screen,
                style: style,
                purpose: purpose,
                overlayMode: overlayMode,
                capturedFrames: capturedFrames,
                onColorPicked: onColorPicked,
                onRecaptureRegion: onRecaptureRegion,
                sessionID: sessionID,
                generation: generation,
                allowsTransientCapture: allowsTransientCapture,
                reuseSeed: seed,
                reuseGroupLabel: seed == nil ? nil : reuseGroupLabel
            ) { [weak self] result in
                self?.finish(with: result)
            }
        }
        for panel in panels {
            panel.orderFrontRegardless()
            panel.sharingType = OverlayCapturePolicy.showcaseSharingType
        }
        let mouseLocation = NSEvent.mouseLocation
        let initialPanel = panels.first { $0.frame.contains(mouseLocation) } ?? panels.first
        initialPanel?.makeKey()
    }

    private func finish(with result: AreaSelectionResult?) {
        guard !didFinish else { return }
        didFinish = true
        watchdog?.cancel()
        watchdog = nil
        if let escapeMonitor {
            NSEvent.removeMonitor(escapeMonitor)
            self.escapeMonitor = nil
        }
        let completion = onComplete
        let activePanels = panels
        panels.removeAll()
        capturedFrames.removeAll()
        for panel in activePanels { panel.dismissWithoutCompleting() }
        Self.retainedSessions.removeAll { $0 === self }
        Task { @MainActor in completion(result) }
    }

    /// Hands late pre-captured frames to any session still on screen.
    ///
    /// Live mode presents the overlay before the frames exist; color picking
    /// starts working as soon as this lands.
    static func updateCapturedFrames(_ frames: [CGDirectDisplayID: CGImage]) {
        guard !frames.isEmpty else { return }
        for session in retainedSessions {
            session.applyCapturedFrames(frames)
        }
    }

    static func cancelRecordingRegionSelection() {
        let sessions = retainedSessions.filter { $0.purpose == .recordingRegion }
        for session in sessions {
            session.finish(with: nil)
        }
    }

    private func applyCapturedFrames(_ frames: [CGDirectDisplayID: CGImage]) {
        guard !didFinish else { return }
        capturedFrames.merge(frames) { _, new in new }
        for panel in panels {
            panel.updateCapturedFrames(capturedFrames)
        }
    }
}

final class AreaSelectionPanel: NSPanel {
    private let onComplete: (AreaSelectionResult?) -> Void
    private let trackingView: AreaTrackingView
    private var didFinish = false

    static func show(
        style: CaptureSelectionStyle,
        purpose: AreaSelectionPurpose = .capture,
        on screen: NSScreen? = nil,
        overlayMode: CaptureOverlayMode = .live,
        capturedFrames: [CGDirectDisplayID: CGImage] = [:],
        onColorPicked: ((SampledColor) -> Void)? = nil,
        onRecaptureRegion: (@MainActor (CGRect) async -> CGImage?)? = nil,
        sessionID: UUID = UUID(),
        generation: UInt64 = 0,
        allowsTransientCapture: Bool = false,
        reuseSeed: LiftSeed? = nil,
        reuseGroupLabel: String? = nil,
        onComplete: @escaping (AreaSelectionResult?) -> Void
    ) {
        AreaSelectionSession.show(
            style: style,
            purpose: purpose,
            on: screen,
            overlayMode: overlayMode,
            capturedFrames: capturedFrames,
            onColorPicked: onColorPicked,
            onRecaptureRegion: onRecaptureRegion,
            sessionID: sessionID,
            generation: generation,
            allowsTransientCapture: allowsTransientCapture,
            reuseSeed: reuseSeed,
            reuseGroupLabel: reuseGroupLabel,
            onComplete: onComplete
        )
    }

    /// Supplies pre-captured frames that finished after the overlay appeared.
    static func updateCapturedFrames(_ frames: [CGDirectDisplayID: CGImage]) {
        AreaSelectionSession.updateCapturedFrames(frames)
    }

    @MainActor
    static func cancelRecordingRegionSelection() {
        AreaSelectionSession.cancelRecordingRegionSelection()
    }

    fileprivate func updateCapturedFrames(_ frames: [CGDirectDisplayID: CGImage]) {
        trackingView.updateCapturedFrames(frames)
    }

    fileprivate init(
        screen: NSScreen,
        style: CaptureSelectionStyle,
        purpose: AreaSelectionPurpose,
        overlayMode: CaptureOverlayMode,
        capturedFrames: [CGDirectDisplayID: CGImage],
        onColorPicked: ((SampledColor) -> Void)?,
        onRecaptureRegion: (@MainActor (CGRect) async -> CGImage?)? = nil,
        sessionID: UUID,
        generation: UInt64,
        allowsTransientCapture: Bool,
        reuseSeed: LiftSeed?,
        reuseGroupLabel: String?,
        onComplete: @escaping (AreaSelectionResult?) -> Void
    ) {
        let contentSize = screen.frame.size
        let trackingView = AreaTrackingView(
            frame: CGRect(origin: .zero, size: contentSize),
            style: style,
            purpose: purpose,
            overlayMode: overlayMode,
            screen: screen,
            capturedFrames: capturedFrames,
            onColorPicked: onColorPicked,
            onRecaptureRegion: onRecaptureRegion,
            sessionID: sessionID,
            generation: generation,
            allowsTransientCapture: allowsTransientCapture,
            reuseSeed: reuseSeed,
            reuseGroupLabel: reuseGroupLabel
        )
        self.trackingView = trackingView
        self.onComplete = onComplete
        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .screenSaver
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        // 决策 8 同族：遮罩面板不进入任何录屏、系统截屏或自己的截图。
        // `sharingType` 是逐窗口属性，排序后可能被重置，所以每次前置后重设。
        sharingType = OverlayCapturePolicy.showcaseSharingType
        ignoresMouseEvents = false
        acceptsMouseMovedEvents = true
        isMovableByWindowBackground = false
        setFrame(screen.frame, display: true)
        trackingView.onSelectionComplete = { [weak self] rect in self?.finish(with: rect) }
        trackingView.autoresizingMask = [.width, .height]
        contentView?.addSubview(trackingView)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func orderFrontRegardless() {
        super.orderFrontRegardless()
        sharingType = OverlayCapturePolicy.showcaseSharingType
        RecordingWindowExclusionRegistry.shared.register(self)
    }

    override func close() { finish(with: nil) }

    fileprivate func dismissWithoutCompleting() {
        guard !didFinish else { return }
        didFinish = true
        super.close()
    }

    private func finish(with result: AreaSelectionResult?) {
        guard !didFinish else { return }
        didFinish = true
        let completion = onComplete
        super.close()
        completion(result)
    }
}
