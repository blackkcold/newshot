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
                    // A Space switch changes the context under a parked pointer; do not let a
                    // pending dwell pop the shelf open on the new Space.
                    self?.cancelDwellTask()
                    self?.refreshFullScreenSuppression()
                    // macOS wallpapers are per-Space. The shelf joins every Space, so a switch
                    // without activating another app must refresh the wallpaper snapshot.
                    self?.refreshWallpaperIfNeeded(force: true)
                }
            })
        notificationObservers.append(
            workspaceCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.cancelDwellTask()
                    self?.refreshFullScreenSuppression()
                    // A Space can switch to a different wallpaper even when the display did not
                    // change. The wallpaper-only surface follows it; the other styles ignore it.
                    self?.refreshWallpaperIfNeeded(force: true)
                }
            })
        notificationObservers.append(
            workspaceCenter.addObserver(
                forName: NSWorkspace.didWakeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refreshWallpaperIfNeeded(force: true)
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
                    guard let self else { return }
                    MenuBarGeometry.invalidate()
                    if let activeDisplayID = self.activeDisplayID,
                        ScreenshotShelfScreenResolver.screen(for: activeDisplayID) == nil
                    {
                        self.activeDisplayID = ScreenshotShelfScreenResolver.displayID(
                            underMouse: NSEvent.mouseLocation
                        )
                    }
                    self.finishHideImmediately()
                    self.refreshPresentation(immediate: true)
                    self.refreshWallpaperIfNeeded(force: true)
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
    }

}
