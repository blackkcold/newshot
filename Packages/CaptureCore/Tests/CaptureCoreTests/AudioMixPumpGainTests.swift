import Foundation
import Testing

@testable import CaptureCore

struct AudioMixPumpGainTests {
    private let support = AudioMixPumpTestSupport()

    @Test func microphoneGainRaisesSecondTickLevel() throws {
        let microphone = try support.makeRing(role: .microphone)
        support.write(support.constant(0.1, frames: 960), to: microphone)
        let pump = support.makePump(layout: .mixed, microphoneGainDB: 12)
        pump.start()
        try pump.updateInputs(
            support.inputs(
                rings: [.microphone: microphone],
                formats: [.microphone: AudioSourceFormat(sampleRate: 48_000, channelCount: 1)],
                active: [.microphone],
                everEnabled: [.microphone],
                generations: [.microphone: UUID()]
            )
        )

        let first = try #require(try pump.nextTick(for: support.hostTime(forSample: 480)))
        #expect(first.micLevel.isFinite)
        #expect(first.micPeak.isFinite)

        let second = try #require(try pump.nextTick(for: support.hostTime(forSample: 960)))
        // +12 dB is about ×3.981; the 8 ms (384-frame) ramp is complete by tick 2.
        #expect(abs(second.micLevel - 0.398) < 0.01)
        #expect(abs(second.micPeak - 0.398) < 0.01)
        #expect(second.micLimiting == false)
        #expect(second.systemLevel == 0)
        #expect(second.systemPeak == 0)
        #expect(second.systemLimiting == false)
    }

    @Test func microphoneGainAttenuates() throws {
        let microphone = try support.makeRing(role: .microphone)
        support.write(support.constant(0.1, frames: 960), to: microphone)
        let pump = support.makePump(layout: .mixed, microphoneGainDB: -12)
        pump.start()
        try pump.updateInputs(
            support.inputs(
                rings: [.microphone: microphone],
                formats: [.microphone: AudioSourceFormat(sampleRate: 48_000, channelCount: 1)],
                active: [.microphone],
                everEnabled: [.microphone],
                generations: [.microphone: UUID()]
            )
        )
        _ = try #require(try pump.nextTick(for: support.hostTime(forSample: 480)))

        let second = try #require(try pump.nextTick(for: support.hostTime(forSample: 960)))
        // −12 dB is about ×0.2512; the ramp has settled by tick 2.
        #expect(abs(second.micLevel - 0.0251) < 0.005)
        #expect(abs(second.micPeak - 0.0251) < 0.005)
        #expect(second.micLimiting == false)
    }

    @Test func microphoneGainAtMaximumClampLimitsOverUnityInput() throws {
        let microphone = try support.makeRing(role: .microphone)
        support.write(support.constant(1, frames: 960), to: microphone)
        // 100 dB is clamped to the documented +24 dB ceiling; over-unity input
        // still has to leave the separate microphone track within ±1.
        let pump = support.makePump(layout: .separateTracks, microphoneGainDB: 100)
        pump.start()
        try pump.updateInputs(
            support.inputs(
                rings: [.microphone: microphone],
                formats: [.microphone: AudioSourceFormat(sampleRate: 48_000, channelCount: 1)],
                active: [.microphone],
                everEnabled: [.microphone],
                generations: [.microphone: UUID()]
            )
        )
        _ = try #require(try pump.nextTick(for: support.hostTime(forSample: 480)))

        let second = try #require(try pump.nextTick(for: support.hostTime(forSample: 960)))
        #expect(abs(second.micPeak - 1) < 0.001)
        #expect(second.micLimiting)
        let microphoneBlock = try #require(second.blocks[.microphone])
        #expect(microphoneBlock.channels.allSatisfy { $0.allSatisfy { abs($0) <= 1 } })
    }

    @Test func microphoneGainAtMinimumClampAttenuates() throws {
        let microphone = try support.makeRing(role: .microphone)
        support.write(support.constant(0.5, frames: 960), to: microphone)
        // −100 dB is clamped to the documented −24 dB floor (gain ×0.0631).
        let pump = support.makePump(layout: .separateTracks, microphoneGainDB: -100)
        pump.start()
        try pump.updateInputs(
            support.inputs(
                rings: [.microphone: microphone],
                formats: [.microphone: AudioSourceFormat(sampleRate: 48_000, channelCount: 1)],
                active: [.microphone],
                everEnabled: [.microphone],
                generations: [.microphone: UUID()]
            )
        )
        _ = try #require(try pump.nextTick(for: support.hostTime(forSample: 480)))

        let second = try #require(try pump.nextTick(for: support.hostTime(forSample: 960)))
        // 0.5 × 10^(−24/20) ≈ 0.0315; the ramp has settled by tick 2.
        #expect(abs(second.micLevel - 0.0315) < 0.005)
        #expect(abs(second.micPeak - 0.0315) < 0.005)
        #expect(second.micLimiting == false)
    }

    @Test func microphoneGainAboveTheCeilingStillUsesTwentyFourDecibels() throws {
        let microphone = try support.makeRing(role: .microphone)
        support.write(support.constant(0.01, frames: 960), to: microphone)
        // A sub-unity input proves the clamp itself: +100 dB would reach
        // 0.01 × 100_000 and limit, while the +24 dB ceiling lands at ×15.85.
        let pump = support.makePump(layout: .separateTracks, microphoneGainDB: 100)
        pump.start()
        try pump.updateInputs(
            support.inputs(
                rings: [.microphone: microphone],
                formats: [.microphone: AudioSourceFormat(sampleRate: 48_000, channelCount: 1)],
                active: [.microphone],
                everEnabled: [.microphone],
                generations: [.microphone: UUID()]
            )
        )
        _ = try #require(try pump.nextTick(for: support.hostTime(forSample: 480)))

        let second = try #require(try pump.nextTick(for: support.hostTime(forSample: 960)))
        // 0.01 × 10^(+24/20) ≈ 0.1585; the ramp has settled by tick 2.
        #expect(abs(second.micLevel - 0.1585) < 0.005)
        #expect(abs(second.micPeak - 0.1585) < 0.005)
        #expect(second.micLimiting == false)
    }

    @Test func systemRoleLimiterReportsOverUnity() throws {
        let system = try support.makeRing(role: .system)
        support.write(support.constant(1.5, frames: 960), to: system)
        let pump = support.makePump(layout: .mixed, microphoneGainDB: 0)
        pump.start()
        try pump.updateInputs(
            support.inputs(
                rings: [.system: system],
                formats: [.system: AudioSourceFormat(sampleRate: 48_000, channelCount: 1)],
                active: [.system],
                everEnabled: [.system],
                generations: [.system: UUID()]
            )
        )
        _ = try #require(try pump.nextTick(for: support.hostTime(forSample: 480)))

        let second = try #require(try pump.nextTick(for: support.hostTime(forSample: 960)))
        #expect(abs(second.systemPeak - 1) < 0.001)
        #expect(second.systemLimiting)
        let mixed = try #require(second.blocks[.mixed])
        #expect(mixed.channels.allSatisfy { $0.allSatisfy { abs($0) <= 1 } })
    }

    @Test func gainOverUnityEngagesLimiterAndReportsIt() throws {
        let microphone = try support.makeRing(role: .microphone)
        support.write(support.constant(0.6, frames: 960), to: microphone)
        let pump = support.makePump(layout: .mixed, microphoneGainDB: 12)
        pump.start()
        try pump.updateInputs(
            support.inputs(
                rings: [.microphone: microphone],
                formats: [.microphone: AudioSourceFormat(sampleRate: 48_000, channelCount: 1)],
                active: [.microphone],
                everEnabled: [.microphone],
                generations: [.microphone: UUID()]
            )
        )
        _ = try #require(try pump.nextTick(for: support.hostTime(forSample: 480)))

        let second = try #require(try pump.nextTick(for: support.hostTime(forSample: 960)))
        #expect(abs(second.micPeak - 1) < 0.01)
        #expect(second.micLimiting)
        let mixed = try #require(second.blocks[.mixed])
        #expect(mixed.channels.allSatisfy { $0.allSatisfy { abs($0) <= 1 } })
    }

    @Test func limiterReleasePersistsAcrossTicks() throws {
        let microphone = try support.makeRing(role: .microphone)
        support.write(support.constant(1.5), to: microphone, hostTime: 0)
        let pump = support.makePump(layout: .mixed, microphoneGainDB: 12)
        pump.start()
        try pump.updateInputs(
            support.inputs(
                rings: [.microphone: microphone],
                formats: [.microphone: AudioSourceFormat(sampleRate: 48_000, channelCount: 1)],
                active: [.microphone],
                everEnabled: [.microphone],
                generations: [.microphone: UUID()]
            )
        )
        let first = try #require(try pump.nextTick(for: support.hostTime(forSample: 480)))
        #expect(first.micLimiting)

        support.write(
            support.constant(0.5),
            to: microphone,
            hostTime: support.hostTime(forSample: 480)
        )
        let second = try #require(try pump.nextTick(for: support.hostTime(forSample: 960)))

        // The 250 ms release has only recovered a fraction of the tick-1 attenuation,
        // so the second tick stays well below the 0.5 input.
        #expect(second.micPeak < 0.5)
        #expect(second.micLimiting)
    }

    @Test func gainAppliesToMicrophoneOnly() throws {
        let system = try support.makeRing(role: .system)
        let microphone = try support.makeRing(role: .microphone)
        support.write(support.constant(0.1, frames: 960), to: system)
        support.write(support.constant(0.1, frames: 960), to: microphone)
        let pump = support.makePump(layout: .separateTracks, microphoneGainDB: 12)
        pump.start()
        try pump.updateInputs(
            support.inputs(
                rings: [.system: system, .microphone: microphone],
                formats: [
                    .system: AudioSourceFormat(sampleRate: 48_000, channelCount: 1),
                    .microphone: AudioSourceFormat(sampleRate: 48_000, channelCount: 1),
                ],
                active: [.system, .microphone],
                everEnabled: [.system, .microphone],
                generations: [.system: UUID(), .microphone: UUID()]
            )
        )
        _ = try #require(try pump.nextTick(for: support.hostTime(forSample: 480)))

        let second = try #require(try pump.nextTick(for: support.hostTime(forSample: 960)))
        #expect(abs(second.systemLevel - 0.1) < 0.01)
        #expect(abs(second.systemPeak - 0.1) < 0.01)
        #expect(abs(second.micLevel - 0.398) < 0.01)
        #expect(abs(second.micPeak - 0.398) < 0.01)
        #expect(second.systemLimiting == false)
    }

    @Test func inactiveMicrophoneReportsZeroPeakAndNoLimiting() throws {
        let system = try support.makeRing(role: .system)
        let microphone = try support.makeRing(role: .microphone)
        support.write(support.constant(0.2, frames: 960), to: system)
        support.write(support.constant(0.6), to: microphone, hostTime: 0)
        let pump = support.makePump(layout: .separateTracks, microphoneGainDB: 12)
        pump.start()
        let systemID = UUID()
        try pump.updateInputs(
            support.inputs(
                rings: [.system: system, .microphone: microphone],
                formats: [
                    .system: AudioSourceFormat(sampleRate: 48_000, channelCount: 1),
                    .microphone: AudioSourceFormat(sampleRate: 48_000, channelCount: 1),
                ],
                active: [.system, .microphone],
                everEnabled: [.system, .microphone],
                generations: [.system: systemID, .microphone: UUID()]
            )
        )
        let first = try #require(try pump.nextTick(for: support.hostTime(forSample: 480)))
        #expect(first.micLimiting)

        // The microphone stays ever-enabled, so its track is still emitted as silence.
        try pump.updateInputs(
            support.inputs(
                rings: [.system: system],
                formats: [.system: AudioSourceFormat(sampleRate: 48_000, channelCount: 1)],
                active: [.system],
                everEnabled: [.system, .microphone],
                generations: [.system: systemID]
            )
        )
        support.write(
            support.constant(0.2),
            to: system,
            hostTime: support.hostTime(forSample: 480)
        )
        let second = try #require(try pump.nextTick(for: support.hostTime(forSample: 960)))

        let microphoneBlock = try #require(second.blocks[.microphone])
        #expect(microphoneBlock.isSilence)
        #expect(second.micPeak == 0)
        #expect(second.micLimiting == false)
        #expect(abs(second.systemPeak - 0.2) < 0.01)
    }

    @Test func mixedLayoutNeverExceedsUnity() throws {
        let system = try support.makeRing(role: .system)
        let microphone = try support.makeRing(role: .microphone)
        support.write(support.constant(0.9, frames: 960), to: system)
        support.write(support.constant(0.9, frames: 960), to: microphone)
        let pump = support.makePump(layout: .mixed, microphoneGainDB: 12)
        pump.start()
        try pump.updateInputs(
            support.inputs(
                rings: [.system: system, .microphone: microphone],
                formats: [
                    .system: AudioSourceFormat(sampleRate: 48_000, channelCount: 1),
                    .microphone: AudioSourceFormat(sampleRate: 48_000, channelCount: 1),
                ],
                active: [.system, .microphone],
                everEnabled: [.system, .microphone],
                generations: [.system: UUID(), .microphone: UUID()]
            )
        )
        _ = try #require(try pump.nextTick(for: support.hostTime(forSample: 480)))

        let second = try #require(try pump.nextTick(for: support.hostTime(forSample: 960)))
        #expect(second.micLimiting)
        let mixed = try #require(second.blocks[.mixed])
        #expect(mixed.channels.allSatisfy { $0.allSatisfy { abs($0) <= 1 } })
    }

    @Test func peaksAreFiniteAndClamped() throws {
        let system = try support.makeRing(role: .system)
        var samples = [Float](repeating: 0.25, count: 480)
        samples[0] = .infinity
        samples[1] = -.infinity
        samples[2] = .nan
        samples[3] = 4
        samples[4] = -4
        support.write([samples], to: system)
        let pump = support.makePump(layout: .mixed)
        pump.start()
        try pump.updateInputs(
            support.inputs(
                rings: [.system: system],
                formats: [.system: AudioSourceFormat(sampleRate: 48_000, channelCount: 1)],
                active: [.system],
                everEnabled: [.system],
                generations: [.system: UUID()]
            )
        )

        let tick = try #require(try pump.nextTick(for: support.hostTime(forSample: 480)))
        #expect(tick.systemPeak.isFinite)
        #expect(tick.micPeak.isFinite)
        #expect(tick.systemLevel.isFinite)
        #expect(tick.micLevel.isFinite)
        #expect((0...1).contains(tick.systemPeak))
        #expect((0...1).contains(tick.micPeak))
        #expect((0...1).contains(tick.systemLevel))
        #expect((0...1).contains(tick.micLevel))
    }
}
