import AppKit
import CaptureCore

/// Draws the fallback image for a drag out of the shelf.
///
/// The primary drag image is a snapshot of the live card (`ScreenshotShelfDragGhostRenderer`);
/// this renderer is used when that snapshot cannot be produced. It draws the card thumbnail
/// clipped to the card's rounded shape, framed by a hairline border and a soft shadow, and can
/// draw the rail's hanger above the card. The shadow is baked into the image padding so the
/// system never clips it at the screen edge.
enum ScreenshotShelfDragImageRenderer {
    /// Transparent margin reserved for the shadow on every side, in points.
    static let padding: CGFloat = 12

    /// Renders the drag image at an explicit backing scale.
    ///
    /// - Parameters:
    ///   - thumbnail: The card's preview image. `nil` still produces a framed
    ///     placeholder so the drag always has a visual.
    ///   - cardSize: The card's size in points.
    ///   - cornerRadius: Corner radius matching the shelf card.
    ///   - scale: Backing scale for the bitmap representation.
    ///   - showsHanger: Whether the rail's ring, thread, and dot are drawn above the card.
    ///   - hangerHeight: Room reserved above the card for the hanger.
    /// - Returns: A ready-to-drag image, or `nil` for non-positive input.
    static func image(
        thumbnail: CGImage?,
        cardSize: CGSize,
        cornerRadius: CGFloat = 14,
        scale: CGFloat = 2,
        showsHanger: Bool = false,
        hangerHeight: CGFloat = 0
    ) -> NSImage? {
        guard cardSize.width > 0, cardSize.height > 0,
            scale > 0, scale.isFinite
        else { return nil }

        let resolvedHanger: CGFloat =
            showsHanger && hangerHeight.isFinite ? max(0, hangerHeight) : 0
        let size = CGSize(
            width: cardSize.width + padding * 2,
            height: cardSize.height + resolvedHanger + padding * 2
        )
        let pixelWidth = Int((size.width * scale).rounded())
        let pixelHeight = Int((size.height * scale).rounded())
        guard pixelWidth > 0, pixelHeight > 0 else { return nil }

        guard
            let representation = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: pixelWidth,
                pixelsHigh: pixelHeight,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            )
        else { return nil }
        representation.size = size

        guard let context = NSGraphicsContext(bitmapImageRep: representation) else {
            return nil
        }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        draw(
            thumbnail: thumbnail,
            cardSize: cardSize,
            cornerRadius: cornerRadius,
            showsHanger: showsHanger,
            hangerHeight: resolvedHanger
        )
        NSGraphicsContext.restoreGraphicsState()

        let image = NSImage(size: size)
        image.addRepresentation(representation)
        return image
    }

    private static func draw(
        thumbnail: CGImage?,
        cardSize: CGSize,
        cornerRadius: CGFloat,
        showsHanger: Bool,
        hangerHeight: CGFloat
    ) {
        let cardRect = CGRect(origin: CGPoint(x: padding, y: padding), size: cardSize)
        let path = NSBezierPath(
            roundedRect: cardRect,
            xRadius: cornerRadius,
            yRadius: cornerRadius
        )

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 10
        shadow.shadowOffset = NSSize(width: 0, height: -3)
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
        shadow.set()
        NSColor(calibratedWhite: 0.12, alpha: 1).setFill()
        path.fill()
        NSGraphicsContext.restoreGraphicsState()

        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        if let thumbnail {
            drawAspectFill(thumbnail, in: cardRect)
        }
        NSGraphicsContext.restoreGraphicsState()

        NSColor(calibratedWhite: 0.5, alpha: 0.45).setStroke()
        path.lineWidth = 1
        path.stroke()

        if showsHanger, hangerHeight > 0 {
            drawHanger(above: cardRect, height: hangerHeight)
        }
    }

    /// Draws the rail's ring, thread, and attachment dot above the card.
    ///
    /// The geometry mirrors `ThreadHangerView`: the ring at the top, a 1 pt thread, and the dot
    /// seated on the card's top edge. The card rect uses AppKit's bottom-left origin, so the
    /// hanger occupies the space above `cardRect.maxY`.
    private static func drawHanger(above cardRect: CGRect, height: CGFloat) {
        let ringDiameter = ScreenshotShelfMetrics.ringDiameter
        let dotDiameter = ScreenshotShelfMetrics.attachmentDotDiameter
        let threadLength = max(0, height - ringDiameter - dotDiameter)
        let centerX = cardRect.midX
        let top = cardRect.maxY + height

        NSColor.labelColor.withAlphaComponent(0.5).setStroke()
        let ring = NSBezierPath(
            ovalIn: CGRect(
                x: centerX - ringDiameter / 2,
                y: top - ringDiameter,
                width: ringDiameter,
                height: ringDiameter
            )
        )
        ring.lineWidth = 1
        ring.stroke()

        NSColor.labelColor.withAlphaComponent(0.55).setFill()
        NSBezierPath(
            rect: CGRect(
                x: centerX - 0.5,
                y: cardRect.maxY + dotDiameter,
                width: 1,
                height: threadLength
            )
        ).fill()

        NSColor.labelColor.withAlphaComponent(0.7).setFill()
        NSBezierPath(
            ovalIn: CGRect(
                x: centerX - dotDiameter / 2,
                y: cardRect.maxY,
                width: dotDiameter,
                height: dotDiameter
            )
        ).fill()
    }

    private static func drawAspectFill(_ image: CGImage, in rect: CGRect) {
        let imageSize = CGSize(width: image.width, height: image.height)
        guard imageSize.width > 0, imageSize.height > 0 else { return }

        let scale = max(rect.width / imageSize.width, rect.height / imageSize.height)
        let drawSize = CGSize(
            width: imageSize.width * scale,
            height: imageSize.height * scale
        )
        let origin = CGPoint(
            x: rect.midX - drawSize.width / 2,
            y: rect.midY - drawSize.height / 2
        )
        NSImage(cgImage: image, size: imageSize).draw(
            in: CGRect(origin: origin, size: drawSize)
        )
    }
}
