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

    @Test func shelfKeepsItsSeamAtTheScreenTopWhenTheMenuBarAutoHides() {
        let screen = CGRect(x: 0, y: 0, width: 1_000, height: 1_000)
        // The shelf must not inherit the 28 pt menu-bar reveal band: that band is for panels that
        // float inside the screen, and it used to push the tongue to 27.5 pt below the edge.
        let seam = ScreenshotShelfGeometry.effectiveVisibleFrame(
            visibleFrame: screen,
            screenFrame: screen,
            reservingMenuBarReveal: false
        )
        #expect(seam.maxY == 1_000)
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
