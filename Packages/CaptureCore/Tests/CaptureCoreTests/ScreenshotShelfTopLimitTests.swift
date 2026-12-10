import CoreGraphics
import SharedKit
import Testing

@testable import CaptureCore

/// Menu-bar seam resolution for a top-anchored shelf.
///
/// Kept out of `ScreenshotShelfGeometryTests` so that suite stays under the type-body limit; the
/// shipping `ScreenshotShelfGeometry` and `ScreenshotShelfComposer` are still the code under test.
struct ScreenshotShelfTopLimitTests {
    @Test func topLimitUsesTheVisibleMenuBarBottom() {
        let screen = CGRect(x: 0, y: 0, width: 1_920, height: 1_080)
        let visible = CGRect(x: 0, y: 80, width: 1_920, height: 970)
        let limit = ScreenshotShelfGeometry.shelfTopLimit(
            visibleFrame: visible,
            screenFrame: screen,
            menuBar: ScreenshotShelfMenuBarSample(
                bottom: 1_050,
                height: 30,
                isOnScreen: true
            ),
            isMainDisplay: true,
            fallbackRevealHeight: 34
        )
        #expect(limit == 1_050)
    }

    @Test func topLimitUsesTheRealNotchBarBottomOverVisibleFrame() {
        let screen = CGRect(x: 1_920, y: 188, width: 1_470, height: 704)
        let visible = CGRect(x: 1_920, y: 188, width: 1_470, height: 672)
        let limit = ScreenshotShelfGeometry.shelfTopLimit(
            visibleFrame: visible,
            screenFrame: screen,
            menuBar: ScreenshotShelfMenuBarSample(
                bottom: 859,
                height: 33,
                isOnScreen: true
            ),
            isMainDisplay: false,
            fallbackRevealHeight: 34
        )
        #expect(visible.maxY == 860)
        #expect(limit == 859)
    }

    @Test func topLimitReservesTheHiddenBarHeight() {
        let screen = CGRect(x: 0, y: 0, width: 1_440, height: 900)
        for height in [30.0, 33.0] {
            let limit = ScreenshotShelfGeometry.shelfTopLimit(
                visibleFrame: screen,
                screenFrame: screen,
                menuBar: ScreenshotShelfMenuBarSample(
                    bottom: 900,
                    height: height,
                    isOnScreen: false
                ),
                isMainDisplay: true,
                fallbackRevealHeight: 25
            )
            let expected = 900 - height
            #expect(abs(limit - expected) < 0.0001, "height \(height)")
        }
    }

    @Test func topLimitFallsBackToTheRevealBandOnTheMainDisplay() {
        let screen = CGRect(x: 0, y: 0, width: 1_440, height: 900)
        let cases: [(CGFloat, CGFloat)] = [(28, 872), (34, 866), (0, 872), (.nan, 872)]
        for (reveal, expected) in cases {
            let limit = ScreenshotShelfGeometry.shelfTopLimit(
                visibleFrame: screen,
                screenFrame: screen,
                menuBar: nil,
                isMainDisplay: true,
                fallbackRevealHeight: reveal
            )
            #expect(limit == expected, "reveal \(reveal)")
        }
    }

    @Test func topLimitKeepsTheFullHeightOnASecondaryDisplayWithoutABar() {
        let screen = CGRect(x: 1_920, y: 0, width: 1_440, height: 900)
        let limit = ScreenshotShelfGeometry.shelfTopLimit(
            visibleFrame: screen,
            screenFrame: screen,
            menuBar: nil,
            isMainDisplay: false,
            fallbackRevealHeight: 34
        )
        #expect(limit == 900)
    }

    @Test func topLimitUsesVisibleFrameWhenTheBarIsVisibleWithoutASample() {
        let screen = CGRect(x: 0, y: 0, width: 1_920, height: 1_080)
        let visible = CGRect(x: 0, y: 0, width: 1_920, height: 860)
        let limit = ScreenshotShelfGeometry.shelfTopLimit(
            visibleFrame: visible,
            screenFrame: screen,
            menuBar: nil,
            isMainDisplay: true,
            fallbackRevealHeight: 34
        )
        #expect(limit == 860)
    }

    @Test func topLimitIgnoresAnInvalidSample() {
        let screen = CGRect(x: 0, y: 0, width: 1_440, height: 900)
        let invalidSamples = [
            ScreenshotShelfMenuBarSample(bottom: .nan, height: 30, isOnScreen: true),
            ScreenshotShelfMenuBarSample(bottom: 899, height: 0, isOnScreen: true),
            ScreenshotShelfMenuBarSample(bottom: 899, height: 65, isOnScreen: true),
            ScreenshotShelfMenuBarSample(bottom: 899, height: .nan, isOnScreen: false),
        ]
        for sample in invalidSamples {
            let limit = ScreenshotShelfGeometry.shelfTopLimit(
                visibleFrame: screen,
                screenFrame: screen,
                menuBar: sample,
                isMainDisplay: true,
                fallbackRevealHeight: 28
            )
            #expect(limit == 872)
        }
    }

    @Test func topLimitCapsAStaleOnScreenSampleByTheVisibleFrame() {
        let screen = CGRect(x: 0, y: 0, width: 1_920, height: 1_080)
        let visible = CGRect(x: 0, y: 0, width: 1_920, height: 1_050)
        let limit = ScreenshotShelfGeometry.shelfTopLimit(
            visibleFrame: visible,
            screenFrame: screen,
            menuBar: ScreenshotShelfMenuBarSample(
                bottom: 1_051,
                height: 30,
                isOnScreen: true
            ),
            isMainDisplay: true,
            fallbackRevealHeight: 34
        )
        #expect(limit == 1_050)
    }

    @Test func topLimitClampsAHiddenSampleToTheVisibleBar() {
        let screen = CGRect(x: 1_920, y: 188, width: 1_470, height: 704)
        let visible = CGRect(x: 1_920, y: 188, width: 1_470, height: 672)
        let limit = ScreenshotShelfGeometry.shelfTopLimit(
            visibleFrame: visible,
            screenFrame: screen,
            menuBar: ScreenshotShelfMenuBarSample(
                bottom: 892,
                height: 30,
                isOnScreen: false
            ),
            isMainDisplay: false,
            fallbackRevealHeight: 34
        )
        // 892 - 30 = 862 would sit two points inside the visible bar; clamp to 860.
        #expect(limit == 860)
    }

    @Test func topLimitRejectsInvalidFrames() {
        #expect(
            ScreenshotShelfGeometry.shelfTopLimit(
                visibleFrame: .zero,
                screenFrame: CGRect(x: 0, y: 0, width: 1, height: 1),
                menuBar: nil,
                isMainDisplay: true,
                fallbackRevealHeight: 28
            ) == .zero
        )
    }

    @Test func topLimitMovesTheTongueGlassToTheBarWithoutBottomOverflow() throws {
        let screen = CGRect(x: 0, y: 0, width: 1_440, height: 900)
        let limit = ScreenshotShelfGeometry.shelfTopLimit(
            visibleFrame: screen,
            screenFrame: screen,
            menuBar: ScreenshotShelfMenuBarSample(
                bottom: 900,
                height: 30,
                isOnScreen: false
            ),
            isMainDisplay: true,
            fallbackRevealHeight: 25
        )
        let visible = shrunkenVisibleFrame(screen: screen, screenFrame: screen, limit: limit)
        let composition = try #require(
            ScreenshotShelfComposer.compose(
                cardAspects: [16.0 / 10.0],
                cardHeight: 96,
                visibleFrame: visible,
                anchor: .top,
                mode: .expanded,
                idleAppearance: .tongue,
                seamBottom: limit
            )
        )
        let metrics = composition.metrics
        let glass = metrics.glassRect(
            inPanelOf: composition.panelFrame.size,
            edge: .top,
            inset: metrics.glassInset,
            topInset: ScreenshotShelfMetrics.tongueSeamCap
        )
        #expect(composition.panelFrame.maxY - glass.minY == limit)
        #expect(composition.panelFrame.minY >= visible.minY - 0.5)
        #expect(
            composition.panelFrame.maxY
                <= limit + ScreenshotShelfMetrics.tongueSeamCap + 0.5
        )
    }

    @Test func topLimitMovesTheRailTopEightPointsBelowTheBar() throws {
        let screen = CGRect(x: 0, y: 0, width: 1_440, height: 900)
        let limit = ScreenshotShelfGeometry.shelfTopLimit(
            visibleFrame: screen,
            screenFrame: screen,
            menuBar: ScreenshotShelfMenuBarSample(
                bottom: 900,
                height: 33,
                isOnScreen: false
            ),
            isMainDisplay: true,
            fallbackRevealHeight: 34
        )
        let visible = shrunkenVisibleFrame(screen: screen, screenFrame: screen, limit: limit)
        let composition = try #require(
            ScreenshotShelfComposer.compose(
                cardAspects: [16.0 / 10.0],
                cardHeight: 96,
                visibleFrame: visible,
                anchor: .top,
                mode: .expanded,
                idleAppearance: .rail,
                seamBottom: limit
            )
        )
        #expect(composition.panelFrame.maxY == limit - 8)
    }

    @Test func sideAnchorsKeepTheFullVisibleFrame() throws {
        let screen = CGRect(x: 0, y: 0, width: 1_440, height: 900)
        let visible = ScreenshotShelfGeometry.effectiveVisibleFrame(
            visibleFrame: screen,
            screenFrame: screen,
            reservingMenuBarReveal: false
        )
        let composition = try #require(
            ScreenshotShelfComposer.compose(
                cardAspects: [16.0 / 10.0],
                cardHeight: 96,
                visibleFrame: visible,
                anchor: .leading,
                mode: .expanded,
                idleAppearance: .tongue,
                seamBottom: nil
            )
        )
        #expect(composition.panelFrame.midY == visible.midY)
    }

    /// Shrinks a full usable frame to the menu bar top limit, the way the manager does.
    private func shrunkenVisibleFrame(
        screen: CGRect,
        screenFrame: CGRect,
        limit: CGFloat
    ) -> CGRect {
        var visible = ScreenshotShelfGeometry.effectiveVisibleFrame(
            visibleFrame: screen,
            screenFrame: screenFrame,
            reservingMenuBarReveal: false
        )
        visible.size.height = max(0, min(visible.height, limit - visible.minY))
        return visible
    }
}
