import CoreGraphics

/// What to do with a completed wallpaper capture.
public enum WallpaperCompletionDecision: Equatable, Sendable {
    /// The snapshot still describes the panel on screen; publish it.
    case publish
    /// The panel, crop, or display changed while the capture ran; discard it and capture again.
    case retry
    /// The style is no longer active, the generation is stale, or the display cannot be resolved;
    /// keep the fallback and wait for the next trigger.
    case discard
}

/// The inputs of a completion-time wallpaper check.
public struct WallpaperCompletionRequest: Equatable, Sendable {
    /// Whether the capture's generation is still the current one.
    public var generationMatches: Bool
    /// Whether the Menu Bar surface is still selected and enabled.
    public var styleIsMenuBar: Bool
    /// The key the snapshot was captured for.
    public var capturedKey: ScreenshotShelfWallpaperCacheKey
    /// The key the current expanded panel needs; `nil` when it cannot be built.
    public var requiredKey: ScreenshotShelfWallpaperCacheKey?
    /// The display the capture targeted.
    public var capturedDisplayID: CGDirectDisplayID
    /// The display the shelf is committed to, if one is known.
    public var activeDisplayID: CGDirectDisplayID?
    /// Whether `activeDisplayID` maps to a real screen. An unresolved id must not start a retry
    /// loop; the screen-parameters observer will reset it.
    public var activeDisplayResolvable: Bool

    /// Creates a completion request.
    public init(
        generationMatches: Bool,
        styleIsMenuBar: Bool,
        capturedKey: ScreenshotShelfWallpaperCacheKey,
        requiredKey: ScreenshotShelfWallpaperCacheKey?,
        capturedDisplayID: CGDirectDisplayID,
        activeDisplayID: CGDirectDisplayID?,
        activeDisplayResolvable: Bool
    ) {
        self.generationMatches = generationMatches
        self.styleIsMenuBar = styleIsMenuBar
        self.capturedKey = capturedKey
        self.requiredKey = requiredKey
        self.capturedDisplayID = capturedDisplayID
        self.activeDisplayID = activeDisplayID
        self.activeDisplayResolvable = activeDisplayResolvable
    }
}

/// The completion-time guard for the Menu Bar surface's wallpaper snapshot.
///
/// A capture takes long enough for a burst of screenshots to widen the expanded panel, or for the
/// shelf to move displays. The generation check alone proves only that no newer capture started;
/// this policy proves that the result still describes what is on screen. Publishing a snapshot
/// whose key no longer matches would leave the slice unable to cover the surface and the shelf
/// would silently stay on the neutral fallback.
public enum ScreenshotShelfWallpaperCompletionPolicy {
    /// Decides whether a completed capture may be published.
    ///
    /// - Parameter request: The capture, panel, and display state at completion time.
    /// - Returns: Publish, retry, or discard.
    public static func decide(_ request: WallpaperCompletionRequest) -> WallpaperCompletionDecision {
        guard request.generationMatches, request.styleIsMenuBar, let requiredKey = request.requiredKey
        else { return .discard }
        if let activeDisplayID = request.activeDisplayID,
            activeDisplayID != request.capturedDisplayID
        {
            return request.activeDisplayResolvable ? .retry : .discard
        }
        guard request.capturedKey == requiredKey else { return .retry }
        return .publish
    }
}
