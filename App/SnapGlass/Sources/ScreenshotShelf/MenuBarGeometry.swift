import AppKit
import CaptureCore
import CoreGraphics

/// Reads the real menu bar window for a display.
///
/// `NSScreen.visibleFrame.maxY` is normally the bar bottom, but it stops being reliable when
/// the bar is auto-hidden or a Space hides it. The WindowServer menu bar window keeps its real
/// height (30 pt on the external display, 33 pt on the built-in), so the shelf can reserve that
/// height even while the bar is parked above the display. The value is cached per display
/// because the query walks the window server list.
@MainActor
enum MenuBarGeometry {
    private struct CacheEntry {
        var frame: CGRect
        var visibleFrame: CGRect
        var mainScreenMaxY: CGFloat
        var sample: ScreenshotShelfMenuBarSample?
    }

    /// The tallest window accepted as a menu bar. A notch bar is 33 pt; 64 leaves room for a
    /// future system change without accepting an arbitrary WindowServer window.
    nonisolated static let maximumWindowHeight: CGFloat = 64

    /// One WindowServer menu bar candidate.
    ///
    /// The layer and the on-screen flag are part of the candidate because a hidden duplicate can
    /// sit at the display's top edge too; the position alone cannot tell it from the real bar.
    struct Window: Equatable, Sendable {
        /// Window bounds in Core Graphics coordinates.
        var bounds: CGRect
        /// WindowServer layer; the menu bar occupies layer 24.
        var layer: Int
        /// The WindowServer's own on-screen flag.
        var isOnScreen: Bool
    }

    private static var cache: [CGDirectDisplayID: CacheEntry] = [:]

    /// Returns the menu bar sample for a display, or `nil` when no menu bar window matches it.
    ///
    /// - Parameter screen: The display whose bar is requested.
    /// - Returns: The on-screen or hidden menu bar window, or `nil` for a display without a bar.
    static func sample(for screen: NSScreen) -> ScreenshotShelfMenuBarSample? {
        let displayID =
            (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]
            as? NSNumber)?.uint32Value ?? 0
        guard let main = mainScreen() else { return nil }
        if let cached = cache[displayID],
            cached.frame == screen.frame,
            cached.visibleFrame == screen.visibleFrame,
            cached.mainScreenMaxY == main.frame.maxY
        {
            return cached.sample
        }

        let sample = readSample(for: screen, mainScreenMaxY: main.frame.maxY)
        cache[displayID] = CacheEntry(
            frame: screen.frame,
            visibleFrame: screen.visibleFrame,
            mainScreenMaxY: main.frame.maxY,
            sample: sample
        )
        return sample
    }

    /// Drops the cached values after a display or menu bar change.
    static func invalidate() {
        cache.removeAll()
    }

    /// Matches synthetic WindowServer bounds to one display's menu bar.
    ///
    /// The horizontal span alone is ambiguous: two displays stacked vertically with the same
    /// width share it. The vertical check pins the window to the display's own top edge, and
    /// also distinguishes an on-screen bar from the copy macOS parks one bar-height above the
    /// display while it is hidden. A duplicate on-screen window wins over a hidden one, and the
    /// taller of two equal-class windows wins, so a zero-height placeholder cannot displace the
    /// real bar.
    ///
    /// - Parameters:
    ///   - windows: WindowServer bounds for every candidate menu bar window.
    ///   - screenFrame: The display's full AppKit frame.
    ///   - mainScreenMaxY: The AppKit top edge of the main display, used to convert CG bounds.
    /// - Returns: The chosen sample, or `nil` when no window belongs to this display.
    nonisolated static func match(
        windows: [Window],
        screenFrame: CGRect,
        mainScreenMaxY: CGFloat
    ) -> ScreenshotShelfMenuBarSample? {
        guard screenFrame.minX.isFinite,
            screenFrame.minY.isFinite,
            screenFrame.width.isFinite,
            screenFrame.height.isFinite,
            screenFrame.maxY.isFinite,
            mainScreenMaxY.isFinite
        else { return nil }

        let expectedTop = mainScreenMaxY - screenFrame.maxY
        var onScreen: ScreenshotShelfMenuBarSample?
        var hidden: ScreenshotShelfMenuBarSample?

        for window in windows {
            guard window.layer == 24 else { continue }
            let bounds = window.bounds
            guard bounds.minX.isFinite,
                bounds.minY.isFinite,
                bounds.width.isFinite,
                bounds.height.isFinite,
                bounds.height >= 1,
                bounds.height <= maximumWindowHeight
            else { continue }
            guard abs(bounds.minX - screenFrame.minX) <= 1,
                abs(bounds.maxX - screenFrame.maxX) <= 1
            else { continue }

            let onScreenByPosition = abs(bounds.minY - expectedTop) <= 1
            let hiddenByPosition = abs(bounds.minY - (expectedTop - bounds.height)) <= 1
            // The WindowServer's own flag decides which copy this is. A hidden duplicate parked
            // at the display's top edge must not masquerade as the on-screen bar.
            let isOnScreen = window.isOnScreen && onScreenByPosition
            let isHidden = !window.isOnScreen && hiddenByPosition
            guard isOnScreen || isHidden else { continue }

            let candidate = ScreenshotShelfMenuBarSample(
                bottom: mainScreenMaxY - bounds.maxY,
                height: bounds.height,
                isOnScreen: isOnScreen
            )
            if isOnScreen {
                if candidate.height > (onScreen?.height ?? 0) {
                    onScreen = candidate
                }
            } else if candidate.height > (hidden?.height ?? 0) {
                hidden = candidate
            }
        }

        return onScreen ?? hidden
    }

    private static func readSample(
        for screen: NSScreen,
        mainScreenMaxY: CGFloat
    ) -> ScreenshotShelfMenuBarSample? {
        // `.optionOnScreenOnly` omits the hidden bar that auto-hide parks above the display.
        let options: CGWindowListOption = [.excludeDesktopElements]
        guard
            let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID)
                as? [[String: Any]]
        else { return nil }

        var candidates: [Window] = []
        for window in windows {
            guard (window[kCGWindowOwnerName as String] as? String) == "Window Server",
                (window[kCGWindowName as String] as? String) == "Menubar",
                let windowBounds = window[kCGWindowBounds as String] as? [String: Any],
                let rect = CGRect(dictionaryRepresentation: windowBounds as CFDictionary)
            else { continue }
            candidates.append(
                Window(
                    bounds: rect,
                    layer: (window[kCGWindowLayer as String] as? NSNumber)?.intValue ?? -1,
                    isOnScreen: (window[kCGWindowIsOnscreen as String] as? NSNumber)?.boolValue
                        ?? false
                )
            )
        }
        return match(
            windows: candidates,
            screenFrame: screen.frame,
            mainScreenMaxY: mainScreenMaxY
        )
    }

    private static func mainScreen() -> NSScreen? {
        NSScreen.screens.first(where: { $0.frame.origin == .zero }) ?? NSScreen.main
    }
}
