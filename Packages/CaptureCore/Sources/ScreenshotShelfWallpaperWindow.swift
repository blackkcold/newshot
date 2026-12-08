import CoreGraphics

/// A minimal window descriptor used to choose the wallpaper window.
///
/// The selector is deliberately independent of ScreenCaptureKit so it can be tested with plain
/// values: the only contract is a title, an owner, a layer, and a Quartz-global frame.
public struct ScreenshotShelfWallpaperWindow: Equatable, Sendable {
    /// The WindowServer window ID.
    public var windowID: CGWindowID
    /// The window title; wallpaper windows use the `Wallpaper-` prefix.
    public var title: String
    /// The owning application's name, kept for diagnostics.
    public var ownerName: String
    /// The window-server layer.
    public var layer: Int
    /// The window's Quartz-global frame in points.
    public var frame: CGRect

    /// Creates a window descriptor.
    public init(
        windowID: CGWindowID,
        title: String,
        ownerName: String,
        layer: Int,
        frame: CGRect
    ) {
        self.windowID = windowID
        self.title = title
        self.ownerName = ownerName
        self.layer = layer
        self.frame = frame
    }
}

/// Chooses the WindowServer wallpaper window that belongs to one display.
///
/// The wallpaper window is the raw desktop layer: it contains no application windows, no menu
/// bar, and no Dock. Capturing only this window is the data-source half of the Menu Bar
/// surface's "never sample app windows" guarantee.
public enum ScreenshotShelfWallpaperWindowSelector {
    /// Returns the wallpaper window whose frame matches `displayFrame` most closely.
    ///
    /// A display-sized wallpaper is the normal case. The near match covers sub-point rounding,
    /// the containment cases cover a spanned wallpaper and a display that is larger than the
    /// wallpaper window. Non-wallpaper windows are ignored even if they happen to cover the
    /// display.
    public static func select(
        from windows: [ScreenshotShelfWallpaperWindow],
        for displayFrame: CGRect
    ) -> ScreenshotShelfWallpaperWindow? {
        guard displayFrame.width > 0, displayFrame.height > 0 else { return nil }
        let candidates = windows.filter {
            $0.title.hasPrefix("Wallpaper-") && $0.frame.width > 1 && $0.frame.height > 1
        }
        guard !candidates.isEmpty else { return nil }

        let near = candidates.first {
            abs($0.frame.minX - displayFrame.minX) < 0.5
                && abs($0.frame.minY - displayFrame.minY) < 0.5
                && abs($0.frame.width - displayFrame.width) < 0.5
                && abs($0.frame.height - displayFrame.height) < 0.5
        }
        if let near { return near }

        if let containing = candidates.first(where: { $0.frame.contains(displayFrame) }) {
            return containing
        }
        if let contained = candidates.first(where: { displayFrame.contains($0.frame) }) {
            return contained
        }
        // A partially overlapping wallpaper is not safe to guess: the display-local crop would
        // slice the wrong region. Return nil and let the neutral fallback hold the surface.
        return nil
    }
}
