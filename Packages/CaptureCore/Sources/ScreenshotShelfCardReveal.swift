import Foundation

/// Owns when the card row may become visible during a tongue expand/collapse.
///
/// `morphTongue` snaps the window to its final frame before the glass animates, so the cards are
/// already laid out at full panel coordinates while the glass is still small. A row that is
/// visible at p=0 then sticks out on both sides and below the glass. The row therefore stays
/// hidden until the glass is nearly settled, and hides at once when the shelf folds.
///
/// The state machine is pure so the timing can be tested without waiting: the manager only sleeps
/// for ``revealDelay`` and then asks whether the reveal is due.
public struct ScreenshotShelfCardReveal: Equatable, Sendable {
    /// Seconds after the expansion starts before the row fades in.
    ///
    /// The glass grows with `.spring(response: 0.42, dampingFraction: 0.8)`; 0.26s is roughly 85%
    /// of that response, close enough to the final outline that the row cannot poke past it.
    public static let revealDelay: TimeInterval = 0.26
    /// Duration of the row's fade, matching the view's `.easeOut(duration: 0.12)`.
    public static let fadeDuration: TimeInterval = 0.12

    /// Whether the row is drawn right now.
    public private(set) var isVisible: Bool
    /// Absolute time at which a scheduled reveal becomes due, when one is pending.
    public private(set) var deadline: Date?

    /// Creates a reveal in the rail's default state: the row is visible and nothing is pending.
    public init() {
        isVisible = true
        deadline = nil
    }

    /// Whether a reveal is scheduled but has not fired yet.
    public var isPendingReveal: Bool { deadline != nil }

    /// Hides the row immediately and drops any pending reveal.
    ///
    /// Collapsing calls this before its animation starts, so the cards never ride the shrinking
    /// glass outward. It also cancels a pending expansion reveal, which must not fire after the
    /// shelf has already folded.
    public mutating func hide() {
        isVisible = false
        deadline = nil
    }

    /// Hides the row and schedules its reveal for `delay` seconds from `now`.
    ///
    /// - Parameters:
    ///   - now: Current time, injectable for tests.
    ///   - delay: Seconds to wait before the row may appear.
    public mutating func scheduleReveal(
        now: Date,
        delay: TimeInterval = ScreenshotShelfCardReveal.revealDelay
    ) {
        isVisible = false
        deadline = now.addingTimeInterval(max(0, delay))
    }

    /// Reveals the row if the scheduled deadline has elapsed.
    ///
    /// - Parameter now: Current time, injectable for tests.
    /// - Returns: `true` when this call revealed the row.
    @discardableResult
    public mutating func revealIfDue(now: Date) -> Bool {
        guard let deadline, now >= deadline else { return false }
        self.deadline = nil
        isVisible = true
        return true
    }

    /// Shows the row at once: the rail never hides it, and reduce-motion skips the delay.
    public mutating func show() {
        isVisible = true
        deadline = nil
    }
}
