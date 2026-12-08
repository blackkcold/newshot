import Foundation

/// Pure gain and limiting logic for the microphone test preview.
///
/// The preview reuses the recording limiter threshold: the gain is applied to
/// both RMS and peak, values are clamped to `0...1`, and `isLimiting` reports
/// whether the gained peak crossed unity before clamping.
///
/// This preview clamps gain to `-24...24` dB. The preferences UI intentionally
/// exposes the narrower recording range of `-12...+24` dB.
public struct MicrophoneTestLevelProcessor: Sendable {
    /// One processed preview tick.
    public struct Output: Sendable, Equatable {
        /// Gained RMS, clamped to `0...1`.
        public let rms: Float
        /// Gained peak, clamped to `0...1`.
        public let peak: Float
        /// Whether the gained peak exceeded unity.
        public let isLimiting: Bool

        /// Creates a preview output.
        ///
        /// - Parameters:
        ///   - rms: Gained RMS, clamped to `0...1`.
        ///   - peak: Gained peak, clamped to `0...1`.
        ///   - isLimiting: Whether the gained peak exceeded unity.
        public init(rms: Float, peak: Float, isLimiting: Bool) {
            self.rms = rms
            self.peak = peak
            self.isLimiting = isLimiting
        }
    }

    /// Creates a preview processor.
    public init() {}

    /// Applies a preview gain and reports the resulting levels.
    ///
    /// - Parameters:
    ///   - rms: Linear RMS before gain.
    ///   - peak: Linear peak before gain.
    ///   - gainDB: Preview gain in decibels, clamped to `-24...24`.
    ///     Non-finite gains use 0 dB.
    /// - Returns: The gained levels and limiting flag.
    public func process(rms: Float, peak: Float, gainDB: Float) -> Output {
        let decibels = gainDB.isFinite ? min(24, max(-24, gainDB)) : 0
        let linear = Float(pow(10.0, Double(decibels) / 20.0))
        let sanitizedRMS = rms.isFinite ? max(0, rms) : 0
        let sanitizedPeak = peak.isFinite ? max(0, peak) : 0
        let amplifiedPeak = sanitizedPeak * linear

        return Output(
            rms: min(1, sanitizedRMS * linear),
            peak: min(1, amplifiedPeak),
            isLimiting: amplifiedPeak > 1
        )
    }
}
