import AppKit
import CaptureCore
import SharedKit

/// Pointer timing, collapse/arm tasks, and the presentation branches extracted from
/// `refreshPresentation`. Keeping them in their own file leaves the presentation file inside the
/// project's source-length limit without changing the state machine.
@MainActor
extension ScreenshotShelfManager {
    // MARK: - Collapse timer and pointer

    func handlePointerInside(_ inside: Bool) {
        if inside {
            cancelCollapseTask()
            modeState.pointerEntered(
                at: viewModel.pointerLocation,
                now: Date(),
                dwell: Self.dwellDelay
            )
            scheduleDwellIfNeeded()
            if phase == .visible, viewModel.layout.mode != modeState.mode {
                refreshPresentation()
            }
        } else {
            cancelDwellTask()
            if collapseToRail, phase == .visible {
                modeState.pointerExited(now: Date(), delay: Self.pointerExitCollapseDelay)
                scheduleCollapseIfNeeded()
            }
        }
    }

    /// Restarts the dwell from the new pointer position when it travels across the handle.
    ///
    /// A pointer that arrives and settles still opens the shelf; one that sweeps across leaves
    /// the window before the dwell can elapse.
    func handlePointerMoved(_ location: CGPoint) {
        guard modeState.dwellDeadline != nil else { return }
        if modeState.pointerMoved(to: location, now: Date(), dwell: Self.dwellDelay) {
            scheduleDwellIfNeeded()
        }
    }

    /// Expands the shelf only after the pointer has rested on the collapsed handle.
    ///
    /// The handle is small and sits over other apps' title bars, so expanding on mere entry
    /// would make it easy to interrupt a click on a browser tab. The dwell makes expansion
    /// deliberate while still allowing a quick click on the handle to open it immediately.
    func scheduleDwellIfNeeded() {
        guard collapseToRail,
            phase == .visible,
            modeState.mode == .collapsed,
            viewModel.isPointerInside,
            !isMenuTracking,
            !modeState.isSuppressed,
            !modeState.isInteractionHeld,
            let deadline = modeState.dwellDeadline
        else { return }

        let delay = max(0.01, deadline.timeIntervalSinceNow)
        dwellTask?.cancel()
        dwellTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            self.expandIfPointerDwelled()
        }
    }

    func expandIfPointerDwelled() {
        guard collapseToRail,
            phase == .visible,
            modeState.mode == .collapsed,
            viewModel.isPointerInside,
            !isMenuTracking,
            !modeState.isSuppressed,
            !modeState.isInteractionHeld
        else { return }
        guard modeState.expandIfDwellElapsed(now: Date()) else { return }
        refreshPresentation()
    }

    func cancelDwellTask() {
        dwellTask?.cancel()
        dwellTask = nil
        modeState.cancelDwell()
    }

    func scheduleCollapseIfNeeded() {
        guard collapseToRail,
            phase == .visible,
            modeState.mode == .expanded,
            !isMenuTracking,
            !modeState.isSuppressed,
            !viewModel.isPointerInside
        else { return }
        let delay: TimeInterval
        if let deadline = modeState.idleDeadline {
            delay = max(0.05, deadline.timeIntervalSinceNow)
        } else {
            modeState.pointerExited(now: Date(), delay: Self.pointerExitCollapseDelay)
            delay = Self.pointerExitCollapseDelay
        }
        collapseTask?.cancel()
        collapseTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            self.collapseIfIdle()
        }
    }

    func collapseIfIdle() {
        guard collapseToRail,
            phase == .visible,
            modeState.mode == .expanded,
            !isMenuTracking,
            !viewModel.isPointerInside,
            !modeState.isSuppressed
        else { return }
        guard modeState.collapseIfIdle(now: Date()) else { return }
        // `refreshPresentation` morphs the tongue and ends in `reconcileShelfInput`, which owns
        // the re-arm cooldown; scheduling it here as well would restart that cooldown.
        refreshPresentation()
    }

    func scheduleArmExpansion() {
        armExpansionTask?.cancel()
        armGeneration &+= 1
        let generation = armGeneration
        armGate.begin(now: Date(), delay: Self.armExpansionDelay)
        armExpansionTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.armExpansionDelay * 1_000_000_000))
            guard let self, generation == self.armGeneration else { return }
            // A cancellation that bypassed `cancelCollapseTasks()` must not strand the gate
            // pending, which would disable hover expansion forever. The generation check above
            // keeps that cleanup from clearing a cooldown that already replaced this one.
            if Task.isCancelled {
                self.armGate.cancel()
                return
            }
            // The sleep is the authority. If the wall clock moved backwards, `fire` would
            // refuse and leave the gate pending forever, which disables every later hover
            // expansion — the exact failure this gate exists to prevent.
            _ = self.armGate.fire(now: Date())
            self.armGate.cancel()
            self.armExpansionTask = nil
            self.modeState.armExpansion()
            // A pointer that returned during the cooldown must rest for a fresh dwell before the
            // shelf opens; the cooldown never expands it by itself.
            guard self.viewModel.isPointerInside,
                self.modeState.mode == .collapsed,
                self.phase == .visible
            else { return }
            self.modeState.pointerEntered(
                at: self.viewModel.pointerLocation,
                now: Date(),
                dwell: Self.dwellDelay
            )
            self.scheduleDwellIfNeeded()
        }
    }

    func cancelCollapseTask() {
        collapseTask?.cancel()
        collapseTask = nil
    }

    func cancelCollapseTasks() {
        cancelCollapseTask()
        cancelDwellTask()
        armExpansionTask?.cancel()
        armExpansionTask = nil
        armGate.cancel()
    }

    func setMode(_ mode: ScreenshotShelfMode) {
        guard modeState.mode != mode else { return }
        switch mode {
        case .expanded:
            modeState.expand()
        case .collapsed:
            modeState.collapse()
        }
        cancelCollapseTask()
        cancelDwellTask()
        // `refreshPresentation` reconciles the input state, which owns the re-arm cooldown.
        refreshPresentation()
    }

    func updateModeSuppression() {
        let suppressed = captureSuppressionCount > 0 || isRecordingShelfHidden || isFullScreenSuppressed
        modeState.setSuppressed(suppressed, now: Date(), delay: Self.interactionResumeDelay)
        if suppressed {
            cancelCollapseTask()
            cancelDwellTask()
        }
    }

    // MARK: - Presentation helpers

    func hideForDisabledPanelCreation() {
        // Do not instantiate the drag-overlay controller here: this path has no shelf panel,
        // so creating the controller would make its first preview callback cancel the drag.
        // Production panel teardown goes through `hidePanel` / `finishHideImmediately`,
        // which cancel the overlay explicitly.
        panel?.orderOut(nil)
        phase = .hidden
        removeGlobalMonitor()
        cancelCollapseTasks()
        displayFollower.stop()
        isDisplayHandoff = false
        reconcileShelfInput()
        publishState()
    }

    func hideForUnavailablePresentation(immediate: Bool) {
        switch phase {
        case .visible, .appearing:
            hidePanel(immediate: immediate)
        case .hidden, .disappearing:
            break
        }
        displayFollower.stop()
        publishState()
    }

    func handleVisibleModeChange(
        _ layout: ScreenshotShelfLayout,
        modeChanged: Bool
    ) -> Bool {
        guard phase == .visible, modeChanged else { return false }
        if layout.usesTongueSurface {
            morphTongue(to: layout)
        } else {
            crossfade(to: layout)
        }
        scheduleCollapseIfNeeded()
        publishState()
        return true
    }

    func handleAppearingPhase(
        _ layout: ScreenshotShelfLayout,
        modeChanged: Bool
    ) -> Bool {
        guard phase == .appearing else { return false }
        pendingLayout = layout
        if !modeChanged {
            viewModel.layout = layout
        }
        publishState()
        return true
    }

    func applyPresentationPhase(
        _ layout: ScreenshotShelfLayout,
        immediate: Bool
    ) {
        switch phase {
        case .hidden:
            showPanel(layout: layout, immediate: immediate)
        case .visible:
            applyFrame(layout.panelFrame)
        case .disappearing:
            finishHideImmediately()
            showPanel(layout: layout, immediate: immediate)
        case .appearing:
            break
        }
    }
}
