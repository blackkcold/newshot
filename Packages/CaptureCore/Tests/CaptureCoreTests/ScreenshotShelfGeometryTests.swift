import CoreGraphics
import SharedKit
import Testing

@testable import CaptureCore

struct ScreenshotShelfGeometryTests {
    private let rail = ScreenshotShelfMetrics.rail
    private let tongue = ScreenshotShelfMetrics.tongue

    // MARK: - Rail (the shipping appearance)

    @Test func railSitsBelowTheMenuBarAndAboveTheCardRow() {
        let visibleFrame = CGRect(x: 100, y: 50, width: 1_000, height: 700)
        let frame = ScreenshotShelfGeometry.panelFrame(
            visibleFrame: visibleFrame,
            cardWidths: [160, 240],
            cardHeight: 96,
            anchor: .top,
            metrics: rail
        )

        // Visual content: 160 + 240 + 12 spacing + 28 menu = 440; the panel adds 16 pt
        // of shadow room on each side and 24 pt below the cards.
        #expect(frame.width == 472)
        #expect(frame.height == 150)
        #expect(frame.midX == visibleFrame.midX)
        #expect(frame.maxY == visibleFrame.maxY - 8)
        #expect(frame.minY == visibleFrame.maxY - 158)

        // Rail is 16 pt below the usable top; card top is 22 pt below the rail.
        let railY = frame.maxY - rail.topInset
        #expect(railY == visibleFrame.maxY - 16)
        let cardTopY = frame.maxY - rail.cardTopOffset
        #expect(cardTopY == railY - (rail.railZone + rail.railGap))
    }

    @Test func railLineHangsExactlyOneRingAboveTheCards() {
        // The pre-tongue invariant, restored: the rail line is the ring's hanging point.
        #expect(rail.railLineY == rail.cardTopOffset - ScreenshotShelfMetrics.ringCenterAboveCard)
    }

    @Test func railReservesRoomForTheStrongestHoverShadow() {
        for cardHeight in [64.0, 96.0, 160.0] {
            let bottomRoom =
                rail.panelHeight(cardHeight: cardHeight)
                - (rail.cardTopOffset + cardHeight)
            #expect(
                bottomRoom >= ScreenshotShelfMetrics.hoverShadowBottomExtent,
                "cardHeight \(cardHeight)"
            )
        }
    }

    @Test func railAnchorsKeepThePanelInsideTheUsableFrame() {
        let visibleFrame = CGRect(x: 100, y: 50, width: 1_000, height: 700)
        for anchor in ScreenshotShelfAnchor.allCases where !anchor.isVertical {
            let frame = ScreenshotShelfGeometry.panelFrame(
                visibleFrame: visibleFrame,
                cardWidths: [160, 240],
                cardHeight: 96,
                anchor: anchor,
                metrics: rail
            )
            #expect(frame.minX >= visibleFrame.minX - 0.5, "\(anchor)")
            #expect(frame.maxX <= visibleFrame.maxX + 0.5, "\(anchor)")
            #expect(frame.minY >= visibleFrame.minY - 0.5, "\(anchor)")
            #expect(frame.maxY <= visibleFrame.maxY + 0.5, "\(anchor)")
        }
    }

    @Test func railTopLeadingAndTrailingSitFlushWithTheUsableEdges() {
        let visibleFrame = CGRect(x: 100, y: 50, width: 1_000, height: 700)
        let leading = ScreenshotShelfGeometry.panelFrame(
            visibleFrame: visibleFrame,
            cardWidths: [160, 240],
            cardHeight: 96,
            anchor: .topLeading,
            metrics: rail
        )
        let trailing = ScreenshotShelfGeometry.panelFrame(
            visibleFrame: visibleFrame,
            cardWidths: [160, 240],
            cardHeight: 96,
            anchor: .topTrailing,
            metrics: rail
        )

        #expect(leading.minX == visibleFrame.minX)
        #expect(trailing.maxX == visibleFrame.maxX)
    }

    @Test func collapsedRailIsTheTightHandle() {
        let expanded = CGRect(x: 0, y: 500, width: 472, height: 150)
        let collapsed = ScreenshotShelfGeometry.collapsedFrame(
            expandedFrame: expanded,
            metrics: rail
        )
        #expect(collapsed.width == ScreenshotShelfMetrics.collapsedHandleWidth)
        #expect(collapsed.height == ScreenshotShelfMetrics.collapsedHandleHeight)
        #expect(collapsed.midX == expanded.midX)
        #expect(collapsed.maxY == expanded.maxY)
    }

    @Test func sixRailCardsAtMaximumHeightFitWithoutOverflowingTheScreen() {
        let naturalWidths = Array(repeating: CGFloat(284.4), count: 6)
        let visibleWidth: CGFloat = 1_470
        let fitted = ScreenshotShelfGeometry.fittedCardWidths(
            naturalWidths: naturalWidths,
            availableWidth: visibleWidth,
            metrics: rail
        )

        #expect(fitted.count == 6)
        let contentWidth =
            fitted.reduce(0, +)
            + rail.cardSpacing * 5
            + rail.endMenuWidth
        #expect(contentWidth <= visibleWidth - rail.screenMargin * 2 + 0.5)
        #expect(fitted.allSatisfy { $0 > 0 })

        let frame = ScreenshotShelfGeometry.panelFrame(
            visibleFrame: CGRect(x: 0, y: 0, width: visibleWidth, height: 900),
            cardWidths: fitted,
            cardHeight: 160,
            anchor: .top,
            metrics: rail
        )
        #expect(frame.width <= naturalWidths.reduce(0, +) + 0.5 || frame.width <= visibleWidth)
    }

    @Test func veryNarrowDisplaysStillReturnAPositiveRailPanel() {
        let fitted = ScreenshotShelfGeometry.fittedCardWidths(
            naturalWidths: [180, 220, 140],
            availableWidth: 300,
            metrics: rail
        )
        #expect(fitted.count == 3)
        #expect(fitted.allSatisfy { $0 >= 1 })

        let frame = ScreenshotShelfGeometry.panelFrame(
            visibleFrame: CGRect(x: 50, y: 20, width: 300, height: 600),
            cardWidths: fitted,
            cardHeight: 96,
            anchor: .top,
            metrics: rail
        )
        #expect(frame.width > 0)
        #expect(frame.width <= 300)
        #expect(frame.height == 150)
    }

    @Test func railRejectsScreensThatCannotHoldTheHandleAndShadow() {
        #expect(
            ScreenshotShelfGeometry.panelFrame(
                visibleFrame: CGRect(x: 10, y: 20, width: 20, height: 100),
                cardWidths: [80],
                cardHeight: 40,
                anchor: .top,
                metrics: rail
            ) == .zero
        )
        #expect(
            ScreenshotShelfGeometry.panelFrame(
                visibleFrame: CGRect(x: 10, y: 20, width: 400, height: 30),
                cardWidths: [80],
                cardHeight: 40,
                anchor: .top,
                metrics: rail
            ) == .zero
        )
    }

    // MARK: - Tongue

    @Test func tonguePanelHangsOnTheSeamAndKeepsTheGlassAroundItsCards() {
        let visibleFrame = CGRect(x: 100, y: 50, width: 1_000, height: 700)
        let frame = ScreenshotShelfGeometry.panelFrame(
            visibleFrame: visibleFrame,
            cardWidths: [160, 240],
            cardHeight: 96,
            anchor: .top,
            metrics: tongue
        )

        // Cards: 160 + 240 + 4 spacing + (10 pt fillet + 6 pt breathing room) per side = 436 pt of
        // glass, plus the 20 pt transparent shadow margin on each side.
        #expect(frame.width == 476)
        // 16 pt above the cards, 10 pt below them inside the glass (the bottom fillet), 20 pt
        // shadow room below, plus the 2 pt seam cap.
        #expect(frame.height == 144)
        #expect(frame.midX == visibleFrame.midX)
        // The window extends two points above the menu bar; the visible tongue starts at the bar.
        #expect(frame.maxY == visibleFrame.maxY + ScreenshotShelfMetrics.tongueSeamCap)

        let surface = tongue.surfaceWidth(cardWidths: [160, 240])
        #expect(surface == 436)
        #expect(tongue.surfaceHeight(panelHeight: frame.height) == 122)
    }

    @Test func tongueCardRowIsCentredInsideTheGlass() {
        // One 100 pt card in the 209 pt minimum glass: the row sits at 30 + 44.5, not at 20.
        let narrow = tongue.cardBand(
            inPanelOf: CGSize(width: tongue.panelWidth(cardWidths: [100]), height: 133)
        )
        #expect(tongue.cardRowLeading(in: narrow, cardWidths: [100]) == 74.5)
        // Three cards at the design size leave exactly the 6 pt glass padding.
        let design = tongue.cardBand(
            inPanelOf: CGSize(width: tongue.panelWidth(cardWidths: [100, 100, 100]), height: 133)
        )
        #expect(tongue.cardRowLeading(in: design, cardWidths: [100, 100, 100]) == 36)
    }

    @Test func railGlassRectIsTheWholeWindow() {
        // The rail's window is its visible area: no transparent glass margin, no offset row.
        let metrics = ScreenshotShelfMetrics.rail
        let width = metrics.panelWidth(cardWidths: [168, 168])
        let size = CGSize(width: width, height: metrics.panelHeight(cardHeight: 108))
        #expect(metrics.glassRect(inPanelOf: size) == CGRect(origin: .zero, size: size))
        #expect(metrics.glassInset == 0)
        // The row still starts at the rail's 16 pt window inset, exactly as before the tongue.
        let glass = metrics.glassRect(inPanelOf: size)
        #expect(metrics.cardRowLeading(in: glass, cardWidths: [168, 168]) == 16)
    }

    @Test func collapsedGlassFillsTheTightWindowAndExpandedKeepsItsShadowRoom() {
        // The collapsed window is tight to the tongue except for the 2 pt contact-shadow band the
        // window now keeps below the glass, so the glass stays the 209 × 19.2 idle slab.
        let collapsed = CGSize(width: 209, height: 21.2)
        #expect(
            tongue.glassRect(inPanelOf: collapsed, edge: .top, inset: 0, bottomInset: 2)
                == CGRect(x: 0, y: 0, width: 209, height: 19.2)
        )
        #expect(
            tongue.glassRect(
                inPanelOf: CGSize(width: 21.2, height: 209),
                edge: .leading,
                inset: 0,
                bottomInset: 2
            )
                == CGRect(x: 0, y: 0, width: 19.2, height: 209)
        )
        // The bottom band is opt-in: without it the tight window still *is* the glass.
        #expect(
            tongue.glassRect(inPanelOf: collapsed, edge: .top, inset: 0)
                == CGRect(origin: .zero, size: collapsed)
        )
        // The expanded panel keeps its 20 pt shadow room and the 343.2 × 122 glass.
        #expect(
            tongue.glassRect(inPanelOf: CGSize(width: 383.2, height: 142), edge: .top)
                == CGRect(x: 20, y: 0, width: 343.2, height: 122)
        )
        #expect(tongue.glassInset == 20)
    }

    @Test func tongueGlassRectKeepsTheSeamFlush() {
        let size = CGSize(width: 360, height: 133)
        let top = tongue.glassRect(inPanelOf: size, edge: .top)
        #expect(top == CGRect(x: 20, y: 0, width: 320, height: 113))
        // A side shelf loses the transparent margin only on the non-seam side.
        let leading = tongue.glassRect(inPanelOf: CGSize(width: 133, height: 300), edge: .leading)
        #expect(leading == CGRect(x: 0, y: 20, width: 113, height: 260))
        let trailing = tongue.glassRect(inPanelOf: CGSize(width: 133, height: 300), edge: .trailing)
        #expect(trailing == CGRect(x: 20, y: 20, width: 113, height: 260))
    }

    @Test func tongueCardRowStartsBelowTheInvertedFillets() {
        let frame = ScreenshotShelfGeometry.panelFrame(
            visibleFrame: CGRect(x: 0, y: 0, width: 1_000, height: 700),
            cardWidths: [160],
            cardHeight: 96,
            anchor: .top,
            metrics: tongue
        )
        let cardTopY = frame.maxY - tongue.cardTopOffset
        #expect(cardTopY == frame.maxY - 16)
        // The fillet never reaches the cards.
        #expect(tongue.cardTopOffset >= ScreenshotShelfMetrics.panelTopRadius)
    }

    @Test func tongueKeepsBreathingRoomBelowTheCards() {
        for cardHeight in [64.0, 96.0, 160.0] {
            let bottomRoom =
                tongue.panelHeight(cardHeight: cardHeight)
                - (tongue.cardTopOffset + cardHeight)
            #expect(bottomRoom >= 6, "cardHeight \(cardHeight)")
        }
    }

    @Test func allTongueAnchorsKeepThePanelInsideTheUsableFrame() {
        let visibleFrame = CGRect(x: 100, y: 50, width: 1_000, height: 700)
        for anchor in ScreenshotShelfAnchor.allCases where !anchor.isVertical {
            let frame = ScreenshotShelfGeometry.panelFrame(
                visibleFrame: visibleFrame,
                cardWidths: [160, 240],
                cardHeight: 96,
                anchor: anchor,
                metrics: tongue
            )
            #expect(frame.minX >= visibleFrame.minX - 0.5, "\(anchor)")
            #expect(frame.maxX <= visibleFrame.maxX + 0.5, "\(anchor)")
            #expect(frame.minY >= visibleFrame.minY - 0.5, "\(anchor)")
            #expect(
                frame.maxY <= visibleFrame.maxY + ScreenshotShelfMetrics.tongueSeamCap,
                "\(anchor)"
            )
        }
    }

    @Test func singleCardPanelNeverGetsNarrowerThanTheTongue() {
        let frame = ScreenshotShelfGeometry.panelFrame(
            visibleFrame: CGRect(x: 0, y: 0, width: 1_000, height: 700),
            cardWidths: [100],
            cardHeight: 90,
            anchor: .top,
            metrics: tongue
        )
        #expect(frame.width == ScreenshotShelfMetrics.minimumPanelWidth + tongue.shadowInset * 2)
        #expect(frame.height == 138)
    }

    @Test func threeDefaultCardsPayForTheFilletAroundTheDesignRow() {
        let frame = ScreenshotShelfGeometry.panelFrame(
            visibleFrame: CGRect(x: 0, y: 0, width: 1_440, height: 900),
            cardWidths: [100, 100, 100],
            cardHeight: 90,
            anchor: .top,
            metrics: tongue
        )
        // The design file's 320 × 113 glass only left 6 pt of padding, all of which the 10 pt
        // fillet consumed. The same row now gets 340 × 116 of glass: the outline's straight edge
        // is 16 pt from each card, and the visible card margin is the designed 6 pt.
        #expect(tongue.surfaceWidth(cardWidths: [100, 100, 100]) == 340)
        #expect(tongue.surfaceHeight(panelHeight: frame.height) == 116)
        #expect(frame.width == 380)
        #expect(frame.height == 138)
    }

    @Test func veryNarrowDisplaysStillReturnAPositiveTonguePanel() {
        let fitted = ScreenshotShelfGeometry.fittedCardWidths(
            naturalWidths: [180, 220, 140],
            availableWidth: 300,
            metrics: tongue
        )
        #expect(fitted.count == 3)
        #expect(fitted.allSatisfy { $0 >= 1 })

        let frame = ScreenshotShelfGeometry.panelFrame(
            visibleFrame: CGRect(x: 50, y: 20, width: 300, height: 600),
            cardWidths: fitted,
            cardHeight: 96,
            anchor: .top,
            metrics: tongue
        )
        #expect(frame.width > 0)
        #expect(frame.width <= 300)
        #expect(frame.height == 144)
    }

    @Test func invalidGeometryReturnsZero() {
        #expect(
            ScreenshotShelfGeometry.panelFrame(
                visibleFrame: CGRect(x: 10, y: 20, width: 20, height: 100),
                cardWidths: [80],
                cardHeight: 40,
                anchor: .top,
                metrics: tongue
            ) == .zero
        )
        #expect(
            ScreenshotShelfGeometry.panelFrame(
                visibleFrame: CGRect(x: 10, y: 20, width: 400, height: 30),
                cardWidths: [80],
                cardHeight: 40,
                anchor: .top,
                metrics: tongue
            ) == .zero
        )
        #expect(
            ScreenshotShelfGeometry.fittedCardWidths(
                naturalWidths: [80],
                availableWidth: 0,
                metrics: tongue
            ) == []
        )
        #expect(
            ScreenshotShelfGeometry.collapsedFrame(
                expandedFrame: .zero,
                metrics: tongue
            ) == .zero
        )
    }

    @Test func effectiveVisibleFrameReservesOnlyTheAutoHiddenMenuBar() {
        let screen = CGRect(x: 0, y: 0, width: 1_000, height: 1_000)
        let effective = ScreenshotShelfGeometry.effectiveVisibleFrame(
            visibleFrame: screen,
            screenFrame: screen
        )

        #expect(effective.minY == 0)
        #expect(effective.maxY == 972)
    }

    @Test func effectiveVisibleFrameWithoutTheReservationKeepsTheFullHeight() {
        let screen = CGRect(x: 0, y: 0, width: 1_000, height: 1_000)
        // The primitive still exists for callers that own their seam (the shelf's top limit is
        // resolved separately by `shelfTopLimit`); this pins the raw frame, not the shelf's
        // placement. The 28 pt band is covered by the test above.
        let unreserved = ScreenshotShelfGeometry.effectiveVisibleFrame(
            visibleFrame: screen,
            screenFrame: screen,
            reservingMenuBarReveal: false
        )
        #expect(unreserved.maxY == 1_000)
        #expect(
            ScreenshotShelfGeometry.effectiveVisibleFrame(
                visibleFrame: screen,
                screenFrame: screen
            ).maxY == 972
        )
    }

    @Test func effectiveVisibleFrameLeavesVisibleBarsAlone() {
        let screen = CGRect(x: 0, y: 0, width: 1_440, height: 900)
        let visible = CGRect(x: 0, y: 85, width: 1_440, height: 785)

        #expect(
            ScreenshotShelfGeometry.effectiveVisibleFrame(
                visibleFrame: visible,
                screenFrame: screen
            ) == visible
        )
    }

}
