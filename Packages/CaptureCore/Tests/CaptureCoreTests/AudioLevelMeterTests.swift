import Foundation
import Testing

@testable import CaptureCore

struct AudioLevelMeterTests {
    private let step: TimeInterval = 0.1

    private func amplitude(decibels: Float) -> Float {
        Float(pow(10.0, Double(decibels) / 20.0))
    }

    private func tickTime(_ tick: Int) -> TimeInterval {
        Double(tick) * step
    }

    @discardableResult
    private func feed(
        _ meter: inout AudioLevelMeter,
        decibels: Float,
        peakDB: Float? = nil,
        limiting: Bool = false,
        from startTick: Int,
        to endTick: Int
    ) -> AudioLevelMeter.Reading {
        var reading = meter.reading
        for tick in startTick...endTick {
            reading = meter.update(
                rms: amplitude(decibels: decibels),
                peak: amplitude(decibels: peakDB ?? decibels),
                limiting: limiting,
                at: tickTime(tick)
            )
        }
        return reading
    }

    /// Deterministic linear congruential generator so the random-sequence tests are reproducible.
    private struct SeededGenerator {
        private var state: UInt64

        init(seed: UInt64) {
            self.state = seed
        }

        mutating func nextUnit() -> Float {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Float(state >> 40) / Float(1 << 24)
        }

        mutating func nextDecibels() -> Float {
            -80 + nextUnit() * 80
        }
    }

    @Test func initialReadingIsCentered() {
        let meter = AudioLevelMeter()

        #expect(meter.reading == .empty)
        #expect(abs(meter.reading.threshold - 0.5) < 0.000_1)
        #expect(meter.reading.level == 0)
        #expect(abs(meter.scaleLowDB - -52) < 0.000_1)
        #expect(abs(meter.scaleHighDB - -28) < 0.000_1)
        #expect(!meter.reading.isTooQuiet)
        #expect(!meter.reading.isHot)
        #expect(!meter.reading.isLimiting)
    }

    @Test func readingInitializerClampsOutOfRangePositions() {
        let reading = AudioLevelMeter.Reading(
            level: 2,
            peak: -1,
            rangeStart: .nan,
            rangeEnd: 1.5,
            threshold: -3,
            hot: 4,
            isTooQuiet: false,
            isHot: false,
            isLimiting: false
        )

        #expect(reading.level == 1)
        #expect(reading.peak == 0)
        #expect(reading.rangeStart == 0)
        #expect(reading.rangeEnd == 1)
        #expect(reading.threshold == 0)
        #expect(reading.hot == 1)
        #expect((0...1).contains(reading.level))
        #expect((0...1).contains(reading.peak))
        #expect((0...1).contains(reading.rangeStart))
        #expect((0...1).contains(reading.rangeEnd))
        #expect((0...1).contains(reading.threshold))
        #expect((0...1).contains(reading.hot))
    }

    @Test func quietInputStaysLeftOfThresholdAndFlagsTooQuiet() {
        var meter = AudioLevelMeter()
        let reading = feed(&meter, decibels: -55, from: 0, to: 30)

        #expect(reading.isTooQuiet)
        #expect(reading.level < reading.threshold)
        #expect(reading.threshold >= 0.25)
        #expect(reading.threshold <= 0.6)
    }

    @Test func normalSpeechMovementIsVisible() {
        var meter = AudioLevelMeter()
        var levels: [Float] = []

        for tick in 0...4 {
            levels.append(feed(&meter, decibels: -50, from: tick, to: tick).level)
        }
        for tick in 5...9 {
            levels.append(feed(&meter, decibels: -30, from: tick, to: tick).level)
        }
        for tick in 10...14 {
            levels.append(feed(&meter, decibels: -45, from: tick, to: tick).level)
        }
        for tick in 15...19 {
            levels.append(feed(&meter, decibels: -25, from: tick, to: tick).level)
        }

        let highest = levels.max() ?? 0
        let lowest = levels.min() ?? 0
        #expect(highest - lowest > 0.2)
    }

    @Test func thresholdStaysInReadableBand() {
        var meter = AudioLevelMeter()
        var generator = SeededGenerator(seed: 0xA11CE)

        for tick in 0..<200 {
            let decibels = generator.nextDecibels()
            let reading = meter.update(
                rms: amplitude(decibels: decibels),
                peak: amplitude(decibels: decibels),
                limiting: false,
                at: tickTime(tick)
            )
            #expect(reading.level.isFinite)
            #expect(reading.peak.isFinite)
            #expect(reading.rangeStart.isFinite)
            #expect(reading.rangeEnd.isFinite)
            #expect(reading.threshold.isFinite)
            #expect(reading.hot.isFinite)
            #expect(reading.rangeStart <= reading.rangeEnd)
            if tick >= 10 {
                #expect(reading.threshold >= 0.25)
                #expect(reading.threshold <= 0.6)
            }
        }
    }

    @Test func fullScalePeakKeepsThresholdAtQuarterFloor() {
        var meter = AudioLevelMeter()
        _ = feed(&meter, decibels: -48, peakDB: 0, from: 0, to: 30)

        // RMS -48 keeps `windowMin - 6` above `(4T - 3) / 3`, so the
        // quarter-position term controls the low end. Float32 lands on
        // 0.24999999 without the displayed-position clamp.
        #expect(abs(meter.scaleHighDB - 3) < 0.000_1)
        #expect(abs(meter.scaleLowDB - Float(-163.0 / 3.0)) < 0.01)
        #expect(meter.reading.threshold >= 0.25)
        #expect(meter.reading.threshold < 0.250_1)
        #expect(meter.reading.threshold <= 0.6)
    }

    @Test func rangeTracksWindowMinimumAndMaximum() {
        var meter = AudioLevelMeter()
        _ = feed(&meter, decibels: -50, from: 0, to: 4)
        let reading = feed(&meter, decibels: -20, from: 5, to: 9)

        let span = meter.scaleHighDB - meter.scaleLowDB
        let expectedStart = (-50 - meter.scaleLowDB) / span
        let expectedEnd = (-20 - meter.scaleLowDB) / span

        #expect(reading.rangeStart < reading.rangeEnd)
        #expect(abs(reading.rangeStart - expectedStart) < 0.01)
        #expect(abs(reading.rangeEnd - expectedEnd) < 0.01)

        let quiet = feed(&meter, decibels: -60, from: 10, to: 10)
        #expect(quiet.rangeStart == 0)
        #expect(quiet.rangeStart <= quiet.rangeEnd)

        let loud = feed(&meter, decibels: -10, peakDB: -10, from: 11, to: 11)
        #expect(loud.rangeEnd == 1)
        #expect(loud.rangeStart <= loud.rangeEnd)
    }

    @Test func windowEvictsSamplesOlderThanFourSeconds() {
        var meter = AudioLevelMeter()
        _ = meter.update(
            rms: amplitude(decibels: -40),
            peak: 1,
            limiting: false,
            at: 0
        )
        _ = feed(&meter, decibels: -60, peakDB: -60, from: 1, to: 46)

        // The +0 dBFS peak is older than 4 s, so the ceiling target falls back
        // to the quiet floor and the scale starts slewing down.
        #expect(meter.scaleHighDB < -5)
        #expect(!meter.reading.isHot)
    }

    @Test func hugeTimeGapClampsElapsedTimeAtHalfASecond() {
        var meter = AudioLevelMeter()
        _ = feed(&meter, decibels: -40, peakDB: 0, limiting: true, from: 0, to: 13)
        #expect(abs(meter.scaleHighDB - 3) < 0.001)

        let reading = meter.update(
            rms: amplitude(decibels: -60),
            peak: amplitude(decibels: -60),
            limiting: false,
            at: 10
        )

        // Elapsed time is clamped to 0.5 s, so the ceiling falls 12.5 dB and
        // the held peak decays 12 dB instead of jumping by 8.7 s worth.
        #expect(abs(meter.scaleHighDB - -9.5) < 0.01)
        #expect(reading.isLimiting == false)
        #expect(reading.peak > 0.5)
        #expect(reading.level.isFinite)
    }

    @Test func scaleSlewIsBoundedAfterSuddenFullScalePeak() {
        var meter = AudioLevelMeter()
        _ = feed(&meter, decibels: -60, from: 0, to: 4)
        let highBefore = meter.scaleHighDB
        let lowBefore = meter.scaleLowDB

        _ = meter.update(
            rms: amplitude(decibels: -40),
            peak: 1,
            limiting: false,
            at: 0.5
        )

        #expect(meter.scaleHighDB > highBefore)
        #expect(meter.scaleHighDB - highBefore <= 2.5 + 0.000_1)
        #expect(abs(meter.scaleLowDB - lowBefore) <= 2.5 + 0.000_1)
    }

    @Test func minimumScaleSpanIsTwentyFourDecibels() {
        var meter = AudioLevelMeter()
        var generator = SeededGenerator(seed: 0xBEEF)

        for tick in 0..<200 {
            let decibels = generator.nextDecibels()
            _ = meter.update(
                rms: amplitude(decibels: decibels),
                peak: amplitude(decibels: decibels),
                limiting: false,
                at: tickTime(tick)
            )
            if tick >= 10 {
                #expect(meter.scaleHighDB - meter.scaleLowDB >= 24 - 0.01)
            }
        }
    }

    @Test func loudPeakExpandsTheCeiling() {
        var meter = AudioLevelMeter()
        _ = feed(&meter, decibels: -40, peakDB: -3, from: 0, to: 40)

        #expect(meter.scaleHighDB > -10)
    }

    @Test func tooQuietUsesHysteresis() {
        var meter = AudioLevelMeter()

        let quiet = feed(&meter, decibels: -50, from: 0, to: 15)
        #expect(!quiet.isTooQuiet)

        let entered = feed(&meter, decibels: -50, from: 16, to: 21)
        #expect(entered.isTooQuiet)

        let hysteresisBand = feed(&meter, decibels: -38, from: 22, to: 23)
        #expect(hysteresisBand.isTooQuiet)

        let exited = feed(&meter, decibels: -30, from: 24, to: 29)
        #expect(!exited.isTooQuiet)
    }

    @Test func peakHoldHoldsThenDecays() {
        var meter = AudioLevelMeter()
        let initial = meter.update(
            rms: amplitude(decibels: -60),
            peak: amplitude(decibels: -6),
            limiting: false,
            at: 0
        )

        var halfSecond = initial
        var threeSeconds = initial
        for tick in 1...30 {
            let reading = feed(&meter, decibels: -60, peakDB: -60, from: tick, to: tick)
            if tick == 5 {
                halfSecond = reading
            }
            if tick == 30 {
                threeSeconds = reading
            }
        }

        #expect(halfSecond.peak > 0.8)
        #expect(threeSeconds.peak < halfSecond.peak - 0.2)
    }

    @Test func limitingHoldLastsEightHundredMilliseconds() {
        var meter = AudioLevelMeter()
        let initial = meter.update(
            rms: amplitude(decibels: -30),
            peak: amplitude(decibels: -12),
            limiting: true,
            at: 0
        )
        #expect(initial.isLimiting)

        let halfSecond = feed(&meter, decibels: -30, from: 1, to: 5)
        #expect(halfSecond.isLimiting)

        let later = feed(&meter, decibels: -30, from: 6, to: 9)
        #expect(!later.isLimiting)
    }

    @Test func hotZoneTracksAbsoluteHeadroom() {
        var highScaleMeter = AudioLevelMeter()
        let highScale = feed(&highScaleMeter, decibels: -40, peakDB: 0, from: 0, to: 30)
        #expect(abs(highScale.hot - 0.89) < 0.02)

        var lowScaleMeter = AudioLevelMeter()
        let lowScale = feed(&lowScaleMeter, decibels: -40, peakDB: -19, from: 0, to: 20)
        #expect(lowScale.hot == 1)
    }

    @Test func nonFiniteInputsStayFinite() {
        var meter = AudioLevelMeter()
        let inputs: [(Float, Float)] = [
            (.nan, .nan),
            (.infinity, .infinity),
            (-.infinity, 1),
            (-5, -5),
            (0, 0),
            (1e30, 1e30),
        ]

        for (index, input) in inputs.enumerated() {
            let reading = meter.update(
                rms: input.0,
                peak: input.1,
                limiting: false,
                at: tickTime(index)
            )
            #expect(reading.level.isFinite)
            #expect(reading.peak.isFinite)
            #expect(reading.rangeStart.isFinite)
            #expect(reading.rangeEnd.isFinite)
            #expect(reading.threshold.isFinite)
            #expect(reading.hot.isFinite)
            #expect(reading.level >= 0 && reading.level <= 1)
            #expect(reading.peak >= 0 && reading.peak <= 1)
            #expect(reading.rangeStart >= 0 && reading.rangeStart <= 1)
            #expect(reading.rangeEnd >= 0 && reading.rangeEnd <= 1)
            #expect(reading.threshold >= 0 && reading.threshold <= 1)
            #expect(reading.hot >= 0 && reading.hot <= 1)
        }
    }

    @Test func resetRestoresEmpty() {
        var meter = AudioLevelMeter()
        _ = feed(&meter, decibels: -20, peakDB: -3, limiting: true, from: 0, to: 20)

        meter.reset()

        #expect(meter.reading == .empty)
        #expect(abs(meter.scaleLowDB - -52) < 0.000_1)
        #expect(abs(meter.scaleHighDB - -28) < 0.000_1)
    }

    @Test func backwardsTimeDoesNotCrash() {
        var meter = AudioLevelMeter()
        _ = meter.update(
            rms: amplitude(decibels: -20),
            peak: amplitude(decibels: -3),
            limiting: true,
            at: 5
        )

        let reading = meter.update(
            rms: amplitude(decibels: -45),
            peak: amplitude(decibels: -20),
            limiting: false,
            at: 1
        )

        #expect(reading.level.isFinite)
        #expect(reading.threshold >= 0.25)
        #expect(reading.threshold <= 0.6)
    }
}
