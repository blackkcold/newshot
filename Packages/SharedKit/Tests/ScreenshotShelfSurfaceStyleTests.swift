import Foundation
import Testing

@testable import SharedKit

struct ScreenshotShelfSurfaceStyleTests {
    @Test func defaultsToGlass() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(ScreenshotShelfPreferences.surfaceStyle(in: defaults) == .glass)
    }

    @Test func persistedSurfaceStyleRoundTrips() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set(
            ScreenshotShelfSurfaceStyle.liquidGlass.rawValue,
            forKey: PreferenceKeys.screenshotShelfSurfaceStyle
        )
        #expect(ScreenshotShelfPreferences.surfaceStyle(in: defaults) == .liquidGlass)

        defaults.set(
            ScreenshotShelfSurfaceStyle.glass.rawValue,
            forKey: PreferenceKeys.screenshotShelfSurfaceStyle
        )
        #expect(ScreenshotShelfPreferences.surfaceStyle(in: defaults) == .glass)

        defaults.set(
            ScreenshotShelfSurfaceStyle.menuBar.rawValue,
            forKey: PreferenceKeys.screenshotShelfSurfaceStyle
        )
        #expect(ScreenshotShelfPreferences.surfaceStyle(in: defaults) == .menuBar)
    }

    @Test func invalidSurfaceStyleFallsBackToGlass() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set("frosted", forKey: PreferenceKeys.screenshotShelfSurfaceStyle)
        #expect(ScreenshotShelfPreferences.surfaceStyle(in: defaults) == .glass)
        #expect(
            defaults.string(forKey: PreferenceKeys.screenshotShelfSurfaceStyle)
                == ScreenshotShelfSurfaceStyle.glass.rawValue
        )
        #expect(ScreenshotShelfSurfaceStyle.allCases == [.glass, .liquidGlass, .menuBar])
    }

    @Test func selectableCasesHideTheLegacyLiquidGlass() {
        #expect(ScreenshotShelfSurfaceStyle.selectableCases == [.glass, .menuBar])
    }

    /// The Settings picker must always have a selected tag without rewriting the stored raw
    /// value: `.liquidGlass` and unknown strings read as Glass, and only Menu Bar stays distinct.
    @Test func pickerDisplayKeepsMenuBarAndMapsLegacyAndUnknownValuesToGlass() {
        #expect(ScreenshotShelfSurfaceStyle.displayStyle(forRawValue: "glass") == .glass)
        #expect(ScreenshotShelfSurfaceStyle.displayStyle(forRawValue: "liquidGlass") == .glass)
        #expect(ScreenshotShelfSurfaceStyle.displayStyle(forRawValue: "menuBar") == .menuBar)
        #expect(ScreenshotShelfSurfaceStyle.displayStyle(forRawValue: "frosted") == .glass)
        #expect(ScreenshotShelfSurfaceStyle.displayStyle(forRawValue: "") == .glass)
    }

    @Test func glassEngineDefaultsToAutomaticAndRejectsUnknownValues() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(ScreenshotShelfPreferences.glassEngine(in: defaults) == .auto)

        defaults.set("system", forKey: PreferenceKeys.screenshotShelfGlassEngine)
        #expect(ScreenshotShelfPreferences.glassEngine(in: defaults) == .auto)
        #expect(
            defaults.string(forKey: PreferenceKeys.screenshotShelfGlassEngine)
                == ScreenshotShelfGlassEngine.auto.rawValue
        )

        defaults.set(
            ScreenshotShelfGlassEngine.custom.rawValue,
            forKey: PreferenceKeys.screenshotShelfGlassEngine
        )
        #expect(ScreenshotShelfPreferences.glassEngine(in: defaults) == .custom)
    }

    @Test func rawValuesAndLocalizationKeysAreStable() {
        #expect(ScreenshotShelfSurfaceStyle.glass.rawValue == "glass")
        #expect(ScreenshotShelfSurfaceStyle.liquidGlass.rawValue == "liquidGlass")
        #expect(ScreenshotShelfSurfaceStyle.menuBar.rawValue == "menuBar")
        #expect(ScreenshotShelfSurfaceStyle.glass.localizationKey == "Shelf surface: glass")
        #expect(
            ScreenshotShelfSurfaceStyle.liquidGlass.localizationKey
                == "Shelf surface: liquid glass"
        )
        #expect(
            ScreenshotShelfSurfaceStyle.menuBar.localizationKey
                == "Shelf surface: menu bar"
        )
    }

    private func makeDefaults() throws -> (UserDefaults, String) {
        let suiteName = "ScreenshotShelfSurfaceStyleTests-\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            throw CocoaError(.fileReadUnknown)
        }
        return (defaults, suiteName)
    }
}
