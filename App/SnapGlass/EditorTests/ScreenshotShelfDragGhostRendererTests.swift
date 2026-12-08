import AppKit
import CaptureCore
import Testing

@MainActor
struct ScreenshotShelfDragGhostRendererTests {
    @Test func ghostGeometryMatchesTheCardPaddingAndHanger() throws {
        let card = makeCard(thumbnail: try makeThumbnail())
        let content = makeContent(card: card, showsHanger: true)

        let ghost = try #require(
            ScreenshotShelfDragGhostRenderer.makeGhost(
                content: content,
                scale: 2,
                colorScheme: .light
            )
        )

        let padding = ScreenshotShelfDragGhostRenderer.padding
        #expect(
            ghost.size
                == CGSize(
                    width: 74 + padding * 2,
                    height: 80 + ScreenshotShelfMetrics.hangerHeight + padding * 2
                )
        )
        #expect(ghost.cardOrigin == CGPoint(x: padding, y: padding + ScreenshotShelfMetrics.hangerHeight))
        #expect(ghost.cardSize == CGSize(width: 74, height: 80))
        #expect(ghost.padding == padding)
        #expect(ghost.hangerHeight == ScreenshotShelfMetrics.hangerHeight)
    }

    @Test func tongueGhostReservesNoHangerRoom() throws {
        let card = makeCard(thumbnail: try makeThumbnail())
        let content = makeContent(card: card, showsHanger: false)

        let ghost = try #require(
            ScreenshotShelfDragGhostRenderer.makeGhost(
                content: content,
                scale: 2,
                colorScheme: .light
            )
        )

        let padding = ScreenshotShelfDragGhostRenderer.padding
        #expect(ghost.size.height == 80 + padding * 2)
        #expect(ghost.cardOrigin == CGPoint(x: padding, y: padding))
        #expect(ghost.hangerHeight == 0)
    }

    @Test func railGhostDrawsAHangerAboveTheCard() throws {
        let card = makeCard(thumbnail: try makeThumbnail())
        let ghost = try #require(
            ScreenshotShelfDragGhostRenderer.makeGhost(
                content: makeContent(card: card, showsHanger: true),
                scale: 2,
                colorScheme: .light
            )
        )

        // The top half of the hanger reservation is ring and thread; the card's shadow cannot
        // reach it. Any visible pixel there proves the hanger was baked into the image.
        let hangerBand = CGRect(
            x: ghost.cardOrigin.x + 1,
            y: ghost.padding,
            width: ghost.cardSize.width - 2,
            height: ghost.hangerHeight / 2
        )
        #expect(maxAlpha(in: ghost.image, rect: hangerBand) > 0.1)
    }

    @Test func tongueGhostLeavesTheHangerBandEmpty() throws {
        let card = makeCard(thumbnail: try makeThumbnail())
        let ghost = try #require(
            ScreenshotShelfDragGhostRenderer.makeGhost(
                content: makeContent(card: card, showsHanger: false),
                scale: 2,
                colorScheme: .light
            )
        )

        // The tongue reserves no hanger: the top padding above the card holds only the card
        // shadow's faint tail (< 0.1 alpha). A baked ring or thread would be ~0.5 alpha.
        let emptyBand = CGRect(
            x: ghost.cardOrigin.x + 1,
            y: 0,
            width: ghost.cardSize.width - 2,
            height: ghost.padding / 2
        )
        #expect(maxAlpha(in: ghost.image, rect: emptyBand) < 0.1)
    }

    @Test func ghostContainsTheThumbnail() throws {
        let card = makeCard(thumbnail: try makeThumbnail())
        let ghost = try #require(
            ScreenshotShelfDragGhostRenderer.makeGhost(
                content: makeContent(card: card, showsHanger: false),
                scale: 1,
                colorScheme: .light
            )
        )

        let center = CGPoint(
            x: ghost.cardOrigin.x + ghost.cardSize.width / 2,
            y: ghost.cardOrigin.y + ghost.cardSize.height / 2
        )
        let color = try #require(pixelColor(in: ghost.image, at: center))
        #expect(color.blueComponent > color.redComponent + 0.1)
        #expect(color.blueComponent > 0.2)
    }

    @Test func ghostIsRenderedAtTheRequestedScale() throws {
        let card = makeCard(thumbnail: try makeThumbnail())
        let ghost = try #require(
            ScreenshotShelfDragGhostRenderer.makeGhost(
                content: makeContent(card: card, showsHanger: false),
                scale: 2,
                colorScheme: .light
            )
        )
        let representation = try #require(bitmap(of: ghost.image))

        #expect(representation.pixelsWide == Int((ghost.size.width * 2).rounded()))
        #expect(representation.pixelsHigh == Int((ghost.size.height * 2).rounded()))
    }

    @Test func fallbackGhostKeepsTheSameOuterSizeAndChrome() throws {
        let card = makeCard(thumbnail: try makeThumbnail())
        let content = makeContent(card: card, showsHanger: true)

        let ghost = try #require(
            ScreenshotShelfDragGhostRenderer.fallback(content: content, scale: 2)
        )

        let padding = ScreenshotShelfDragImageRenderer.padding
        #expect(
            ghost.size
                == CGSize(
                    width: 74 + padding * 2,
                    height: 80 + ScreenshotShelfMetrics.hangerHeight + padding * 2
                )
        )
        #expect(ghost.cardOrigin == CGPoint(x: padding, y: padding + ScreenshotShelfMetrics.hangerHeight))
    }

    private func makeContent(
        card: ScreenshotShelfCard,
        showsHanger: Bool
    ) -> ScreenshotShelfDragOverlayContent {
        ScreenshotShelfDragOverlayContent(
            card: card,
            cardWidth: 74,
            cardHeight: 80,
            imageOpacity: 1,
            locale: Locale(identifier: "en_US"),
            showsHanger: showsHanger,
            hangerHeight: showsHanger ? ScreenshotShelfMetrics.hangerHeight : 0
        )
    }

    private func makeCard(thumbnail: CGImage) -> ScreenshotShelfCard {
        ScreenshotShelfCard(
            captureID: UUID(),
            imagePixelSize: CGSize(width: 40, height: 30),
            displayScale: 1,
            scaleSourcePixelWidth: nil,
            decodedThumbnail: thumbnail
        )
    }

    private func makeThumbnail() throws -> CGImage {
        let context = try #require(
            CGContext(
                data: nil,
                width: 40,
                height: 30,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        context.setFillColor(NSColor.systemBlue.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
        return try #require(context.makeImage())
    }

    private func maxAlpha(in image: NSImage, rect: CGRect) -> CGFloat {
        guard let representation = bitmap(of: image) else { return 0 }
        var maximum: CGFloat = 0
        let scale = CGFloat(representation.pixelsWide) / image.size.width
        let minX = max(0, Int((rect.minX * scale).rounded(.down)))
        let maxX = min(representation.pixelsWide - 1, Int((rect.maxX * scale).rounded(.up)))
        let minY = max(0, Int((rect.minY * scale).rounded(.down)))
        let maxY = min(representation.pixelsHigh - 1, Int((rect.maxY * scale).rounded(.up)))
        guard minX <= maxX, minY <= maxY else { return 0 }
        for row in minY...maxY {
            for column in minX...maxX {
                if let color = representation.colorAt(x: column, y: row)?.usingColorSpace(.sRGB) {
                    maximum = max(maximum, color.alphaComponent)
                }
            }
        }
        return maximum
    }

    private func pixelColor(in image: NSImage, at point: CGPoint) -> NSColor? {
        guard let representation = bitmap(of: image) else { return nil }
        let scale = CGFloat(representation.pixelsWide) / image.size.width
        let column = Int((point.x * scale).rounded())
        let row = Int((point.y * scale).rounded())
        guard column >= 0, row >= 0,
            column < representation.pixelsWide,
            row < representation.pixelsHigh
        else { return nil }
        return representation.colorAt(x: column, y: row)?.usingColorSpace(.sRGB)
    }

    private func bitmap(of image: NSImage) -> NSBitmapImageRep? {
        if let existing = image.representations.first as? NSBitmapImageRep {
            return existing
        }
        guard let tiff = image.tiffRepresentation else { return nil }
        return NSBitmapImageRep(data: tiff)
    }
}
