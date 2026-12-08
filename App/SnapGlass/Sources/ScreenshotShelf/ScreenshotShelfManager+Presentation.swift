import AppKit
import CaptureCore
import SharedKit
import SwiftUI

@MainActor
extension ScreenshotShelfManager {
    // MARK: - Presentation

    func refreshPresentation(immediate: Bool = false) {
        guard createsPanel else {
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
            return
        }

        guard shouldPresentPanel,
            let screen = displayScreen ?? NSScreen.screens.first
        else {
            switch phase {
            case .visible, .appearing:
                hidePanel(immediate: immediate)
            case .hidden, .disappearing:
                break
            }
            displayFollower.stop()
            publishState()
            return
        }

        synchronizeCards()
        let layout = makeLayout(for: screen)
        guard layout.panelFrame.width > 0, layout.panelFrame.height > 0 else {
            hidePanel(immediate: true)
            publishState()
            return
        }

        let modeChanged = layout.mode != viewModel.layout.mode
        if phase == .visible, modeChanged {
            if layout.usesTongueSurface {
                morphTongue(to: layout)
            } else {
                crossfade(to: layout)
            }
            scheduleCollapseIfNeeded()
            publishState()
            return
        }
        if phase == .appearing {
            pendingLayout = layout
            if !modeChanged {
                viewModel.layout = layout
            }
            publishState()
            return
        }

        updateViewModel(layout)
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
        publishState()
    }

    func schedulePresentationUpdate() {
        guard !presentationUpdateScheduled else { return }
        presentationUpdateScheduled = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.presentationUpdateScheduled = false
            self.refreshPresentation()
        }
    }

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

    /// Updates the SwiftUI model atomically. Content changes on a visible shelf animate; the
    /// first appearance stays static so the window slide is the only entry motion.
    func updateViewModel(_ layout: ScreenshotShelfLayout) {
        let oldIDs = viewModel.layout.cards.map(\.id)
        let newIDs = layout.cards.map(\.id)
        let modeChanged = viewModel.layout.mode != layout.mode
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        // Growing into the panel must animate the cards in, not pop them: the window frame grows
        // around them, so an instant insert would look like a cut.
        if phase == .visible, !reduceMotion,
            modeChanged || (layout.mode == .expanded && oldIDs != newIDs)
        {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                viewModel.layout = layout
            }
        } else {
            viewModel.layout = layout
        }
    }

    /// Crossfades a visible shelf to a new layout while the panel is transparent.
    ///
    /// AppKit window-frame animation and SwiftUI layout animation must never run together: the
    /// cards would be clipped by the shrinking window. Fading out first lets the frame and the
    /// model change atomically, then fades the new layout back in.
    ///
    /// - Parameters:
    ///   - layout: The layout to commit.
    ///   - fadeOutDuration: Time to fade the old layout out.
    ///   - fadeInDuration: Time to fade the new layout in.
    ///   - settleOffset: Extra points above the final origin where the appearance starts, so
    ///     the shelf settles into place. Zero for in-place changes such as expanding.
    func crossfade(
        to layout: ScreenshotShelfLayout,
        fadeOutDuration: TimeInterval = 0.10,
        fadeInDuration: TimeInterval = 0.12,
        settleOffset: CGFloat = 0
    ) {
        guard phase == .visible, let panel else {
            isDisplayHandoff = false
            showCardRowImmediately()
            updateViewModel(layout)
            applyFrame(layout.panelFrame)
            return
        }
        dragOverlayController.cancel()
        presentationGeneration &+= 1
        let generation = presentationGeneration
        NSAnimationContext.runAnimationGroup { context in
            context.duration = fadeOutDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
        } completionHandler: {
            Task { @MainActor [weak self, weak panel] in
                guard let self, let panel,
                    self.phase == .visible,
                    generation == self.presentationGeneration
                else {
                    self?.isDisplayHandoff = false
                    return
                }
                panel.setFrame(layout.panelFrame, display: true)
                panel.assertSharingType()
                panel.prepareForDisplay()
                // A crossfade is the rail's path (and a display handoff), never the tongue morph:
                // its row is always visible, so a stale hidden row can never survive a rail show.
                self.showCardRowImmediately()
                self.viewModel.layout = layout
                self.reconcileShelfInput()

                let finalOrigin = layout.panelFrame.origin
                if settleOffset > 0 {
                    panel.setFrameOrigin(
                        CGPoint(x: finalOrigin.x, y: finalOrigin.y + settleOffset)
                    )
                }
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = fadeInDuration
                    context.timingFunction = CAMediaTimingFunction(
                        controlPoints: 0.16, 1, 0.3, 1
                    )
                    if settleOffset > 0 {
                        panel.animator().setFrameOrigin(finalOrigin)
                    }
                    panel.animator().alphaValue = 1
                } completionHandler: {
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.isDisplayHandoff = false
                        // `applyFrame` refuses to run during a handoff, so the input state is
                        // reconciled here once the new display's frame is fully in place.
                        self.reconcileShelfInput()
                    }
                }
            }
        }
    }

    /// Grows or shrinks the tongue through the expanded/collapsed transition.
    ///
    /// The window frame can only be set as a whole, so the shape cannot animate inside a window
    /// that is itself being resized by AppKit. Growing therefore snaps the window to its final
    /// frame first and animates the SwiftUI surface inside it; shrinking animates the surface
    /// back first and only then snaps the window tight around it. The rail keeps its original
    /// crossfade, whose smaller handle window never had this problem.
    ///
    /// - Parameter layout: The layout to commit.
    func morphTongue(to layout: ScreenshotShelfLayout) {
        guard let panel else {
            showCardRowImmediately()
            updateViewModel(layout)
            applyFrame(layout.panelFrame)
            return
        }
        dragOverlayController.cancel()
        presentationGeneration &+= 1
        let generation = presentationGeneration
        let expanding = layout.mode == .expanded
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        if reduceMotion {
            // No glass spring means no window of time where the row could poke past the outline.
            showCardRowImmediately()
            panel.setFrame(layout.panelFrame, display: true)
            panel.assertSharingType()
            panel.prepareForDisplay()
            viewModel.layout = layout
            reconcileShelfInput()
            return
        }

        if expanding {
            // The window has already snapped to its final frame, so a row visible at p=0 would
            // stand at full panel coordinates over a 209×19.2 glass — out on both sides and below
            // it. Hide it before the spring starts and fade it in once the glass is nearly done.
            hideCardRowThenReveal()
            panel.setFrame(layout.panelFrame, display: false)
            panel.assertSharingType()
            panel.prepareForDisplay()
            withAnimation(.spring(response: 0.42, dampingFraction: 0.8)) {
                viewModel.layout = layout
            }
            reconcileShelfInput()
            return
        }

        // Hide at once, before the shrink begins, so the cards never ride the glass outward.
        hideCardRowImmediately()
        withAnimation(.spring(response: 0.45, dampingFraction: 1.0)) {
            viewModel.layout = layout
        }
        let target = layout.panelFrame
        Task { @MainActor [weak self, weak panel] in
            try? await Task.sleep(nanoseconds: 360_000_000)
            guard let self, let panel,
                generation == self.presentationGeneration,
                self.phase == .visible
            else { return }
            panel.setFrame(target, display: false)
            panel.assertSharingType()
            panel.prepareForDisplay()
            self.reconcileShelfInput()
        }
    }

    /// Hides the card row and schedules its reveal once the glass spring is nearly settled.
    ///
    /// The generation check keeps a cancelled task from revealing a row that a newer collapse
    /// already hid: a fast hover in and out must always end consistent, never stranded hidden.
    func hideCardRowThenReveal() {
        cardRevealTask?.cancel()
        cardRevealTask = nil
        cardRevealGeneration &+= 1
        let generation = cardRevealGeneration
        cardReveal.scheduleReveal(now: Date())
        applyCardRowVisibility(animated: false)

        let delay = ScreenshotShelfCardReveal.revealDelay
        cardRevealTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self, !Task.isCancelled, generation == self.cardRevealGeneration else {
                return
            }
            if !self.cardReveal.revealIfDue(now: Date()) {
                // The sleep is the authority: a wall clock that moved backwards must not leave
                // the row hidden for the rest of the session.
                self.cardReveal.show()
            }
            self.cardRevealTask = nil
            self.applyCardRowVisibility(animated: true)
        }
    }

    /// Hides the card row now and cancels any pending reveal.
    func hideCardRowImmediately() {
        cardRevealTask?.cancel()
        cardRevealTask = nil
        cardRevealGeneration &+= 1
        cardReveal.hide()
        applyCardRowVisibility(animated: false)
    }

    /// Shows the card row now. Used by the rail, reduce-motion, and a fresh show.
    func showCardRowImmediately() {
        cardRevealTask?.cancel()
        cardRevealTask = nil
        cardRevealGeneration &+= 1
        cardReveal.show()
        applyCardRowVisibility(animated: false)
    }

    private func applyCardRowVisibility(animated: Bool) {
        let visible = cardReveal.isVisible
        guard viewModel.isCardRowVisible != visible else { return }
        if animated {
            withAnimation(.easeOut(duration: ScreenshotShelfCardReveal.fadeDuration)) {
                viewModel.setCardRowVisible(visible)
            }
        } else {
            viewModel.setCardRowVisible(visible)
        }
    }

    /// Starts the pointer-display follower with the pointer's current display as its baseline.
    ///
    /// A capture or a manual show has just chosen where the shelf belongs; baselining the
    /// pointer means the follower waits for a real display change instead of undoing that
    /// placement on its first tick.
    func startDisplayFollower() {
        displayFollower.start(
            baselineDisplayID: ScreenshotShelfScreenResolver.displayID(
                underMouse: NSEvent.mouseLocation
            )
        )
    }

    /// Moves the shelf to another display with a short crossfade and a small settle.
    ///
    /// The window frame is never animated across the desktop: the two displays can have
    /// different widths, heights, and backing scales, so a flying window would clip cards,
    /// pass through the seam, and be recorded while it travels. Fading out first keeps every
    /// frame drawn at the correct size and scale.
    func movePanel(to screen: NSScreen) {
        guard let panel, phase == .visible, shouldPresentPanel else { return }
        let layout = makeLayout(for: screen)
        guard layout.panelFrame.width > 0, layout.panelFrame.height > 0 else { return }
        if panel.frame == layout.panelFrame {
            viewModel.layout = layout
            isDisplayHandoff = false
            reconcileShelfInput()
            refreshWallpaperIfNeeded(force: true)
            return
        }

        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            presentationGeneration &+= 1
            panel.setFrame(layout.panelFrame, display: true)
            panel.assertSharingType()
            panel.prepareForDisplay()
            panel.alphaValue = 1
            viewModel.layout = layout
            isDisplayHandoff = false
            reconcileShelfInput()
            refreshWallpaperIfNeeded(force: true)
            return
        }

        isDisplayHandoff = true
        let isCollapsed = modeState.mode == .collapsed
        crossfade(
            to: layout,
            fadeOutDuration: 0.10,
            fadeInDuration: isCollapsed ? 0.12 : 0.16,
            settleOffset: isCollapsed ? 0 : 4
        )
        refreshWallpaperIfNeeded(force: true)
    }

    func makeLayout(
        for screen: NSScreen,
        mode requestedMode: ScreenshotShelfMode? = nil
    ) -> ScreenshotShelfLayout {
        let resolvedMode = requestedMode ?? modeState.mode
        let effectiveAppearance: ScreenshotShelfIdleAppearance =
            anchor.isVertical ? .tongue : idleAppearance
        let cardAspects = cards.map { card -> CGFloat in
            guard card.imagePixelSize.width > 0, card.imagePixelSize.height > 0 else {
                return 4.0 / 3.0
            }
            return card.imagePixelSize.width / card.imagePixelSize.height
        }
        let visible = ScreenshotShelfGeometry.effectiveVisibleFrame(
            visibleFrame: screen.visibleFrame,
            screenFrame: screen.frame,
            reservingMenuBarReveal: false
        )
        // The tongue must start on the bar's real bottom, not merely on `visibleFrame.maxY`.
        // Side shelves keep their existing screen-edge seam.
        let seamBottom: CGFloat? =
            anchor.edge == .top
            ? (MenuBarGeometry.bottom(for: screen) ?? screen.visibleFrame.maxY)
            : nil
        // Use the manager's refreshed value rather than re-reading defaults here: a half-applied
        // external write must not pair a new surface style with the cached material/shadow fields.
        let style = shelfSurfaceStyle
        let composition = ScreenshotShelfComposer.compose(
            cardAspects: cardAspects,
            cardHeight: cardHeight,
            visibleFrame: visible,
            anchor: anchor,
            mode: resolvedMode,
            idleAppearance: effectiveAppearance,
            seamBottom: seamBottom,
            surfaceStyle: style
        )
        let shadow = ScreenshotShelfShadow.resolve(
            surfaceStyle: style,
            shadowEnabled: shelfShadow,
            mode: resolvedMode,
            strength: shelfShadowStrength
        )
        return ScreenshotShelfLayout(
            cards: cards,
            cardWidths: composition?.cardWidths ?? [],
            panelFrame: composition?.panelFrame ?? .zero,
            cardHeight: cardHeight,
            imageOpacity: imageOpacity,
            locale: AppLocalization.locale(in: defaults),
            metrics: composition?.metrics ?? .preset(for: effectiveAppearance),
            anchor: anchor,
            idleAppearance: composition?.idleAppearance ?? effectiveAppearance,
            mode: resolvedMode,
            material: shelfMaterial,
            surfaceStyle: style,
            shadow: shadow,
            castsShadow: shelfShadow,
            blurRadius: shelfBlurRadius
        )
    }

    func showPanel(layout: ScreenshotShelfLayout, immediate: Bool) {
        let panel = self.panel ?? ScreenshotShelfPanel(contentRect: layout.panelFrame, model: viewModel)
        self.panel = panel
        attachControllers(to: panel)
        panel.assertSharingType()
        dragOverlayController.cancel()
        dragOverlayController.prewarm()
        refreshWallpaperIfNeeded()
        isDisplayHandoff = false
        // A fresh show draws its cards immediately; only the tongue morph hides them for the
        // glass spring, and a hidden row left over from a previous morph must not survive here.
        showCardRowImmediately()

        if immediate {
            presentationGeneration &+= 1
            panel.alphaValue = 1
            panel.setFrame(layout.panelFrame, display: true)
            panel.orderFrontRegardless()
            panel.assertSharingType()
            panel.prepareForDisplay()
            phase = .visible
            installClickDismissMonitorIfNeeded()
            // The re-arm is owned by the reconcile below; calling it here as well would start a
            // second cooldown that cancels the first one's deadline.
            reconcileShelfInput()
            scheduleCollapseIfNeeded()
            startDisplayFollower()
            return
        }

        presentationGeneration &+= 1
        let generation = presentationGeneration
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let startFrame = reduceMotion ? layout.panelFrame : offscreenFrame(for: layout.panelFrame)
        panel.alphaValue = 0.01
        panel.setFrame(startFrame, display: false)
        panel.orderFrontRegardless()
        panel.assertSharingType()
        panel.prepareForDisplay()
        phase = .appearing
        installClickDismissMonitorIfNeeded()

        NSAnimationContext.runAnimationGroup { context in
            context.duration = reduceMotion ? 0.14 : 0.30
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1)
            if !reduceMotion {
                panel.animator().setFrameOrigin(layout.panelFrame.origin)
            }
            panel.animator().alphaValue = 1
        } completionHandler: {
            Task { @MainActor [weak self, weak panel] in
                guard let self, let panel,
                    generation == self.presentationGeneration
                else { return }
                self.phase = .visible
                self.reconcileShelfInput()
                panel.alphaValue = 1
                panel.assertSharingType()
                self.startDisplayFollower()
                if let pending = self.pendingLayout {
                    self.pendingLayout = nil
                    if pending.mode != self.viewModel.layout.mode {
                        self.crossfade(to: pending)
                    } else {
                        self.applyFrame(pending.panelFrame)
                        self.viewModel.layout = pending
                    }
                }
                self.scheduleCollapseIfNeeded()
                if self.modeState.mode == .collapsed {
                    self.scheduleDwellIfNeeded()
                }
                self.publishState()
            }
        }
    }

    func hidePanel(immediate: Bool) {
        cancelCollapseTasks()
        modeState.cancelInteraction()
        keyboardController.exit()
        dragOverlayController.cancel()
        displayFollower.stop()
        isDisplayHandoff = false
        guard let panel else {
            phase = .hidden
            resetPointerState()
            removeGlobalMonitor()
            reconcileShelfInput()
            return
        }
        if !immediate, phase == .disappearing { return }

        presentationGeneration &+= 1
        let generation = presentationGeneration
        removeGlobalMonitor()
        NSCursor.arrow.set()

        if immediate {
            panel.orderOut(nil)
            panel.alphaValue = 1
            phase = .hidden
            pendingLayout = nil
            resetPointerState()
            reconcileShelfInput()
            return
        }

        phase = .disappearing
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let endFrame = offscreenFrame(for: panel.frame)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = reduceMotion ? 0.12 : 0.20
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            if !reduceMotion {
                panel.animator().setFrameOrigin(endFrame.origin)
            }
            panel.animator().alphaValue = 0
        } completionHandler: {
            Task { @MainActor [weak self, weak panel] in
                guard let self, let panel,
                    generation == self.presentationGeneration
                else { return }
                panel.orderOut(nil)
                panel.alphaValue = 1
                self.phase = .hidden
                self.pendingLayout = nil
                self.resetPointerState()
                self.reconcileShelfInput()
                self.publishState()
            }
        }
    }

    func finishHideImmediately() {
        presentationGeneration &+= 1
        cancelCollapseTasks()
        modeState.cancelInteraction()
        keyboardController.exit()
        dragOverlayController.cancel()
        displayFollower.stop()
        isDisplayHandoff = false
        panel?.orderOut(nil)
        panel?.alphaValue = 1
        phase = .hidden
        pendingLayout = nil
        resetPointerState()
        removeGlobalMonitor()
        reconcileShelfInput()
        NSCursor.arrow.set()
    }

    func resetPointerState() {
        viewModel.setPointerInside(false)
        viewModel.setPointerLocation(nil)
    }

    func applyFrame(_ frame: CGRect) {
        guard let panel, phase == .visible, !isDisplayHandoff else { return }
        // Runs before the early return: a frame that already matches still ends a presentation
        // change (a mode morph, a preference edit) and the input state must follow it.
        reconcileShelfInput()
        guard panel.frame != frame else { return }
        // The outline is drawn from the view's bounds, so an animated size change *is* the
        // tongue growing into the panel. Snapping the frame would throw that away.
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            panel.setFrame(frame, display: true)
        } else {
            panel.setFrame(frame, display: true, animate: true)
        }
        panel.assertSharingType()
    }

    /// Re-establishes the pointer state the shelf's current presentation requires.
    ///
    /// One function owns the only piece of input state left: whether the collapsed shelf may
    /// expand again. The window is always interactive — hover arrives through the panel's own
    /// tracking area for both surfaces — so there is no click-through or monitor state to apply.
    /// Every presentation change ends here — show, hide, frame set, tongue morph, crossfade, and
    /// display handoff — so no path can leave a collapsed shelf unable to reopen.
    ///
    /// The expansion re-arm is scheduled, not forced: a collapse clears `isExpansionArmed` and
    /// this call starts the cooldown that restores it, so the pointer that caused the collapse
    /// cannot immediately reopen the shelf.
    func reconcileShelfInput() {
        let intent = ScreenshotShelfInputPolicy.intent(
            mode: modeState.mode,
            usesTongueSurface: viewModel.layout.usesTongueSurface,
            collapseToRail: collapseToRail,
            isSettled: phase == .visible,
            isMenuTracking: isMenuTracking
        )
        guard intent.allowsExpansion else { return }
        clearStaleModeSuppression()
        if armGate.needsSchedule(isArmed: modeState.isExpansionArmed, now: Date()) {
            scheduleArmExpansion()
        }
    }

    /// Clears a suppression flag that no longer matches the manager's live state.
    ///
    /// A suppressed mode state refuses both expansion and collapse, so a flag left over from a
    /// capture, a recording, or a full-screen app would keep the idle shelf inert. Reconciling it
    /// only on a real mismatch keeps this from re-basing the idle countdown on every frame update.
    private func clearStaleModeSuppression() {
        let suppressed =
            captureSuppressionCount > 0 || isRecordingShelfHidden || isFullScreenSuppressed
        guard modeState.isSuppressed != suppressed else { return }
        modeState.setSuppressed(suppressed, now: Date(), delay: Self.interactionResumeDelay)
    }

    func offscreenFrame(for frame: CGRect) -> CGRect {
        let offset = frame.height + 12
        return frame.offsetBy(dx: 0, dy: offset)
    }

    func installClickDismissMonitorIfNeeded() {
        guard !collapseToRail,
            globalMouseMonitor == nil,
            phase == .visible || phase == .appearing
        else { return }
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.hide()
            }
        }
    }

    func removeGlobalMonitor() {
        guard let monitor = globalMouseMonitor else { return }
        NSEvent.removeMonitor(monitor)
        globalMouseMonitor = nil
    }

    func prewarm() {
        guard createsPanel, isEnabled, panel == nil,
            let screen = displayScreen ?? NSScreen.main
        else { return }

        let metrics = shelfSurfaceStyle == .menuBar
            ? ScreenshotShelfMetrics.menuBar
            : ScreenshotShelfMetrics.preset(
                for: anchor.isVertical ? .tongue : idleAppearance
            )
        let frame = CGRect(
            x: screen.visibleFrame.maxX + 80,
            y: screen.visibleFrame.maxY + 80,
            width: 240,
            height: metrics.panelHeight(cardHeight: cardHeight)
        )
        viewModel.layout = ScreenshotShelfLayout(
            cards: [],
            cardWidths: [],
            panelFrame: frame,
            cardHeight: cardHeight,
            imageOpacity: imageOpacity,
            locale: AppLocalization.locale(in: defaults),
            metrics: metrics,
            anchor: anchor,
            idleAppearance: metrics.appearance,
            mode: .expanded,
            material: shelfMaterial,
            surfaceStyle: shelfSurfaceStyle,
            blurRadius: shelfBlurRadius
        )
        let warmPanel = ScreenshotShelfPanel(contentRect: frame, model: viewModel)
        panel = warmPanel
        attachControllers(to: warmPanel)
        dragOverlayController.prewarm()
        warmPanel.orderFrontRegardless()
        warmPanel.assertSharingType()
        warmPanel.prepareForDisplay()
        warmPanel.orderOut(nil)
    }

    func schedulePrewarm() {
        guard createsPanel else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            self?.prewarm()
        }
    }

}
