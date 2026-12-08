import Foundation

/// The pointer-routing state one shelf presentation requires.
///
/// The shelf window is always interactive now: both idle surfaces are small enough to leave the
/// app underneath usable, and both receive real tracking-area events. What remains is a single
/// decision — whether a collapsed shelf may expand again once its re-arm cooldown has elapsed.
public struct ScreenshotShelfInputIntent: Equatable, Sendable {
    /// Whether the collapsed shelf may expand again once its re-arm cooldown has elapsed.
    public var allowsExpansion: Bool

    /// Creates an intent from its one decision.
    ///
    /// - Parameter allowsExpansion: Whether hover may expand the collapsed shelf.
    public init(allowsExpansion: Bool) {
        self.allowsExpansion = allowsExpansion
    }
}

/// Derives the input state for the shelf's current presentation.
///
/// Every presentation change — a show, a hide, a frame set, a tongue morph, a crossfade, or a
/// display handoff — ends by asking this policy and applying the answer. Keeping the decision
/// here means a path that sets the window frame without going through `applyFrame` cannot
/// leave the shelf unable to reopen.
public enum ScreenshotShelfInputPolicy {
    /// Returns the input state required by the supplied presentation.
    ///
    /// Hover is supplied by the panel's own tracking area, for the rail and the tongue alike, so
    /// the surface no longer changes the answer. Both surfaces still need the cooldown re-armed
    /// after a collapse, otherwise a real tracking-area entry is rejected forever.
    ///
    /// - Parameters:
    ///   - mode: Whether the shelf shows its cards or its idle surface.
    ///   - usesTongueSurface: Whether the shelf draws the edge tongue instead of the rail. Both
    ///     surfaces now behave identically; the parameter documents that the answer covers both.
    ///   - collapseToRail: Whether the shelf is allowed to idle in its collapsed form.
    ///   - isSettled: Whether the panel is fully presented, neither appearing nor hidden.
    ///   - isMenuTracking: Whether a menu owns the pointer right now.
    /// - Returns: The re-arm decision for this presentation.
    public static func intent(
        mode: ScreenshotShelfMode,
        usesTongueSurface: Bool,
        collapseToRail: Bool,
        isSettled: Bool,
        isMenuTracking: Bool
    ) -> ScreenshotShelfInputIntent {
        // Both idle surfaces may expand on hover and both own their window, so there is one rule
        // and no per-surface branch left to drift.
        let isIdle = isSettled && collapseToRail && mode == .collapsed && !isMenuTracking
        return ScreenshotShelfInputIntent(allowsExpansion: isIdle)
    }
}
