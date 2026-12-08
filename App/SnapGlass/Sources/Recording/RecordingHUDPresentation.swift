import AVFoundation
import AudioToolbox
import CaptureCore
import Foundation

/// Value snapshot rendered by the audio recording HUD.
public struct RecordingHUDPresentation: Sendable, Equatable {
    /// Audio sources currently feeding the recording.
    public let mode: AudioSourceMode
    /// Elapsed recording time in seconds.
    public let duration: TimeInterval
    /// System-audio RMS level clamped to `0...1`.
    public let systemLevel: Float
    /// Microphone RMS level clamped to `0...1`.
    public let micLevel: Float
    /// Drawable system-audio meter reading; `.empty` before the first tick.
    public let systemMeter: AudioLevelMeter.Reading
    /// Drawable microphone meter reading; `.empty` before the first tick.
    public let micMeter: AudioLevelMeter.Reading
    /// Zero-based index of the segment currently receiving samples.
    public let segmentIndex: Int
    /// Count of segments that P3 has fully published.
    public let savedCount: Int
    /// Lifecycle phase the HUD is rendering.
    public let state: RecordingLifecycle
    /// Whether reduce-motion is on; suppresses level and pulse animations.
    public let reduceMotion: Bool
    /// Whether reduce-transparency is on; swaps the glass backdrop for an opaque one.
    public let reduceTransparency: Bool

    /// Creates a presentation snapshot, sanitizing the duration and levels.
    public init(
        mode: AudioSourceMode,
        duration: TimeInterval,
        systemLevel: Float,
        micLevel: Float,
        systemMeter: AudioLevelMeter.Reading = .empty,
        micMeter: AudioLevelMeter.Reading = .empty,
        segmentIndex: Int,
        savedCount: Int,
        state: RecordingLifecycle,
        reduceMotion: Bool = false,
        reduceTransparency: Bool = false
    ) {
        self.mode = mode
        self.duration = duration.isFinite ? max(0, duration) : 0
        self.systemLevel = Self.clampedLevel(systemLevel)
        self.micLevel = Self.clampedLevel(micLevel)
        self.systemMeter = systemMeter
        self.micMeter = micMeter
        self.segmentIndex = max(0, segmentIndex)
        self.savedCount = max(0, savedCount)
        self.state = state
        self.reduceMotion = reduceMotion
        self.reduceTransparency = reduceTransparency
    }

    func resolvingAccessibility(reduceMotion: Bool, reduceTransparency: Bool) -> Self {
        Self(
            mode: mode,
            duration: duration,
            systemLevel: systemLevel,
            micLevel: micLevel,
            systemMeter: systemMeter,
            micMeter: micMeter,
            segmentIndex: segmentIndex,
            savedCount: savedCount,
            state: state,
            reduceMotion: reduceMotion,
            reduceTransparency: reduceTransparency
        )
    }

    /// The localization key for the worst input level among the active sources.
    ///
    /// The most urgent state wins: limiter active, then high, then low, then
    /// normal. A presentation without audio sources, or whose active sources have
    /// not produced a sample yet, has no input-level status.
    var inputLevelKey: String? {
        let readings: [AudioLevelMeter.Reading]
        switch mode {
        case .system:
            readings = [systemMeter]
        case .microphone:
            readings = [micMeter]
        case .systemAndMicrophone:
            readings = [systemMeter, micMeter]
        case .none:
            return nil
        }
        guard readings.contains(where: { $0 != .empty }) else { return nil }
        if readings.contains(where: { $0.isLimiting }) { return "Input level: limiter active" }
        if readings.contains(where: { $0.isHot }) { return "Input level: high" }
        if readings.contains(where: { $0.isTooQuiet }) { return "Input level: low" }
        return "Input level: normal"
    }

    private static func clampedLevel(_ value: Float) -> Float {
        guard value.isFinite else { return 0 }
        return min(max(value, 0), 1)
    }
}

/// Plays every leased track in sync and reports when the preview has ended.
@MainActor
final class RecordingAudioPreviewPlayer {
    private var engine: AVAudioEngine?
    private var nodes: [AVAudioPlayerNode] = []
    private var files: [AVAudioFile] = []
    private var unfinishedTracks = 0
    private var onFinished: (() -> Void)?

    var isPlaying: Bool { engine != nil }

    func play(urls: [URL], onFinished: @escaping () -> Void) throws {
        stop()
        guard !urls.isEmpty else { throw RecordingPreviewError.notPreviewable }

        let engine = AVAudioEngine()
        var files: [AVAudioFile] = []
        var nodes: [AVAudioPlayerNode] = []
        for url in urls {
            let file = try AVAudioFile(forReading: url)
            let node = AVAudioPlayerNode()
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: file.processingFormat)
            node.scheduleFile(file, at: nil) { [weak self] in
                Task { @MainActor [weak self] in
                    self?.trackFinished()
                }
            }
            files.append(file)
            nodes.append(node)
        }

        try engine.start()
        self.engine = engine
        self.files = files
        self.nodes = nodes
        unfinishedTracks = nodes.count
        self.onFinished = onFinished

        let hostTime = AudioGetCurrentHostTime() + AVAudioTime.hostTime(forSeconds: 0.08)
        let startTime = AVAudioTime(hostTime: hostTime)
        nodes.forEach { $0.play(at: startTime) }
    }

    func stop() {
        let engine = self.engine
        let nodes = self.nodes
        self.engine = nil
        self.nodes = []
        files = []
        unfinishedTracks = 0
        onFinished = nil
        nodes.forEach { $0.stop() }
        engine?.stop()
    }

    private func trackFinished() {
        guard engine != nil else { return }
        unfinishedTracks -= 1
        guard unfinishedTracks == 0 else { return }
        let completion = onFinished
        stop()
        completion?()
    }
}
