import SharedKit
import Testing

@testable import SurfaceKit

@Suite("Surface catalog")
struct SurfaceCatalogTests {
    @Test func everyShelfStyleHasAtLeastOneRecipe() {
        for style in ScreenshotShelfSurfaceStyle.allCases {
            #expect(!SurfaceCatalog.presets(for: style).isEmpty)
        }
    }

    @Test func wallpaperBlurIsTheMenuBarRecipe() {
        let presets = SurfaceCatalog.presets(for: .menuBar)
        #expect(presets.map(\.id) == ["wallpaperBlur"])
        #expect(presets.first?.capabilities.contains(.offscreen) == true)
        #expect(presets.first?.capabilities.contains(.requiresWallpaperSnapshot) == true)
    }

    @Test func theCatalogCoversTheReservedRecipes() {
        #expect(
            SurfaceCatalog.presets.map(\.id) == [
                "wallpaperBlur",
                "desktopGlass",
                "windowGlass",
                "liquidGlass",
                "solidHUD",
                "rail",
            ])
    }
}
