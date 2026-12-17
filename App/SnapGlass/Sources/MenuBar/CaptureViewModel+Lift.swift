import AppKit
import CaptureCore
import SharedKit

// MARK: - 临时取图接线

/// 「摘取 / 收一组 / 问选区」从选区确认到临时表面的唯一接线。
///
/// 分流点仍在 `performAreaSelection`：这里拿到的已经是一次确认过的选区，
/// 只负责取一次成片、复核票号、并且**只交接一次**。普通发布路径不经过本文件。
extension CaptureViewModel {
    /// 取一次临时成片，装进临时表面。
    ///
    /// 这条路径不写截图架、不写历史、不写剪贴板、不跑自动 OCR、不落盘。
    /// 采样本身只发生在用户明确确认之后，且必须先把私密表面藏好并确认离屏。
    func takeTransient(
        _ selection: AreaCaptureSelectionResult,
        intent: TransientIntent,
        overlayMode: CaptureOverlayMode,
        capturedDisplays: PreCapturedDisplays,
        sessionID: UUID
    ) async {
        guard intent.hasAvailableHost, let ticket = selection.ticket else { return }
        guard !isTransientCaptureBlocked else {
            showToast(
                message: AppLocalization.string("Finish the screen recording before lifting a selection."),
                type: .info
            )
            return
        }
        guard ticket.sessionID == sessionID, TransientCaptureCoordinator.shared.isCurrentSession(sessionID),
            let claim = TransientCaptureCoordinator.shared.claim(ticket, intent: intent)
        else { return }

        var didInstall = false
        defer {
            if !didInstall {
                TransientCaptureCoordinator.shared.release(claim)
            }
        }

        let identity = TransientSelectionIdentity(ticket: ticket)
        let image: CGImage
        do {
            image = try await takeTransientPayload(
                selection,
                overlayMode: overlayMode,
                capturedDisplays: capturedDisplays,
                identity: identity
            )
        } catch CaptureError.permissionDenied {
            openWindow?("permission")
            return
        } catch let error as TransientCaptureError {
            presentTransientFailure(error)
            return
        } catch {
            presentTransientFailure(.payloadUnavailable)
            return
        }

        // 每个 await 之后都要复核：会话仍在、代次没过期、几何没变、任务没被取消。
        guard !Task.isCancelled,
            TransientCaptureCoordinator.shared.isStillCurrent(claim),
            let identity,
            identity.isGeometryCurrent
        else { return }

        let seed = identity.seed(for: selection.screenRect)
        // 第二道闸：票号只约束「这一次确认」，这里再把「已经交接给 Lift」记下来。
        // Lift 侧按成员 UUID 去重，重复 present 会造出重复成员，所以重试、迟到
        // 回调或双击都不能再走一次 present；同一选区要再取，必须重新框选换代。
        guard
            LiftPresentationLedger.claim(
                sessionID: ticket.sessionID,
                selectionRevision: ticket.contentRevision
            )
        else { return }

        LiftWorkspace.shared.present(
            image,
            seed: seed,
            collect: intent == .collect,
            onReuse: { [weak self] seed in
                self?.reuseSelectionArea(ReuseSeed(geometry: seed))
            }
        )
        TransientCaptureCoordinator.shared.markInstalled(claim)
        didInstall = true
    }

    /// 取出这次临时确认唯一的成片。
    ///
    /// `snapshot` 只裁本轮冻结帧，缺帧直接报错而不重拍；`live` 才在确认后
    /// 走一次公共取帧口（那里已隐藏私密表面）。两条路都经过严格裁切与独立缓冲。
    private func takeTransientPayload(
        _ selection: AreaCaptureSelectionResult,
        overlayMode: CaptureOverlayMode,
        capturedDisplays: PreCapturedDisplays,
        identity: TransientSelectionIdentity?
    ) async throws -> CGImage {
        guard let identity else { throw TransientCaptureError.displayUnavailable }
        guard identity.isGeometryCurrent else { throw TransientCaptureError.displayUnavailable }
        guard identity.displayFrame.insetBy(dx: -1, dy: -1).contains(selection.screenRect) else {
            throw TransientCaptureError.selectionOutsideDisplay
        }

        if overlayMode == .snapshot {
            guard let frozenFrame = capturedDisplays.images[identity.ticket.displayID],
                let displayFrame = capturedDisplays.displayFrames[identity.ticket.displayID]
            else { throw TransientCaptureError.missingFrozenFrame }
            return try SafePayloadBuilder.payload(
                fromFrozenFrame: frozenFrame,
                quartzRect: selection.screenRect,
                displayFrame: displayFrame,
                normalizedPath: selection.normalizedPath
            )
        }

        let result = try await captureWithoutScreenshotShelf(
            mode: CaptureCore.CaptureMode.area(selection.screenRect),
            options: Self.currentCaptureOptions()
        )
        return try SafePayloadBuilder.payload(
            fromRegionImage: result.image,
            normalizedPath: selection.normalizedPath
        )
    }

    private func presentTransientFailure(_ error: TransientCaptureError) {
        let message: String
        switch error {
        case .missingFrozenFrame:
            message = AppLocalization.string("This selection was not lifted. Try again.")
        case .selectionOutsideDisplay, .displayUnavailable:
            message = AppLocalization.string("The screen changed. Draw the area again.")
        case .payloadUnavailable:
            message = AppLocalization.string("This selection could not be lifted.")
        case .selectionTooSmall:
            message = AppLocalization.string("Draw a larger area first.")
        }
        showToast(message: message, type: .error)
    }

    // MARK: 再摘同处

    /// 从本组条召回复用会话：只装上一张的几何空框，确认前不采样。
    func reuseSelectionArea(_ seed: ReuseSeed) {
        guard closeFogMenuForCapture() else { return }
        Task {
            guard !isCapturing, !isScrollCaptureActive else { return }
            guard !isTransientCaptureBlocked else {
                showToast(
                    message: AppLocalization.string("Finish the screen recording before lifting a selection."),
                    type: .info
                )
                return
            }
            // 关掉「摘取」连带关掉复用；这是同一批能力的下游。
            guard FlowPreferences.shared.lift, FlowPreferences.shared.reuse else { return }
            isCapturing = true
            defer { isCapturing = false }

            guard seed.geometryRevision == DisplayGeometry.currentRevision(),
                let liftSeed = seed.liftSeed
            else {
                showToast(
                    message: AppLocalization.string("The screen layout changed. Draw the area again."),
                    type: .info
                )
                return
            }
            guard
                let screen = NSScreen.screens.first(where: { screen in
                    (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID)
                        == seed.displayID
                })
            else {
                showToast(
                    message: AppLocalization.string("That display is no longer available."),
                    type: .error
                )
                return
            }

            let sessionID = TransientCaptureCoordinator.shared.beginSession()
            defer {
                TransientCaptureCoordinator.shared.endSession(sessionID)
                LiftPresentationLedger.reset()
            }

            let selection = await awaitReuseAreaSelection(
                seed: liftSeed,
                on: screen,
                sessionID: sessionID,
                groupLabel: Self.reuseGroupLabel(for: seed)
            )
            guard let selection,
                case .capture(let captureSelection) = selection,
                captureSelection.action == .collect
            else { return }
            await takeTransient(
                captureSelection,
                intent: .collect,
                overlayMode: .live,
                capturedDisplays: .empty,
                sessionID: sessionID
            )
        }
    }

    /// 复用会话的遮罩：固定实时透明框，不预截、不取色、不扫码。
    private func awaitReuseAreaSelection(
        seed: LiftSeed,
        on screen: NSScreen,
        sessionID: UUID,
        groupLabel: String?
    ) async -> AreaSelectionResult? {
        await withCheckedContinuation { continuation in
            var didResume = false
            Task { @MainActor in
                AreaSelectionPanel.show(
                    style: .rectangle,
                    purpose: .reuseSelection,
                    on: screen,
                    overlayMode: .live,
                    capturedFrames: [:],
                    onColorPicked: nil,
                    onRecaptureRegion: nil,
                    sessionID: sessionID,
                    generation: TransientCaptureCoordinator.shared.nextGeneration(),
                    allowsTransientCapture: false,
                    reuseSeed: seed,
                    reuseGroupLabel: groupLabel,
                    onComplete: { result in
                        guard !didResume else { return }
                        didResume = true
                        continuation.resume(returning: result)
                    }
                )
                CaptureEffectRecorder.shared.record(.overlay)
            }
        }
    }

    /// 「本组第 N 张」文案；表面没给序号时退回默认提示。
    private static func reuseGroupLabel(for seed: ReuseSeed) -> String? {
        guard let ordinal = seed.memberOrdinal else { return nil }
        return AppLocalization.string("Group item %d", ordinal)
    }

    /// 会话结束时清掉交接记录，避免把上一轮带进下一轮。
    func resetTransientPresentationLedger() {
        LiftPresentationLedger.reset()
    }
}

// MARK: - 交接账本

/// 记录「哪个确认已经交给 Lift」。
///
/// 一次只允许一个前台选区会话，所以只保留最后一个会话与其最后交接的内容版本：
/// 常量内存，也不会因为历史会话累积。`contentRevision` 在同一会话内单调递增，
/// 重新框选、移动或缩放后再确认都算新一代；同一代只交接一次。
@MainActor
private enum LiftPresentationLedger {
    private static var lastSessionID: UUID?
    private static var lastSelectionRevision: UInt64 = 0

    /// 申请一次交接权。
    ///
    /// - Returns: 同一会话里同一（或更旧）的内容版本只放行一次；`false` 时调用方
    ///   必须静默返回，不得重试 present。
    static func claim(sessionID: UUID, selectionRevision: UInt64) -> Bool {
        if lastSessionID == sessionID, selectionRevision <= lastSelectionRevision {
            return false
        }
        lastSessionID = sessionID
        lastSelectionRevision = selectionRevision
        return true
    }

    /// 会话结束时清账，避免把上一轮的交接记录带进下一轮。
    static func reset() {
        lastSessionID = nil
        lastSelectionRevision = 0
    }
}
