import AppKit
import SharedKit
import Testing

/// Pins the developer-only escape hatch that lets NewShot's own overlays appear
/// in still screenshots, and the shelf admission rule shared with sampling.
struct OverlayCapturePolicyTests {
    private func configuration(
        developerMode: Bool = false,
        captureShowsOwnOverlays: Bool = false,
        showcaseEnabled: Bool = false
    ) -> OverlayCapturePolicy.Configuration {
        OverlayCapturePolicy.Configuration(
            developerMode: developerMode,
            captureShowsOwnOverlays: captureShowsOwnOverlays,
            showcaseEnabled: showcaseEnabled
        )
    }

    @Test func defaultsToExclusionWhenDeveloperModeIsOff() {
        let policy = configuration()

        #expect(!OverlayCapturePolicy.allowsOwnOverlaysInScreenshots(for: policy))
        #expect(OverlayCapturePolicy.sharingType(for: policy) == .none)
        #expect(
            OverlayCapturePolicy.samplingRejection(
                configuration: policy,
                privateSurfacesHidden: true,
                shelfLogicallyVisible: true,
                shelfPanelVisible: true
            ) == .shelfStillLogicallyVisible
        )
    }

    @Test func developerModeAloneKeepsOverlaysExcludedAndShelfSuppressed() {
        let policy = configuration(developerMode: true)

        #expect(!OverlayCapturePolicy.allowsOwnOverlaysInScreenshots(for: policy))
        #expect(OverlayCapturePolicy.sharingType(for: policy) == .none)
        #expect(
            OverlayCapturePolicy.samplingRejection(
                configuration: policy,
                privateSurfacesHidden: true,
                shelfLogicallyVisible: true,
                shelfPanelVisible: true
            ) != nil
        )
    }

    @Test func captureFlagAloneKeepsOverlaysExcludedAndShelfSuppressed() {
        let policy = configuration(captureShowsOwnOverlays: true)

        #expect(!OverlayCapturePolicy.allowsOwnOverlaysInScreenshots(for: policy))
        #expect(OverlayCapturePolicy.sharingType(for: policy) == .none)
        #expect(
            OverlayCapturePolicy.samplingRejection(
                configuration: policy,
                privateSurfacesHidden: true,
                shelfLogicallyVisible: true,
                shelfPanelVisible: true
            ) != nil
        )
    }

    @Test func showcaseAloneCannotAdmitVisibleShelf() {
        let policy = configuration(showcaseEnabled: true)

        #expect(!OverlayCapturePolicy.allowsOwnOverlaysInScreenshots(for: policy))
        #expect(OverlayCapturePolicy.sharingType(for: policy) == .readOnly)
        #expect(
            OverlayCapturePolicy.samplingRejection(
                configuration: policy,
                privateSurfacesHidden: true,
                shelfLogicallyVisible: true,
                shelfPanelVisible: true
            ) == .shelfStillLogicallyVisible
        )
    }

    @Test func bothDeveloperFlagsAllowVisibleShelfButNeverVisiblePrivateSurfaces() {
        let policy = configuration(
            developerMode: true,
            captureShowsOwnOverlays: true
        )

        #expect(OverlayCapturePolicy.allowsOwnOverlaysInScreenshots(for: policy))
        #expect(OverlayCapturePolicy.sharingType(for: policy) == .readOnly)
        #expect(
            OverlayCapturePolicy.samplingRejection(
                configuration: policy,
                privateSurfacesHidden: true,
                shelfLogicallyVisible: true,
                shelfPanelVisible: true
            ) == nil
        )
        #expect(
            OverlayCapturePolicy.samplingRejection(
                configuration: policy,
                privateSurfacesHidden: false,
                shelfLogicallyVisible: true,
                shelfPanelVisible: true
            ) == .privateSurfacesStillVisible
        )
    }

    @Test func normalModeRejectsActualVisiblePanelWhenLogicalPhaseIsHidden() {
        let policy = configuration()

        #expect(
            OverlayCapturePolicy.samplingRejection(
                configuration: policy,
                privateSurfacesHidden: true,
                shelfLogicallyVisible: false,
                shelfPanelVisible: true
            ) == .shelfWindowStillVisible
        )
        #expect(
            OverlayCapturePolicy.samplingRejection(
                configuration: policy,
                privateSurfacesHidden: true,
                shelfLogicallyVisible: false,
                shelfPanelVisible: false
            ) == nil
        )
    }

    @Test func readsConfigurationFromInjectedDefaultsWithoutUsingStandardDefaults() throws {
        let suiteName = "OverlayCapturePolicyTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let initial = OverlayCapturePolicy.loadConfiguration(in: defaults)
        #expect(initial.developerMode == false)
        #expect(initial.captureShowsOwnOverlays == false)
        #expect(initial.showcaseEnabled == ShowcaseMode.isEnabled)

        defaults.set(true, forKey: PreferenceKeys.developerMode)
        defaults.set(true, forKey: PreferenceKeys.devCaptureShowsOwnOverlays)

        let loaded = OverlayCapturePolicy.loadConfiguration(in: defaults)
        #expect(loaded.developerMode == true)
        #expect(loaded.captureShowsOwnOverlays == true)
        #expect(loaded.showcaseEnabled == ShowcaseMode.isEnabled)
    }
}
