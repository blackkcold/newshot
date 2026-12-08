import Foundation

/// Owns the re-arm cooldown that follows a collapse.
///
/// The collapsed tongue may only re-expand once this gate has fired, so a pointer that caused the
/// collapse cannot immediately reopen the shelf. The deadline lives here instead of in the
/// manager's `Task` handle: a handle that is never reset to `nil` reads as "armed forever" and
/// silently disables every later hover expansion.
public struct ScreenshotShelfArmGate: Equatable, Sendable {
    /// Absolute time at which the cooldown finishes, when one is scheduled.
    public private(set) var deadline: Date?

    /// Creates a gate with no cooldown scheduled.
    public init() {}

    /// Whether a cooldown is scheduled but has not fired yet.
    public var isPending: Bool { deadline != nil }

    /// Whether the caller must schedule a cooldown now.
    ///
    /// Only a collapsed, unarmed shelf with nothing already scheduled needs one. Calling this
    /// repeatedly during a pending cooldown is a no-op, so re-reconciling presentation cannot
    /// push the deadline out and starve hover.
    ///
    /// - Parameters:
    ///   - isArmed: Whether hover expansion is currently allowed.
    ///   - now: Current time, injectable for tests.
    /// - Returns: `true` when a cooldown must be started.
    public mutating func needsSchedule(isArmed: Bool, now: Date) -> Bool {
        !isArmed && deadline == nil
    }

    /// Starts the cooldown.
    ///
    /// - Parameters:
    ///   - now: Current time, injectable for tests.
    ///   - delay: Seconds the shelf stays disarmed.
    public mutating func begin(now: Date, delay: TimeInterval) {
        deadline = now.addingTimeInterval(max(0, delay))
    }

    /// Consumes the cooldown if it has elapsed.
    ///
    /// - Parameter now: Current time, injectable for tests.
    /// - Returns: `true` when the cooldown elapsed and expansion may be re-armed.
    public mutating func fire(now: Date) -> Bool {
        guard let deadline, now >= deadline else { return false }
        self.deadline = nil
        return true
    }

    /// Drops a pending cooldown, for example when the shelf is hidden or reset.
    public mutating func cancel() {
        deadline = nil
    }
}
