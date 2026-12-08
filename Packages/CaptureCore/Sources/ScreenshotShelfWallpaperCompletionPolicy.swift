import CoreGraphics

/// What to do with a completed wallpaper capture.
public enum ScreenshotShelfWallpaperCompletionDecision: Equatable, Sendable {
    /// The snapshot still describes the panel on screen; publish it.
    case publish
    /// The panel, crop, or display changed while the capture ran; discard it and capture again.
    case retry
    /// The style is no longer active, the generation is stale, or the display cannot be resolved;
    /// keep the fallback and wait for the next trigger.
    case discard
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
    /// - Parameters:
    ///   - generationMatches: Whether the capture's generation is still the current one.
    ///   - styleIsMenuBar: Whether the Menu Bar surface is still selected and enabled.
    ///   - capturedKey: The key the snapshot was captured for.
    ///   - requiredKey: The key the current expanded panel needs; `nil` when it cannot be built.
    ///   - capturedDisplayID: The display the capture targeted.
    ///   - activeDisplayID: The display the shelf is committed to, if one is known.
    ///   - activeDisplayResolvable: Whether `activeDisplayID` maps to a real screen. An unresolved
    ///     id must not start a retry loop; the screen-parameters observer will reset it.
    /// - Returns: Publish, retry, or discard.
    public static func decide(
        generationMatches: Bool,
        styleIsMenuBar: Bool,
        capturedKey: ScreenshotShelfWallpaperCacheKey,
        requiredKey: ScreenshotShelfWallpaperCacheKey?,
        capturedDisplayID: CGDirectDisplayID,
        activeDisplayID: CGDirectDisplayID?,
        activeDisplayResolvable: Bool
    ) -> ScreenshotShelfWallpaperCompletionDecision {
        guard generationMatches, styleIsMenuBar, let requiredKey else { return .discard }
        if let activeDisplayID, activeDisplayID != capturedDisplayID {
            return activeDisplayResolvable ? .retry : .discard
        }
        guard capturedKey == requiredKey else { return .retry }
        return .publish
    }
}
