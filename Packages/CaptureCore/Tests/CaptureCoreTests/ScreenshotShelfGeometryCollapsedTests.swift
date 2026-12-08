import CoreGraphics
import SharedKit
import Testing

@testable import CaptureCore

/// Collapsed, side-attached, and drag-preview placement.
struct ScreenshotShelfGeometryCollapsedTests {
    private let tongue = ScreenshotShelfMetrics.tongue

    @Test func dragPreviewFrameReservesRoomForHangerAndPadding() {
        let frame = ScreenshotShelfGeometry.dragPreviewFrame(
            cardTopLeft: CGPoint(x: 100, y: 700),
            cardWidth: 200,
            cardHeight: 150,
            padding: 32,
            hangerHeight: 23
        )

        #expect(frame == CGRect(x: 68, y: 518, width: 264, height: 237))
        #expect(frame.minX + 32 == 100)
        #expect(frame.maxY - 32 - 23 == 700)
    }

    @Test func dragPreviewFrameWithoutAHangerIsTight() {
        let frame = ScreenshotShelfGeometry.dragPreviewFrame(
            cardTopLeft: CGPoint(x: 100, y: 700),
            cardWidth: 200,
            cardHeight: 150,
            padding: 32,
            hangerHeight: 0
        )

        #expect(frame == CGRect(x: 68, y: 518, width: 264, height: 214))
        #expect(frame.maxY - 32 == 700)
    }

    @Test func dragPreviewFrameRejectsInvalidInput() {
        #expect(
            ScreenshotShelfGeometry.dragPreviewFrame(
                cardTopLeft: .zero,
                cardWidth: 0,
                cardHeight: 150,
                padding: 32,
                hangerHeight: 23
            ) == .zero
        )
        #expect(
            ScreenshotShelfGeometry.dragPreviewFrame(
                cardTopLeft: .zero,
                cardWidth: 200,
                cardHeight: 150,
                padding: -1,
                hangerHeight: 23
            ) == .zero
        )
    }

    @Test func shelfScreenTopLeftFlipsAppKitYAxis() {
        let point = ScreenshotShelfGeometry.shelfScreenTopLeft(
            panelFrame: CGRect(x: 100, y: 500, width: 300, height: 200),
            localX: 20,
            localY: 30
        )
        #expect(point == CGPoint(x: 120, y: 670))
        #expect(
            ScreenshotShelfGeometry.shelfScreenTopLeft(
                panelFrame: .zero,
                localX: .infinity,
                localY: 0
            ) == .zero
        )
    }

    @Test func collapsedTongueStaysInsideTheExpandedFrameForAllTopAnchors() {
        let visibleFrame = CGRect(x: 100, y: 50, width: 1_000, height: 700)
        for anchor in ScreenshotShelfAnchor.allCases where !anchor.isVertical {
            let expanded = ScreenshotShelfGeometry.panelFrame(
                visibleFrame: visibleFrame,
                cardWidths: [160, 240],
                cardHeight: 96,
                anchor: anchor,
                metrics: tongue
            )
            let collapsed = ScreenshotShelfGeometry.collapsedFrame(
                expandedFrame: expanded,
                metrics: tongue
            )

            #expect(collapsed.maxY == expanded.maxY, "\(anchor)")
            #expect(collapsed.midX == expanded.midX, "\(anchor)")
            #expect(
                collapsed.width == ScreenshotShelfMetrics.collapsedTongue.width,
                "\(anchor)"
            )
            #expect(
                collapsed.height == ScreenshotShelfMetrics.tongueCollapsedWindowHeight,
                "\(anchor)"
            )
            #expect(collapsed.minX >= expanded.minX - 0.5, "\(anchor)")
            #expect(collapsed.maxX <= expanded.maxX + 0.5, "\(anchor)")
            #expect(collapsed.minY >= expanded.minY - 0.5, "\(anchor)")
        }
    }

    @Test func collapsedTongueWindowAddsTwoPointsAboveTheGlassBottom() {
        let expanded = CGRect(x: 100, y: 200, width: 383.2, height: 144)
        let collapsed = ScreenshotShelfGeometry.collapsedFrame(
            expandedFrame: expanded,
            metrics: tongue
        )
        // 24 pt window: 2 pt seam cap + 19.2 pt visible glass + 2.8 pt contact band.
        #expect(abs(collapsed.width - 209) < 0.001)
        #expect(abs(collapsed.height - 24) < 0.001)
        #expect(abs(collapsed.maxY - expanded.maxY) < 0.001)
        #expect(abs(collapsed.midX - expanded.midX) < 0.001)
        #expect(
            tongue.glassRect(
                inPanelOf: collapsed.size,
                edge: .top,
                inset: 0,
                topInset: ScreenshotShelfMetrics.tongueSeamCap,
                bottomInset: ScreenshotShelfMetrics.tongueCollapsedBottomInset
            ) == CGRect(x: 0, y: 2, width: 209, height: 19.2)
        )
    }

    @Test func tongueTopShapeStartsAtTheMenuBarBottom() {
        let visibleFrame = CGRect(x: 100, y: 50, width: 1_000, height: 700)
        let panel = ScreenshotShelfGeometry.panelFrame(
            visibleFrame: visibleFrame,
            cardWidths: [160],
            cardHeight: 96,
            anchor: .top,
            metrics: tongue,
            seamBottom: visibleFrame.maxY
        )
        // The window extends two points above the real seam; the shape starts at the seam.
        #expect(panel.maxY == visibleFrame.maxY + ScreenshotShelfMetrics.tongueSeamCap)
        let collapsed = ScreenshotShelfGeometry.collapsedFrame(
            expandedFrame: panel,
            metrics: tongue
        )
        let glass = tongue.glassRect(
            inPanelOf: collapsed.size,
            edge: .top,
            inset: 0,
            topInset: ScreenshotShelfMetrics.tongueSeamCap,
            bottomInset: ScreenshotShelfMetrics.tongueCollapsedBottomInset
        )
        #expect(glass.minY == ScreenshotShelfMetrics.tongueSeamCap)
        #expect(glass.height == ScreenshotShelfMetrics.collapsedTongue.height)
        // The visible top edge is the bar bottom, not the window top.
        #expect(collapsed.maxY - glass.minY == visibleFrame.maxY)
        #expect(ScreenshotShelfMetrics.tongueCollapsedWindowHeight == 24)
    }

    @Test func menuBarBottomConversionUsesWindowServerBounds() {
        // DELL: 1080 - (0 + 30) = 1050.
        #expect(
            ScreenshotShelfGeometry.menuBarBottom(
                mainScreenMaxY: 1_080,
                menuBarBounds: CGRect(x: 0, y: 0, width: 1_920, height: 30)
            ) == 1_050
        )
        // Built-in: 1080 - (188 + 33) = 859, one point below visibleFrame.maxY.
        #expect(
            ScreenshotShelfGeometry.menuBarBottom(
                mainScreenMaxY: 1_080,
                menuBarBounds: CGRect(x: 1_920, y: 188, width: 1_470, height: 33)
            ) == 859
        )
    }

    @Test func tongueSeamUsesTheRealMenuBarBottomOnBothDisplayProfiles() {
        // DELL: visibleFrame.maxY == menu bar bottom. Built-in: visibleFrame is one point above
        // the real bar bottom. Both must put the visible glass on the bar, not on visibleFrame.
        let profiles: [(visibleMaxY: CGFloat, barBottom: CGFloat)] = [
            (1_050, 1_050),
            (860, 859),
        ]
        for profile in profiles {
            let visibleFrame = CGRect(x: 0, y: 0, width: 1_920, height: profile.visibleMaxY)
            let panel = ScreenshotShelfGeometry.panelFrame(
                visibleFrame: visibleFrame,
                cardWidths: [160, 240],
                cardHeight: 96,
                anchor: .top,
                metrics: tongue,
                seamBottom: profile.barBottom
            )
            let collapsed = ScreenshotShelfGeometry.collapsedFrame(
                expandedFrame: panel,
                metrics: tongue
            )
            let glass = tongue.glassRect(
                inPanelOf: collapsed.size,
                edge: .top,
                inset: 0,
                topInset: ScreenshotShelfMetrics.tongueSeamCap,
                bottomInset: ScreenshotShelfMetrics.tongueCollapsedBottomInset
            )
            #expect(panel.maxY == profile.barBottom + ScreenshotShelfMetrics.tongueSeamCap)
            #expect(collapsed.maxY == panel.maxY)
            #expect(glass.minY == ScreenshotShelfMetrics.tongueSeamCap)
            #expect(glass.height == ScreenshotShelfMetrics.collapsedTongue.height)
            #expect(collapsed.maxY - glass.minY == profile.barBottom)
        }
    }

    @Test func verticalCollapsedWindowGrowsInwardOnly() {
        let panel = CGRect(x: 0, y: 50, width: 132, height: 344)
        let leading = ScreenshotShelfGeometry.verticalCollapsedFrame(
            panelFrame: panel,
            edge: .leading,
            metrics: tongue
        )
        #expect(leading.minX == panel.minX)
        #expect(abs(leading.width - 21.2) < 0.001)
        #expect(abs(leading.height - 209) < 0.001)
        #expect(abs(leading.midY - panel.midY) < 0.001)

        let trailing = ScreenshotShelfGeometry.verticalCollapsedFrame(
            panelFrame: panel,
            edge: .trailing,
            metrics: tongue
        )
        #expect(trailing.maxX == panel.maxX)
        #expect(abs(trailing.width - 21.2) < 0.001)
        // The 19.2 pt glass keeps its seam side flush with the window.
        #expect(
            tongue.glassRect(
                inPanelOf: trailing.size,
                edge: .trailing,
                inset: 0,
                bottomInset: 2
            ) == CGRect(x: 2, y: 0, width: 19.2, height: 209)
        )
    }

    @Test func verticalPanelStacksCardsAndHugsTheEdge() {
        let visibleFrame = CGRect(x: 0, y: 25, width: 1_440, height: 875)
        let frame = ScreenshotShelfGeometry.verticalPanelFrame(
            visibleFrame: visibleFrame,
            cardWidths: [100, 100, 100],
            cardHeight: 90,
            edge: .leading,
            metrics: tongue
        )
        // Widest card plus 6 pt of glass room per side, plus 20 pt of shadow room.
        #expect(frame.width == 132)
        // 16 top pad + 3 × 90 + 2 × 4 spacing + 10 bottom pad (the rounded end), plus 20 pt
        // shadow room per side.
        #expect(frame.height == 344)
        #expect(frame.minX == visibleFrame.minX)
        #expect(frame.midY == visibleFrame.midY)

        let trailing = ScreenshotShelfGeometry.verticalPanelFrame(
            visibleFrame: visibleFrame,
            cardWidths: [100, 100, 100],
            cardHeight: 90,
            edge: .trailing,
            metrics: tongue
        )
        #expect(trailing.maxX == visibleFrame.maxX)
        #expect(trailing.width == frame.width)
    }

    @Test func verticalPanelNeverShorterThanTheTongue() {
        let frame = ScreenshotShelfGeometry.verticalPanelFrame(
            visibleFrame: CGRect(x: 0, y: 0, width: 1_440, height: 900),
            cardWidths: [100],
            cardHeight: 90,
            edge: .leading,
            metrics: tongue
        )
        let minimumSurface =
            ScreenshotShelfMetrics.collapsedTongue.width + tongue.shadowInset * 2
        #expect(frame.height == minimumSurface)
    }

    @Test func verticalTongueIsCentredOnTheEdgeOfThePanel() {
        let panel = ScreenshotShelfGeometry.verticalPanelFrame(
            visibleFrame: CGRect(x: 0, y: 0, width: 1_440, height: 900),
            cardWidths: [100, 100, 100],
            cardHeight: 90,
            edge: .trailing,
            metrics: tongue
        )
        let collapsed = ScreenshotShelfGeometry.verticalCollapsedFrame(
            panelFrame: panel,
            edge: .trailing,
            metrics: tongue
        )
        // The idle window is the tongue plus the 2 pt contact-shadow band on the inner side; the
        // seam side does not move.
        #expect(collapsed.width == ScreenshotShelfMetrics.collapsedTongue.height + 2)
        #expect(collapsed.height == ScreenshotShelfMetrics.collapsedTongue.width)
        #expect(collapsed.maxX == panel.maxX)
        #expect(collapsed.midY == panel.midY)
        #expect(collapsed.minY >= panel.minY)
        #expect(collapsed.maxY <= panel.maxY)
    }

    @Test func verticalPanelRejectsTheTopEdgeAndTinyScreens() {
        #expect(
            ScreenshotShelfGeometry.verticalPanelFrame(
                visibleFrame: CGRect(x: 0, y: 0, width: 1_440, height: 900),
                cardWidths: [100],
                cardHeight: 90,
                edge: .top,
                metrics: tongue
            ) == .zero
        )
        #expect(
            ScreenshotShelfGeometry.verticalPanelFrame(
                visibleFrame: CGRect(x: 0, y: 0, width: 20, height: 100),
                cardWidths: [100],
                cardHeight: 90,
                edge: .leading,
                metrics: tongue
            ) == .zero
        )
    }
}
