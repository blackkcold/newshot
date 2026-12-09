import AppKit
import CoreGraphics
@preconcurrency import ScreenCaptureKit
import SharedKit

/// A wallpaper-only snapshot for the Menu Bar shelf surface.
///
/// `screenRect` is in AppKit global coordinates and describes the region the image covers.
/// `key` identifies the display-local crop and scale so the manager can reuse the snapshot until
/// the display, crop, or scale changes.
public struct ShelfWallpaperSnapshot: Sendable {
    /// The wallpaper pixels, cropped to `screenRect`.
    public let image: CGImage
    /// The AppKit-global region the image covers.
    public let screenRect: CGRect
    /// The cache key the snapshot was captured for.
    public let key: ScreenshotShelfWallpaperCacheKey
    /// When the capture completed.
    public let capturedAt: Date

    /// Creates a snapshot.
    public init(
        image: CGImage,
        screenRect: CGRect,
        key: ScreenshotShelfWallpaperCacheKey,
        capturedAt: Date
    ) {
        self.image = image
        self.screenRect = screenRect
        self.key = key
        self.capturedAt = capturedAt
    }

    /// The backing scale the snapshot was captured at.
    public var scale: CGFloat { key.scale }
}

/// Captures the WindowServer wallpaper for one display.
///
/// The content filter includes only the wallpaper window. No application window, menu bar, or
/// Dock is part of the capture, which is the data-source half of the Menu Bar surface's
/// isolation. The rendering half is SurfaceKit's Core Image backend, which consumes only this
/// snapshot and never samples a window.
public enum ShelfWallpaperProvider {
    /// Extra points captured on every side so a window animation can settle without a second
    /// capture. The manager uses the same value when it builds the cache key.
    public static let defaultMargin: CGFloat = 8

    private static let logger = Logger(category: "shelf-wallpaper")
    private static let captureTimeoutMilliseconds = 5_000

    /// Captures the wallpaper behind the expanded panel frame.
    ///
    /// - Parameters:
    ///   - displayID: The display the shelf is committed to.
    ///   - displayFrame: The display's Quartz-global frame. The manager passes the same value it
    ///     used for the required cache key, so a snapshot can never be built against a different
    ///     frame source and fail to match forever.
    ///   - panelFrame: The expanded panel's AppKit-global frame; the capture is padded and
    ///     clamped to the display.
    ///   - scale: The display's backing scale. The output image is `scale` pixels per point.
    ///   - margin: Extra points captured on every side so a window animation can settle without
    ///     a second capture.
    /// - Returns: A snapshot, or `nil` when permission is missing, the wallpaper window is not
    ///   available, or ScreenCaptureKit fails. The caller shows a neutral fallback; it must not
    ///   switch to a window-server backdrop.
    public static func capture(
        displayID: CGDirectDisplayID,
        displayFrame: CGRect,
        panelFrame: CGRect,
        scale: CGFloat,
        margin: CGFloat = 8
    ) async -> ShelfWallpaperSnapshot? {
        guard
            scale > 0,
            displayFrame.width > 0,
            displayFrame.height > 0,
            panelFrame.width > 0,
            panelFrame.height > 0
        else { return nil }
        let startedAt = Date()
        guard CGPreflightScreenCaptureAccess() else {
            logger.warning(
                "Shelf wallpaper capture skipped: Screen Recording permission is not granted"
            )
            return nil
        }

        do {
            let content = try await SCShareableContent.excludingDesktopWindows(
                false,
                onScreenWindowsOnly: true
            )
            guard let display = content.displays.first(where: { $0.displayID == displayID })
            else {
                logger.warning("Shelf wallpaper capture: display \(displayID) is not available")
                return nil
            }

            guard
                let wallpaper = resolveWallpaperWindow(
                    in: content,
                    displayID: displayID,
                    displayFrame: displayFrame
                )
            else { return nil }

            let mainScreenMaxY = CGFloat(CGDisplayBounds(CGMainDisplayID()).height)
            guard
                let source = ScreenshotShelfWallpaperGeometry.captureSourceRect(
                    panelFrame: panelFrame,
                    displayFrame: displayFrame,
                    mainScreenMaxY: mainScreenMaxY,
                    margin: margin,
                    scale: scale
                )
            else {
                logger.debug(
                    "Shelf wallpaper capture: panel does not overlap display \(displayID)"
                )
                return nil
            }

            let configuration = makeConfiguration(source: source, scale: scale)
            let filter = SCContentFilter(display: display, including: [wallpaper])
            let image = try await captureStillImage(
                filter: filter,
                configuration: configuration
            )

            let key = ScreenshotShelfWallpaperCacheKey(
                displayID: displayID,
                sourceRect: source,
                scale: scale
            )
            logger.info(
                "Shelf wallpaper captured display=\(displayID) "
                    + "size=\(image.width)x\(image.height) "
                    + "in \(Int(Date().timeIntervalSince(startedAt) * 1000))ms"
            )
            return makeSnapshot(
                image: image,
                source: source,
                displayFrame: displayFrame,
                mainScreenMaxY: mainScreenMaxY,
                key: key
            )
        } catch {
            logger.error("Shelf wallpaper capture failed", error: error)
            return nil
        }
    }

    /// Picks the wallpaper window that covers the display.
    ///
    /// - Parameters:
    ///   - content: The shareable content returned for this capture.
    ///   - displayID: The display the shelf is committed to, for the log line.
    ///   - displayFrame: The display's Quartz-global frame.
    /// - Returns: The wallpaper window, or `nil` when none covers the display.
    private static func resolveWallpaperWindow(
        in content: SCShareableContent,
        displayID: CGDirectDisplayID,
        displayFrame: CGRect
    ) -> SCWindow? {
        let candidates = content.windows.map { window in
            ScreenshotShelfWallpaperWindow(
                windowID: window.windowID,
                title: window.title ?? "",
                ownerName: window.owningApplication?.applicationName ?? "",
                layer: window.windowLayer,
                frame: window.frame
            )
        }
        guard
            let selected = ScreenshotShelfWallpaperWindowSelector.select(
                from: candidates,
                for: displayFrame
            ),
            let wallpaper = content.windows.first(where: { $0.windowID == selected.windowID })
        else {
            logger.warning(
                "Shelf wallpaper capture: no Wallpaper-* window for display \(displayID)"
            )
            return nil
        }
        return wallpaper
    }

    /// Builds the stream configuration for a single wallpaper frame.
    ///
    /// - Parameters:
    ///   - source: The display-local source rect in points.
    ///   - scale: The display's backing scale.
    /// - Returns: A configuration that captures exactly one still frame of the source rect.
    private static func makeConfiguration(source: CGRect, scale: CGFloat) -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        configuration.sourceRect = source
        configuration.width = max(1, Int((source.width * scale).rounded()))
        configuration.height = max(1, Int((source.height * scale).rounded()))
        configuration.scalesToFit = false
        configuration.showsCursor = false
        configuration.capturesAudio = false
        if #available(macOS 14.0, *) {
            configuration.captureResolution = .best
        }
        return configuration
    }

    /// Wraps a captured wallpaper image in the snapshot the manager stores.
    ///
    /// - Parameters:
    ///   - image: The captured wallpaper pixels.
    ///   - source: The display-local source rect the image covers.
    ///   - displayFrame: The display's Quartz-global frame.
    ///   - mainScreenMaxY: The main display's height, for the Quartz-to-AppKit flip.
    ///   - key: The cache key the snapshot was captured for.
    /// - Returns: The snapshot, stamped with the completion time.
    private static func makeSnapshot(
        image: CGImage,
        source: CGRect,
        displayFrame: CGRect,
        mainScreenMaxY: CGFloat,
        key: ScreenshotShelfWallpaperCacheKey
    ) -> ShelfWallpaperSnapshot {
        let globalQuartz = ScreenshotShelfWallpaperGeometry.capturedGlobalRect(
            sourceRect: source,
            displayFrame: displayFrame
        )
        let screenRect = ScreenshotShelfWallpaperGeometry.appKitRect(
            fromQuartz: globalQuartz,
            mainScreenMaxY: mainScreenMaxY
        )
        logger.info(
            "Shelf wallpaper captured \(Int(source.width * key.scale))x"
                + "\(Int(source.height * key.scale)) px on display \(key.displayID)"
        )
        return ShelfWallpaperSnapshot(
            image: image,
            screenRect: screenRect,
            key: key,
            capturedAt: Date()
        )
    }

    private static func captureStillImage(
        filter: SCContentFilter,
        configuration: SCStreamConfiguration
    ) async throws -> CGImage {
        try await withThrowingTimeout(
            milliseconds: captureTimeoutMilliseconds,
            timeoutError: {
                CaptureError.captureFailed(reason: "Shelf wallpaper capture timed out")
            },
            operation: {
                if #available(macOS 14.0, *) {
                    return try await SCScreenshotManager.captureImage(
                        contentFilter: filter,
                        configuration: configuration
                    )
                }
                return try await SingleFrameCapture.capture(
                    with: filter,
                    configuration: configuration,
                    logger: logger
                )
            }
        )
    }
}
