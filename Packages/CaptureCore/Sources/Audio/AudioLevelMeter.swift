import Foundation

/// A pure model that turns 10 Hz RMS and peak samples into drawable meter readings.
///
/// The model keeps a four-second rolling window, a dynamic decibel range with at
/// least 24 dB of span, hysteretic "too quiet" detection, peak hold, and a short
/// limiting hold. Every position in a ``Reading`` is clamped to `0...1`, so a
/// view can draw values without further mapping.
public struct AudioLevelMeter: Sendable, Equatable {
    /// A drawable snapshot of the meter at one tick.
    public struct Reading: Sendable, Equatable {
        /// Current level position, `0...1`.
        public let level: Float
        /// Held peak position, `0...1`.
        public let peak: Float
        /// Position of the recent RMS minimum, `0...1`.
        public let rangeStart: Float
        /// Position of the recent RMS maximum, `0...1`.
        public let rangeEnd: Float
        /// Position of the suggested quiet threshold, `0...1`.
        public let threshold: Float
        /// Position of the `-3 dBFS` boundary where the hot zone starts, `0...1`.
        public let hot: Float
        /// Whether the smoothed level stayed below the quiet threshold long enough.
        public let isTooQuiet: Bool
        /// Whether the window peak entered the hot zone.
        public let isHot: Bool
        /// Whether the limiter engaged within the last 0.8 seconds.
        public let isLimiting: Bool

        /// A centered reading used before any samples arrive.
        public static let empty = Reading(
            level: 0,
            peak: 0,
            rangeStart: 0,
            rangeEnd: 0,
            threshold: 0.5,
            hot: 1,
            isTooQuiet: false,
            isHot: false,
            isLimiting: false
        )

        /// Creates a reading.
        ///
        /// - Parameters:
        ///   - level: Current level position, `0...1`.
        ///   - peak: Held peak position, `0...1`.
        ///   - rangeStart: Recent RMS minimum position, `0...1`.
        ///   - rangeEnd: Recent RMS maximum position, `0...1`.
        ///   - threshold: Quiet threshold position, `0...1`.
        ///   - hot: Hot-zone boundary position, `0...1`.
        ///   - isTooQuiet: Whether the input is too quiet.
        ///   - isHot: Whether the window peak entered the hot zone.
        ///   - isLimiting: Whether the limiter engaged recently.
        public init(
            level: Float,
            peak: Float,
            rangeStart: Float,
            rangeEnd: Float,
            threshold: Float,
            hot: Float,
            isTooQuiet: Bool,
            isHot: Bool,
            isLimiting: Bool
        ) {
            self.level = Self.clampedPosition(level)
            self.peak = Self.clampedPosition(peak)
            self.rangeStart = Self.clampedPosition(rangeStart)
            self.rangeEnd = Self.clampedPosition(rangeEnd)
            self.threshold = Self.clampedPosition(threshold)
            self.hot = Self.clampedPosition(hot)
            self.isTooQuiet = isTooQuiet
            self.isHot = isHot
            self.isLimiting = isLimiting
        }

        /// Clamps a meter position to the documented `0...1` contract.
        private static func clampedPosition(_ value: Float) -> Float {
            guard value.isFinite else { return 0 }
            return min(max(value, 0), 1)
        }
    }

    private struct WindowSample: Equatable {
        let time: TimeInterval
        let rmsDB: Float
        let peakDB: Float
    }

    private struct WindowSummary {
        let minRMSDB: Float
        let maxRMSDB: Float
        let maxPeakDB: Float
    }

    private enum MeterConstants {
        static let quietThresholdDB: Float = -40
        static let quietEnterSeconds: TimeInterval = 2
        static let quietExitSeconds: TimeInterval = 0.4
        static let quietHysteresisDB: Float = 3
        static let windowSeconds: TimeInterval = 4
        static let scaleSlewDBPerSecond: Float = 25
        static let levelFallDBPerSecond: Float = 30
        static let peakHoldSeconds: TimeInterval = 1.2
        static let peakDecayDBPerSecond: Float = 24
        static let clipHoldSeconds: TimeInterval = 0.8
        static let initialLowDB: Float = -52
        static let initialHighDB: Float = -28
        static let maxScaleDB: Float = 3
        static let hotThresholdDB: Float = -3
        static let floorDB: Float = -120
        static let ceilingDB: Float = 24
        static let maxTickSeconds: TimeInterval = 0.5
        static let sessionResetGap: TimeInterval = 0.5
    }

    /// The low end of the current display range in dBFS.
    private(set) var scaleLowDB: Float = MeterConstants.initialLowDB
    /// The high end of the current display range in dBFS.
    private(set) var scaleHighDB: Float = MeterConstants.initialHighDB
    /// The most recent reading.
    public private(set) var reading: Reading = .empty

    private var window: [WindowSample] = []
    private var lastTime: TimeInterval = 0
    private var hasLastTime = false
    private var displayedLevelDB: Float = MeterConstants.floorDB
    private var heldPeakDB: Float = MeterConstants.floorDB
    private var peakHoldUntil: TimeInterval = 0
    private var quietBelowSince: TimeInterval?
    private var quietAboveSince: TimeInterval?
    private var tooQuiet = false
    private var limitingUntil: TimeInterval = -.infinity

    /// Creates a meter in its centered, empty state.
    public init() {}

    /// Updates the meter with one tick and returns the new reading.
    ///
    /// Tick spacing may vary. Elapsed time is clamped to `0...0.5` seconds, and a
    /// timestamp more than half a second before the previous one starts a new
    /// session: the window and hold states are cleared but the display range is kept.
    ///
    /// - Parameters:
    ///   - rms: Linear RMS for this tick, after gain and limiting.
    ///   - peak: Linear peak for this tick, after limiting.
    ///   - limiting: Whether the limiter engaged during this tick.
    ///   - time: Seconds since the session started.
    /// - Returns: The updated reading.
    @discardableResult
    public mutating func update(
        rms: Float,
        peak: Float,
        limiting: Bool,
        at time: TimeInterval
    ) -> Reading {
        let safeTime = time.isFinite ? time : lastTime
        if hasLastTime, safeTime < lastTime - MeterConstants.sessionResetGap {
            restartSession()
        }
        let elapsed = hasLastTime ? safeTime - lastTime : 0
        let deltaTime = Float(min(max(elapsed, 0), MeterConstants.maxTickSeconds))
        lastTime = safeTime
        hasLastTime = true

        let rmsDB = Self.decibels(rms)
        let peakDB = Self.decibels(peak)
        appendWindow(rmsDB: rmsDB, peakDB: peakDB, at: safeTime)
        let summary = windowSummary()
        updateScale(summary: summary, deltaTime: deltaTime)
        updateLevel(rmsDB: rmsDB, deltaTime: deltaTime)
        updateTooQuiet(at: safeTime)
        updatePeak(peakDB: peakDB, at: safeTime, deltaTime: deltaTime)
        if limiting {
            limitingUntil = max(limitingUntil, safeTime + MeterConstants.clipHoldSeconds)
        }
        reading = makeReading(summary: summary, at: safeTime)
        return reading
    }

    /// Clears the window and hold states and returns to the centered empty reading.
    public mutating func reset() {
        restartSession()
        scaleLowDB = MeterConstants.initialLowDB
        scaleHighDB = MeterConstants.initialHighDB
        reading = .empty
    }

    private mutating func restartSession() {
        window.removeAll()
        displayedLevelDB = MeterConstants.floorDB
        heldPeakDB = MeterConstants.floorDB
        peakHoldUntil = 0
        quietBelowSince = nil
        quietAboveSince = nil
        tooQuiet = false
        limitingUntil = -.infinity
        hasLastTime = false
    }

    private mutating func appendWindow(rmsDB: Float, peakDB: Float, at time: TimeInterval) {
        window.append(WindowSample(time: time, rmsDB: rmsDB, peakDB: peakDB))
        let cutoff = time - MeterConstants.windowSeconds
        window.removeAll { $0.time < cutoff }
    }

    private func windowSummary() -> WindowSummary {
        guard let first = window.first else {
            return WindowSummary(
                minRMSDB: MeterConstants.floorDB,
                maxRMSDB: MeterConstants.floorDB,
                maxPeakDB: MeterConstants.floorDB
            )
        }
        var minRMS = first.rmsDB
        var maxRMS = first.rmsDB
        var maxPeak = first.peakDB
        for sample in window.dropFirst() {
            minRMS = min(minRMS, sample.rmsDB)
            maxRMS = max(maxRMS, sample.rmsDB)
            maxPeak = max(maxPeak, sample.peakDB)
        }
        return WindowSummary(minRMSDB: minRMS, maxRMSDB: maxRMS, maxPeakDB: maxPeak)
    }

    private mutating func updateScale(summary: WindowSummary, deltaTime: Float) {
        let threshold = MeterConstants.quietThresholdDB
        let highTarget = min(
            MeterConstants.maxScaleDB,
            max(summary.maxPeakDB + 3, threshold + 12)
        )
        let lowCandidate = min(
            summary.minRMSDB - 6,
            threshold - 12,
            (4 * threshold - highTarget) / 3
        )
        let lowTarget = max(threshold - 18, lowCandidate)
        let maxStep = MeterConstants.scaleSlewDBPerSecond * deltaTime

        scaleLowDB = Self.move(scaleLowDB, toward: lowTarget, maxStep: maxStep)
        scaleHighDB = Self.move(scaleHighDB, toward: highTarget, maxStep: maxStep)
        // `lowCandidate` is always at most `T - 12` and `highTarget` is at
        // least `T + 12`, so the slewed values already satisfy the documented
        // `low >= T - 18` / `low <= T - 12` bands. Re-apply only the high
        // floor and the quarter-position term; the latter can still pull
        // `low` down after an independent high-end slew.
        scaleHighDB = max(scaleHighDB, threshold + 12)
        scaleLowDB = min(scaleLowDB, (4 * threshold - scaleHighDB) / 3)
    }

    private mutating func updateLevel(rmsDB: Float, deltaTime: Float) {
        if rmsDB >= displayedLevelDB {
            displayedLevelDB = rmsDB
        } else {
            let fallen = displayedLevelDB - MeterConstants.levelFallDBPerSecond * deltaTime
            displayedLevelDB = max(rmsDB, fallen)
        }
        displayedLevelDB = min(
            MeterConstants.ceilingDB,
            max(MeterConstants.floorDB, displayedLevelDB)
        )
    }

    private mutating func updateTooQuiet(at time: TimeInterval) {
        let threshold = MeterConstants.quietThresholdDB
        if displayedLevelDB < threshold {
            quietAboveSince = nil
            if quietBelowSince == nil {
                quietBelowSince = time
            }
            if let since = quietBelowSince,
                !tooQuiet,
                time - since >= MeterConstants.quietEnterSeconds
            {
                tooQuiet = true
            }
        } else if displayedLevelDB > threshold + MeterConstants.quietHysteresisDB {
            quietBelowSince = nil
            if quietAboveSince == nil {
                quietAboveSince = time
            }
            if let since = quietAboveSince,
                tooQuiet,
                time - since >= MeterConstants.quietExitSeconds
            {
                tooQuiet = false
            }
        } else {
            quietBelowSince = nil
            quietAboveSince = nil
        }
    }

    private mutating func updatePeak(peakDB: Float, at time: TimeInterval, deltaTime: Float) {
        if peakDB >= heldPeakDB {
            heldPeakDB = peakDB
            peakHoldUntil = time + MeterConstants.peakHoldSeconds
        } else if time >= peakHoldUntil {
            let decayed = heldPeakDB - MeterConstants.peakDecayDBPerSecond * deltaTime
            heldPeakDB = max(peakDB, decayed)
        }
        heldPeakDB = min(
            MeterConstants.ceilingDB,
            max(MeterConstants.floorDB, heldPeakDB)
        )
    }

    private func makeReading(summary: WindowSummary, at time: TimeInterval) -> Reading {
        Reading(
            level: position(displayedLevelDB),
            peak: position(heldPeakDB),
            rangeStart: position(summary.minRMSDB),
            rangeEnd: position(summary.maxRMSDB),
            threshold: thresholdPosition(),
            hot: position(MeterConstants.hotThresholdDB),
            isTooQuiet: tooQuiet,
            isHot: summary.maxPeakDB > MeterConstants.hotThresholdDB,
            isLimiting: time <= limitingUntil
        )
    }

    private func position(_ decibels: Float) -> Float {
        let span = scaleHighDB - scaleLowDB
        guard span > 0 else {
            return 0
        }
        return min(1, max(0, (decibels - scaleLowDB) / span))
    }

    private func thresholdPosition() -> Float {
        // The range constraints place the threshold in 25%–60%, but Float32
        // division can land a hair under 25% when `low` comes from
        // `(4T - high) / 3` (for example `high == +3` yields 0.24999999).
        // Clamp the displayed position so the quarter-position contract is
        // guaranteed numerically as well as analytically.
        min(0.6, max(0.25, position(MeterConstants.quietThresholdDB)))
    }

    private static func decibels(_ amplitude: Float) -> Float {
        guard amplitude.isFinite else {
            return MeterConstants.floorDB
        }
        let magnitude = max(amplitude, 1e-6)
        let value = 20 * log10(magnitude)
        return min(MeterConstants.ceilingDB, max(MeterConstants.floorDB, value))
    }

    private static func move(_ value: Float, toward target: Float, maxStep: Float) -> Float {
        if target > value {
            return min(target, value + maxStep)
        }
        if target < value {
            return max(target, value - maxStep)
        }
        return value
    }
}
