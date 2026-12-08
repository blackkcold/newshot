import CaptureCore
import CoreGraphics
import Foundation

/// Drives the shipping collapse/expand state machine through one reopen cycle.
///
/// The probe owns the same pieces the manager owns — `ScreenshotShelfModeState` plus the shared
/// `ScreenshotShelfInputPolicy` — and applies them in the order a presentation change does: set
/// the mode, then reconcile the input state, which is what schedules the re-arm cooldown.
///
/// Its clock is virtual, so the run is instant and deterministic. What it cannot prove is that the
/// manager calls `reconcileShelfInput()` after every presentation change; that is enforced by the
/// single call site in `ScreenshotShelfManager+Presentation.swift`, and the `shelf-reopen`
/// scenario fails the moment this state machine stops re-arming.
enum AgentShelfReopenProbe {
    /// Seconds the pointer spends away before the idle countdown starts.
    static let pointerLeaveAt: Double = 0.4
    /// Extra seconds after the re-arm cooldown before the pointer rests on the tongue again.
    static let reentrySlack: Double = 0.1

    /// The measured history and invariants of one reopen cycle.
    struct Result: Equatable {
        /// Every mode change, in order, with the virtual timestamp it happened at.
        var history: [AgentReport.ShelfReport.ModeEvent]
        /// One check per invariant the fix must hold.
        var checks: [AgentReport.ShelfReport.Check]
    }

    /// Runs expand → collapse → expand and measures the result.
    ///
    /// - Parameters:
    ///   - startMode: The mode the shelf is in when the scenario starts.
    ///   - timings: Collapse delay, re-arm cooldown, and hover dwell to use.
    /// - Returns: The mode history and the invariant checks.
    static func run(startMode: ScreenshotShelfMode, timings: AgentShelfScenario.Reopen) -> Result {
        var harness = Harness(mode: startMode, timings: timings)
        harness.present()
        harness.collapse()
        harness.reopen()
        return harness.result()
    }

    /// The manager's collapsed/expanded lifecycle, replayed on a virtual clock.
    private struct Harness {
        var modeState: ScreenshotShelfModeState
        let timings: AgentShelfScenario.Reopen
        /// Virtual seconds since the shelf was presented.
        var clock: Double = 0
        var history: [AgentReport.ShelfReport.ModeEvent]
        /// The cooldown gate, the same value type the manager owns. Modelling it with a bare
        /// deadline hid the bug: a fire that does not clear the pending cooldown disables every
        /// later expansion, and nothing in the probe noticed.
        var armGate = ScreenshotShelfArmGate()
        /// Whether firing the cooldown also cleared its pending state.
        var armGateClearedAfterFire = false
        /// Whether the shelf was armed when the pointer came back.
        var armedOnReentry = false
        var failure: String?

        init(mode: ScreenshotShelfMode, timings: AgentShelfScenario.Reopen) {
            modeState = ScreenshotShelfModeState(mode: mode)
            self.timings = timings
            history = [
                AgentReport.ShelfReport.ModeEvent(atSeconds: 0, mode: mode.rawValue)
            ]
        }

        /// The first presentation: the shelf shows its cards and owns the mouse.
        mutating func present() {
            reconcile()
        }

        /// The pointer leaves, the idle countdown elapses, and the shelf folds.
        mutating func collapse() {
            let leftAt = AgentShelfReopenProbe.pointerLeaveAt
            advance(to: leftAt)
            modeState.pointerExited(now: date, delay: timings.collapseDelaySeconds)
            let collapseAt = leftAt + timings.collapseDelaySeconds
            advance(to: collapseAt)
            guard modeState.collapseIfIdle(now: date) else {
                failure = "the shelf did not fold after its idle countdown"
                return
            }
            record(mode: .collapsed, at: collapseAt)
            // The production manager reconciles right after the morph completes; that call is
            // what starts the re-arm cooldown instead of leaving the tongue permanently disarmed.
            reconcile()
        }

        /// The pointer rests on the idle tongue and the shelf expands again.
        mutating func reopen() {
            guard failure == nil else { return }
            let reentryAt = (armDeadlineSeconds ?? clock) + AgentShelfReopenProbe.reentrySlack
            advance(to: reentryAt)
            armedOnReentry = modeState.isExpansionArmed
            modeState.pointerEntered(
                at: CGPoint(x: 40, y: 16),
                now: date,
                dwell: timings.dwellSeconds
            )
            let expandAt = reentryAt + timings.dwellSeconds
            advance(to: expandAt)
            guard modeState.expandIfDwellElapsed(now: date) else {
                failure = "hover did not expand the shelf a second time"
                return
            }
            record(mode: .expanded, at: expandAt)
            reconcile()
        }

        /// Applies the same decisions `ScreenshotShelfManager.reconcileShelfInput()` applies.
        mutating func reconcile() {
            let intent = ScreenshotShelfInputPolicy.intent(
                mode: modeState.mode,
                usesTongueSurface: true,
                collapseToRail: true,
                isSettled: true,
                isMenuTracking: false
            )
            guard intent.allowsExpansion else { return }
            if armGate.needsSchedule(isArmed: modeState.isExpansionArmed, now: date) {
                armGate.begin(now: date, delay: timings.cooldownSeconds)
            }
        }

        /// Moves the virtual clock, running a pending re-arm whose deadline has passed.
        mutating func advance(to time: Double) {
            clock = max(clock, time)
            // Firing consumes the cooldown. A gate that stayed pending here would read as "a
            // cooldown is already scheduled" on the next collapse and never re-arm hover.
            guard armGate.fire(now: date) else { return }
            armGateClearedAfterFire = !armGate.isPending
            modeState.armExpansion()
        }

        mutating func record(mode: ScreenshotShelfMode, at time: Double) {
            history.append(
                AgentReport.ShelfReport.ModeEvent(atSeconds: time, mode: mode.rawValue)
            )
        }

        /// The current instant as a `Date`, so the shipping state machine sees real time.
        var date: Date { Date(timeIntervalSinceReferenceDate: clock) }

        /// The pending cooldown deadline on this harness's virtual clock.
        var armDeadlineSeconds: Double? { armGate.deadline?.timeIntervalSinceReferenceDate }

        func result() -> Result {
            let modes = history.map(\.mode)
            let expandedCount = modes.filter { $0 == ScreenshotShelfMode.expanded.rawValue }.count
            let sequence = modes.joined(separator: " → ")
            let expectedModes = [
                ScreenshotShelfMode.expanded.rawValue,
                ScreenshotShelfMode.collapsed.rawValue,
                ScreenshotShelfMode.expanded.rawValue,
            ]
            let checks: [AgentReport.ShelfReport.Check] = [
                AgentReport.ShelfReport.Check(
                    name: "reopenModeSequence",
                    expected: "expanded → collapsed → expanded",
                    actual: failure ?? sequence,
                    passed: failure == nil && modes == expectedModes
                ),
                AgentReport.ShelfReport.Check(
                    name: "reopenExpandedCount",
                    expected: "2",
                    actual: "\(expandedCount)",
                    passed: expandedCount == 2
                ),
                AgentReport.ShelfReport.Check(
                    name: "reopenArmedOnReentry",
                    expected: "true",
                    actual: "\(armedOnReentry)",
                    passed: armedOnReentry
                ),
                AgentReport.ShelfReport.Check(
                    name: "reopenCooldownClearsAfterFiring",
                    expected: "true",
                    actual: "\(armGateClearedAfterFire)",
                    passed: armGateClearedAfterFire
                ),
            ]
            return Result(history: history, checks: checks)
        }
    }
}
