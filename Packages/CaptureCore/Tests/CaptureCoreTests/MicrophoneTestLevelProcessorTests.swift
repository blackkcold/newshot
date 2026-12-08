import Foundation
import Testing

@testable import CaptureCore

struct MicrophoneTestLevelProcessorTests {
    private let processor = MicrophoneTestLevelProcessor()

    @Test func zeroGainPassesThrough() {
        let output = processor.process(rms: 0.1, peak: 0.2, gainDB: 0)

        #expect(abs(output.rms - 0.1) < 0.000_1)
        #expect(abs(output.peak - 0.2) < 0.000_1)
        #expect(!output.isLimiting)
    }

    @Test func sixDecibelsDoublesAmplitude() {
        let output = processor.process(rms: 0.1, peak: 0.1, gainDB: 6)

        #expect(abs(output.rms - 0.199_5) < 0.001)
        #expect(abs(output.peak - 0.199_5) < 0.001)
        #expect(!output.isLimiting)
    }

    @Test func twelveDecibelsQuadruples() {
        let output = processor.process(rms: 0.1, peak: 0.1, gainDB: 12)

        #expect(abs(output.rms - 0.398) < 0.001)
        #expect(abs(output.peak - 0.398) < 0.001)
        #expect(!output.isLimiting)
    }

    @Test func negativeGainAttenuates() {
        let output = processor.process(rms: 0.2, peak: 0.2, gainDB: -12)

        #expect(abs(output.rms - 0.050_2) < 0.001)
        #expect(abs(output.peak - 0.050_2) < 0.001)
        #expect(!output.isLimiting)
    }

    @Test func peakOverUnityFlagsLimitingAndClamps() {
        let output = processor.process(rms: 0.3, peak: 0.6, gainDB: 12)

        #expect(output.peak == 1)
        #expect(output.rms == 1)
        #expect(output.isLimiting)
    }

    @Test func gainIsClampedToMinus24Plus24() {
        let low = processor.process(rms: 0.5, peak: 0.5, gainDB: -100)
        let high = processor.process(rms: 0.01, peak: 0.01, gainDB: 100)

        #expect(abs(low.rms - 0.5 * 0.063_1) < 0.001)
        #expect(abs(high.rms - 0.158_5) < 0.001)
        #expect(!low.isLimiting)
        #expect(!high.isLimiting)
    }

    @Test func nonFiniteInputsBecomeZero() {
        let output = processor.process(rms: .nan, peak: .infinity, gainDB: .nan)

        #expect(output.rms == 0)
        #expect(output.peak == 0)
        #expect(!output.isLimiting)
    }
}
