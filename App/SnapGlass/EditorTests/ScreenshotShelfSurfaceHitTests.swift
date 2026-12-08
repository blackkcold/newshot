import CaptureCore
import CoreGraphics
import Testing

/// The idle tongue keeps a 2.8 pt transparent band below its glass so the contact shadow is
/// never clipped, plus a 2 pt transparent seam cap above it. Both bands must stay click-through:
/// the window is always-on-top and owns the pointer for its whole frame.
struct ScreenshotShelfSurfaceHitTests {
    private let metrics = ScreenshotShelfMetrics.tongue

    @Test func collapsedWindowGlassStaysNineteenPointTwoInsideTheTwentyFourPointWindow() {
        let layout = collapsedLayout
        #expect(layout.panelSize == CGSize(width: 209, height: 24))
        #expect(layout.glassRect == CGRect(x: 0, y: 2, width: 209, height: 19.2))
        #expect(layout.surfaceShape.width == 209)
        #expect(layout.surfaceShape.height == 19.2)
    }

    @Test func glassHitsButTheTwoPointShadowBandStaysClickThrough() {
        let layout = collapsedLayout
        let centerX: CGFloat = 104.5

        // Inside the glass (visible glass spans 2...21.2).
        #expect(
            layout.containsShelfPoint(
                CGPoint(x: centerX, y: 20.0),
                tolerance: ScreenshotShelfLayout.hitTolerance
            )
        )
        // Halfway into the transparent band, still within the 1.5 pt tolerance.
        #expect(
            layout.containsShelfPoint(
                CGPoint(x: centerX, y: 22.0),
                tolerance: ScreenshotShelfLayout.hitTolerance
            )
        )
        // Past the tolerance (21.2 + 1.5 = 22.7), inside the band: not a hit.
        #expect(
            !layout.containsShelfPoint(
                CGPoint(x: centerX, y: 22.9),
                tolerance: ScreenshotShelfLayout.hitTolerance
            )
        )
        #expect(
            !layout.containsShelfPoint(
                CGPoint(x: centerX, y: 23.5),
                tolerance: ScreenshotShelfLayout.hitTolerance
            )
        )
    }

    @Test func sideTongueAlsoKeepsItsShadowBandOutsideTheHitArea() {
        let window = CGSize(width: 21.2, height: 209)
        let layout = ScreenshotShelfLayout(
            cards: [],
            cardWidths: [],
            panelFrame: CGRect(origin: .zero, size: window),
            cardHeight: 90,
            imageOpacity: 1,
            locale: .current,
            metrics: metrics,
            anchor: .leading,
            idleAppearance: .tongue,
            mode: .collapsed
        )
        #expect(layout.glassRect == CGRect(x: 0, y: 0, width: 19.2, height: 209))
        #expect(layout.containsShelfPoint(CGPoint(x: 10, y: 104.5), tolerance: 1.5))
        // 2 pt past the inner glass edge is outside the reached tolerance.
        #expect(!layout.containsShelfPoint(CGPoint(x: 20.9, y: 104.5), tolerance: 1.5))
    }

    private var collapsedLayout: ScreenshotShelfLayout {
        ScreenshotShelfLayout(
            cards: [],
            cardWidths: [],
            panelFrame: CGRect(origin: .zero, size: CGSize(width: 209, height: 24)),
            cardHeight: 90,
            imageOpacity: 1,
            locale: .current,
            metrics: metrics,
            anchor: .top,
            idleAppearance: .tongue,
            mode: .collapsed
        )
    }
}
