import SharedKit
import SwiftUI

struct AppearancePreferencesView: View {
    @AppStorage(PreferenceKeys.appearanceMode)
    private var appearanceMode = PreferenceDefaults.appearanceMode

    var body: some View {
        ScrollView {
            PreferencesCardGrid {
                PreferencesCard {
                    PreferencesCardHeader(systemImage: "paintpalette", title: "Theme")

                    ThemePreviewCard(selection: selection)

                    PreferencesCardCaption(text: "Changes apply immediately to every NewShot window.")
                }
            }
        }
    }

    /// The stored raw value stays the source of truth; the thumbnails only speak
    /// in `AppearanceMode`, so an unknown or empty value falls back to System.
    private var selection: Binding<AppearanceMode> {
        Binding(
            get: { AppearanceMode(rawValue: appearanceMode) ?? .system },
            set: { appearanceMode = $0.rawValue }
        )
    }
}
