import Foundation
import Testing

@testable import CaptureCore

struct AudioPeakLimiterTests {
    @Test func initialGainIsUnity() {
        let limiter = AudioPeakLimiter(sampleRate: 48_000)

        #expect(limiter.gain == 1)
        #expect(!limiter.isAttenuating)
    }

    @Test func overRangePeakAttacksInstantly() {
        var limiter = AudioPeakLimiter(sampleRate: 48_000)

        let gain = limiter.update(peak: 1.5)
        let output = AudioPeakLimiter.clamp(1.5 * gain)

        #expect(abs(gain - 2.0 / 3.0) < 0.000_1)
        #expect(output <= 1)
        #expect(limiter.isAttenuating)
    }

    @Test func releaseRecoversOverQuarterSecond() {
        var limiter = AudioPeakLimiter(sampleRate: 48_000)
        _ = limiter.update(peak: 1.5)

        for _ in 0..<12_000 {
            _ = limiter.update(peak: 0)
        }

        #expect(abs(limiter.gain - 1) < 0.000_1)
        #expect(!limiter.isAttenuating)
    }

    @Test func attenuationPersistsAcrossChunks() {
        var limiter = AudioPeakLimiter(sampleRate: 48_000)
        _ = limiter.update(peak: 1.5)

        let gain = limiter.update(peak: 0.1)
        let output = AudioPeakLimiter.clamp(0.1 * gain)

        #expect(gain < 1)
        #expect(output < 0.1)
    }

    @Test func nonFinitePeakIsIgnored() {
        var limiter = AudioPeakLimiter(sampleRate: 48_000)
        _ = limiter.update(peak: 1.5)
        let attenuated = limiter.gain

        let gain = limiter.update(peak: .nan)

        #expect(gain.isFinite)
        #expect(gain >= attenuated)
        #expect(gain <= 1)
    }

    @Test func invalidSampleRateDoesNotDivideByZero() {
        var limiter = AudioPeakLimiter(sampleRate: 0)

        let attacked = limiter.update(peak: 2)
        let released = limiter.update(peak: 0.5)

        #expect(attacked.isFinite)
        #expect(released.isFinite)
        #expect(attacked == 0.5)
        #expect(released > attacked)
    }

    @Test func clampBoundsToUnity() {
        #expect(AudioPeakLimiter.clamp(2) == 1)
        #expect(AudioPeakLimiter.clamp(-2) == -1)
        #expect(AudioPeakLimiter.clamp(0.25) == 0.25)
        #expect(AudioPeakLimiter.clamp(-0.25) == -0.25)
    }
}
