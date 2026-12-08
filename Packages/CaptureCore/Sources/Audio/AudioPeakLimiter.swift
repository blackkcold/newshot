import Foundation

/// A sample-frame peak limiter with instantaneous attack and a linear release.
///
/// One ``update(peak:)`` call represents one sample frame (or one sample
/// interval), and the release is measured in calls at `sampleRate`: after
/// roughly `releaseSeconds * sampleRate` calls without a peak above unity, the
/// gain returns to 1. ``AudioMixPolicy`` calls it once per frame.
///
/// Callers that already own a block should still call this per frame, or scale
/// `releaseSeconds` by the block length. Calling it once per block would make
/// the release take `releaseSeconds` per block, which is unusably slow.
///
/// An over-range peak attacks instantly to target unity, but Float rounding can
/// leave the scaled sample a hair above unity. Apply ``clamp(_:)`` to the
/// limited samples (as ``AudioMixPolicy`` does) to guarantee an output within
/// `-1...1`. The math matches the limiter previously embedded in
/// ``AudioMixPolicy``.
public struct AudioPeakLimiter: Sendable, Equatable {
    private let releaseStep: Float

    /// The current gain, `0...1`.
    public private(set) var gain: Float = 1

    /// Whether the limiter is still recovering from attenuation.
    public var isAttenuating: Bool {
        gain < 1
    }

    /// Creates a limiter.
    ///
    /// - Parameters:
    ///   - sampleRate: Sample rate in hertz, clamped to `1...768_000`.
    ///   - releaseSeconds: Release duration in seconds, clamped to `0.01...1`;
    ///     non-finite values use the default of 0.25 seconds.
    public init(sampleRate: Int, releaseSeconds: Double = 0.25) {
        let safeRate = min(max(1, sampleRate), 768_000)
        let seconds =
            releaseSeconds.isFinite
            ? min(1.0, max(0.01, releaseSeconds))
            : 0.25
        let releaseFrames = max(1, Int(Double(safeRate) * seconds))
        self.releaseStep = 1 / Float(releaseFrames)
    }

    /// Applies one sample-frame peak and returns the gain for that frame.
    ///
    /// Each call advances the release by one step of
    /// `1 / (sampleRate * releaseSeconds)`, so a per-frame caller recovers in
    /// `releaseSeconds` of audio.
    ///
    /// - Parameter peak: Linear peak magnitude for one sample frame. Non-finite
    ///   values are treated as silence.
    /// - Returns: The gain to apply to that frame, `0...1`.
    public mutating func update(peak: Float) -> Float {
        let magnitude = peak.isFinite ? abs(peak) : 0
        if magnitude > 1 {
            gain = min(gain, 1 / magnitude)
        } else {
            gain = min(1, gain + releaseStep)
        }
        return gain
    }

    /// Clamps a sample to `-1...1`.
    ///
    /// - Parameter value: The sample to clamp.
    /// - Returns: The sample limited to unity magnitude.
    public static func clamp(_ value: Float) -> Float {
        min(1, max(-1, value))
    }
}
