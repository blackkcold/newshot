import CoreGraphics

/// Coordinate conversion and clamping for the wallpaper-only surface.
///
/// The shelf layout speaks AppKit screen coordinates (bottom-left origin, main screen at 0, 0).
/// ScreenCaptureKit speaks Quartz display coordinates (top-left origin, main screen at 0, 0).
/// Keeping every conversion in one pure type keeps the wallpaper nailed to the screen across
/// display arrangements, Retina scales, and window animations.
public enum ScreenshotShelfWallpaperGeometry {
    /// Converts an AppKit global rect to a Quartz global rect.
    public static func quartzRect(fromAppKit rect: CGRect, mainScreenMaxY: CGFloat) -> CGRect {
        CGRect(
            x: rect.minX,
            y: mainScreenMaxY - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }

    /// Converts a Quartz global rect to an AppKit global rect.
    public static func appKitRect(fromQuartz rect: CGRect, mainScreenMaxY: CGFloat) -> CGRect {
        CGRect(
            x: rect.minX,
            y: mainScreenMaxY - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }

    /// Expands a display-local rect outward to whole backing pixels.
    ///
    /// A fractional source rect makes ScreenCaptureKit round its output size, which in turn makes
    /// the wallpaper drift by a fraction of a point when it is drawn again. Aligning before the
    /// capture keeps the snapshot's points and pixels in an exact 1:scale relationship.
    public static func pixelAligned(_ rect: CGRect, scale: CGFloat) -> CGRect {
        guard scale > 0, rect.width > 0, rect.height > 0 else { return rect }
        let minX = (rect.minX * scale).rounded(.down) / scale
        let minY = (rect.minY * scale).rounded(.down) / scale
        let maxX = (rect.maxX * scale).rounded(.up) / scale
        let maxY = (rect.maxY * scale).rounded(.up) / scale
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// The display-local capture rect for a panel, padded by `margin` and clamped to the display.
    ///
    /// - Parameters:
    ///   - panelFrame: The expanded panel frame in AppKit global coordinates.
    ///   - displayFrame: The target display's frame in Quartz global coordinates.
    ///   - mainScreenMaxY: The main screen's AppKit `frame.maxY`, the hinge between the two spaces.
    ///   - margin: Extra points captured on every side so the surface can grow or settle without
    ///     a second capture. Negative values are treated as zero.
    /// - Returns: The rect relative to the display's top-left corner, or `nil` when the panel and
    ///   display do not overlap.
    public static func sourceRect(
        panelFrame: CGRect,
        displayFrame: CGRect,
        mainScreenMaxY: CGFloat,
        margin: CGFloat
    ) -> CGRect? {
        guard
            panelFrame.width > 0,
            panelFrame.height > 0,
            displayFrame.width > 0,
            displayFrame.height > 0,
            mainScreenMaxY.isFinite
        else { return nil }

        let padded = quartzRect(fromAppKit: panelFrame, mainScreenMaxY: mainScreenMaxY)
            .insetBy(dx: -max(0, margin), dy: -max(0, margin))
        let clamped = padded.intersection(displayFrame)
        guard !clamped.isNull, clamped.width > 0, clamped.height > 0 else { return nil }

        return CGRect(
            x: clamped.minX - displayFrame.minX,
            y: clamped.minY - displayFrame.minY,
            width: clamped.width,
            height: clamped.height
        )
    }

    /// The pixel-aligned, display-clamped capture rect shared by the provider and the cache key.
    ///
    /// The raw rect is padded and clamped in points; pixel alignment then expands it outward by
    /// less than one backing pixel, and the final intersection keeps it inside the display. Using
    /// one function for both the capture and the key prevents a fresh snapshot from looking
    /// "different" on every layout pass.
    public static func captureSourceRect(
        panelFrame: CGRect,
        displayFrame: CGRect,
        mainScreenMaxY: CGFloat,
        margin: CGFloat,
        scale: CGFloat
    ) -> CGRect? {
        guard scale > 0 else { return nil }
        guard
            let raw = sourceRect(
                panelFrame: panelFrame,
                displayFrame: displayFrame,
                mainScreenMaxY: mainScreenMaxY,
                margin: margin
            )
        else { return nil }

        let displayLocal = CGRect(origin: .zero, size: displayFrame.size)
        let aligned = pixelAligned(raw, scale: scale).intersection(displayLocal)
        guard !aligned.isNull, aligned.width > 0, aligned.height > 0 else { return nil }
        return aligned
    }

    /// Converts a display-local capture rect back to Quartz global coordinates.
    public static func capturedGlobalRect(sourceRect: CGRect, displayFrame: CGRect) -> CGRect {
        CGRect(
            x: displayFrame.minX + sourceRect.minX,
            y: displayFrame.minY + sourceRect.minY,
            width: sourceRect.width,
            height: sourceRect.height
        )
    }

    /// The image's draw rect inside a flipped surface view.
    ///
    /// The view's top-left is the surface's top-left. The image covers `snapshotScreenRect` in
    /// AppKit coordinates, so its top-left sits above and left of the view by the difference in
    /// their maxima. The result is in the view's flipped point space; the caller draws the image
    /// at its natural point size.
    public static func imageRect(
        snapshotScreenRect: CGRect,
        surfaceScreenRect: CGRect
    ) -> CGRect {
        CGRect(
            x: snapshotScreenRect.minX - surfaceScreenRect.minX,
            y: surfaceScreenRect.maxY - snapshotScreenRect.maxY,
            width: snapshotScreenRect.width,
            height: snapshotScreenRect.height
        )
    }

    /// Whether the snapshot covers the surface, allowing half a point for fractional layout.
    public static func covers(_ surfaceScreenRect: CGRect, by snapshotScreenRect: CGRect) -> Bool {
        snapshotScreenRect.insetBy(dx: -0.5, dy: -0.5).contains(surfaceScreenRect)
    }
}
