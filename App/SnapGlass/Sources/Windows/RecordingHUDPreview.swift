import SwiftUI

/// A drawn recording control panel, so its three sliders need no explanation.
///
/// It is a SwiftUI drawing on a painted desktop: no window is created and no
/// screen is sampled. The panel opacity here is the real `Panel opacity`
/// preference, so dragging the slider moves the strip in front of you, and the
/// hidden state dims it and strikes it through the way the panel disappears.
struct RecordingHUDPreview: View {
    /// The `Panel opacity` preference, 0.3...1.
    let panelOpacity: Double
    /// Whether the floating panel is hidden during recordings.
    let isHidden: Bool
    /// Whether a frame is drawn around the captured area.
    let showsCaptureFrame: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private static let canvasWidth: CGFloat = 260
    private static let canvasHeight: CGFloat = 92
    private static let barWidth: CGFloat = 210
    private static let barHeight: CGFloat = 48

    var body: some View {
        ZStack {
            PreferencesPreviewBackdrop()

            if showsCaptureFrame {
                captureFrame
            }

            controlBar
                .opacity(isHidden ? 0.12 : min(max(panelOpacity, 0.2), 1))

            if isHidden {
                slash
            }
        }
        .frame(width: Self.canvasWidth, height: Self.canvasHeight)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: panelOpacity)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: isHidden)
        .accessibilityHidden(true)
    }

    /// The dark strip: record, pause, stop, and a progress line underneath.
    private var controlBar: some View {
        VStack(spacing: 7) {
            HStack(spacing: 6) {
                Circle()
                    .fill(Color(red: 0.95, green: 0.34, blue: 0.32))
                    .frame(width: 6.5, height: 6.5)

                Circle()
                    .fill(Color.white.opacity(0.55))
                    .frame(width: 6.5, height: 6.5)

                Circle()
                    .fill(Color.white.opacity(0.35))
                    .frame(width: 6.5, height: 6.5)

                Spacer(minLength: 0)
            }

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.18))
                    .frame(height: 2)

                Capsule()
                    .fill(Color.white.opacity(0.80))
                    .frame(width: 118, height: 2)
            }
        }
        .padding(.horizontal, 12)
        .frame(width: Self.barWidth, height: Self.barHeight)
        .background(
            Color(white: 0.11).opacity(0.86),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
        }
    }

    /// The 1.5 pt red dashed outline the app draws around the captured area.
    private var captureFrame: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .strokeBorder(
                Color.red.opacity(0.85),
                style: StrokeStyle(lineWidth: 1.5, dash: [5, 3])
            )
            .padding(10)
    }

    /// A single diagonal: the panel is off, and the drawing should not pretend
    /// otherwise by showing a dim bar alone.
    private var slash: some View {
        Rectangle()
            .fill(Color.red.opacity(0.65))
            .frame(width: 150, height: 1.5)
            .rotationEffect(.degrees(-22))
    }
}
