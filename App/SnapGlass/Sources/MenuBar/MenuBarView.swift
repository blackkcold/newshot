import CaptureCore
import Foundation
import KeyboardShortcuts
import SharedKit
import SwiftUI

struct MenuBarView: View {
    @Environment(\.openWindow) private var openWindow
    @EnvironmentObject private var viewModel: CaptureViewModel
    @EnvironmentObject private var router: PreferencesRouter
    @EnvironmentObject private var updater: UpdaterManager
    @EnvironmentObject private var onboarding: OnboardingRuntime
    @AppStorage(PreferenceKeys.fogMenuEnabled)
    private var fogMenuEnabled = PreferenceDefaults.fogMenuEnabled
    /// The temporary lift card and group, so the menu can recall what is held.
    @ObservedObject private var liftWorkspace = LiftWorkspace.shared

    var body: some View {
        if let update = updater.availableUpdate {
            Button {
                updater.presentUpdate()
            } label: {
                Label(
                    AppLocalization.string("Update to %@", update.displayVersion),
                    systemImage: "arrow.down.circle.fill"
                )
            }
            Divider()
        }

        if viewModel.isCapturing {
            Text("Capturing…")
            Divider()
        }

        Button("Area Capture") {
            viewModel.captureArea()
        }
        .globalKeyboardShortcut(.captureArea)
        .disabled(viewModel.isCapturing || viewModel.isScrollCaptureActive)

        Button("Window Capture") {
            viewModel.captureWindow()
        }
        .globalKeyboardShortcut(.captureWindow)
        .disabled(viewModel.isCapturing || viewModel.isScrollCaptureActive)

        Button("Fullscreen Capture") {
            viewModel.captureFullscreen()
        }
        .globalKeyboardShortcut(.captureFullscreen)
        .disabled(viewModel.isCapturing || viewModel.isScrollCaptureActive)

        Menu("All Displays") {
            Button("All Displays Capture") {
                viewModel.captureAllDisplays()
            }
            .disabled(viewModel.isCapturing || viewModel.isScrollCaptureActive)

            Button("All Displays (One per Display)") {
                viewModel.captureEachDisplay()
            }
            .disabled(viewModel.isCapturing || viewModel.isScrollCaptureActive)
        }
        .disabled(viewModel.isCapturing || viewModel.isScrollCaptureActive)

        if fogMenuEnabled {
            Button("Quick Menu") {
                viewModel.toggleFogMenu()
            }
            .globalKeyboardShortcut(.fogQuickMenu)
            .disabled(viewModel.isCapturing || viewModel.isScrollCaptureActive)
        }

        if viewModel.isScrollCaptureActive {
            Button {
                viewModel.captureNextScrollFrame()
            } label: {
                Text("Capture Next Scroll Frame (\(viewModel.scrollCapturedFrameCount))")
            }
            .disabled(viewModel.isCapturing)

            Button("Finish Scrolling Capture") {
                viewModel.finishScrollCapture()
            }
            .disabled(viewModel.scrollCapturedFrameCount < 2 || viewModel.isCapturing)

            Button("Cancel Scrolling Capture", role: .destructive) {
                viewModel.cancelScrollCapture()
            }
        }

        Divider()

        recordingAction
        audioSourceMenu

        Divider()

        Button {
            viewModel.toggleScreenshotShelf()
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(screenshotShelfToggleTitle)
                if let reason = screenshotShelfUnavailableReason {
                    Text(verbatim: reason)
                        .font(DS.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .globalKeyboardShortcut(.screenshotShelf)
        .disabled(!viewModel.canToggleScreenshotShelf)

        // Brings back a temporary card or group the user lost track of: a surface with
        // no room on screen, a window moved over it, or a display change. The row only
        // exists while something is actually held, so it is never a permanent no-op,
        // and it is disabled rather than silently ignored while a capture hides every
        // private surface.
        if liftWorkspace.hasContent {
            Button(currentLiftMenuTitle) {
                liftWorkspace.showCurrent()
            }
            .disabled(liftWorkspace.isSuppressed)
        }

        Button("OCR from Clipboard") {
            viewModel.ocrFromClipboard()
        }
        .globalKeyboardShortcut(.ocrFromClipboard)

        Divider()

        Button("Library") {
            AppWindowPresenter.present(id: "history") {
                openWindow(id: "history")
            }
        }
        .keyboardShortcut("h", modifiers: [.command, .shift])

        Button("Settings…") {
            AppWindowPresenter.present(id: "preferences") {
                openWindow(id: "preferences")
            }
        }
        .keyboardShortcut(",", modifiers: .command)

        Divider()

        Menu("Help") {
            // "Where is it?" is a question about location, not a request to re-read the
            // guide: the coach answers it without claiming onboarding is unfinished.
            Button("Where is NewShot?") {
                onboarding.showCoach()
            }

            MenuBarTipsSection(onShowGuide: {
                // A replay, not a reset: the completion marker stays so the next launch
                // still treats this user as onboarded.
                onboarding.replayGuide()
            })

            Divider()

            // On a first run the permission window is suppressed so it cannot appear on
            // top of the guide; this row is how the user grants later.
            Button("Screen Recording Permission…") {
                AppWindowPresenter.present(id: "permission") {
                    openWindow(id: "permission")
                }
            }

            Button("Check for Updates...") {
                updater.presentUpdate()
            }
            .disabled(updater.state.isChecking)
        }

        Divider()

        Button("Quit NewShot") {
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q", modifiers: .command)
    }

    @ViewBuilder
    private var recordingAction: some View {
        switch viewModel.recordingStatus {
        case .idle:
            Button("Start Audio Recording") {
                Task { await viewModel.startDefaultAudioRecording() }
            }
            .disabled(!viewModel.canStartRecording)

            Button("Start Screen Recording") {
                viewModel.startRecording()
            }
            .globalKeyboardShortcut(.screenRecording)
            .disabled(!viewModel.canStartRecording)
        case .selectingSource:
            Button("Cancel Recording Setup") {
                viewModel.cancelPendingRecordingStart()
            }
        case .countdown:
            Button("Cancel Recording Countdown") {
                viewModel.cancelPendingRecordingStart()
            }
        case .starting, .recording:
            if viewModel.isAudioRecordingActive {
                audioStopAction
            } else {
                screenStopAction
            }
        case .saving:
            if viewModel.currentRecordingKind == .audio {
                Text("Saving audio recording")
            } else {
                Text("Saving screen recording")
            }
        }
    }

    private var audioStopAction: some View {
        Button {
            Task { _ = await viewModel.stopAudioRecording() }
        } label: {
            // The menu-bar scene is rendered by ControlCenter outside the app's
            // window; a `TimelineView` here subscribes the remote scene to a
            // per-second update and can block the main thread on its fence. The
            // elapsed time is resolved when the menu is built (the menu is rebuilt
            // when it opens), which is the moment the user reads it.
            Text(
                localizedStopTitle(
                    kind: .audio,
                    duration: viewModel.audioRecordingElapsedSeconds(at: Date())
                ))
        }
        .disabled(
            !RecordingMenuModel.isEnabled(
                kind: .audio,
                isRecording: viewModel.isAudioRecordingActive,
                isSaving: viewModel.isRecordingSaving
            ))
    }

    private var screenStopAction: some View {
        Button {
            Task { _ = await viewModel.stopRecordingAndSave() }
        } label: {
            // Static for the same reason as the audio stop title above: no live
            // timeline in a ControlCenter-hosted menu scene.
            Text(localizedStopTitle(kind: .screen, duration: screenRecordingElapsed(at: Date())))
        }
        .disabled(
            !RecordingMenuModel.isEnabled(
                kind: .screen,
                isRecording: viewModel.recordingStatus == .starting || viewModel.recordingStatus == .recording,
                isSaving: viewModel.isRecordingSaving
            ))
    }

    private var audioSourceMenu: some View {
        let defaultMode = viewModel.defaultAudioRecordingMode
        let currentMode = viewModel.currentAudioRecordingMode ?? defaultMode
        let items = RecordingMenuModel.modeItems(defaultMode: defaultMode, currentMode: currentMode)
            .filter { $0.mode != .none }

        return Menu("Audio Recording Source") {
            Section("Default for Next Audio Recording") {
                ForEach(items, id: \.mode) { item in
                    Button {
                        viewModel.setDefaultAudioRecordingMode(item.mode)
                    } label: {
                        menuModeLabel(item, isSelected: item.isDefault)
                    }
                }
            }

            if viewModel.isAudioRecordingActive {
                Section("This Audio Recording") {
                    ForEach(items, id: \.mode) { item in
                        Button {
                            Task { await viewModel.applyAudioSourceMode(item.mode) }
                        } label: {
                            menuModeLabel(item, isSelected: item.isCurrent)
                        }
                    }
                }
            }
        }
    }

    private var screenshotShelfToggleTitle: LocalizedStringKey {
        viewModel.isScreenshotShelfVisible
            ? LocalizedStringKey("Hide Screenshot Shelf")
            : LocalizedStringKey("Show Screenshot Shelf")
    }

    /// Which held surface the menu row can bring back.
    ///
    /// One row, not two: `showCurrent()` restores the card first and the group second,
    /// so a second row would be a no-op whenever both exist.
    private var currentLiftMenuTitle: LocalizedStringKey {
        liftWorkspace.card != nil
            ? LocalizedStringKey("Show Current Lift")
            : LocalizedStringKey("Show Current Collection")
    }

    /// Why the screenshot shelf toggle is unavailable, when it is.
    ///
    /// `canToggle` is `isEnabled && hasItems && !isRecordingShelfHidden`, and the
    /// first two factors are published separately, so each branch below states a
    /// fact the app already knows. The last branch is the only remaining cause,
    /// not a guess. Returned as a second line on the same item because native menu
    /// tooltips on disabled items are not reliable; the entry itself stays.
    private var screenshotShelfUnavailableReason: String? {
        guard !viewModel.canToggleScreenshotShelf else { return nil }
        if !viewModel.isScreenshotShelfEnabled {
            return AppLocalization.string("Screenshot shelf is off in Settings.")
        }
        if !viewModel.hasScreenshotShelfItems {
            return AppLocalization.string("No screenshots in the shelf yet.")
        }
        return AppLocalization.string("Hidden while recording.")
    }

    private func menuModeLabel(_ item: RecordingMenuModeItem, isSelected: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark")
                .opacity(isSelected ? 1 : 0)
                .frame(width: 12)
            Text(localizedModeName(item.mode))
        }
    }

    private func localizedModeName(_ mode: AudioSourceMode) -> String {
        switch mode {
        case .system:
            AppLocalization.string("System Audio")
        case .microphone:
            AppLocalization.string("Microphone")
        case .systemAndMicrophone:
            AppLocalization.string("System Audio + Microphone")
        case .none:
            AppLocalization.string("No Audio")
        }
    }

    private func localizedStopTitle(kind: RecordingKind, duration: TimeInterval) -> String {
        let modelTitle = RecordingMenuModel.stopTitle(kind: kind, duration: duration)
        let elapsed: String
        if let opening = modelTitle.lastIndex(of: "("), let closing = modelTitle.lastIndex(of: ")"), opening < closing {
            elapsed = String(modelTitle[modelTitle.index(after: opening)..<closing])
        } else {
            elapsed = "0:00"
        }
        let key = kind == .audio ? "Stop Audio Recording (%@)" : "Stop and Save (%@)"
        return AppLocalization.string(key, elapsed)
    }

    private func screenRecordingElapsed(at date: Date) -> TimeInterval {
        guard let startedAt = viewModel.recordingSessionController.recordingStartedAt else { return 0 }
        return max(0, date.timeIntervalSince(startedAt))
    }
}
