import AppKit
import SharedKit
import Testing

/// Pins the developer-only escape hatch that lets NewShot's own overlays appear
/// in still screenshots.
///
/// The policy reads `UserDefaults.standard`, so the tests run serially and
/// restore any previously stored values instead of leaving the machine's real
/// developer preferences cleared.
@Suite(.serialized)
struct OverlayCapturePolicyTests {
    private let developerModeKey = PreferenceKeys.developerMode
    private let overlaysKey = PreferenceKeys.devCaptureShowsOwnOverlays

    @Test func defaultsToExclusionWhenDeveloperModeIsOff() {
        withCleanDefaults { defaults in
            defaults.set(false, forKey: overlaysKey)

            #expect(OverlayCapturePolicy.showsOwnOverlaysInScreenshots == false)
            #expect(OverlayCapturePolicy.sharingType == .none)
        }
    }

    @Test func developerModeAloneKeepsOverlaysExcluded() {
        withCleanDefaults { defaults in
            defaults.set(true, forKey: developerModeKey)
            defaults.set(false, forKey: overlaysKey)

            #expect(OverlayCapturePolicy.showsOwnOverlaysInScreenshots == false)
            #expect(OverlayCapturePolicy.sharingType == .none)
        }
    }

    @Test func developerModeAndFlagAllowOverlaysInScreenshots() {
        withCleanDefaults { defaults in
            defaults.set(true, forKey: developerModeKey)
            defaults.set(true, forKey: overlaysKey)

            #expect(OverlayCapturePolicy.showsOwnOverlaysInScreenshots == true)
            #expect(OverlayCapturePolicy.sharingType == .readOnly)
        }
    }

    /// Runs `body` with both keys absent, then puts back whatever was stored.
    private func withCleanDefaults(_ body: (UserDefaults) -> Void) {
        let defaults = UserDefaults.standard
        let savedDeveloperMode = defaults.object(forKey: developerModeKey)
        let savedOverlays = defaults.object(forKey: overlaysKey)
        defer {
            restore(savedDeveloperMode, forKey: developerModeKey, in: defaults)
            restore(savedOverlays, forKey: overlaysKey, in: defaults)
        }

        defaults.removeObject(forKey: developerModeKey)
        defaults.removeObject(forKey: overlaysKey)
        body(defaults)
    }

    private func restore(_ value: Any?, forKey key: String, in defaults: UserDefaults) {
        if let value {
            defaults.set(value, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }
}
