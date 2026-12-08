import CoreGraphics
import Foundation
import Testing

@testable import CaptureCore

/// The card band is the rectangle a card row may occupy without crossing the drawn glass.
///
/// The tongue's outline is not its bounding box: below the inverted top fillets the sides run at
/// `panelTopRadius` inside the glass, and the bottom radius pulls the last `panelTopRadius` points
/// in as well. Centring the row in `glassRect` therefore pushes a card corner out of the shape —
/// a 4 pt overhang at the card top and a matching one at the bottom.
struct ScreenshotShelfCardBandTests {
    private let tongue = ScreenshotShelfMetrics.tongue
    private let cardHeight: CGFloat = 96

    @Test func cardBandInsetsTheCurvedEdgesByThePanelRadius() {
        let radius = ScreenshotShelfMetrics.panelTopRadius

        let top = tongue.cardBand(inPanelOf: CGSize(width: 360, height: 122), edge: .top)
        #expect(
            top == CGRect(x: 20 + radius, y: 0, width: 320 - radius * 2, height: 102 - radius)
        )

        // A side shelf turns the same outline a quarter turn: the rounded ends are the top and
        // bottom, and the inner edge stays straight, so the band keeps the glass width.
        let leading = tongue.cardBand(inPanelOf: CGSize(width: 122, height: 360), edge: .leading)
        #expect(
            leading == CGRect(x: 0, y: 20 + radius, width: 102, height: 320 - radius * 2)
        )

        let trailing = tongue.cardBand(inPanelOf: CGSize(width: 122, height: 360), edge: .trailing)
        #expect(
            trailing == CGRect(x: 20, y: 20 + radius, width: 102, height: 320 - radius * 2)
        )
    }

    @Test func railCardBandIsTheGlassItself() {
        let size = CGSize(width: 360, height: 148)
        #expect(
            ScreenshotShelfMetrics.rail.cardBand(inPanelOf: size, edge: .top)
                == ScreenshotShelfMetrics.rail.glassRect(inPanelOf: size, edge: .top)
        )
    }

    @Test func tongueWidthAndHeightPayForTheRadiusOnTopOfThePadding() {
        // 153.6 + 153.6 + 4 spacing = 311.2 pt of visual row.
        let widths: [CGFloat] = [153.6, 153.6]
        let surface = tongue.surfaceWidth(cardWidths: widths)
        #expect(surface == 343.2)
        #expect(tongue.panelWidth(cardWidths: widths) == 383.2)

        // Bottom room must cover the bottom radius, not just the 7 pt breathing pad; the window
        // also carries the 2 pt seam cap above the visible glass.
        #expect(tongue.panelHeight(cardHeight: cardHeight) == 144)
        #expect(
            tongue.panelHeight(cardHeight: cardHeight)
                - (tongue.cardTopOffset + cardHeight)
                >= ScreenshotShelfMetrics.panelTopRadius
        )
    }

    @Test func twoCardRowStartsAtTheBandPlusSixPoints() {
        let widths: [CGFloat] = [153.6, 153.6]
        let size = CGSize(
            width: tongue.panelWidth(cardWidths: widths),
            height: tongue.panelHeight(cardHeight: cardHeight)
        )
        let glass = tongue.glassRect(inPanelOf: size, edge: .top)
        let band = tongue.cardBand(inPanelOf: size, edge: .top)
        #expect(band.minX == 30)
        #expect(band.width == 323.2)

        let leading = tongue.cardRowLeading(in: band, cardWidths: widths)
        #expect(leading == 36)
        // The row keeps the configured 6 pt of breathing room from the straight side edge.
        #expect(leading - band.minX == 6)
        #expect(abs((band.maxX - (leading + tongue.visualWidth(cardWidths: widths))) - 6) < 0.001)
    }

    @Test func twoAndFiveCardRowsStayInsideTheDrawnShape() throws {
        let sets: [[CGFloat]] = [
            [1440.0 / 900.0, 1440.0 / 900.0],
            [
                1440.0 / 900.0, 1440.0 / 900.0, 2200.0 / 960.0, 900.0 / 1600.0,
                1440.0 / 900.0,
            ],
        ]
        for aspects in sets {
            let composition = try #require(
                ScreenshotShelfComposer.compose(
                    cardAspects: aspects,
                    cardHeight: cardHeight,
                    visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 860),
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
            let visual = metrics.visualWidth(cardWidths: composition.cardWidths)
            var rowOriginX = metrics.cardRowLeading(in: band, cardWidths: composition.cardWidths)
            let cardTopY = glass.minY + metrics.cardTopOffset
            #expect(abs((band.width - visual) / 2 - 6) < 0.001, "\(aspects.count) cards padding")

            for (index, width) in composition.cardWidths.enumerated() {
                let rect = CGRect(x: rowOriginX, y: cardTopY, width: width, height: cardHeight)
                for corner in [
                    CGPoint(x: rect.minX, y: rect.minY),
                    CGPoint(x: rect.maxX, y: rect.minY),
                    CGPoint(x: rect.minX, y: rect.maxY),
                    CGPoint(x: rect.maxX, y: rect.maxY),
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
        }
    }
}
