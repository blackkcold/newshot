import AppKit
import CaptureCore
import CoreGraphics

/// Reads the real menu bar bottom for a display.
///
/// `NSScreen.visibleFrame.maxY` is normally the bar bottom, but on notched displays the
/// WindowServer menu bar window can extend a point past it. Anchoring the shelf to the actual
/// window keeps the tongue's full-width top edge on the bar; the value is cached per display
/// because the query walks the window server list.
@MainActor
enum MenuBarGeometry {
    private struct CacheEntry {
        var frame: CGRect
        var visibleFrame: CGRect
        var bottom: CGFloat?
    }

    private static var cache: [CGDirectDisplayID: CacheEntry] = [:]

    /// Returns the menu bar bottom in AppKit coordinates, or `nil` when it cannot be read.
    static func bottom(for screen: NSScreen) -> CGFloat? {
        let displayID =
            (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]
            as? NSNumber)?.uint32Value ?? 0
        if let cached = cache[displayID],
            cached.frame == screen.frame,
            cached.visibleFrame == screen.visibleFrame
        {
            return cached.bottom
        }

        let bottom = readBottom(for: screen)
        cache[displayID] = CacheEntry(
            frame: screen.frame,
            visibleFrame: screen.visibleFrame,
            bottom: bottom
        )
        return bottom
    }

    /// Drops the cached values after a display or menu bar change.
    static func invalidate() {
        cache.removeAll()
    }

    private static func readBottom(for screen: NSScreen) -> CGFloat? {
        guard let main = NSScreen.screens.first(where: { $0.frame.origin == .zero }) else {
            return nil
        }
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard
            let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID)
                as? [[String: Any]]
        else { return nil }

        for window in windows {
            guard (window[kCGWindowOwnerName as String] as? String) == "Window Server",
                (window[kCGWindowName as String] as? String) == "Menubar",
                let bounds = window[kCGWindowBounds as String] as? [String: Any],
                let windowX = (bounds["X"] as? NSNumber)?.doubleValue,
                let windowY = (bounds["Y"] as? NSNumber)?.doubleValue,
                let width = (bounds["Width"] as? NSNumber)?.doubleValue,
                let height = (bounds["Height"] as? NSNumber)?.doubleValue
            else { continue }

            // Match the display by its horizontal span. The menu bar window is as wide as the
            // display, and the two displays here start at 0 and 1920.
            let screenFrame = screen.frame
            guard abs(windowX - screenFrame.minX) <= 1,
                abs((windowX + width) - screenFrame.maxX) <= 1
            else { continue }

            return ScreenshotShelfGeometry.menuBarBottom(
                mainScreenMaxY: main.frame.maxY,
                menuBarBounds: CGRect(x: windowX, y: windowY, width: width, height: height)
            )
        }
        return nil
    }
}
