import CoreGraphics
import SharedKit
import Testing

@testable import CaptureCore

/// The shelf's drop shadow is a value, so the surface style, the user's shadow switch, and the
/// mode can be resolved by one pure function that the view and the tests share.
@Suite("Shelf shadow")
struct ScreenshotShelfShadowTests {
    @Test func presetsMatchTheDesignValues() {
        #expect(ScreenshotShelfShadow.none == ScreenshotShelfShadow(opacity: 0, radius: 0, offsetY: 0))

        // The idle slab keeps a visible contact shadow so the 19.2 pt glass reads as lifted.
        #expect(ScreenshotShelfShadow.collapsed.opacity == 0.16)
        #expect(ScreenshotShelfShadow.collapsed.radius == 1)
        #expect(ScreenshotShelfShadow.collapsed.offsetY == 0.8)

        // The expanded panel keeps the shipping wide shadow.
        #expect(ScreenshotShelfShadow.expanded.opacity == 0.12)
        #expect(ScreenshotShelfShadow.expanded.radius == 10)
        #expect(ScreenshotShelfShadow.expanded.offsetY == 6)
    }

    /// The collapsed window cannot grow: its whole frame swallows pointer events. The contact
    /// shadow must therefore fit in the 2.8 pt band that the window already reserves for it.
    @Test func collapsedShadowFitsTheClickThroughBand() {
        let shadow = ScreenshotShelfShadow.collapsed
        #expect(
            shadow.offsetY + shadow.radius * 2
                <= ScreenshotShelfMetrics.tongueCollapsedBottomInset
        )
    }

    @Test func liquidGlassNeverCastsAShadow() {
        for mode in [ScreenshotShelfMode.collapsed, .expanded] {
            #expect(
                ScreenshotShelfShadow.resolve(
                    surfaceStyle: .liquidGlass,
                    shadowEnabled: true,
                    mode: mode
                ) == .none
            )
            // Turning the switch off cannot add a shadow either.
            #expect(
                ScreenshotShelfShadow.resolve(
                    surfaceStyle: .liquidGlass,
                    shadowEnabled: false,
                    mode: mode
                ) == .none
            )
        }
    }

    @Test func disabledShadowResolvesToNoneForBothModes() {
        for mode in [ScreenshotShelfMode.collapsed, .expanded] {
            #expect(
                ScreenshotShelfShadow.resolve(
                    surfaceStyle: .glass,
                    shadowEnabled: false,
                    mode: mode
                ) == .none
            )
        }
    }

    @Test func glassResolvesByMode() {
        #expect(
            ScreenshotShelfShadow.resolve(
                surfaceStyle: .glass,
                shadowEnabled: true,
                mode: .collapsed
            ) == .collapsed
        )
        #expect(
            ScreenshotShelfShadow.resolve(
                surfaceStyle: .glass,
                shadowEnabled: true,
                mode: .expanded
            ) == .expanded
        )
    }

    /// Menu Bar is a continuation of the bar, not a lifted panel: a shadow under its top edge
    /// would draw the seam the surface exists to remove, so neither the switch nor the strength
    /// slider can add one.
    @Test func menuBarNeverCastsAShadow() {
        for mode in [ScreenshotShelfMode.collapsed, .expanded] {
            #expect(
                ScreenshotShelfShadow.resolve(
                    surfaceStyle: .menuBar,
                    shadowEnabled: true,
                    mode: mode
                ) == .none
            )
            #expect(
                ScreenshotShelfShadow.resolve(
                    surfaceStyle: .menuBar,
                    shadowEnabled: false,
                    mode: mode
                ) == .none
            )
            #expect(
                ScreenshotShelfShadow.resolve(
                    surfaceStyle: .menuBar,
                    shadowEnabled: true,
                    mode: mode,
                    strength: 0.5
                ) == .none
            )
            #expect(
                ScreenshotShelfShadow.resolve(
                    surfaceStyle: .menuBar,
                    shadowEnabled: true,
                    mode: mode,
                    strength: 0
                ) == .none
            )
        }
    }

    /// Strength only dims the shadow. Radius and offset stay put so a slider drag
    /// never reshapes the shadow — that is what would make the glass jump.
    @Test(arguments: [ScreenshotShelfMode.collapsed, .expanded])
    func strengthScalesOpacityWithoutMovingTheShadow(_ mode: ScreenshotShelfMode) {
        let full: ScreenshotShelfShadow = mode == .collapsed ? .collapsed : .expanded

        let half = ScreenshotShelfShadow.resolve(
            surfaceStyle: .glass,
            shadowEnabled: true,
            mode: mode,
            strength: 0.5
        )
        #expect(abs(half.opacity - full.opacity * 0.5) < 1e-12)
        #expect(half.radius == full.radius)
        #expect(half.offsetY == full.offsetY)

        #expect(
            ScreenshotShelfShadow.resolve(
                surfaceStyle: .glass,
                shadowEnabled: true,
                mode: mode,
                strength: 1
            ) == full
        )
        #expect(
            ScreenshotShelfShadow.resolve(
                surfaceStyle: .glass,
                shadowEnabled: true,
                mode: mode,
                strength: 0
            ) == .none
        )
    }

    @Test func strengthIsClampedToZeroThroughOne() {
        for mode in [ScreenshotShelfMode.collapsed, .expanded] {
            let full: ScreenshotShelfShadow = mode == .collapsed ? .collapsed : .expanded
            #expect(
                ScreenshotShelfShadow.resolve(
                    surfaceStyle: .glass,
                    shadowEnabled: true,
                    mode: mode,
                    strength: -2
                ) == .none
            )
            #expect(
                ScreenshotShelfShadow.resolve(
                    surfaceStyle: .glass,
                    shadowEnabled: true,
                    mode: mode,
                    strength: 4
                ) == full
            )
            // A stored NaN must not paint a shadow with an undefined alpha.
            #expect(
                ScreenshotShelfShadow.resolve(
                    surfaceStyle: .glass,
                    shadowEnabled: true,
                    mode: mode,
                    strength: .nan
                ) == full
            )
        }
    }

    @Test func liquidGlassAndDisabledIgnoreStrength() {
        for mode in [ScreenshotShelfMode.collapsed, .expanded] {
            #expect(
                ScreenshotShelfShadow.resolve(
                    surfaceStyle: .liquidGlass,
                    shadowEnabled: true,
                    mode: mode,
                    strength: 0.5
                ) == .none
            )
            #expect(
                ScreenshotShelfShadow.resolve(
                    surfaceStyle: .glass,
                    shadowEnabled: false,
                    mode: mode,
                    strength: 0.5
                ) == .none
            )
        }
    }
}
