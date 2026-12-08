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
