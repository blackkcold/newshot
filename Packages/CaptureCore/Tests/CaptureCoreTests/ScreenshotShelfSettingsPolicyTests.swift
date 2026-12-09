import SharedKit
import Testing

@testable import CaptureCore

@Suite("Shelf settings policy")
struct ScreenshotShelfSettingsPolicyTests {
    @Test func railIdleDisablesTheTongueControlsButSideAnchorsDoNot() {
        #expect(
            !ScreenshotShelfSettingsPolicy.usesTongueSurface(
                anchor: .top,
                idleAppearance: .rail
            )
        )
        #expect(
            ScreenshotShelfSettingsPolicy.usesTongueSurface(
                anchor: .top,
                idleAppearance: .tongue
            )
        )
        #expect(
            ScreenshotShelfSettingsPolicy.usesTongueSurface(
                anchor: .leading,
                idleAppearance: .rail
            )
        )
        #expect(
            ScreenshotShelfSettingsPolicy.usesTongueSurface(
                anchor: .trailing,
                idleAppearance: .rail
            )
        )
        #expect(
            !ScreenshotShelfSettingsPolicy.usesTongueSurface(
                anchor: .topLeading,
                idleAppearance: .rail
            )
        )
    }

    @Test func materialOnlyAppliesToClearGlassOnTheTongue() {
        #expect(
            ScreenshotShelfSettingsPolicy.isMaterialEnabled(
                shelfEnabled: true,
                style: .glass,
                usesTongueSurface: true
            )
        )
        #expect(
            !ScreenshotShelfSettingsPolicy.isMaterialEnabled(
                shelfEnabled: true,
                style: .liquidGlass,
                usesTongueSurface: true
            )
        )
        #expect(
            !ScreenshotShelfSettingsPolicy.isMaterialEnabled(
                shelfEnabled: true,
                style: .menuBar,
                usesTongueSurface: true
            )
        )
        #expect(
            !ScreenshotShelfSettingsPolicy.isMaterialEnabled(
                shelfEnabled: true,
                style: .glass,
                usesTongueSurface: false
            )
        )
    }

    @Test func frostOnlyAppliesToNonSolidClearGlass() {
        #expect(
            ScreenshotShelfSettingsPolicy.isFrostEnabled(
                shelfEnabled: true,
                style: .glass,
                material: .auto,
                usesTongueSurface: true
            )
        )
        #expect(
            ScreenshotShelfSettingsPolicy.isFrostEnabled(
                shelfEnabled: true,
                style: .glass,
                material: .clear,
                usesTongueSurface: true
            )
        )
        #expect(
            !ScreenshotShelfSettingsPolicy.isFrostEnabled(
                shelfEnabled: true,
                style: .glass,
                material: .solid,
                usesTongueSurface: true
            )
        )
        #expect(
            !ScreenshotShelfSettingsPolicy.isFrostEnabled(
                shelfEnabled: true,
                style: .menuBar,
                material: .auto,
                usesTongueSurface: true
            )
        )
        #expect(
            !ScreenshotShelfSettingsPolicy.isFrostEnabled(
                shelfEnabled: true,
                style: .liquidGlass,
                material: .auto,
                usesTongueSurface: true
            )
        )
    }

    @Test func shadowOnlyAppliesToClearGlass() {
        #expect(
            ScreenshotShelfSettingsPolicy.isShadowEnabled(
                shelfEnabled: true,
                style: .glass,
                usesTongueSurface: true
            )
        )
        #expect(
            !ScreenshotShelfSettingsPolicy.isShadowEnabled(
                shelfEnabled: true,
                style: .menuBar,
                usesTongueSurface: true
            )
        )
        #expect(
            !ScreenshotShelfSettingsPolicy.isShadowEnabled(
                shelfEnabled: true,
                style: .liquidGlass,
                usesTongueSurface: true
            )
        )
        #expect(
            !ScreenshotShelfSettingsPolicy.isShadowEnabled(
                shelfEnabled: true,
                style: .glass,
                usesTongueSurface: false
            )
        )
    }

    @Test func strengthNeedsAPolicyAndAPreference() {
        #expect(
            ScreenshotShelfSettingsPolicy.isShadowStrengthEnabled(
                shelfEnabled: true,
                style: .glass,
                shadowEnabled: true,
                usesTongueSurface: true
            )
        )
        #expect(
            !ScreenshotShelfSettingsPolicy.isShadowStrengthEnabled(
                shelfEnabled: true,
                style: .glass,
                shadowEnabled: false,
                usesTongueSurface: true
            )
        )
        #expect(
            !ScreenshotShelfSettingsPolicy.isShadowStrengthEnabled(
                shelfEnabled: true,
                style: .menuBar,
                shadowEnabled: true,
                usesTongueSurface: true
            )
        )
    }

    @Test func menuBarAndLiquidGlassHideTheControlsTheyCannotUse() {
        for style in [ScreenshotShelfSurfaceStyle.menuBar, .liquidGlass] {
            #expect(
                !ScreenshotShelfSettingsPolicy.showsMaterial(
                    style: style,
                    usesTongueSurface: true
                )
            )
            #expect(
                !ScreenshotShelfSettingsPolicy.showsFrost(
                    style: style,
                    material: .auto,
                    usesTongueSurface: true
                )
            )
            #expect(
                !ScreenshotShelfSettingsPolicy.showsShadow(
                    style: style,
                    usesTongueSurface: true
                )
            )
            #expect(
                !ScreenshotShelfSettingsPolicy.showsShadowStrength(
                    style: style,
                    shadowEnabled: true,
                    usesTongueSurface: true
                )
            )
        }
    }

    @Test func glassKeepsTheControlsItCanUse() {
        #expect(
            ScreenshotShelfSettingsPolicy.showsMaterial(
                style: .glass,
                usesTongueSurface: true
            )
        )
        #expect(
            ScreenshotShelfSettingsPolicy.showsFrost(
                style: .glass,
                material: .auto,
                usesTongueSurface: true
            )
        )
        #expect(
            ScreenshotShelfSettingsPolicy.showsShadow(
                style: .glass,
                usesTongueSurface: true
            )
        )
        #expect(
            ScreenshotShelfSettingsPolicy.showsShadowStrength(
                style: .glass,
                shadowEnabled: true,
                usesTongueSurface: true
            )
        )
        #expect(
            !ScreenshotShelfSettingsPolicy.showsFrost(
                style: .glass,
                material: .solid,
                usesTongueSurface: true
            )
        )
        #expect(
            !ScreenshotShelfSettingsPolicy.showsShadowStrength(
                style: .glass,
                shadowEnabled: false,
                usesTongueSurface: true
            )
        )
        #expect(
            !ScreenshotShelfSettingsPolicy.showsMaterial(
                style: .glass,
                usesTongueSurface: false
            )
        )
    }
}
