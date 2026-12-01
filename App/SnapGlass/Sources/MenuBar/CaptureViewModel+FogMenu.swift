import Foundation
import SharedKit

/// Fog quick menu support for the app's view model.
///
/// The menu reuses the existing entry points from the menu bar and hot keys.
/// No capture, recording, shelf, or window logic is duplicated here: every slot
/// calls the same method the user would otherwise reach from the menu.
@MainActor
extension CaptureViewModel: FogMenuActionDispatching {
    /// Takes the availability snapshot for one opening.
    ///
    /// The snapshot is read once, when the menu opens, so slots cannot shift
    /// while the user is aiming.
    ///
    /// - Returns: Capture, recording, and shelf state.
    public func fogMenuAvailability() -> FogMenuAvailabilityInput {
        FogMenuAvailabilityInput(
            isCapturing: isCapturing,
            isScrollCaptureActive: isScrollCaptureActive,
            canStartRecording: canStartRecording,
            isScreenshotShelfEnabled: isScreenshotShelfEnabled,
            canToggleScreenshotShelf: canToggleScreenshotShelf,
            isScreenshotShelfBlockedByEditor: screenshotShelfManager.isEditingSuppressed
        )
    }

    /// Runs one menu action through its existing implementation.
    ///
    /// Called only after the panel is off screen. The controller does not filter
    /// items: an unavailable action is rejected there with a visible and spoken
    /// explanation, so it never reaches this method.
    ///
    /// - Parameter action: The confirmed action.
    public func performFogMenuAction(_ action: FogMenuActionID) {
        switch action {
        case .area:
            captureArea()
        case .window:
            captureWindow()
        case .fullscreen:
            captureFullscreen()
        case .screenRecording:
            startRecording()
        case .audioRecording:
            Task { await startDefaultAudioRecording() }
        case .clipboardOCR:
            ocrFromClipboard()
        case .screenshotShelf:
            toggleScreenshotShelf()
        case .history:
            // `openWindow` is already wrapped in `AppWindowPresenter.present`
            // by App.swift. Wrapping it again starts a second presentation for
            // the same id, which is dropped as in-flight, so the window can
            // fail to open. This must stay a single, unwrapped call.
            openWindow?("history")
        }
    }

    /// Opens or closes the fog quick menu.
    func toggleFogMenu() {
        fogMenuController.toggle()
    }

    /// Closes the fog menu before a capture or recording asks for pixels.
    ///
    /// Carbon-registered global shortcuts never reach the panel's local key
    /// monitor, so the menu cannot close itself for them. Every capture entry
    /// point calls this first; when the panel cannot be confirmed off screen
    /// the capture is abandoned instead of risking the menu in the result.
    ///
    /// - Returns: `true` when no menu is open or the panel is off screen.
    @discardableResult
    func closeFogMenuForCapture() -> Bool {
        guard let controller = fogMenuControllerIfLoaded else { return true }
        return controller.closeImmediatelyForCapture()
    }
}
