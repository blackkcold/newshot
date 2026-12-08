import AppKit
import CaptureCore
import Testing

@MainActor
struct ScreenshotShelfDragImageRendererTests {
    @Test func imageMatchesTheCardSizePlusShadowPadding() throws {
        let cardSize = CGSize(width: 120, height: 90)
        let image = try #require(
            ScreenshotShelfDragImageRenderer.image(thumbnail: nil, cardSize: cardSize, scale: 2)
        )

        let padding = ScreenshotShelfDragImageRenderer.padding
        #expect(
            image.size
                == CGSize(
                    width: cardSize.width + padding * 2,
                    height: cardSize.height + padding * 2
                )
        )
    }

    @Test func imageIsRenderedAtTheRequestedScale() throws {
        let image = try #require(
            ScreenshotShelfDragImageRenderer.image(
                thumbnail: nil,
                cardSize: CGSize(width: 80, height: 60),
                scale: 2
            )
        )
        let representation = try #require(image.representations.first as? NSBitmapImageRep)

        #expect(representation.pixelsWide == Int((image.size.width * 2).rounded()))
        #expect(representation.pixelsHigh == Int((image.size.height * 2).rounded()))
    }

    @Test func aThumbnailProducesTheSameOuterSize() throws {
        let thumbnail = try makeThumbnail(width: 40, height: 30)
        let withThumbnail = try #require(
            ScreenshotShelfDragImageRenderer.image(
                thumbnail: thumbnail,
                cardSize: CGSize(width: 60, height: 45),
                scale: 1
            )
        )
        let withoutThumbnail = try #require(
            ScreenshotShelfDragImageRenderer.image(
                thumbnail: nil,
                cardSize: CGSize(width: 60, height: 45),
                scale: 1
            )
        )

        #expect(withThumbnail.size == withoutThumbnail.size)
    }

    @Test func hangerAddsHeightWithoutChangingWidth() throws {
        let cardSize = CGSize(width: 60, height: 45)
        let base = try #require(
            ScreenshotShelfDragImageRenderer.image(
                thumbnail: nil,
                cardSize: cardSize,
                scale: 1
            )
        )
        let rail = try #require(
            ScreenshotShelfDragImageRenderer.image(
                thumbnail: nil,
                cardSize: cardSize,
                scale: 1,
                showsHanger: true,
                hangerHeight: ScreenshotShelfMetrics.hangerHeight
            )
        )

        #expect(rail.size.width == base.size.width)
        #expect(rail.size.height == base.size.height + ScreenshotShelfMetrics.hangerHeight)
    }

    @Test func hangerPixelsStayOutOfTheTongueImage() throws {
        let cardSize = CGSize(width: 60, height: 45)
        let tongue = try #require(
            ScreenshotShelfDragImageRenderer.image(
                thumbnail: nil,
                cardSize: cardSize,
                scale: 2,
                showsHanger: false,
                hangerHeight: ScreenshotShelfMetrics.hangerHeight
            )
        )
        let representation = try #require(tongue.representations.first as? NSBitmapImageRep)
        let padding = Int(ScreenshotShelfDragImageRenderer.padding * 2)
        let topEdge = 4

        // Far above the card there is only transparent padding. Aggregate the row so a failure
        // reports one value rather than one issue per sample.
        var maximumAlpha: CGFloat = 0
        for column in stride(from: padding, to: representation.pixelsWide - padding, by: 2) {
            let color = representation.colorAt(x: column, y: topEdge)?.usingColorSpace(.sRGB)
            maximumAlpha = max(maximumAlpha, color?.alphaComponent ?? 0)
        }
        #expect(maximumAlpha < 0.02)
    }

    @Test func zeroCardSizeReturnsNil() {
        #expect(
            ScreenshotShelfDragImageRenderer.image(
                thumbnail: nil,
                cardSize: .zero,
                scale: 2
            ) == nil
        )
    }

    @Test func nonPositiveScaleReturnsNil() {
        #expect(
            ScreenshotShelfDragImageRenderer.image(
                thumbnail: nil,
                cardSize: CGSize(width: 40, height: 30),
                scale: 0
            ) == nil
        )
    }

    private func makeThumbnail(width: Int, height: Int) throws -> CGImage {
        let context = try #require(
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        context.setFillColor(NSColor.systemBlue.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try #require(context.makeImage())
    }
}
