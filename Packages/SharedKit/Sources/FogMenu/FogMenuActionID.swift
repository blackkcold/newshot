import Foundation

/// One action offered by the fog quick menu.
///
/// The raw value is persisted in `UserDefaults` through ``FogMenuConfiguration``
/// and must never be localized or renamed. Display names come from
/// ``localizationKey``; the menu itself draws only ``systemImageName``.
public enum FogMenuActionID: String, CaseIterable, Codable, Sendable {
    /// Area capture, reusing `CaptureViewModel.captureArea()`.
    case area
    /// Window capture, reusing `CaptureViewModel.captureWindow()`.
    case window
    /// Fullscreen capture, reusing `CaptureViewModel.captureFullscreen()`.
    case fullscreen
    /// Screen recording, reusing `CaptureViewModel.startRecording()`.
    case screenRecording
    /// Audio-only recording, reusing `CaptureViewModel.startDefaultAudioRecording()`.
    case audioRecording
    /// OCR from the clipboard, reusing `CaptureViewModel.ocrFromClipboard()`.
    case clipboardOCR
    /// Recent screenshot shelf toggle, reusing `CaptureViewModel.toggleScreenshotShelf()`.
    case screenshotShelf
    /// History library window, reusing `AppWindowPresenter.present(id: "history")`.
    case history

    /// Localization key naming the action, shared with the menu bar and settings.
    public var localizationKey: String {
        switch self {
        case .area: "Area Capture"
        case .window: "Window Capture"
        case .fullscreen: "Fullscreen Capture"
        case .screenRecording: "Start Screen Recording"
        case .audioRecording: "Start Audio Recording"
        case .clipboardOCR: "OCR from Clipboard"
        case .screenshotShelf: "Toggle Screenshot Shelf"
        case .history: "History"
        }
    }

    /// SF Symbol drawn for the action; the menu has no other label.
    public var systemImageName: String {
        switch self {
        case .area: "viewfinder"
        case .window: "macwindow"
        case .fullscreen: "rectangle.inset.filled"
        case .screenRecording: "record.circle"
        case .audioRecording: "waveform"
        case .clipboardOCR: "text.viewfinder"
        case .screenshotShelf: "rectangle.stack"
        case .history: "clock.arrow.circlepath"
        }
    }

    /// The order used before the user rearranges the menu.
    ///
    /// Declaration order is the product default: three captures, then the two
    /// recordings, then clipboard OCR, the shelf, and the history library.
    public static var defaultOrder: [FogMenuActionID] {
        allCases
    }
}
