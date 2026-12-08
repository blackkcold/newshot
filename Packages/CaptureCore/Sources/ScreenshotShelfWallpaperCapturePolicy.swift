import CoreGraphics
import Foundation
import SharedKit

/// Identifies one wallpaper capture: display, display-local crop, and backing scale.
public struct ScreenshotShelfWallpaperCacheKey: Hashable, Sendable {
    /// The display the snapshot belongs to.
    public var displayID: CGDirectDisplayID
    /// The display-local capture rect in points.
    public var sourceRect: CGRect
    /// The backing scale of the capture.
    public var scale: CGFloat

    /// Creates a cache key.
    public init(displayID: CGDirectDisplayID, sourceRect: CGRect, scale: CGFloat) {
        self.displayID = displayID
        self.sourceRect = sourceRect
        self.scale = scale
    }
}

/// The inputs that decide whether a new wallpaper capture is justified.
public struct ScreenshotShelfWallpaperCaptureState: Sendable {
    /// The configured surface style.
    public var style: ScreenshotShelfSurfaceStyle
    /// The current snapshot's key, if any.
    public var snapshotKey: ScreenshotShelfWallpaperCacheKey?
    /// When the current snapshot was captured.
    public var snapshotDate: Date?
    /// The key the current expanded panel needs.
    public var requiredKey: ScreenshotShelfWallpaperCacheKey
    /// The time the decision is made.
    public var now: Date
    /// The maximum age of a snapshot.
    public var ttl: TimeInterval
    /// Whether another capture is already running.
    public var isCaptureInFlight: Bool

    /// Creates a capture state.
    public init(
        style: ScreenshotShelfSurfaceStyle,
        snapshotKey: ScreenshotShelfWallpaperCacheKey?,
        snapshotDate: Date?,
        requiredKey: ScreenshotShelfWallpaperCacheKey,
        now: Date,
        ttl: TimeInterval,
        isCaptureInFlight: Bool
    ) {
        self.style = style
        self.snapshotKey = snapshotKey
        self.snapshotDate = snapshotDate
        self.requiredKey = requiredKey
        self.now = now
        self.ttl = ttl
        self.isCaptureInFlight = isCaptureInFlight
    }
}

/// The refresh policy for the Menu Bar surface's wallpaper snapshot.
///
/// One small capture every five minutes is cheap, but a capture on every layout pass would not
/// be. The policy keeps a matching, fresh snapshot and only recaptures when the display, the
/// crop, the scale, or the style changes, when the snapshot is missing, or when it has aged out.
public enum ScreenshotShelfWallpaperCapturePolicy {
    /// The default maximum age of a snapshot.
    public static let defaultTTL: TimeInterval = 300

    /// Returns whether a capture should start.
    public static func shouldCapture(_ state: ScreenshotShelfWallpaperCaptureState) -> Bool {
        guard state.style == .menuBar else { return false }
        guard !state.isCaptureInFlight else { return false }
        guard let snapshotKey = state.snapshotKey, let snapshotDate = state.snapshotDate else {
            return true
        }
        guard snapshotKey == state.requiredKey else { return true }
        return state.now.timeIntervalSince(snapshotDate) >= max(0, state.ttl)
    }
}
