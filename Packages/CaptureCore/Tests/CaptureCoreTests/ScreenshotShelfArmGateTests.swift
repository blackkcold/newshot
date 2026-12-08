import Foundation
import Testing

@testable import CaptureCore

/// Covers the re-arm cooldown that follows every collapse.
///
/// The gate owns the cooldown deadline instead of letting a `Task` handle double as a boolean.
/// A handle that is never cleared back to `nil` looks armed forever, which silently disables the
/// second hover expansion — the seam these tests pin down.
struct ScreenshotShelfArmGateTests {
    private let start = Date(timeIntervalSinceReferenceDate: 5_000)

    @Test func secondCollapseAfterAFiredCooldownStillSchedules() {
        var gate = ScreenshotShelfArmGate()

        // First collapse: the cooldown is scheduled, fires, and re-arms expansion.
        let firstScheduled = gate.needsSchedule(isArmed: false, now: start)
        #expect(firstScheduled)
        gate.begin(now: start, delay: 0.6)
        let firstFired = gate.fire(now: start.addingTimeInterval(0.6))
        #expect(firstFired)
        #expect(!gate.isPending)

        // Second collapse: the shelf must be able to start a *fresh* cooldown. The shipped bug
        // left the old task handle set, so this call returned false and hover never came back.
        let secondScheduled = gate.needsSchedule(isArmed: false, now: start.addingTimeInterval(10))
        #expect(secondScheduled)
        gate.begin(now: start.addingTimeInterval(10), delay: 0.6)
        let secondFired = gate.fire(now: start.addingTimeInterval(10.6))
        #expect(secondFired)
    }

    @Test func repeatedNeedsScheduleDuringCooldownDoesNotRestartTheTimer() {
        var gate = ScreenshotShelfArmGate()
        gate.begin(now: start, delay: 0.6)
        let deadline = gate.deadline
        #expect(deadline == start.addingTimeInterval(0.6))

        // Reconciling presentation again mid-cooldown must not push the deadline out.
        let early = gate.needsSchedule(isArmed: false, now: start.addingTimeInterval(0.2))
        let later = gate.needsSchedule(isArmed: false, now: start.addingTimeInterval(0.4))
        #expect(!early)
        #expect(!later)
        #expect(gate.deadline == deadline)
        let halfFired = gate.fire(now: start.addingTimeInterval(0.5))
        #expect(!halfFired)
        #expect(gate.deadline == deadline)
        let fired = gate.fire(now: start.addingTimeInterval(0.6))
        #expect(fired)
    }

    @Test func noCooldownIsNeededWhileExpansionIsArmed() {
        var gate = ScreenshotShelfArmGate()
        let needed = gate.needsSchedule(isArmed: true, now: start)
        #expect(!needed)
        #expect(!gate.isPending)
    }

    @Test func cancelClearsTheCooldownSoItCanBeScheduledAgain() {
        var gate = ScreenshotShelfArmGate()
        gate.begin(now: start, delay: 0.6)
        #expect(gate.isPending)

        gate.cancel()
        #expect(!gate.isPending)
        #expect(gate.deadline == nil)

        // A cancelled cooldown never fires, and the next reconcile schedules a new one.
        let firedAfterCancel = gate.fire(now: start.addingTimeInterval(1))
        #expect(!firedAfterCancel)
        let rescheduled = gate.needsSchedule(isArmed: false, now: start.addingTimeInterval(1))
        #expect(rescheduled)
        gate.begin(now: start.addingTimeInterval(1), delay: 0.6)
        let fired = gate.fire(now: start.addingTimeInterval(1.6))
        #expect(fired)
    }

    @Test func aZeroLengthCooldownFiresImmediately() {
        var gate = ScreenshotShelfArmGate()
        gate.begin(now: start, delay: 0)
        let fired = gate.fire(now: start)
        #expect(fired)
        #expect(!gate.isPending)
    }
}
