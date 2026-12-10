import AppKit
import CaptureCore
import HistoryCore
import SharedKit

@MainActor
extension ScreenshotShelfManager {
    // MARK: - Observers and preferences

    func installObservers() {
        installWorkspaceObservers()
        installAppObservers()
        installLockStateObservers()
    }

    private func installWorkspaceObservers() {
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        notificationObservers.append(
            workspaceCenter.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    // A Space switch changes the context under a parked pointer; do not let a
                    // pending dwell pop the shelf open on the new Space.
                    self.cancelDwellTask()
                    self.refreshFullScreenSuppression()
                    // macOS wallpapers are per-Space. The shelf joins every Space, so a switch
                    // without activating another app must refresh the wallpaper snapshot.
                    self.refreshWallpaperIfNeeded(force: true)
                    // A Space can come back with a different menu bar or a different display
                    // height. Only a visible shelf needs a geometry pass.
                    if self.phase == .visible {
                        self.scheduleGeometryRecheck(delay: 0.2)
                    }
                }
            })
        notificationObservers.append(
            workspaceCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.cancelDwellTask()
                    self.refreshFullScreenSuppression()
                    // A Space can switch to a different wallpaper even when the display did not
                    // change. The wallpaper-only surface follows it; the other styles ignore it.
                    self.refreshWallpaperIfNeeded(force: true)
                    // Activation changes the full-screen state; only a frame that no longer
                    // matches the resolver needs a recheck. Doing this on every activation
                    // would move the shelf for no reason, and the synchronous `makeLayout`
                    // below must not run while a drag or a morph owns the panel.
                    if self.phase == .visible,
                        self.canRecheckGeometryNow,
                        let screen = self.displayScreen,
                        self.geometryRecheckNeeded(for: screen)
                    {
                        self.scheduleGeometryRecheck(delay: 0.2)
                    }
                }
            })
        notificationObservers.append(
            workspaceCenter.addObserver(
                forName: NSWorkspace.didWakeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    // The display wakes with the bar still parked offscreen; the cache from
                    // before sleep is not trustworthy.
                    MenuBarGeometry.invalidate()
                    self.refreshWallpaperIfNeeded(force: true)
                    self.scheduleGeometryRecheck(delay: 0.3)
                }
            })
    }

    private func installAppObservers() {
        installScreenParametersObserver()
        installActivationObserver()
        installDefaultsObserver()
        installHistoryObserver()
        installMenuTrackingObservers()
    }

    private func installScreenParametersObserver() {
        notificationObservers.append(
            NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.handleScreenParametersChanged()
                }
            })
    }

    private func installActivationObserver() {
        notificationObservers.append(
            NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    // The user may have changed the wallpaper in System Settings and then
                    // returned to NewShot. Refresh once on activation.
                    self?.refreshWallpaperIfNeeded(force: true)
                }
            })
    }

    private func installDefaultsObserver() {
        notificationObservers.append(
            NotificationCenter.default.addObserver(
                forName: UserDefaults.didChangeNotification,
                object: defaults,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in self?.refreshPreferences() }
            })
    }

    private func installHistoryObserver() {
        notificationObservers.append(
            NotificationCenter.default.addObserver(
                forName: HistoryActor.imagesDidChange,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in await self?.reconcileHistory() }
            })
    }

    private func installMenuTrackingObservers() {
        notificationObservers.append(
            NotificationCenter.default.addObserver(
                forName: NSMenu.didBeginTrackingNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.isMenuTracking = true
                    self?.cancelCollapseTask()
                    self?.cancelDwellTask()
                }
            })
        notificationObservers.append(
            NotificationCenter.default.addObserver(
                forName: NSMenu.didEndTrackingNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isMenuTracking = false
                    self.scheduleCollapseIfNeeded()
                    // A pointer still resting on the handle resumes its dwell after the menu closes.
                    if self.viewModel.isPointerInside,
                        self.modeState.mode == .collapsed,
                        self.phase == .visible
                    {
                        self.modeState.pointerEntered(
                            at: self.viewModel.pointerLocation,
                            now: Date(),
                            dwell: Self.dwellDelay
                        )
                        self.scheduleDwellIfNeeded()
                    }
                }
            })
    }

    private func installLockStateObservers() {
        let distributedCenter = DistributedNotificationCenter.default()
        notificationObservers.append(
            distributedCenter.addObserver(
                forName: Notification.Name("com.apple.screenIsLocked"),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in self?.setScreenLocked(true) }
            })
        notificationObservers.append(
            distributedCenter.addObserver(
                forName: Notification.Name("com.apple.screenIsUnlocked"),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in self?.setScreenLocked(false) }
            })
    }

    func setScreenLocked(_ isLocked: Bool) {
        if isLocked {
            modeState.reset()
            presentationState.setScreenLocked(true)
            cancelCollapseTasks()
            finishHideImmediately()
            removeGlobalMonitor()
            publishState()
        } else {
            presentationState.setScreenLocked(false)
        }
    }

    func refreshPreferences() {
        let wasEnabled = isEnabled
        let enabled = ScreenshotShelfPreferences.isEnabled(in: defaults)
        if isEnabled && !enabled { presentationState.hide() }
        isEnabled = enabled
        if !wasEnabled, enabled {
            // While disabled the shelf did not track full-screen changes; align
            // suppression before this method does any presentation work.
            refreshFullScreenSuppression()
        }
        cardHeight = CGFloat(ScreenshotShelfPreferences.cardHeight(in: defaults))
        imageOpacity = ScreenshotShelfPreferences.imageOpacity(in: defaults)
        let newAnchor = ScreenshotShelfPreferences.anchor(in: defaults)
        let anchorChanged = newAnchor != anchor
        anchor = newAnchor
        let newCollapseToRail = ScreenshotShelfPreferences.collapseToRail(in: defaults)
        let collapseChanged = newCollapseToRail != collapseToRail
        collapseToRail = newCollapseToRail
        let newShowsCountBadge = ScreenshotShelfPreferences.showsCountBadge(in: defaults)
        let badgeChanged = newShowsCountBadge != showsCountBadge
        showsCountBadge = newShowsCountBadge
        let newIdleAppearance = ScreenshotShelfPreferences.idleAppearance(in: defaults)
        let appearanceChanged = newIdleAppearance != idleAppearance
        idleAppearance = newIdleAppearance
        let newMaterial = ScreenshotShelfPreferences.material(in: defaults)
        let materialChanged = newMaterial != shelfMaterial
        shelfMaterial = newMaterial
        let newSurfaceStyle = ScreenshotShelfPreferences.surfaceStyle(in: defaults)
        let surfaceStyleChanged = newSurfaceStyle != shelfSurfaceStyle
        shelfSurfaceStyle = newSurfaceStyle
        let glassEngineChanged = refreshGlassEngine(in: defaults)
        let newShadow = ScreenshotShelfPreferences.castsShadow(in: defaults)
        let shadowChanged = newShadow != shelfShadow
        shelfShadow = newShadow
        let newBlurRadius = CGFloat(ScreenshotShelfPreferences.blurRadius(in: defaults))
        let blurChanged = newBlurRadius != shelfBlurRadius
        shelfBlurRadius = newBlurRadius
        let newShadowStrength = ScreenshotShelfPreferences.shadowStrength(in: defaults)
        let shadowStrengthChanged = newShadowStrength != shelfShadowStrength
        shelfShadowStrength = newShadowStrength
        if collapseToRail {
            removeGlobalMonitor()
        } else if collapseChanged, modeState.mode == .collapsed {
            modeState.expand()
            cancelCollapseTask()
        }
        let evictedIDs = state.setLimit(ScreenshotShelfPreferences.count(in: defaults))
        removeCards(for: evictedIDs)
        scheduleAssetRemoval(for: evictedIDs)
        synchronizeCards()
        if phase == .visible,
            anchorChanged || collapseChanged || badgeChanged || appearanceChanged || materialChanged
                || surfaceStyleChanged || glassEngineChanged || shadowChanged || blurChanged
                || shadowStrengthChanged
        {
            if let screen = displayScreen ?? NSScreen.screens.first {
                let layout = makeLayout(for: screen)
                if layout.panelFrame.width > 0 {
                    if let panel, layout.panelFrame == panel.frame {
                        updateViewModel(layout)
                    } else {
                        crossfade(to: layout)
                    }
                }
            }
            installClickDismissMonitorIfNeeded()
            reconcileShelfInput()
        } else {
            schedulePresentationUpdate()
        }
        if shelfSurfaceStyle == .menuBar {
            refreshWallpaperIfNeeded(force: surfaceStyleChanged)
        } else {
            clearWallpaper()
        }
        if collapseToRail {
            scheduleCollapseIfNeeded()
        }
    }

    /// Reads the glass engine and reports whether it changed.
    ///
    /// Kept out of `refreshPreferences` so that function stays within the lint budget.
    private func refreshGlassEngine(in defaults: UserDefaults) -> Bool {
        let newEngine = ScreenshotShelfPreferences.glassEngine(in: defaults)
        let changed = newEngine != shelfGlassEngine
        shelfGlassEngine = newEngine
        return changed
    }

    func refreshFullScreenSuppression() {
        // The panel can only exist while the shelf is enabled and non-empty
        // (`shouldPresentPanel`). Outside that window there is nothing to hide,
        // so skip the WindowServer window-list enumeration. Both ways back into
        // the window re-align first: `refreshPreferences` (disabled → enabled)
        // and `captureCompleted` (0 → 1 card).
        guard isEnabled, hasItems else { return }

        // `frontmostAppCoversDisplay` synchronously enumerates the WindowServer window list.
        // Doing that while a drag session owns the pointer can stall the main thread for
        // seconds. The drag-end path replays this refresh.
        if viewModel.isCardDragActive {
            pendingFullScreenSuppressionRefresh = true
            return
        }

        let targetDisplayID = (displayScreen ?? NSScreen.main)
            .flatMap(ScreenshotShelfScreenResolver.displayID(for:))
        let isCovered =
            (frontmostAppCoversDisplay
            ?? ScreenshotShelfScreenResolver.frontmostAppCoversDisplay)(targetDisplayID)
        guard isCovered != isFullScreenSuppressed else { return }
        isFullScreenSuppressed = isCovered
        if isCovered {
            presentationState.beginSuppression(.fullScreen)
        } else {
            presentationState.endSuppression(.fullScreen)
        }
        updateModeSuppression()
        refreshPresentation(immediate: isCovered)
        if !isCovered {
            scheduleCollapseIfNeeded()
        }
    }

    /// Replays system work that was deliberately deferred while a card drag owned the pointer.
    func refreshSystemStateAfterDragIfNeeded() {
        guard !viewModel.isCardDragActive else { return }
        if pendingFullScreenSuppressionRefresh {
            pendingFullScreenSuppressionRefresh = false
            refreshFullScreenSuppression()
        }
        if pendingWallpaperRefresh {
            pendingWallpaperRefresh = false
            refreshWallpaperIfNeeded(force: true)
        }
        replayPendingGeometryRecheck()
    }

    // MARK: - Menu-bar geometry recheck

    /// Replaces the panel only after a display or menu bar change has settled.
    ///
    /// `visibleFrame` can still report the pre-change frame inside the notification callback.
    /// Showing immediately would either place the shelf under the bar or flash the old frame and
    /// then jump. When the new layout differs, hide once, wait for the system to settle, and show
    /// once with the settled frame.
    func handleScreenParametersChanged() {
        MenuBarGeometry.invalidate()
        if let activeDisplayID,
            ScreenshotShelfScreenResolver.screen(for: activeDisplayID) == nil
        {
            self.activeDisplayID = ScreenshotShelfScreenResolver.displayID(
                underMouse: NSEvent.mouseLocation
            )
        }

        cancelPendingGeometryWork()
        let expectedFrame = (displayScreen ?? NSScreen.screens.first).flatMap { screen -> CGRect? in
            let layout = makeLayout(for: screen)
            return layout.panelFrame.width > 0 && layout.panelFrame.height > 0
                ? layout.panelFrame
                : nil
        }
        let needsDebounce = phase == .visible && expectedFrame != panel?.frame

        finishHideImmediately()
        guard needsDebounce else {
            refreshPresentation(immediate: true)
            refreshWallpaperIfNeeded(force: true)
            // The first layout used the sample read before the system settled; recheck once
            // more after the show so the expected frame is compared against fresh geometry.
            scheduleGeometryRecheck(delay: 0.25)
            return
        }
        screenParameterShowTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard let self, !Task.isCancelled else { return }
            self.screenParameterShowTask = nil
            // The 250 ms wait is not a guarantee that `visibleFrame` and the WindowServer list
            // are final; invalidate again so this show does not reuse the pre-change cache.
            MenuBarGeometry.invalidate()
            self.refreshPresentation(immediate: true)
            self.refreshWallpaperIfNeeded(force: true)
            self.scheduleGeometryRecheck(delay: 0.25)
        }
    }

    /// Schedules one coalesced menu-bar geometry recheck.
    ///
    /// A recheck that arrives during a transition, handoff, or drag is remembered instead of
    /// being dropped; the transition completion or drag replay runs it.
    ///
    /// - Parameter delay: Seconds to wait before reading the system again.
    func scheduleGeometryRecheck(delay: TimeInterval = 0.35) {
        cancelGeometryRecheck()
        guard phase == .visible, canRecheckGeometryNow else {
            pendingGeometryRecheck = true
            return
        }
        let nanoseconds = UInt64(max(0, delay) * 1_000_000_000)
        geometryRecheckTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: nanoseconds)
            guard let self, !Task.isCancelled else { return }
            self.runGeometryRecheck()
        }
    }

    /// Whether the panel may be moved by a geometry recheck right now.
    var canRecheckGeometryNow: Bool {
        !isPresentationTransitioning
            && !isDisplayHandoff
            && !viewModel.isCardDragActive
            && !dragOutController.isNativeDragSessionActive
    }

    /// Runs the coalesced recheck, or remembers it for the transition/drag that owns the panel.
    func runGeometryRecheck() {
        cancelGeometryRecheck()
        guard phase == .visible, canRecheckGeometryNow else {
            pendingGeometryRecheck = true
            return
        }
        pendingGeometryRecheck = false
        // The cached sample may predate the bar move that caused this recheck.
        MenuBarGeometry.invalidate()
        guard let screen = displayScreen ?? NSScreen.screens.first else { return }
        guard geometryRecheckNeeded(for: screen) else { return }
        refreshPresentation()
        refreshWallpaperIfNeeded(force: true)
    }

    /// Whether the panel frame differs from the layout the shipping resolver would produce.
    ///
    /// Comparing the whole frame, not `panel.maxY > topLimit`, matters: the tongue window always
    /// sits two points above its seam, so the top-only test would recheck forever.
    ///
    /// - Parameter screen: The display the shelf is committed to.
    /// - Returns: `true` when a fresh layout would move the panel.
    func geometryRecheckNeeded(for screen: NSScreen) -> Bool {
        guard let panel else { return false }
        let layout = makeLayout(for: screen)
        guard layout.panelFrame.width > 0, layout.panelFrame.height > 0 else { return false }
        return layout.panelFrame != panel.frame
    }

    /// Replays a recheck deferred by a transition or drag.
    func replayPendingGeometryRecheck() {
        guard pendingGeometryRecheck, phase == .visible else { return }
        pendingGeometryRecheck = false
        scheduleGeometryRecheck(delay: 0)
    }

    /// Cancels every pending geometry task. Used when a fresh show or hide replaces the panel.
    func cancelPendingGeometryWork() {
        cancelGeometryRecheck()
        cancelScreenParameterShow()
        pendingGeometryRecheck = false
    }

    /// Cancels only the delayed recheck; a replay may still be pending.
    func cancelGeometryRecheck() {
        geometryRecheckTask?.cancel()
        geometryRecheckTask = nil
    }

    /// Cancels the debounced show that follows a display or menu bar change.
    func cancelScreenParameterShow() {
        screenParameterShowTask?.cancel()
        screenParameterShowTask = nil
    }

    // MARK: - Transition ownership

    /// Marks a crossfade or tongue morph as the owner of the panel frame.
    ///
    /// - Returns: A token that only this transition may end.
    func beginPresentationTransition() -> UInt64 {
        cancelGeometryRecheck()
        presentationTransitionID &+= 1
        isPresentationTransitioning = true
        return presentationTransitionID
    }

    /// Ends the transition that owns the panel and replays a deferred recheck.
    ///
    /// An older completion must not clear the flag a newer transition set.
    ///
    /// - Parameter token: The token returned by ``beginPresentationTransition()``.
    func endPresentationTransition(_ token: UInt64) {
        guard token == presentationTransitionID else { return }
        isPresentationTransitioning = false
        replayPendingGeometryRecheck()
    }

    /// Drops transition ownership without replaying it. A new show or hide replaces the panel.
    func cancelPresentationTransition() {
        presentationTransitionID &+= 1
        isPresentationTransitioning = false
    }

}
