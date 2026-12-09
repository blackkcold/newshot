import CaptureCore
import CoreGraphics
import SharedKit
import SurfaceKit
import Testing

@Suite("Shelf layout surface contract")
struct ScreenshotShelfLayoutContractTests {
    @Test func menuBarForcesTheFixedBlurAndNoShadowWithoutRewritingTheStoredValues() {
        let layout = makeLayout(style: .menuBar, shadow: .expanded, blurRadius: 32)

        #expect(layout.resolvedBlurRadius == SurfaceMetrics.menuBarBlurRadius)
        #expect(layout.resolvedShadow == .none)
        // The stored preferences stay intact so switching back to Glass restores them.
        #expect(layout.blurRadius == 32)
        #expect(layout.shadow == .expanded)
    }

    @Test func glassKeepsTheStoredBlurAndShadow() {
        let layout = makeLayout(style: .glass, shadow: .collapsed, blurRadius: 20)

        #expect(layout.resolvedBlurRadius == 20)
        #expect(layout.resolvedShadow == .collapsed)
    }

    @Test func legacyLiquidGlassKeepsTheStoredShadow() {
        let layout = makeLayout(style: .liquidGlass, shadow: .expanded, blurRadius: 20)

        #expect(layout.resolvedBlurRadius == 20)
        #expect(layout.resolvedShadow == .expanded)
    }

    private func makeLayout(
        style: ScreenshotShelfSurfaceStyle,
        shadow: ScreenshotShelfShadow,
        blurRadius: CGFloat
    ) -> ScreenshotShelfLayout {
        ScreenshotShelfLayout(
            cards: [],
            cardWidths: [],
            panelFrame: .zero,
            cardHeight: 80,
            imageOpacity: 0.5,
            locale: Locale(identifier: "en"),
            metrics: .rail,
            anchor: .top,
            idleAppearance: .tongue,
            mode: .expanded,
            material: .auto,
            surfaceStyle: style,
            shadow: shadow,
            castsShadow: true,
            blurRadius: blurRadius
        )
    }
}
