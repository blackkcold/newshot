import AppKit
import CaptureCore
import SharedKit
import SwiftUI

/// Lets the user tune microphone input gain while a short live test runs.
///
/// The test is deliberately temporary: it starts only from the button, stops
/// after ten seconds, when the card disappears, when a recording starts, or when
/// the input device changes. The meter is the same ``AudioLevelMeterView`` the
/// recording HUD uses at a larger size, so what the user sees here is what a new
/// recording will capture.
struct MicrophoneTestCard: View {
    @EnvironmentObject private var viewModel: CaptureViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @AppStorage(PreferenceKeys.recordingMicrophoneGainDB)
    private var micGain = PreferenceDefaults.recordingMicrophoneGainDB

    @StateObject private var controller = MicrophoneTestController()

    private let permissionService = PermissionService()
    private static let meterWidth: CGFloat = 220
    private static let meterHeight: CGFloat = 8
    private static let statusLineMinHeight: CGFloat = 32

    var body: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "mic", title: "Microphone Check")

            gainGroup

            testButton

            AudioLevelMeterView(
                reading: controller.reading,
                color: .green,
                width: Self.meterWidth,
                height: Self.meterHeight
            )

            statusLine

            PreferencesCardCaption(
                // This is one localized key; splitting it would change the lookup key.
                text:
                    "Applied to new audio recordings. Raise it when the level meter stays in the warning zone."
            )
        }
        .onAppear {
            micGain = clampedGain
            controller.gainDB = clampedGain
        }
        .onChange(of: micGain) { newValue in
            if newValue != clampedGain {
                micGain = clampedGain
            }
            controller.gainDB = clampedGain
        }
        .onChange(of: viewModel.recordingStatus) { status in
            guard status != .idle else { return }
            guard controller.isRunning || controller.state == .requestingPermission else { return }
            controller.stop(reason: .recording)
        }
        .onReceive(
            NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
        ) { _ in
            controller.refreshPermission()
        }
        .onDisappear {
            controller.stop(reason: .viewDisappeared)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: controller.state)
    }

    /// The gain title, live value, and slider that stays enabled during a test.
    private var gainGroup: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Microphone input gain")
                Spacer(minLength: 0)
                Text(gainLabel)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            Slider(
                value: gainBinding,
                in: RecordingAudioPreferenceStore.microphoneGainRange,
                step: 1
            )
            .accessibilityLabel(Text("Microphone input gain"))
            .accessibilityValue(Text(gainLabel))
        }
    }

    @ViewBuilder
    private var testButton: some View {
        if controller.isRunning {
            Button {
                controller.toggle()
            } label: {
                Text("Stop Test")
            }
            .buttonStyle(.bordered)
            .disabled(testButtonDisabled)
        } else {
            Button {
                controller.toggle()
            } label: {
                Text("Test Microphone")
            }
            .buttonStyle(.borderedProminent)
            .disabled(testButtonDisabled)
        }
    }

    /// Fixed-height status text plus the settings shortcut shown after a denial.
    private var statusLine: some View {
        VStack(alignment: .leading, spacing: 8) {
            statusTextLine
                .frame(minHeight: Self.statusLineMinHeight, alignment: .topLeading)

            if showsSettingsButton {
                Button("Open System Settings") {
                    permissionService.openMicrophoneSettings()
                }
            }
        }
    }

    @ViewBuilder
    private var statusTextLine: some View {
        if let statusText {
            Text(statusText)
                .font(.caption)
                .foregroundStyle(statusColor)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var gainBinding: Binding<Double> {
        Binding(
            get: { clampedGain },
            set: { micGain = $0 }
        )
    }

    private var clampedGain: Double {
        guard micGain.isFinite else {
            return PreferenceDefaults.recordingMicrophoneGainDB
        }
        return min(
            max(micGain, RecordingAudioPreferenceStore.microphoneGainRange.lowerBound),
            RecordingAudioPreferenceStore.microphoneGainRange.upperBound
        )
    }

    private var gainLabel: String {
        let rounded = Int(clampedGain.rounded())
        if rounded > 0 {
            return "+\(rounded) dB"
        }
        if rounded < 0 {
            return "−\(abs(rounded)) dB"
        }
        return "0 dB"
    }

    private var testButtonDisabled: Bool {
        viewModel.isRecordingBusy || controller.state == .requestingPermission
    }

    private var showsSettingsButton: Bool {
        controller.state == .permissionDenied && !viewModel.isRecordingBusy
    }

    private var statusText: LocalizedStringKey? {
        if viewModel.isRecordingBusy {
            return "Stop the current recording to test the microphone."
        }

        switch controller.state {
        case .permissionDenied:
            return "Microphone access is needed to test your microphone."
        case .unavailable:
            return "The microphone is unavailable. Check your input device and try again."
        case .deviceChanged:
            return "The input device changed. Test stopped."
        case .failed:
            return "Could not start the microphone test."
        case .finished:
            return "Test finished."
        case .running:
            if controller.reading.isTooQuiet {
                return "Input is too low. Raise the gain or move closer."
            }
            if controller.reading.isLimiting || controller.reading.isHot {
                return "Input is too high. Lower the gain."
            }
            if controller.reading.level > 0, controller.reading.level >= controller.reading.threshold {
                return "Input level looks good."
            }
            return "Listening…"
        case .requestingPermission:
            return "Waiting for microphone access…"
        case .idle:
            return nil
        }
    }

    private var statusColor: Color {
        if viewModel.isRecordingBusy {
            return .secondary
        }

        switch controller.state {
        case .permissionDenied, .failed, .unavailable, .deviceChanged:
            return .red
        case .running:
            let reading = controller.reading
            if reading.isTooQuiet || reading.isLimiting || reading.isHot {
                return .orange
            }
            return .secondary
        case .idle, .requestingPermission, .finished:
            return .secondary
        }
    }
}
