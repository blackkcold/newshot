import AVFoundation
import CaptureCore
import Foundation
import Testing

@Suite("Microphone test controller")
@MainActor
struct MicrophoneTestControllerTests {
    @Test("Denied authorization is reported without creating an engine")
    func deniedAuthorization() async throws {
        let authorizer = FakeMicrophoneAuthorizer(state: .denied)
        let engine = FakeMicrophoneEngine(format: try Self.monoFormat())
        let (controller, factory) = makeController(authorizer: authorizer, engine: engine)

        await controller.start()

        #expect(controller.state == .permissionDenied)
        #expect(controller.reading == .empty)
        #expect(factory.creationCount == 0)
        #expect(authorizer.requestCount == 0)
        #expect(engine.installCount == 0)
        #expect(engine.startCount == 0)
    }

    @Test("A missing input format ends in unavailable")
    func missingFormatIsUnavailable() async {
        let authorizer = FakeMicrophoneAuthorizer(state: .authorized)
        let engine = FakeMicrophoneEngine(format: nil)
        let (controller, factory) = makeController(authorizer: authorizer, engine: engine)

        await controller.start()

        #expect(controller.state == .unavailable)
        #expect(factory.creationCount == 1)
        #expect(engine.installCount == 0)
        #expect(engine.startCount == 0)
        #expect(engine.isRunning == false)
    }

    @Test("A failed tap install stops the engine and reports failure")
    func installFailureCleansUp() async throws {
        let authorizer = FakeMicrophoneAuthorizer(state: .authorized)
        let engine = FakeMicrophoneEngine(format: try Self.monoFormat())
        engine.installError = AudioSourceError.installFailed("test tap")
        let (controller, factory) = makeController(authorizer: authorizer, engine: engine)

        await controller.start()

        #expect(controller.state == .failed)
        #expect(factory.creationCount == 1)
        #expect(engine.installCount == 1)
        #expect(engine.startCount == 0)
        #expect(engine.removeCount == 1)
        #expect(engine.stopCount == 1)
        #expect(engine.isRunning == false)
        #expect(engine.hasConfigurationHandler == false)
    }

    @Test("A failed engine start removes the installed tap and stops the engine")
    func startFailureCleansUp() async throws {
        let authorizer = FakeMicrophoneAuthorizer(state: .authorized)
        let engine = FakeMicrophoneEngine(format: try Self.monoFormat())
        engine.startError = AudioSourceError.startFailed("test engine")
        let (controller, factory) = makeController(authorizer: authorizer, engine: engine)

        await controller.start()

        #expect(controller.state == .failed)
        #expect(factory.creationCount == 1)
        #expect(engine.installCount == 1)
        #expect(engine.startCount == 1)
        #expect(engine.removeCount == 1)
        #expect(engine.stopCount == 1)
        #expect(engine.isRunning == false)
        #expect(engine.hasTap == false)
        #expect(engine.hasConfigurationHandler == false)
    }

    @Test("Starting installs the tap and stopping with the user reason releases it")
    func startThenUserStop() async throws {
        let authorizer = FakeMicrophoneAuthorizer(state: .authorized)
        let engine = FakeMicrophoneEngine(format: try Self.monoFormat())
        let (controller, _) = makeController(authorizer: authorizer, engine: engine)

        await controller.start()

        #expect(controller.state == .running)
        #expect(engine.installCount == 1)
        #expect(engine.startCount == 1)
        #expect(engine.isRunning)
        #expect(engine.hasTap)
        #expect(engine.hasConfigurationHandler)

        controller.stop(reason: .user)

        #expect(controller.state == .idle)
        #expect(controller.reading == .empty)
        #expect(engine.removeCount == 1)
        #expect(engine.stopCount == 1)
        #expect(engine.isRunning == false)
        #expect(engine.hasTap == false)
        #expect(engine.hasConfigurationHandler == false)
    }

    @Test("A device configuration change stops the test")
    func deviceChangeStopsTest() async throws {
        let authorizer = FakeMicrophoneAuthorizer(state: .authorized)
        let engine = FakeMicrophoneEngine(format: try Self.monoFormat())
        let (controller, _) = makeController(authorizer: authorizer, engine: engine)

        await controller.start()
        engine.emitConfigurationChange()

        #expect(await waitFor { controller.state == .deviceChanged })
        #expect(controller.state == .deviceChanged)
        #expect(engine.isRunning == false)
        #expect(engine.removeCount == 1)
        #expect(engine.stopCount == 1)
    }

    @Test("A stale device change from a stopped engine is ignored after restart")
    func staleDeviceChangeAfterRestartIsIgnored() async throws {
        let authorizer = FakeMicrophoneAuthorizer(state: .authorized)
        let engine = FakeMicrophoneEngine(format: try Self.monoFormat())
        let (controller, _) = makeController(authorizer: authorizer, engine: engine)

        await controller.start()
        #expect(controller.state == .running)

        controller.stop(reason: .user)
        #expect(controller.state == .idle)

        await controller.start()
        #expect(controller.state == .running)
        #expect(engine.isRunning)

        // Fire the handler installed by the first engine; its queued main-actor
        // work must not stop the second test or overwrite its running state.
        engine.emitRetainedConfigurationChange(at: 0)
        try? await Task.sleep(nanoseconds: 20_000_000)

        #expect(controller.state == .running)
        #expect(engine.isRunning)
        #expect(engine.removeCount == 1)
        #expect(engine.stopCount == 1)
    }

    @Test("The injected auto-stop interval finishes the test")
    func autoStopFinishesTest() async throws {
        let authorizer = FakeMicrophoneAuthorizer(state: .authorized)
        let engine = FakeMicrophoneEngine(format: try Self.monoFormat())
        let (controller, _) = makeController(
            authorizer: authorizer,
            engine: engine,
            autoStopNanoseconds: 20_000_000
        )

        await controller.start()
        #expect(controller.state == .running)

        #expect(await waitFor { controller.state == .finished })
        #expect(controller.state == .finished)
        #expect(engine.isRunning == false)
        #expect(engine.removeCount == 1)
        #expect(engine.stopCount == 1)
    }

    @Test("Stopping while the permission prompt is pending never creates an engine")
    func stopDuringPermissionPrompt() async {
        let authorizer = FakeMicrophoneAuthorizer(state: .unknown, suspendsRequest: true)
        let engine = FakeMicrophoneEngine(format: nil)
        let (controller, factory) = makeController(authorizer: authorizer, engine: engine)

        controller.toggle()
        #expect(await waitFor { authorizer.hasPendingRequest })
        #expect(controller.state == .requestingPermission)

        controller.stop(reason: .user)
        #expect(controller.state == .idle)

        authorizer.resumeRequest(with: .authorized)
        try? await Task.sleep(nanoseconds: 30_000_000)

        #expect(controller.state == .idle)
        #expect(factory.creationCount == 0)
        #expect(engine.installCount == 0)
    }

    @Test("A late tap callback after stop is ignored")
    func lateTapAfterStopIsIgnored() async throws {
        let authorizer = FakeMicrophoneAuthorizer(state: .authorized)
        let format = try Self.monoFormat()
        let engine = FakeMicrophoneEngine(format: format)
        let (controller, _) = makeController(authorizer: authorizer, engine: engine)

        await controller.start()
        let buffer = try makeBuffer(format: format)

        controller.stop(reason: .user)
        #expect(controller.state == .idle)
        #expect(controller.reading == .empty)

        engine.emitRetainedTap(buffer)
        try? await Task.sleep(nanoseconds: 50_000_000)

        #expect(controller.state == .idle)
        #expect(controller.reading == .empty)
    }

    @Test("A live tap buffer reaches the meter")
    func liveTapReachesTheMeter() async throws {
        let authorizer = FakeMicrophoneAuthorizer(state: .authorized)
        let format = try Self.monoFormat()
        let engine = FakeMicrophoneEngine(format: format)
        let (controller, _) = makeController(authorizer: authorizer, engine: engine)

        await controller.start()
        #expect(controller.state == .running)
        #expect(controller.reading == .empty)

        engine.emitTap(try makeBuffer(format: format))
        try? await Task.sleep(nanoseconds: 50_000_000)

        #expect(controller.state == .running)
        #expect(controller.reading != .empty)
        #expect(controller.reading.level > 0)
    }

    // MARK: - Helpers

    private func makeController(
        authorizer: FakeMicrophoneAuthorizer,
        engine: FakeMicrophoneEngine,
        autoStopNanoseconds: UInt64 = 60_000_000_000
    ) -> (MicrophoneTestController, EngineFactoryProbe) {
        let factory = EngineFactoryProbe(engine: engine)
        let controller = MicrophoneTestController(
            authorizer: authorizer,
            engineFactory: factory.makeFactory(),
            autoStopNanoseconds: autoStopNanoseconds
        )
        return (controller, factory)
    }

    private func waitFor(_ condition: @MainActor () -> Bool) async -> Bool {
        for _ in 0..<30 {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        return condition()
    }

    private static func monoFormat() throws -> AVAudioFormat {
        try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
    }

    private func makeBuffer(format: AVAudioFormat) throws -> AVAudioPCMBuffer {
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 512))
        buffer.frameLength = 512
        let samples = try #require(buffer.floatChannelData?[0])
        for index in 0..<Int(buffer.frameLength) {
            samples[index] = 0.05
        }
        return buffer
    }
}

// MARK: - Fakes

private final class FakeMicrophoneAuthorizer: MicrophoneAuthorizing, @unchecked Sendable {
    private let lock = NSLock()
    private var state: MicrophoneAuthorizationState
    private var requests = 0
    private let suspendsRequest: Bool
    private var pendingRequest: CheckedContinuation<MicrophoneAuthorizationState, Never>?

    init(state: MicrophoneAuthorizationState, suspendsRequest: Bool = false) {
        self.state = state
        self.suspendsRequest = suspendsRequest
    }

    var requestCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return requests
    }

    var hasPendingRequest: Bool {
        lock.lock()
        defer { lock.unlock() }
        return pendingRequest != nil
    }

    func currentState() -> MicrophoneAuthorizationState {
        lock.lock()
        defer { lock.unlock() }
        return state
    }

    func requestAccess() async -> MicrophoneAuthorizationState {
        await withCheckedContinuation { continuation in
            lock.lock()
            requests += 1
            let shouldSuspend = suspendsRequest
            let result = state
            if shouldSuspend {
                pendingRequest = continuation
                lock.unlock()
            } else {
                lock.unlock()
                continuation.resume(returning: result)
            }
        }
    }

    func resumeRequest(with newState: MicrophoneAuthorizationState) {
        lock.lock()
        state = newState
        let continuation = pendingRequest
        pendingRequest = nil
        lock.unlock()
        continuation?.resume(returning: newState)
    }
}

private final class FakeMicrophoneEngine: MicrophoneCaptureEngine,
    MicrophoneConfigurationChangeMonitoring, @unchecked Sendable
{
    private let lock = NSLock()
    private var hardwareFormat: AVAudioFormat?
    private var tapHandler: (@Sendable (AVAudioPCMBuffer, AVAudioTime) -> Void)?
    private var retainedTapHandler: (@Sendable (AVAudioPCMBuffer, AVAudioTime) -> Void)?
    private var configurationHandler: (@Sendable () -> Void)?
    private var configurationHandlerHistory: [@Sendable () -> Void] = []
    private var running = false
    private var installs = 0
    private var removes = 0
    private var starts = 0
    private var stops = 0

    var installError: Error?
    var startError: Error?

    init(format: AVAudioFormat?) {
        hardwareFormat = format
    }

    var currentFormat: AVAudioFormat? {
        lock.lock()
        defer { lock.unlock() }
        return hardwareFormat
    }

    var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return running
    }

    var installCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return installs
    }

    var removeCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return removes
    }

    var startCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return starts
    }

    var stopCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return stops
    }

    var hasTap: Bool {
        lock.lock()
        defer { lock.unlock() }
        return tapHandler != nil
    }

    var hasConfigurationHandler: Bool {
        lock.lock()
        defer { lock.unlock() }
        return configurationHandler != nil
    }

    func installTap(
        format: AVAudioFormat,
        handler: @escaping @Sendable (AVAudioPCMBuffer, AVAudioTime) -> Void
    ) throws {
        lock.lock()
        installs += 1
        if let installError {
            lock.unlock()
            throw installError
        }
        tapHandler = handler
        lock.unlock()
    }

    func removeTap() {
        lock.lock()
        removes += 1
        retainedTapHandler = tapHandler
        tapHandler = nil
        lock.unlock()
    }

    func start() throws {
        lock.lock()
        starts += 1
        if let startError {
            lock.unlock()
            throw startError
        }
        running = true
        lock.unlock()
    }

    func stop() {
        lock.lock()
        stops += 1
        running = false
        lock.unlock()
    }

    func setConfigurationChangeHandler(_ handler: (@Sendable () -> Void)?) {
        lock.lock()
        configurationHandler = handler
        if let handler {
            configurationHandlerHistory.append(handler)
        }
        lock.unlock()
    }

    func emitConfigurationChange() {
        lock.lock()
        running = false
        let handler = configurationHandler
        lock.unlock()
        handler?()
    }

    func emitRetainedConfigurationChange(at index: Int) {
        lock.lock()
        let handler =
            index < configurationHandlerHistory.count
            ? configurationHandlerHistory[index] : nil
        lock.unlock()
        handler?()
    }

    func emitRetainedTap(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        let handler = retainedTapHandler
        lock.unlock()
        handler?(buffer, AVAudioTime(sampleTime: 0, atRate: 48_000))
    }

    func emitTap(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        let handler = tapHandler
        lock.unlock()
        handler?(buffer, AVAudioTime(sampleTime: 0, atRate: 48_000))
    }
}

private final class EngineFactoryProbe: @unchecked Sendable {
    private let lock = NSLock()
    private let engine: FakeMicrophoneEngine
    private var creations = 0

    init(engine: FakeMicrophoneEngine) {
        self.engine = engine
    }

    var creationCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return creations
    }

    func makeFactory()
        -> @Sendable () -> any MicrophoneCaptureEngine & MicrophoneConfigurationChangeMonitoring
    {
        { [self] in
            lock.lock()
            creations += 1
            lock.unlock()
            return engine
        }
    }
}
