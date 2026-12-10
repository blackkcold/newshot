import AppKit
import CaptureCore
import SwiftUI

/// Menu-bar label for SnapGlass.
///
/// ControlCenter renders this label in a remote status-item scene, not in the
/// app's own window. It must stay static: no `TimelineView`, no timers, and no
/// width change when a recording starts. A live timeline here blocks the main
/// thread on the remote scene's fence (observed as a hang immediately after the
/// `.recording` transition). The elapsed time belongs in the popover instead.
///
/// The recording dot is deliberately drawn in SwiftUI rather than baked into a
/// symbol so the label keeps system sizing and accessibility behaviour. A filled
/// record glyph and a separate saving glyph still distinguish the states if the
/// system flattens custom colours to a template.
struct MenuBarStatusLabel: View {
    let status: RecordingSessionStatus
    let isCapturing: Bool
    /// The active recording kind, when one is preparing, recording, or saving.
    var recordingKind: RecordingKind?
    var hasFailure: Bool = false
    /// A verified update is waiting; the dot is only shown when no recording
    /// indicator occupies the slot.
    var hasUpdate: Bool = false

    private var indicator: RecordingMenuBarIndicator {
        status.menuBarIndicator(isCapturing: isCapturing, hasFailure: hasFailure)
    }

    var body: some View {
        statusImage
            .frame(width: 16, height: 16)
            // The badge rides on the icon instead of taking a slot beside it: the
            // item keeps one width in every state, and the idle mark is centred
            // rather than pushed left by an empty spacer.
            .overlay(alignment: .topTrailing) {
                badge
                    .offset(x: 2, y: -1)
            }
            .frame(width: 20, height: 18)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("NewShot"))
            .accessibilityValue(accessibilityValue)
    }

    /// Recording, update and failure all reuse one corner, in priority order, so a
    /// second indicator can never widen the item.
    @ViewBuilder
    private var badge: some View {
        if indicator.showsRecordingDot {
            recordingDot
        } else if indicator == .failed {
            Circle()
                .fill(.orange)
                .frame(width: 4.5, height: 4.5)
                .accessibilityHidden(true)
        } else if hasUpdate {
            updateDot
        }
    }

    @ViewBuilder
    private var statusImage: some View {
        if indicator == .camera, let orbitTemplateImage = Self.orbitTemplateImage {
            Image(nsImage: orbitTemplateImage)
                .renderingMode(.template)
                .resizable()
                .interpolation(.high)
                .frame(width: 16, height: 16)
        } else {
            // Same optical size and weight as the mark: switching state must not
            // read as switching app.
            Image(systemName: indicator.systemImage)
                .font(.system(size: 16, weight: .regular))
                .frame(width: 16, height: 16)
        }
    }

    @MainActor
    private static let orbitTemplateImage: NSImage? = {
        guard
            let url = Bundle.main.url(forResource: "MenuBarOrbitMark", withExtension: "svg"),
            let image = NSImage(contentsOf: url)
        else {
            return nil
        }
        image.isTemplate = true
        return image
    }()

    private var accessibilityValue: Text {
        // Same priority as the badge: recording, then failure, then update.
        if indicator == .failed {
            return Text("Recording failed")
        }
        if hasUpdate && !indicator.showsRecordingDot {
            return Text("Update available")
        }
        switch indicator {
        case .camera:
            return Text("")
        case .capturing:
            return Text("Capturing")
        case .preparing:
            return recordingKind == .audio
                ? Text("Preparing audio recording")
                : Text("Preparing screen recording")
        case .recording:
            return recordingKind == .audio ? Text("Recording audio") : Text("Recording screen")
        case .saving:
            return recordingKind == .audio
                ? Text("Saving audio recording")
                : Text("Saving screen recording")
        case .failed:
            return Text("Recording failed")
        }
    }

    private var updateDot: some View {
        Circle()
            .fill(Color.accentColor)
            .frame(width: 5, height: 5)
            .accessibilityHidden(true)
    }

    private var recordingDot: some View {
        Circle()
            .fill(.red)
            .frame(width: 5, height: 5)
            .overlay {
                Circle()
                    .strokeBorder(.white.opacity(0.65), lineWidth: 0.5)
            }
            .accessibilityHidden(true)
    }
}
