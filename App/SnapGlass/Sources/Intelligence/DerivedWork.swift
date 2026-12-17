import Foundation
import OSLog

/// Admission control for heavy derived work.
///
/// Every derivation path shares one background slot: one file, one segment, one
/// frame at a time. Work pauses while a recording is running, while the user is
/// waiting on OCR of their own, and while the Mac is in low power mode or under
/// serious thermal pressure. The first version never preempts a call that cannot
/// be interrupted; it only refuses to start the next one and lets the current one
/// finish and give the slot back.
actor DerivedWorkGate {
    /// Process-wide gate.
    static let shared = DerivedWorkGate()

    /// Why a queued job gave up.
    enum Failure: Error, Equatable {
        /// The job was cancelled while it waited.
        case cancelled
    }

    /// A readable view of why work is paused.
    struct Snapshot: Sendable, Equatable {
        /// Whether a recording is running.
        var recordingActive = false
        /// Whether the user is waiting on their own OCR or export.
        var userPriorityWork = false
        /// Whether the Mac reports low power mode.
        var lowPower = false
        /// Whether the thermal state is serious or critical.
        var thermalPressure = false
        /// Whether a job currently holds the slot.
        var running = false
        /// Whether a job is queued behind the slot.
        var queued = 0

        /// Whether the gate would refuse to start a new unit of work.
        var isPaused: Bool {
            recordingActive || userPriorityWork || lowPower || thermalPressure
        }
    }

    private let logger = Logger(subsystem: "com.snapglass", category: "derived.work")
    private var recordingActive = false
    private var userPriorityWork = false
    private var isRunning = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    /// Pauses or resumes derived work for a recording.
    ///
    /// - Parameter active: Whether a session is capturing.
    func setRecordingActive(_ active: Bool) {
        guard recordingActive != active else { return }
        recordingActive = active
        logger.debug("Derived work recording gate: \(active, privacy: .public)")
    }

    /// Pauses or resumes derived work because the user is waiting on their own job.
    ///
    /// - Parameter active: Whether a user-visible OCR, export, or capture task is running.
    func setUserPriorityWork(_ active: Bool) {
        guard userPriorityWork != active else { return }
        userPriorityWork = active
    }

    /// Current admission state.
    ///
    /// - Returns: The flags that decide whether a new unit may start.
    func snapshot() -> Snapshot {
        let process = ProcessInfo.processInfo
        let thermal = process.thermalState
        return Snapshot(
            recordingActive: recordingActive,
            userPriorityWork: userPriorityWork,
            lowPower: process.isLowPowerModeEnabled,
            thermalPressure: thermal == .serious || thermal == .critical,
            running: isRunning,
            queued: waiters.count
        )
    }

    /// Whether the gate would pause a new unit right now.
    func isPaused() -> Bool {
        snapshot().isPaused
    }

    /// Runs one unit of work on the shared slot.
    ///
    /// The body runs only after the slot is free and every pause has cleared. A
    /// cancelled task never starts the body, and a task cancelled while it waits
    /// leaves the queue without taking the slot.
    ///
    /// - Parameter body: The work to run.
    /// - Returns: Whatever the body returns.
    /// - Throws: ``Failure/cancelled``, ``CancellationError`` or the body's error.
    func perform<T: Sendable>(_ body: @Sendable () async throws -> T) async throws -> T {
        try Task.checkCancellation()
        await acquire()
        do {
            try await waitUntilResumed()
            try Task.checkCancellation()
            let value = try await body()
            release()
            return value
        } catch {
            release()
            throw error
        }
    }

    // MARK: Slot

    private func acquire() async {
        if !isRunning {
            isRunning = true
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    private func release() {
        if waiters.isEmpty {
            isRunning = false
        } else {
            let next = waiters.removeFirst()
            next.resume()
        }
    }

    private func waitUntilResumed() async throws {
        // Reading the system state on every turn keeps a long pause honest without
        // installing a notification observer that could outlive this process.
        while isPaused() {
            try Task.checkCancellation()
            try await Task.sleep(for: .seconds(2))
        }
    }
}
