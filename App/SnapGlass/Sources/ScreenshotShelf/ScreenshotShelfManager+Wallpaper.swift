import AppKit
import CaptureCore
import SharedKit

/// The wallpaper snapshot that backs the Menu Bar surface.
///
/// The snapshot is captured from the WindowServer wallpaper window only; SurfaceKit's Core Image
/// renderer consumes it without reading any window. This file owns the state machine that decides when a capture is
/// justified, keeps an async result from outliving the style or display it belongs to, and drops
/// a result whose panel or display changed while the capture was running.
@MainActor
extension ScreenshotShelfManager {
    private struct RequiredWallpaper: Sendable {
        var key: ScreenshotShelfWallpaperCacheKey
        var displayID: CGDirectDisplayID
        var displayFrame: CGRect
        var panelFrame: CGRect
        var scale: CGFloat
    }

    private static var wallpaperCaptureMargin: CGFloat {
        ShelfWallpaperProvider.defaultMargin
    }

    /// A watchdog independent of `withThrowingTimeout`. The timeout helper cannot return while a
    /// non-cooperative ScreenCaptureKit child ignores cancellation; this resets the in-flight
    /// flag and retries so a hung capture cannot silently disable the surface for the session.
    private static let wallpaperWatchdogSeconds: TimeInterval = 8

    /// Re-captures the wallpaper when the Menu Bar surface is active and the snapshot does not
    /// cover the expanded panel, the display or scale changed, or the snapshot has aged out.
    ///
    /// - Parameter force: Bypasses the freshness and key checks, for Space, display, wake, and
    ///   activation changes. An in-flight capture still coalesces the request.
    func refreshWallpaperIfNeeded(force: Bool = false) {
        guard isEnabled, shelfSurfaceStyle == .menuBar, viewModel.layout.usesTongueSurface else {
            clearWallpaperIfNeeded()
            return
        }
        // `requiredWallpaper` rebuilds the expanded layout and may query the menu-bar window;
        // keep that off the pointer path while a card drag is active.
        if viewModel.isCardDragActive {
            pendingWallpaperRefresh = true
            return
        }
        ensureWallpaperRefreshTimer()
        guard !isWallpaperCaptureInFlight else { return }
        guard let required = requiredWallpaper() else { return }

        let policyState = ScreenshotShelfWallpaperCaptureState(
            style: shelfSurfaceStyle,
            snapshotKey: wallpaperSnapshot?.key,
            snapshotDate: wallpaperSnapshot?.capturedAt,
            requiredKey: required.key,
            now: Date(),
            ttl: ScreenshotShelfWallpaperCapturePolicy.defaultTTL,
            isCaptureInFlight: isWallpaperCaptureInFlight
        )
        if !force, !ScreenshotShelfWallpaperCapturePolicy.shouldCapture(policyState) {
            applyWallpaperToModel(wallpaperSnapshot)
            return
        }

        dropWallpaperFromAnotherSurface(required)
        startWallpaperCapture(required)
    }

    private func clearWallpaperIfNeeded() {
        guard
            wallpaperSnapshot != nil || viewModel.wallpaper != nil
                || wallpaperRefreshTask != nil || isWallpaperCaptureInFlight
        else { return }
        clearWallpaper()
    }

    /// Keeps the previous snapshot while a new capture is in flight when it still belongs to the
    /// same display and scale. A new screenshot can widen the panel before the capture returns;
    /// the compositor covers the old region and the neutral fallback covers only the new edge.
    /// A display or scale change must drop it because its screen-space crop would be wrong.
    private func dropWallpaperFromAnotherSurface(_ required: RequiredWallpaper) {
        guard let old = wallpaperSnapshot,
            old.key != required.key,
            old.key.displayID != required.displayID || old.key.scale != required.scale
        else { return }
        wallpaperSnapshot = nil
        applyWallpaperToModel(nil)
    }

    private func startWallpaperCapture(_ required: RequiredWallpaper) {
        wallpaperGeneration &+= 1
        let generation = wallpaperGeneration
        isWallpaperCaptureInFlight = true
        wallpaperCaptureTask?.cancel()
        wallpaperWatchdogTask?.cancel()
        startWallpaperWatchdog(generation: generation)
        wallpaperCaptureTask = makeWallpaperCaptureTask(
            required: required,
            generation: generation
        )
    }

    private func startWallpaperWatchdog(generation: UInt64) {
        wallpaperWatchdogTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(Self.wallpaperWatchdogSeconds))
            guard let self, !Task.isCancelled, self.wallpaperGeneration == generation,
                self.isWallpaperCaptureInFlight
            else { return }
            self.isWallpaperCaptureInFlight = false
            self.wallpaperCaptureTask?.cancel()
            self.wallpaperCaptureTask = nil
            self.refreshWallpaperIfNeeded(force: true)
        }
    }

    private func makeWallpaperCaptureTask(
        required: RequiredWallpaper,
        generation: UInt64
    ) -> Task<Void, Never> {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let snapshot = await ShelfWallpaperProvider.capture(
                displayID: required.displayID,
                displayFrame: required.displayFrame,
                panelFrame: required.panelFrame,
                scale: required.scale,
                margin: Self.wallpaperCaptureMargin
            )
            guard self.wallpaperGeneration == generation else { return }
            self.isWallpaperCaptureInFlight = false
            self.wallpaperCaptureTask = nil
            self.wallpaperWatchdogTask?.cancel()
            self.wallpaperWatchdogTask = nil

            guard self.isEnabled, self.shelfSurfaceStyle == .menuBar else {
                self.clearWallpaper()
                return
            }
            guard let snapshot else {
                // The old snapshot was dropped above when the key changed; the view shows the
                // neutral fallback. The next trigger, or the five-minute tick, retries.
                return
            }

            let current = self.requiredWallpaper()
            let decision = ScreenshotShelfWallpaperCompletionPolicy.decide(
                WallpaperCompletionRequest(
                    generationMatches: true,
                    styleIsMenuBar: true,
                    capturedKey: snapshot.key,
                    requiredKey: current?.key,
                    capturedDisplayID: required.displayID,
                    activeDisplayID: self.activeDisplayID,
                    activeDisplayResolvable: self.activeDisplayID.flatMap {
                        ScreenshotShelfScreenResolver.screen(for: $0)
                    } != nil
                )
            )
            switch decision {
            case .publish:
                self.wallpaperSnapshot = snapshot
                self.applyWallpaperToModel(snapshot)
            case .retry:
                // A burst of screenshots can widen the panel, or the shelf can move displays,
                // while the capture is in flight. Do not publish a snapshot that no longer
                // covers the surface; build the new key and capture again.
                self.refreshWallpaperIfNeeded(force: true)
            case .discard:
                break
            }
        }
    }

    /// Removes the snapshot and stops the in-flight capture, its watchdog, and the refresh timer.
    func clearWallpaper() {
        wallpaperGeneration &+= 1
        wallpaperCaptureTask?.cancel()
        wallpaperCaptureTask = nil
        wallpaperWatchdogTask?.cancel()
        wallpaperWatchdogTask = nil
        wallpaperRefreshTask?.cancel()
        wallpaperRefreshTask = nil
        isWallpaperCaptureInFlight = false
        wallpaperSnapshot = nil
        applyWallpaperToModel(nil)
    }

    private func requiredWallpaper() -> RequiredWallpaper? {
        guard isEnabled, shelfSurfaceStyle == .menuBar else { return nil }
        guard let screen = wallpaperScreen(),
            let displayID = ScreenshotShelfScreenResolver.displayID(for: screen)
        else { return nil }

        let expanded = makeLayout(for: screen, mode: .expanded)
        guard expanded.panelFrame.width > 0, expanded.panelFrame.height > 0 else { return nil }

        let displayFrame = CGDisplayBounds(displayID)
        let mainScreenMaxY = CGFloat(CGDisplayBounds(CGMainDisplayID()).height)
        let scale = screen.backingScaleFactor
        guard
            let source = ScreenshotShelfWallpaperGeometry.captureSourceRect(
                panelFrame: expanded.panelFrame,
                displayFrame: displayFrame,
                mainScreenMaxY: mainScreenMaxY,
                margin: Self.wallpaperCaptureMargin,
                scale: scale
            )
        else { return nil }

        let key = ScreenshotShelfWallpaperCacheKey(
            displayID: displayID,
            sourceRect: source,
            scale: scale
        )
        return RequiredWallpaper(
            key: key,
            displayID: displayID,
            displayFrame: displayFrame,
            panelFrame: expanded.panelFrame,
            scale: scale
        )
    }

    /// Publishes a snapshot only when it changed, so a timer tick does not republish an identical
    /// image and force every card to re-render.
    private func applyWallpaperToModel(_ snapshot: ShelfWallpaperSnapshot?) {
        let current = viewModel.wallpaper
        switch (current, snapshot) {
        case (nil, nil):
            return
        case let (.some(current), .some(snapshot)):
            guard current.key != snapshot.key || current.capturedAt != snapshot.capturedAt else {
                return
            }
            viewModel.wallpaper = snapshot
        case (.some, nil), (nil, .some):
            viewModel.wallpaper = snapshot
        }
    }

    private func ensureWallpaperRefreshTimer() {
        guard wallpaperRefreshTask == nil else { return }
        wallpaperRefreshTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(
                    for: .seconds(ScreenshotShelfWallpaperCapturePolicy.defaultTTL)
                )
                guard let self, !Task.isCancelled else { return }
                if self.isVisible {
                    // The timer itself is the TTL. Forcing avoids the first tick landing a
                    // fraction before the snapshot's own age and deferring the refresh another
                    // full interval.
                    self.refreshWallpaperIfNeeded(force: true)
                }
            }
        }
    }

    private func wallpaperScreen() -> NSScreen? {
        displayScreen ?? NSScreen.main
    }
}
