import AppKit
import SharedKit

/// Decides whether NewShot's own overlay windows may appear in still screenshots.
///
/// This is a developer-only diagnostic: it makes the shelf/HUD/pins visible to the capture
/// pipeline so the seam, shadow and rim can be inspected in a real PNG. Screen recordings are
/// intentionally not affected: they keep excluding these windows through
/// `SCContentFilter(excludingWindows:)`.
enum OverlayCapturePolicy {
    /// Whether the developer escape hatch currently lets overlays into still screenshots.
    ///
    /// Computed on every read so toggling the preference takes effect without a relaunch.
    static var showsOwnOverlaysInScreenshots: Bool {
        let defaults = UserDefaults.standard
        return defaults.bool(forKey: PreferenceKeys.developerMode)
            && defaults.bool(forKey: PreferenceKeys.devCaptureShowsOwnOverlays)
    }

    /// The sharing type overlays should carry right now.
    ///
    /// `ShowcaseMode` stays the documentation-capture switch; the developer preference is
    /// additive and still requires developer mode to be on.
    static var sharingType: NSWindow.SharingType {
        ShowcaseMode.isEnabled || showsOwnOverlaysInScreenshots ? .readOnly : .none
    }

    /// Sharing type for windows that must never enter a still capture, even in developer mode.
    /// Showcase keeps its documentation override; the developer switch is deliberately ignored.
    static var showcaseSharingType: NSWindow.SharingType {
        ShowcaseMode.isEnabled ? .readOnly : .none
    }

    /// Re-applies the resolved sharing type to a window after ordering it.
    @MainActor
    static func apply(to window: NSWindow) {
        window.sharingType = sharingType
    }
}
