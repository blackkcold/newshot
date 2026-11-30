import Foundation
import KeyboardShortcuts

// MARK: - Shortcut Definitions

extension KeyboardShortcuts.Name {
    /// Shortcut for area capture (Default: ⌘⇧1)
    public static let captureArea = Self("captureArea", default: .init(.one, modifiers: [.command, .shift]))

    /// Shortcut for window capture (Default: ⌘⇧2)
    public static let captureWindow = Self("captureWindow", default: .init(.two, modifiers: [.command, .shift]))

    /// Shortcut for fullscreen capture (Default: ⌘⇧3)
    public static let captureFullscreen = Self(
        "captureFullscreen",
        default: .init(.three, modifiers: [.command, .shift])
    )

    /// Shortcut for OCR from clipboard (Default: ⌘⇧O)
    public static let ocrFromClipboard = Self("ocrFromClipboard", default: .init(.o, modifiers: [.command, .shift]))

    /// Shortcut for toggling the screenshot shelf (Default: ⌘⇧S).
    public static let screenshotShelf = Self("screenshotShelf", default: .init(.s, modifiers: [.command, .shift]))

    /// Shortcut for starting a screen recording (Default: ⌘⇧R).
    public static let screenRecording = Self("screenRecording", default: .init(.r, modifiers: [.command, .shift]))

    /// Optional shortcut for starting an audio-only recording. No key is registered by default.
    public static let audioRecording = Self("audioRecording")

    /// Shortcut that opens the fog quick menu (Default: ⌃⌥Space).
    ///
    /// The default is stored into `UserDefaults` the first time this name is
    /// created, which is why the menu can be discoverable without a first-run
    /// setup step. Users can clear or change it in Settings.
    public static let fogQuickMenu = Self(
        "fogQuickMenu",
        default: .init(.space, modifiers: [.control, .option])
    )
}

// MARK: - HotKeyManager

/// Manager for global keyboard shortcuts
@MainActor
public final class HotKeyManager: ObservableObject {
    /// Shared instance
    public static let shared = HotKeyManager()

    // MARK: - Actions

    /// Action triggered when area capture shortcut is pressed
    public var onCaptureArea: (() -> Void)?

    /// Action triggered when window capture shortcut is pressed
    public var onCaptureWindow: (() -> Void)?

    /// Action triggered when fullscreen capture shortcut is pressed
    public var onCaptureFullscreen: (() -> Void)?

    /// Action triggered when OCR from clipboard shortcut is pressed
    public var onOCRFromClipboard: (() -> Void)?

    /// Action triggered when the screenshot shelf shortcut is pressed.
    public var onScreenshotShelf: (() -> Void)?

    /// Action triggered when the screen-recording shortcut is pressed.
    public var onScreenRecording: (() -> Void)?

    /// Action triggered when the optional audio-recording shortcut is pressed.
    public var onAudioRecording: (() -> Void)?

    /// Action triggered when the fog quick menu shortcut is pressed.
    public var onFogQuickMenu: (() -> Void)?

    /// Token for the defaults observer that keeps the fog menu registration in sync.
    private var fogMenuDefaultsObserver: (any NSObjectProtocol)?

    // MARK: - Initialization

    private init() {
        setupShortcuts()
        refreshFogMenuRegistration()
        observeFogMenuPreferences()
    }

    // MARK: - Setup

    private func setupShortcuts() {
        KeyboardShortcuts.onKeyUp(for: .captureArea) { [weak self] in
            self?.onCaptureArea?()
        }

        KeyboardShortcuts.onKeyUp(for: .captureWindow) { [weak self] in
            self?.onCaptureWindow?()
        }

        KeyboardShortcuts.onKeyUp(for: .captureFullscreen) { [weak self] in
            self?.onCaptureFullscreen?()
        }

        KeyboardShortcuts.onKeyUp(for: .ocrFromClipboard) { [weak self] in
            self?.onOCRFromClipboard?()
        }

        KeyboardShortcuts.onKeyUp(for: .screenshotShelf) { [weak self] in
            self?.onScreenshotShelf?()
        }

        KeyboardShortcuts.onKeyUp(for: .screenRecording) { [weak self] in
            self?.onScreenRecording?()
        }

        KeyboardShortcuts.onKeyUp(for: .audioRecording) { [weak self] in
            self?.onAudioRecording?()
        }

        KeyboardShortcuts.onKeyUp(for: .fogQuickMenu) { [weak self] in
            self?.onFogQuickMenu?()
        }
    }

    // MARK: - Fog Quick Menu Registration

    /// Applies the stored enable flag and shortcut to the fog quick menu hot key.
    ///
    /// `KeyboardShortcuts` registers a name as soon as a handler is attached, so
    /// a disabled menu would still steal its combination. Disabling the name
    /// returns the combination to the system and to other apps; enabling it again
    /// happens whenever Settings, the menu bar, or a defaults change flips the
    /// flag or assigns a new shortcut.
    public func refreshFogMenuRegistration() {
        let isEnabled =
            FogMenuPreferences.load().isEnabled
            && KeyboardShortcuts.getShortcut(for: .fogQuickMenu) != nil
        if isEnabled {
            KeyboardShortcuts.enable(.fogQuickMenu)
        } else {
            KeyboardShortcuts.disable(.fogQuickMenu)
        }
    }

    /// Stops observing preference changes.
    ///
    /// Safe to call more than once. The shared instance never needs it; it exists
    /// so previews and focused tests can tear the manager down cleanly.
    public func invalidate() {
        guard let observer = fogMenuDefaultsObserver else { return }
        NotificationCenter.default.removeObserver(observer)
        fogMenuDefaultsObserver = nil
    }

    private func observeFogMenuPreferences() {
        fogMenuDefaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshFogMenuRegistration()
            }
        }
    }
}
