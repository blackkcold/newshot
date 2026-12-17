import AppKit
import SharedKit

/// Decides whether NewShot's own overlay windows may appear in still screenshots.
///
/// This is a developer-only diagnostic: it makes the shelf/HUD/pins visible to the capture
/// pipeline so the seam, shadow and rim can be inspected in a real PNG. Screen recordings are
/// intentionally not affected: they keep excluding these windows through
/// `SCContentFilter(excludingWindows:)`.
enum OverlayCapturePolicy {
    /// The switches that decide whether the shelf may stay visible in a still capture.
    struct Configuration: Equatable, Sendable {
        let developerMode: Bool
        let captureShowsOwnOverlays: Bool
        let showcaseEnabled: Bool
    }

    /// Why one sampling lease must be refused after suppressing its private surfaces.
    enum SamplingRejection: Equatable, Sendable {
        /// Temporary Lift surfaces, the review board, or another registered private surface
        /// remained visible. Developer overlay diagnostics never relax this check.
        case privateSurfacesStillVisible
        /// The shelf's presentation still says visible or appearing in normal mode.
        case shelfStillLogicallyVisible
        /// The shelf's actual window is still on screen in normal mode, even if its logical
        /// phase already says hidden or disappearing.
        case shelfWindowStillVisible

        /// Fixed diagnostic label; never includes user or window data.
        var logLabel: String {
            switch self {
            case .privateSurfacesStillVisible: "private_surfaces_visible"
            case .shelfStillLogicallyVisible: "shelf_logically_visible"
            case .shelfWindowStillVisible: "shelf_window_visible"
            }
        }
    }

    /// Reads the policy from the supplied defaults; tests inject an isolated suite or pure value.
    static func loadConfiguration(in defaults: UserDefaults = .standard) -> Configuration {
        Configuration(
            developerMode: defaults.bool(forKey: PreferenceKeys.developerMode),
            captureShowsOwnOverlays: defaults.bool(forKey: PreferenceKeys.devCaptureShowsOwnOverlays),
            showcaseEnabled: ShowcaseMode.isEnabled
        )
    }

    /// Current process policy. Computed per read so preference changes apply without relaunch.
    static var currentConfiguration: Configuration { loadConfiguration() }

    /// Whether both developer switches are on. `Showcase` alone never grants this allowance.
    static func allowsOwnOverlaysInScreenshots(for configuration: Configuration) -> Bool {
        configuration.developerMode && configuration.captureShowsOwnOverlays
    }

    /// Whether the developer escape hatch currently lets overlays into still screenshots.
    static var showsOwnOverlaysInScreenshots: Bool {
        allowsOwnOverlaysInScreenshots(for: currentConfiguration)
    }

    /// The sharing type overlays should carry right now.
    ///
    /// `ShowcaseMode` stays the documentation-capture switch; the developer preference is
    /// additive and still requires developer mode to be on.
    static func sharingType(for configuration: Configuration) -> NSWindow.SharingType {
        configuration.showcaseEnabled || allowsOwnOverlaysInScreenshots(for: configuration)
            ? .readOnly : .none
    }

    static var sharingType: NSWindow.SharingType {
        sharingType(for: currentConfiguration)
    }

    /// Sharing type for windows that must never enter a still capture, even in developer mode.
    /// Showcase keeps its documentation override; the developer switch is deliberately ignored.
    static var showcaseSharingType: NSWindow.SharingType {
        ShowcaseMode.isEnabled ? .readOnly : .none
    }

    /// Admission gate shared by every still-sampling lease.
    ///
    /// Only both developer switches allow the shelf to remain visible. Every other
    /// configuration requires the shelf to be hidden logically and as a real window.
    /// Private Lift surfaces are checked first and are never bypassed by this allowance.
    static func samplingRejection(
        configuration: Configuration,
        privateSurfacesHidden: Bool,
        shelfLogicallyVisible: Bool,
        shelfPanelVisible: Bool
    ) -> SamplingRejection? {
        guard privateSurfacesHidden else { return .privateSurfacesStillVisible }
        guard !allowsOwnOverlaysInScreenshots(for: configuration) else { return nil }
        if shelfLogicallyVisible { return .shelfStillLogicallyVisible }
        if shelfPanelVisible { return .shelfWindowStillVisible }
        return nil
    }

    /// Re-applies the resolved sharing type to a window after ordering it.
    @MainActor
    static func apply(to window: NSWindow) {
        window.sharingType = sharingType
    }
}
