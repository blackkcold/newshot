import CaptureCore
import SwiftUI

/// Draws one ``AudioLevelMeter/Reading`` as a horizontal level meter.
///
/// Movement comes from the reading's normalized positions, while the gradient's
/// color at each x is fixed by the reading's absolute `threshold` and `hot`
/// positions. The same view renders the 40 × 5 pt HUD bar and the larger
/// microphone-check preview, which only changes `width` and `height`.
struct AudioLevelMeterView: View {
    private let reading: AudioLevelMeter.Reading
    private let color: Color
    private let isActive: Bool
    private let width: CGFloat
    private let height: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var thresholdPulsing = false

    /// Creates a meter view for one reading.
    ///
    /// - Parameters:
    ///   - reading: The normalized reading to draw.
    ///   - color: The healthy fill color to the right of the threshold.
    ///   - isActive: Whether the source is enabled. An inactive meter draws only a
    ///     faint track, never a threshold, band, peak, or limiting dot.
    ///   - width: The meter width; defaults to the HUD geometry.
    ///   - height: The meter height; defaults to the HUD geometry.
    init(
        reading: AudioLevelMeter.Reading,
        color: Color,
        isActive: Bool = true,
        width: CGFloat = RecordingHUDMetrics.audioMeterWidth,
        height: CGFloat = RecordingHUDMetrics.audioMeterHeight
    ) {
        self.reading = reading
        self.color = color
        self.isActive = isActive
        self.width = width
        self.height = height
    }

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule(style: .continuous)
                .fill(Color.primary.opacity(isActive ? 0.16 : 0.10))

            if isActive {
                activeMeter
            }
        }
        .frame(width: width, height: height)
        .accessibilityHidden(true)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.08), value: reading)
        .onAppear { syncThresholdPulse() }
        .onChange(of: reading.isTooQuiet) { _ in syncThresholdPulse() }
        .onChange(of: reduceMotion) { _ in syncThresholdPulse() }
    }

    /// The band, filled level, threshold, peak, and limiting indicator.
    private var activeMeter: some View {
        ZStack(alignment: .leading) {
            rangeBand
            levelFill
            thresholdLine

            if reading.peak > 0 {
                peakLine
            }

            if reading.isLimiting {
                limitingDot
            }
        }
    }

    /// A faint capsule covering the recent RMS minimum through maximum.
    private var rangeBand: some View {
        Capsule(style: .continuous)
            .fill(Color.primary.opacity(0.14))
            .frame(width: bandWidth, height: height)
            .offset(x: offsetX(reading.rangeStart))
    }

    private var bandWidth: CGFloat {
        max(0, offsetX(reading.rangeEnd) - offsetX(reading.rangeStart))
    }

    /// The absolute full-width gradient, masked to the current level.
    private var levelFill: some View {
        fillGradient
            .frame(width: width, height: height)
            .mask(alignment: .leading) {
                Capsule(style: .continuous)
                    .frame(width: offsetX(reading.level), height: height)
            }
    }

    /// The suggested quiet threshold, pulsing only while the input is too quiet.
    private var thresholdLine: some View {
        DashedMeterLine()
            .stroke(
                Color.primary.opacity(thresholdOpacity),
                style: StrokeStyle(lineWidth: 1, dash: [1.5, 1.5])
            )
            .frame(width: 1, height: height)
            .offset(x: offsetX(reading.threshold) - 0.5)
    }

    /// The held peak tick.
    private var peakLine: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.85))
            .frame(width: 1.5, height: height)
            .offset(x: max(0, min(offsetX(reading.peak) - 0.75, width - 1.5)))
    }

    /// The limiter indicator, drawn over the trailing edge rather than inside the fill.
    private var limitingDot: some View {
        Circle()
            .fill(Color.red)
            .frame(width: 4, height: 4)
            .shadow(color: Color.red.opacity(0.65), radius: 2)
            .offset(x: max(0, width - 4))
    }

    /// Yellow before the threshold, the caller's color after it, and red in the hot zone.
    private var fillGradient: LinearGradient {
        let threshold = normalizedPosition(reading.threshold)
        let hot = max(threshold, normalizedPosition(reading.hot))
        var stops: [Gradient.Stop] = [
            Gradient.Stop(color: warningColor, location: 0),
            Gradient.Stop(color: Color.orange, location: threshold),
            Gradient.Stop(color: color, location: threshold),
        ]
        if hot < 1 {
            stops.append(Gradient.Stop(color: color, location: hot))
            stops.append(Gradient.Stop(color: Color.orange, location: hot))
            stops.append(Gradient.Stop(color: Color.red, location: 1))
        } else {
            // No room for a separate red segment; keep the healthy color to the end.
            stops.append(Gradient.Stop(color: color, location: 1))
        }
        return LinearGradient(stops: stops, startPoint: .leading, endPoint: .trailing)
    }

    private var warningColor: Color {
        Color(red: 0.96, green: 0.76, blue: 0.16)
    }

    /// The threshold is dim until the input stays too quiet, then it breathes.
    private var thresholdOpacity: Double {
        guard reading.isTooQuiet else { return 0.55 }
        return reduceMotion || !thresholdPulsing ? 1 : 0.4
    }

    /// Starts or stops the repeat-forever threshold pulse.
    ///
    /// Uses a state-driven `withAnimation` rather than `phaseAnimator` or
    /// `TimelineView`, so the meter works on macOS 13 and stops cleanly whenever
    /// the input recovers or reduce-motion turns on.
    private func syncThresholdPulse() {
        guard isActive, reading.isTooQuiet, !reduceMotion else {
            if thresholdPulsing {
                withAnimation(nil) { thresholdPulsing = false }
            }
            return
        }
        thresholdPulsing = false
        withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) {
            thresholdPulsing = true
        }
    }

    private func normalizedPosition(_ value: Float) -> CGFloat {
        guard value.isFinite else { return 0 }
        return CGFloat(min(max(value, 0), 1))
    }

    private func offsetX(_ value: Float) -> CGFloat {
        normalizedPosition(value) * width
    }
}

/// A single vertical line used for the dashed threshold marker.
private struct DashedMeterLine: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        return path
    }
}
