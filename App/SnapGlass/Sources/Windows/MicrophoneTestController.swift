import AVFoundation
import CaptureCore
import Combine
import Foundation

/// Owns the short-lived microphone test shown by ``MicrophoneTestCard``.
///
/// The controller checks or requests microphone access, opens one
/// `AVAudioEngineMicrophoneCaptureEngine`, and turns its tap buffers into the
/// same ``AudioLevelMeter/Reading`` the recording HUD draws. It never records to
/// disk and never starts on its own: only an explicit button press calls
/// ``start()`` or ``toggle()``.
///
/// The engine is stopped on the ten-second auto-stop, view disappearance,
/// recording start, device change, permission loss, and deinitialization, so a
/// finished test cannot leave the microphone running.
@MainActor
final class MicrophoneTestController: ObservableObject {
    /// The visible lifecycle state of the microphone test.
    enum State: Equatable, Sendable {
        /// No test has started, or the last test was stopped by the user.
        case idle
        /// Waiting for the system microphone permission prompt.
        case requestingPermission
        /// The engine is capturing and the meter is live.
        case running
        /// The ten-second test reached its natural end.
        case finished
        /// Microphone access is denied or restricted by system policy.
        case permissionDenied
        /// No usable input device or input format exists.
        case unavailable
        /// The input device changed, so the capture was stopped.
        case deviceChanged
        /// The engine could not install its tap or start.
        case failed
    }

    /// Why the active test is being stopped; it selects the resulting state.
    enum StopReason: Equatable, Sendable {
        /// The user pressed Stop Test.
        case user
        /// A recording started while the test was running.
        case recording
        /// The preferences card left the screen.
        case viewDisappeared
        /// The ten-second test timer elapsed.
        case autoStop
        /// The input device or its format changed.
        case deviceChanged
    }

    /// The raw levels extracted from one tap buffer.
    private struct Levels: Sendable {
        let rms: Float
        let peak: Float
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var reading = AudioLevelMeter.Reading.empty

    /// Microphone gain previewed by the test, in decibels.
    ///
    /// The card keeps this in sync with the persisted recording gain. Changing
    /// it while running affects the next tick, so the meter shows the result
    /// immediately without restarting the engine.
    var gainDB: Double = 0

    /// Whether the engine is currently capturing.
    var isRunning: Bool { state == .running }

    private let processor = MicrophoneTestLevelProcessor()
    private let authorizer: any MicrophoneAuthorizing
    private let engineFactory: @Sendable () -> any MicrophoneCaptureEngine & MicrophoneConfigurationChangeMonitoring
    private let autoStopNanoseconds: UInt64
    private var meter = AudioLevelMeter()
    private var engine: (any MicrophoneCaptureEngine & MicrophoneConfigurationChangeMonitoring)?
    private var startedAt = ContinuousClock.now
    private var autoStopTask: Task<Void, Never>?
    private var startTask: Task<Void, Never>?

    /// The generation of the most recent start attempt.
    ///
    /// Each configuration handler captures the value current when it was
    /// installed, so a callback queued by an engine that has already been
    /// stopped cannot stop a newer test or rewrite its state.
    private(set) var engineGeneration = 0

    /// The last instant the running tap delivered one level sample.
    ///
    /// Only the audio tap thread reads or writes this after ``start()`` resets
    /// it on the main actor, before `engine.start()`. Stopping tears the tap
    /// down before the next reset, so those two accesses never overlap. The gate
    /// keeps delivery at roughly 10–12 Hz to match the meter's tick rate, instead
    /// of allocating one main-actor task per audio buffer.
    private nonisolated(unsafe) var lastTapInstant: ContinuousClock.Instant?

    /// Creates a controller with injectable collaborators for tests.
    ///
    /// Production callers use the defaults; tests can supply a fake authorizer,
    /// a fake engine factory, and a short auto-stop interval.
    ///
    /// - Parameters:
    ///   - authorizer: Reads and requests microphone authorization.
    ///   - engineFactory: Creates the capture engine and its configuration monitor.
    ///   - autoStopNanoseconds: Delay before the test stops automatically.
    init(
        authorizer: any MicrophoneAuthorizing = AVMicrophoneAuthorizer(),
        engineFactory:
            @escaping @Sendable () -> any MicrophoneCaptureEngine
            & MicrophoneConfigurationChangeMonitoring = { AVAudioEngineMicrophoneCaptureEngine() },
        autoStopNanoseconds: UInt64 = 10_000_000_000
    ) {
        self.authorizer = authorizer
        self.engineFactory = engineFactory
        self.autoStopNanoseconds = autoStopNanoseconds
    }

    /// Starts or stops the test from one button press.
    func toggle() {
        if isRunning || state == .requestingPermission {
            stop(reason: .user)
            return
        }
        startTask?.cancel()
        startTask = Task { [weak self] in
            await self?.start()
        }
    }

    /// Checks or requests microphone access, then starts a test capture.
    ///
    /// A denied or restricted authorization ends in ``State/permissionDenied``.
    /// A missing input format ends in ``State/unavailable``; an install or start
    /// failure stops the engine and ends in ``State/failed``.
    func start() async {
        guard !isRunning, state != .requestingPermission else { return }

        state = .requestingPermission
        reading = .empty
        meter.reset()

        var authorization = authorizer.currentState()
        if authorization == .unknown {
            authorization = await authorizer.requestAccess()
        }

        // A stop during the permission prompt changes the state; never start the
        // engine after the card has gone away or a recording has begun.
        guard state == .requestingPermission, !Task.isCancelled else { return }

        switch authorization {
        case .authorized:
            break
        case .unknown, .denied, .restricted:
            state = .permissionDenied
            return
        }

        let engine = engineFactory()
        guard let format = engine.currentFormat else {
            state = .unavailable
            return
        }

        engineGeneration &+= 1
        let generation = engineGeneration
        engine.setConfigurationChangeHandler { [weak self] in
            Task { @MainActor in
                self?.handleConfigurationChange(generation: generation)
            }
        }

        // Reset the roughly 10–12 Hz tap gate after the previous tap has been
        // torn down and before this engine starts producing buffers.
        lastTapInstant = nil
        do {
            try engine.installTap(format: format) { [weak self] buffer, _ in
                guard let self else { return }
                let now = ContinuousClock.now
                if let last = self.lastTapInstant {
                    guard now - last >= .milliseconds(80) else { return }
                }
                self.lastTapInstant = now
                guard let levels = Self.extractLevels(from: buffer) else { return }
                Task { @MainActor in
                    self.accept(levels: levels)
                }
            }
            try engine.start()
        } catch {
            engine.setConfigurationChangeHandler(nil)
            engine.removeTap()
            engine.stop()
            state = .failed
            return
        }

        self.engine = engine
        startedAt = ContinuousClock.now
        state = .running
        scheduleAutoStop()
    }

    /// Stops the active test and releases the engine.
    ///
    /// Cleanup is idempotent: calling it again with no engine only updates the
    /// state for the new reason. The ten-second timer is always cancelled.
    ///
    /// - Parameter reason: Why the test stopped; it selects the resulting state.
    func stop(reason: StopReason) {
        startTask?.cancel()
        startTask = nil
        autoStopTask?.cancel()
        autoStopTask = nil

        if let engine {
            engine.setConfigurationChangeHandler(nil)
            engine.removeTap()
            engine.stop()
            self.engine = nil
        }

        meter.reset()
        reading = .empty

        switch reason {
        case .autoStop:
            state = .finished
        case .deviceChanged:
            state = .deviceChanged
        case .user, .recording, .viewDisappeared:
            state = .idle
        }
    }

    /// Clears a denied state after the user grants access in System Settings.
    ///
    /// Called when the app becomes active again; a test never starts implicitly.
    func refreshPermission() {
        guard state == .permissionDenied else { return }
        guard authorizer.currentState() == .authorized else { return }
        state = .idle
    }

    deinit {
        startTask?.cancel()
        autoStopTask?.cancel()
        engine?.setConfigurationChangeHandler(nil)
        engine?.removeTap()
        engine?.stop()
    }

    /// Applies the preview gain and advances the meter with one tap buffer.
    private func accept(levels: Levels) {
        guard state == .running else { return }
        let output = processor.process(
            rms: levels.rms,
            peak: levels.peak,
            gainDB: Float(gainDB)
        )
        let elapsed = Self.seconds(ContinuousClock.now - startedAt)
        reading = meter.update(
            rms: output.rms,
            peak: output.peak,
            limiting: output.isLimiting,
            at: elapsed
        )
    }

    /// Stops the test only when the event belongs to the running engine generation.
    ///
    /// A device-change callback can reach the main actor just after the user
    /// stops one test and starts another. The captured generation keeps that
    /// stale event from stopping the new capture or rewriting its state.
    private func handleConfigurationChange(generation: Int) {
        guard generation == engineGeneration, isRunning else { return }
        stop(reason: .deviceChanged)
    }

    /// Schedules the ten-second limit for one test.
    private func scheduleAutoStop() {
        autoStopTask?.cancel()
        let delay = autoStopNanoseconds
        autoStopTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: delay)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            self?.stop(reason: .autoStop)
        }
    }

    /// Extracts linear RMS and peak from a non-interleaved Float32 tap buffer.
    ///
    /// Runs on the audio thread and allocates only the small ``Levels`` value that
    /// is handed to the main actor.
    private nonisolated static func extractLevels(
        from buffer: AVAudioPCMBuffer
    ) -> Levels? {
        let frameLength = Int(buffer.frameLength)
        let channelCount = Int(buffer.format.channelCount)
        guard frameLength > 0,
            !buffer.format.isInterleaved,
            channelCount == 1 || channelCount == 2,
            let channels = buffer.floatChannelData
        else {
            return nil
        }

        var sumOfSquares: Float = 0
        var peak: Float = 0
        for channel in 0..<channelCount {
            let samples = channels[channel]
            for index in 0..<frameLength {
                let sample = samples[index]
                sumOfSquares += sample * sample
                peak = max(peak, abs(sample))
            }
        }

        let sampleCount = Float(frameLength * channelCount)
        let rms = (sumOfSquares / sampleCount).squareRoot()
        guard rms.isFinite, peak.isFinite else { return nil }
        return Levels(rms: rms, peak: peak)
    }

    /// Converts a monotonic ``Duration`` to seconds.
    ///
    /// The elapsed time comes from ``ContinuousClock`` so a wall-clock adjustment
    /// mid-test cannot move the meter's session time backwards.
    private nonisolated static func seconds(_ duration: Duration) -> TimeInterval {
        let components = duration.components
        return TimeInterval(components.seconds)
            + TimeInterval(components.attoseconds) / 1e18
    }
}
