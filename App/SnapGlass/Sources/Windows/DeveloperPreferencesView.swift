import SharedKit
import SwiftUI

// MARK: - Developer Preferences

/// The always-visible way into the Developer page.
///
/// The page's sidebar entry only exists while Developer Mode is on, so this
/// compact card at the end of General is the only UI entry point that turns it
/// on. It stays visible whatever the mode is, so the switch can never hide
/// itself behind the page it controls.
struct DeveloperEntryCard: View {
    @AppStorage(PreferenceKeys.developerMode)
    private var devMode = PreferenceDefaults.developerMode

    var body: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "hammer", title: "Developer")

            Toggle("Enable Developer Mode", isOn: $devMode)

            PreferencesCardCaption(
                text: "Adds a Developer page for capture overlays and diagnostics."
            )
        }
    }
}

/// The Developer page.
///
/// Its sidebar entry only appears while Developer Mode is on, so the ordinary
/// settings never offer these controls. The cards keep the `@AppStorage` keys
/// they had when they lived at the end of General; every card except the mode
/// switch is gated again here, because turning the mode off while this page is
/// on screen must not leave orphaned controls behind.
struct DeveloperPreferencesPage: View {
    @AppStorage(PreferenceKeys.developerMode)
    private var devMode = PreferenceDefaults.developerMode
    @AppStorage(PreferenceKeys.editorShareCanvasPreview)
    private var shareCanvasPreview = PreferenceDefaults.editorShareCanvasPreview
    @AppStorage(PreferenceKeys.devCaptureShowsOwnOverlays)
    private var captureShowsOwnOverlays = PreferenceDefaults.devCaptureShowsOwnOverlays

    var body: some View {
        ScrollView {
            PreferencesCardGrid {
                developerModeCard

                if devMode {
                    captureOverlaysCard

                    editorCanvasCard

                    #if DEBUG
                        quickMenuPreviewCard
                    #endif
                }
            }
        }
    }

    private var developerModeCard: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "hammer", title: "Developer Mode") {
                statusBadge(enabled: devMode)
            }

            Toggle("Enable Developer Mode", isOn: $devMode)
        }
    }

    private var captureOverlaysCard: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "camera.viewfinder", title: "Capture Overlays")

            Toggle("Show NewShot windows in screenshots", isOn: $captureShowsOwnOverlays)

            VStack(alignment: .leading, spacing: 4) {
                PreferencesCardCaption(text: Self.stillScreenshotsCaption)
                PreferencesCardCaption(
                    text: "While enabled, these windows are also visible to other screen-capture apps."
                )
            }
        }
    }

    private var editorCanvasCard: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "rectangle.on.rectangle", title: "Editor Canvas")

            Toggle(
                "Show the share appearance on the editor canvas",
                isOn: $shareCanvasPreview
            )
        }
    }

    #if DEBUG
        private var quickMenuPreviewCard: some View {
            PreferencesCard {
                PreferencesCardHeader(systemImage: "circle.hexagongrid", title: "Quick Menu Preview")

                Button("Open Quick Menu Preview") {
                    FogMenuPreviewPresenter.show()
                }
                .buttonStyle(.bordered)
            }
        }
    #endif

    private static let stillScreenshotsCaption: LocalizedStringKey =
        "Affects still screenshots only. Screen recordings still exclude the shelf, HUD and pinned windows."

    @ViewBuilder
    private func statusBadge(enabled: Bool) -> some View {
        Label(enabled ? "On" : "Off", systemImage: enabled ? "checkmark.circle.fill" : "circle")
            .font(.caption.weight(.medium))
            .foregroundStyle(enabled ? Color.green : Color.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(enabled ? Color.green.opacity(0.12) : Color.secondary.opacity(0.1), in: Capsule())
    }
}
