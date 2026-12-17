import AppKit
import Foundation

/// 一次采样持有的私密表面租约。
///
/// 由截图入口在取帧前申请、取完释放；嵌套采样各自持有一个，最后一个释放才恢复。
struct TransientSamplingLease {
    /// 注册表里的隐藏令牌。
    let suspension: TransientSurfaceRegistry.Suspension
    /// 本次采样在截图架侧是否实际登记了压制，释放时必须按这个记录配对撤销。
    let shelfSuppression: ScreenshotShelfCaptureSuppression
}

// MARK: - 私密表面登记

/// 所有「不能让截图拍到自己」的表面统一在这里登记。
///
/// 手边卡、本组条、核对板、问答、拖动替身、焦点辅助窗等由各自的宿主在取得有效
/// `windowNumber` 后登记。采样前按令牌嵌套隐藏，并**确认**离屏后才允许取图；最后一个
/// 令牌释放才按原可见性恢复。
///
/// 单独一个 `sharingType`、一次注册或一个固定延时都不构成「已经离屏」的证明，
/// 所以这里的判定只认窗口实际 `isVisible` 状态。
@MainActor
final class TransientSurfaceRegistry {
    /// 注册表本身是进程内单例：截图入口与各表面宿主都要看到同一份名单。
    static let shared = TransientSurfaceRegistry()

    /// 一次隐藏持有的令牌。必须成对 `resume`，嵌套调用各自计数。
    struct Suspension: Equatable, Sendable {
        fileprivate let id: UUID
    }

    /// 某个私密表面允许的展示策略。
    enum Privacy {
        /// 普通浮面在 Showcase 文档模式下可被拍入。
        case showcaseAllowed
        /// 临时摘取内容永不参与任何截图，即使打开 Showcase 或开发诊断开关。
        case neverShared
    }

    private struct Entry {
        weak var window: NSWindow?
        var windowNumber: CGWindowID
        var closeObserver: NSObjectProtocol?
        var privacy: Privacy
        var restoresOnResume: Bool
    }

    private var entries: [ObjectIdentifier: Entry] = [:]
    private var suspensions: [UUID] = []
    private var hiddenBySuspension: Set<ObjectIdentifier> = []
    private let isPointerPressed: () -> Bool

    /// 创建注册表；默认读取系统的鼠标按键状态，测试可注入固定值。
    init(isPointerPressed: @escaping () -> Bool = { NSEvent.pressedMouseButtons != 0 }) {
        self.isPointerPressed = isPointerPressed
    }

    /// 当前是否处于「为采样而隐藏」的状态。
    var isSuspended: Bool { !suspensions.isEmpty }

    /// 登记的表面数量（用于诊断，不参与隐私判定）。
    var registeredSurfaceCount: Int { entries.count }

    // MARK: 登记

    /// 登记一个私密表面。
    ///
    /// 同一窗口重复登记只更新窗口号、隐私策略与恢复所有权；关闭时自动注销。
    ///
    /// - Parameters:
    ///   - window: 需要纳入采样隔离的窗口。
    ///   - privacy: 该窗口允许的最高展示策略；临时摘取必须传 `.neverShared`。
    ///   - restoresOnResume: 是否由注册表在最后一个租约释放时恢复可见性。
    ///     由自己的宿主管理可见性的表面（例如 Lift 工作区）必须传 `false`，
    ///     避免注册表绕过宿主的过期、Space 或抑制判断。
    func register(
        _ window: NSWindow,
        privacy: Privacy = .showcaseAllowed,
        restoresOnResume: Bool = true
    ) {
        let key = ObjectIdentifier(window)
        if var entry = entries[key] {
            entry.privacy = privacy
            entry.restoresOnResume = restoresOnResume
            entries[key] = entry
            syncWindowNumber(for: window, key: key)
            enforcePrivacy()
            return
        }
        let observer = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: window,
            queue: .main
        ) { [weak self, weak window] _ in
            guard let window else { return }
            MainActor.assumeIsolated {
                self?.unregister(window)
            }
        }
        entries[key] = Entry(
            window: window,
            windowNumber: window.windowNumber > 0 ? CGWindowID(window.windowNumber) : 0,
            closeObserver: observer,
            privacy: privacy,
            restoresOnResume: restoresOnResume
        )
        syncWindowNumber(for: window, key: key)
        enforcePrivacy()
    }

    /// 注销一个私密表面；关闭或换号时都要清掉旧 ID。
    func unregister(_ window: NSWindow) {
        let key = ObjectIdentifier(window)
        guard let entry = entries.removeValue(forKey: key) else { return }
        if let observer = entry.closeObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        if entry.windowNumber > 0 {
            RecordingWindowExclusionRegistry.shared.unregister(entry.windowNumber)
        }
        hiddenBySuspension.remove(key)
    }

    // MARK: 隐藏与恢复

    /// 为一次采样隐藏全部私密表面。
    ///
    /// - Parameters:
    ///   - isNativeDragActive: 本应用有原生拖拽进行中时拒绝开始，避免收起源窗口打断拖动。
    ///     只应由宿主传入真实拖拽状态，不再把所有鼠标按下当成拖拽。
    ///   - requiresIdlePointer: 可选的背景预截使用；鼠标按键仍按下时跳过这次预截，
    ///     不阻塞用户已经确认的正式取帧。
    /// - Returns: 隐藏令牌；原生拖拽进行中或背景预截需要等待指针抬起时返回 `nil`。
    func suspend(
        isNativeDragActive: Bool = false,
        requiresIdlePointer: Bool = false
    ) -> Suspension? {
        guard !isNativeDragActive else { return nil }
        if requiresIdlePointer, isPointerPressed() { return nil }
        let token = Suspension(id: UUID())
        suspensions.append(token.id)
        guard suspensions.count == 1 else { return token }
        hiddenBySuspension.removeAll()
        for (key, entry) in entries {
            guard let window = entry.window, window.isVisible else { continue }
            hiddenBySuspension.insert(key)
            window.orderOut(nil)
        }
        enforcePrivacy()
        return token
    }

    /// 释放一个隐藏令牌；最后一个释放时恢复原本可见的表面。
    func resume(_ suspension: Suspension) {
        guard let index = suspensions.firstIndex(of: suspension.id) else { return }
        suspensions.remove(at: index)
        guard suspensions.isEmpty else { return }
        let restoreKeys = hiddenBySuspension
        hiddenBySuspension.removeAll()
        for key in restoreKeys {
            guard let entry = entries[key], entry.restoresOnResume,
                let window = entry.window
            else { continue }
            window.orderFrontRegardless()
        }
        enforcePrivacy()
    }

    /// 所有登记表面是否确实不在屏幕上。
    ///
    /// 未登记就显示出来的表面不在此列：调用方必须保证自己的表面已登记。
    func verifyAllHidden() -> Bool {
        entries.values.allSatisfy { entry in
            guard let window = entry.window else { return true }
            return !window.isVisible
        }
    }

    // MARK: 隐私

    /// 重新套用私密表面的排除策略。
    ///
    /// 每次排序后都要调用：窗口号可能变化、`sharingType` 也可能被重置。
    /// 临时摘取表面固定 `.none`，不接受 Showcase 或开发展示开关放行。
    func enforcePrivacy() {
        for key in Array(entries.keys) {
            guard let window = entries[key]?.window else { continue }
            let resolved: NSWindow.SharingType =
                entries[key]?.privacy == .neverShared
                ? .none
                : OverlayCapturePolicy.showcaseSharingType
            if window.sharingType != resolved {
                window.sharingType = resolved
            }
            syncWindowNumber(for: window, key: key)
        }
    }

    private func syncWindowNumber(for window: NSWindow, key: ObjectIdentifier) {
        guard var entry = entries[key] else { return }
        let current = window.windowNumber > 0 ? CGWindowID(window.windowNumber) : 0
        guard current != entry.windowNumber else {
            if current > 0 {
                RecordingWindowExclusionRegistry.shared.register(window)
            }
            return
        }
        if entry.windowNumber > 0 {
            RecordingWindowExclusionRegistry.shared.unregister(entry.windowNumber)
        }
        entry.windowNumber = current
        entries[key] = entry
        if current > 0 {
            RecordingWindowExclusionRegistry.shared.register(window)
        }
    }
}
