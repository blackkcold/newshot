import Foundation

@testable import CaptureCore

/// Ring, input, and pump builders shared by the audio pump test suites.
struct AudioMixPumpTestSupport {
    let hostTicksPerSecond: UInt64 = 24_000_000
    let sampleRate = 48_000

    func clock() -> AudioSampleClock {
        AudioSampleClock(
            epochHostTime: 0,
            hostTicksPerSecond: hostTicksPerSecond,
            sampleRate: sampleRate
        )
    }

    func hostTime(forSample sample: Int64) -> UInt64 {
        UInt64(sample) * hostTicksPerSecond / UInt64(sampleRate)
    }

    func makeRing(
        role: RecordingTrackRole,
        format: AudioSourceFormat = AudioSourceFormat(sampleRate: 48_000, channelCount: 1),
        capacitySeconds: Double = 2.0
    ) throws -> AudioSourceRingBuffer {
        try AudioSourceRingBuffer(
            role: role,
            sampleRate: format.sampleRate,
            channelCount: format.channelCount,
            hostTicksPerSecond: hostTicksPerSecond,
            capacitySeconds: capacitySeconds
        )
    }

    func write(
        _ channels: [[Float]],
        to ring: AudioSourceRingBuffer,
        hostTime: UInt64 = 0
    ) {
        let frames = channels.first?.count ?? 0
        if channels.count == 1 {
            channels[0].withUnsafeBufferPointer { first in
                _ = ring.write(planar: [first], frameCount: frames, hostTime: hostTime)
            }
        } else {
            channels[0].withUnsafeBufferPointer { first in
                channels[1].withUnsafeBufferPointer { second in
                    _ = ring.write(planar: [first, second], frameCount: frames, hostTime: hostTime)
                }
            }
        }
    }

    func inputs(
        rings: [RecordingTrackRole: AudioSourceRingBuffer],
        formats: [RecordingTrackRole: AudioSourceFormat],
        active: Set<RecordingTrackRole>,
        everEnabled: Set<RecordingTrackRole>,
        generations: [RecordingTrackRole: UUID],
        boundary: Int64? = nil
    ) -> AudioPumpInputs {
        AudioPumpInputs(
            rings: rings,
            formatsByRole: formats,
            activeRoles: active,
            everEnabledRoles: everEnabled,
            generationIDs: generations,
            routeBoundarySample: boundary
        )
    }

    func constant(_ value: Float, frames: Int = 480, channels: Int = 1) -> [[Float]] {
        (0..<channels).map { _ in [Float](repeating: value, count: frames) }
    }

    func makePump(layout: AudioOutputLayout, microphoneGainDB: Float = 0) -> AudioMixPump {
        AudioMixPump(
            clock: clock(),
            policy: AudioMixPolicy(sampleRate: sampleRate),
            layout: layout,
            blockFrames: 480,
            microphoneGainDB: microphoneGainDB
        )
    }
}
