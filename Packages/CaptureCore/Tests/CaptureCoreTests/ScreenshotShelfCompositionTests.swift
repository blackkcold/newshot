import CoreGraphics
import SharedKit
import Testing

@testable import CaptureCore

@Suite("Shelf composition")
struct ScreenshotShelfCompositionTests {
    private let visibleFrame = CGRect(x: 0, y: 0, width: 1_440, height: 860)
    /// Three 100 × 90 captures at the 90 pt design card height.
    private let aspects: [CGFloat] = Array(repeating: 100.0 / 90.0, count: 3)

    @Test func topShelfMatchesTheDesignPanelAndTongue() throws {
        let composition = try #require(compose(anchor: .top, mode: .expanded, appearance: .tongue))

        // The visible glass: 3 × 100 pt cards + 2 × 4 pt spacing + the 10 pt fillet and 6 pt
        // breathing room per side. The design file's 320 pt glass did not pay for the fillet, so
        // the row crossed the drawn edge by 4 pt; the glass is now 20 pt wider.
        #expect(abs(composition.metrics.surfaceWidth(cardWidths: composition.cardWidths) - 340) < 0.001)
        // The window adds 20 pt of transparent shadow room per side.
        #expect(abs(composition.panelFrame.width - 380) < 0.001)
        // 16 pt top pad + 90 pt card + 10 pt bottom fillet + 20 pt shadow room + 2 pt seam cap.
        #expect(abs(composition.panelFrame.height - 138) < 0.001)
        #expect(abs(composition.tongueFrame.width - 209) < 0.001)
        // The idle window is the 2 pt cap + 19.2 pt glass + 2.8 pt contact band.
        #expect(abs(composition.tongueFrame.height - 24) < 0.001)
        #expect(abs(composition.tongueFrame.midX - composition.panelFrame.midX) < 0.001)
        #expect(
            abs(
                composition.panelFrame.maxY
                    - (visibleFrame.maxY + ScreenshotShelfMetrics.tongueSeamCap)
            ) < 0.001
        )
    }

    @Test func menuBarWindowIsTightToTheGlass() throws {
        let composition = try #require(
            compose(
                anchor: .top,
                mode: .expanded,
                appearance: .tongue,
                surfaceStyle: .menuBar
            )
        )
        #expect(composition.metrics.shadowInset == 0)
        #expect(composition.metrics.shadowBottomInset == 0)
        #expect(
            abs(
                composition.panelFrame.width
                    - composition.metrics.surfaceWidth(cardWidths: composition.cardWidths)
            ) < 0.001
        )
        // 2 pt seam cap + 16 pt top pad + 90 pt card + 10 pt bottom fillet. No shadow room.
        #expect(abs(composition.panelFrame.height - 118) < 0.001)
    }

    @Test func railShelfKeepsThePreTongueFrames() throws {
        let composition = try #require(compose(anchor: .top, mode: .expanded, appearance: .rail))

        // 3 × 100 + 2 × 4? No: the rail keeps its 12 pt spacing and 28 pt action menu.
        #expect(abs(composition.panelFrame.width - (300 + 24 + 28 + 32)) < 0.001)
        #expect(abs(composition.panelFrame.height - (30 + 90 + 24)) < 0.001)
        #expect(abs(composition.panelFrame.maxY - (visibleFrame.maxY - 8)) < 0.001)
        #expect(abs(composition.tongueFrame.width - ScreenshotShelfMetrics.collapsedHandleWidth) < 0.001)
        #expect(abs(composition.tongueFrame.height - ScreenshotShelfMetrics.collapsedHandleHeight) < 0.001)
    }

    @Test func railShelfIgnoresTheMenuBarSurfaceStyle() throws {
        // The Menu Bar treatment describes the tongue's glass, not a second layout family. A rail
        // is a hairline with its own shadow room and action menu, so selecting the style while
        // the tongue is active and then switching the idle appearance back to the rail must not
        // drag the rail up to the menu bar or clip its hangers.
        let composition = try #require(
            compose(
                anchor: .top,
                mode: .expanded,
                appearance: .rail,
                surfaceStyle: .menuBar
            )
        )

        #expect(composition.metrics.appearance == .rail)
        #expect(composition.idleAppearance == .rail)
        #expect(abs(composition.panelFrame.width - (300 + 24 + 28 + 32)) < 0.001)
        #expect(abs(composition.panelFrame.height - (30 + 90 + 24)) < 0.001)
        #expect(abs(composition.panelFrame.maxY - (visibleFrame.maxY - 8)) < 0.001)
        #expect(abs(composition.tongueFrame.width - ScreenshotShelfMetrics.collapsedHandleWidth) < 0.001)
        #expect(abs(composition.tongueFrame.height - ScreenshotShelfMetrics.collapsedHandleHeight) < 0.001)
    }

    @Test func menuBarPresetAppliesOnlyToTheTongue() {
        #expect(ScreenshotShelfMetrics.preset(for: .rail, surfaceStyle: .menuBar) == .rail)
        #expect(ScreenshotShelfMetrics.preset(for: .tongue, surfaceStyle: .menuBar) == .menuBar)
        #expect(ScreenshotShelfMetrics.preset(for: .rail, surfaceStyle: .glass) == .rail)
        #expect(ScreenshotShelfMetrics.preset(for: .tongue, surfaceStyle: .glass) == .tongue)
        #expect(ScreenshotShelfMetrics.preset(for: .rail, surfaceStyle: .liquidGlass) == .rail)
        #expect(ScreenshotShelfMetrics.preset(for: .tongue, surfaceStyle: .liquidGlass) == .tongue)
    }

    @Test func compositionMetricsAlwaysMatchThePaintedAppearance() throws {
        // The view paints rail or tongue from `idleAppearance` alone. If the metrics come from the
        // other family, the rail is laid out in a tongue window: its line lands on the menu bar,
        // the hangers are clipped, the cards sit about 22 pt too high, and the idle handle grows
        // from 56 × 14 to the 209 × 24 tongue window.
        let anchors: [ScreenshotShelfAnchor] = [
            .top, .topLeading, .topTrailing, .leading, .trailing,
        ]
        for mode in [ScreenshotShelfMode.expanded, .collapsed] {
            let modeLabel = mode == .collapsed ? "collapsed" : "expanded"
            for appearance in ScreenshotShelfIdleAppearance.allCases {
                for style in ScreenshotShelfSurfaceStyle.allCases {
                    for anchor in anchors {
                        let composition = try #require(
                            ScreenshotShelfComposer.compose(
                                cardAspects: aspects,
                                cardHeight: 90,
                                visibleFrame: visibleFrame,
                                anchor: anchor,
                                mode: mode,
                                idleAppearance: appearance,
                                surfaceStyle: style
                            )
                        )
                        let label =
                            "\(modeLabel) + \(appearance.rawValue) + \(style.rawValue) + \(anchor.rawValue)"
                        #expect(
                            composition.metrics.appearance == composition.idleAppearance,
                            "\(label)"
                        )
                        guard mode == .collapsed else { continue }
                        #expect(composition.panelFrame == composition.tongueFrame, "\(label)")
                        if composition.idleAppearance == .rail {
                            #expect(
                                abs(
                                    composition.panelFrame.width
                                        - ScreenshotShelfMetrics.collapsedHandleWidth
                                ) < 0.001,
                                "\(label)"
                            )
                            #expect(
                                abs(
                                    composition.panelFrame.height
                                        - ScreenshotShelfMetrics.collapsedHandleHeight
                                ) < 0.001,
                                "\(label)"
                            )
                        }
                    }
                }
            }
        }
    }

    @Test func leadingShelfStacksCardsIntoAColumn() throws {
        let composition = try #require(compose(anchor: .leading, mode: .expanded, appearance: .rail))

        // Even when the configured appearance is the rail, a side seam uses the tongue.
        #expect(composition.idleAppearance == .tongue)
        // Widest card 100 pt + 6 pt glass room per side + 20 pt shadow room.
        #expect(abs(composition.panelFrame.width - 132) < 0.001)
        // 16 + 3 × 90 + 2 × 4 + 10 (the bottom fillet), plus 20 pt shadow room above and below.
        #expect(abs(composition.panelFrame.height - 344) < 0.001)
        #expect(composition.panelFrame.height >= ScreenshotShelfMetrics.collapsedTongue.width)
        // The side tongue is the same tight slab, rotated: 21.2 × 209, with the extra 2 pt band on
        // the inner side of the seam.
        #expect(abs(composition.tongueFrame.width - 21.2) < 0.001)
        #expect(abs(composition.tongueFrame.height - 209) < 0.001)
    }

    @Test func collapsedShelfPresentsTheTongueCentredInTheExpandedPanel() throws {
        let expanded = try #require(compose(anchor: .top, mode: .expanded, appearance: .tongue))
        let collapsed = try #require(compose(anchor: .top, mode: .collapsed, appearance: .tongue))

        #expect(collapsed.panelFrame == collapsed.tongueFrame)
        #expect(abs(collapsed.panelFrame.midX - expanded.panelFrame.midX) < 0.001)
        #expect(abs(collapsed.panelFrame.maxY - expanded.panelFrame.maxY) < 0.001)
    }

    @Test func cardRowStaysInsideTheGlassForTwoAndFiveCards() throws {
        // The row must be centred in the card band and, more than that, stay inside the drawn
        // outline. Two cards and five cards (one at the 220 pt cap) both keep the configured
        // 6 pt of breathing room from the tongue's straight side edge.
        let sets: [[CGFloat]] = [
            [100.0 / 90.0, 100.0 / 90.0],
            [100.0 / 90.0, 100.0 / 90.0, 2_200.0 / 960.0, 900.0 / 1_600.0, 100.0 / 90.0],
        ]
        for cardAspects in sets {
            let composition = try #require(
                ScreenshotShelfComposer.compose(
                    cardAspects: cardAspects,
                    cardHeight: 96,
                    visibleFrame: visibleFrame,
                    anchor: .top,
                    mode: .expanded,
                    idleAppearance: .tongue
                )
            )
            let metrics = composition.metrics
            let size = composition.panelFrame.size
            let glass = metrics.glassRect(inPanelOf: size, edge: .top)
            let band = metrics.cardBand(inPanelOf: size, edge: .top)
            let shape = metrics.panelTongue(width: glass.width, height: glass.height)
            var rowOriginX = metrics.cardRowLeading(in: band, cardWidths: composition.cardWidths)
            let leading = rowOriginX - band.minX
            for (index, width) in composition.cardWidths.enumerated() {
                #expect(rowOriginX >= band.minX - 0.001, "card \(index) leading edge")
                #expect(rowOriginX + width <= band.maxX + 0.001, "card \(index) trailing edge")
                for corner in [
                    CGPoint(x: rowOriginX, y: glass.minY + metrics.cardTopOffset),
                    CGPoint(x: rowOriginX + width, y: glass.minY + metrics.cardTopOffset),
                    CGPoint(x: rowOriginX, y: glass.minY + metrics.cardTopOffset + 96),
                    CGPoint(x: rowOriginX + width, y: glass.minY + metrics.cardTopOffset + 96),
                ] {
                    let local = CGPoint(x: corner.x - glass.minX, y: corner.y - glass.minY)
                    #expect(
                        shape.contains(local, tolerance: 0.5),
                        "card \(index) corner \(corner) outside the drawn shape"
                    )
                }
                rowOriginX +=
                    width
                    + (index == composition.cardWidths.count - 1 ? 0 : metrics.cardSpacing)
            }
            let trailing = band.maxX - rowOriginX
            #expect(abs(leading - trailing) <= 0.5, "equal margins for \(cardAspects.count) cards")
            #expect(abs(leading - 6) <= 0.001, "6 pt breathing room for \(cardAspects.count) cards")
        }
    }

    private func compose(
        anchor: ScreenshotShelfAnchor,
        mode: ScreenshotShelfMode,
        appearance: ScreenshotShelfIdleAppearance,
        surfaceStyle: ScreenshotShelfSurfaceStyle = .glass
    ) -> ScreenshotShelfComposition? {
        ScreenshotShelfComposer.compose(
            cardAspects: aspects,
            cardHeight: 90,
            visibleFrame: visibleFrame,
            anchor: anchor,
            mode: mode,
            idleAppearance: appearance,
            surfaceStyle: surfaceStyle
        )
    }
}
