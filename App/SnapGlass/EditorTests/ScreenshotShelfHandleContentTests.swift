import AppKit
import CaptureCore
import SwiftUI
import Testing

/// Renders the real collapsed-handle view offscreen, so the optional badge, the
/// rail's centering, its contrast floor, and the hover state are verified without a
/// GUI session or foreground activation.
@MainActor
struct ScreenshotShelfHandleContentTests {
    @Test func badgeIsOptionalTheRailStaysCenteredAndKeepsContrast() throws {
        let badgeOn = try render(showsCountBadge: true, isPointerInside: false)
        let badgeOff = try render(showsCountBadge: false, isPointerInside: false)
        let hover = try render(showsCountBadge: false, isPointerInside: true)

        // Keep the rendered frames for the delivery report even if an assertion fails.
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ShelfBadgeRenderTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try badgeOn.pngData.write(to: directory.appendingPathComponent("handle-badge-on.png"))
        try badgeOff.pngData.write(to: directory.appendingPathComponent("handle-badge-off.png"))
        try hover.pngData.write(to: directory.appendingPathComponent("handle-badge-off-hover.png"))
        print("SHELF_BADGE_RENDER_DIR=\(directory.path)")

        let handleWidth = Int(ScreenshotShelfMetrics.collapsedHandleWidth * 4)
        let handleHeight = Int(ScreenshotShelfMetrics.collapsedHandleHeight * 4)
        #expect(badgeOn.image.width == handleWidth)
        #expect(badgeOn.image.height == handleHeight)
        #expect(badgeOff.image.width == handleWidth)
        #expect(badgeOff.image.height == handleHeight)

        let onBounds = try #require(badgeOn.nonWhiteBounds())
        let offBounds = try #require(badgeOff.nonWhiteBounds())

        // The rightmost 20 px of the handle can only be reached by the badge.
        let badgeOnlyStrip = (handleWidth - 20)..<handleWidth
        #expect(badgeOn.nonWhitePixels(inX: badgeOnlyStrip) > 100)
        #expect(badgeOff.nonWhitePixels(inX: badgeOnlyStrip) == 0)

        // With the badge hidden the rail is the only visible content and must be centered.
        #expect(abs(offBounds.midX - CGFloat(handleWidth) / 2) <= 2)
        #expect(abs(offBounds.midY - CGFloat(handleHeight) / 2) <= 2)

        // The hidden-badge rail must stay above the 3:1 non-text contrast floor on white.
        let railCore = try #require(badgeOff.color(atX: handleWidth / 2, y: handleHeight / 2))
        #expect(railCore.contrastRatio(against: .white) >= 3.0)

        // Hover keeps a visible thickness change even without the badge. The rail's
        // end caps are 5pt tall, so measure the central capsule column, not the full
        // ink bounds.
        #expect(hover.inkHeight(atX: handleWidth / 2) > badgeOff.inkHeight(atX: handleWidth / 2))
    }

    @Test func previewScaleKeepsTheHandleProportionalAndCentered() throws {
        let preview = try render(showsCountBadge: true, isPointerInside: false, scale: 2)

        // 56×14 at scale 2 = 112×28 points, rendered at 4×.
        #expect(preview.image.width == 448)
        #expect(preview.image.height == 112)

        let bounds = try #require(preview.nonWhiteBounds())
        #expect(abs(bounds.midX - 224) <= 2)
        #expect(abs(bounds.midY - 56) <= 2)
        // The badge is 12pt tall; at scale 2 and 4× it spans 96 px.
        #expect(bounds.height >= 90)
    }

    private func render(
        showsCountBadge: Bool,
        isPointerInside: Bool,
        scale: CGFloat = 1
    ) throws -> RenderedHandle {
        let view =
            ScreenshotShelfHandleContent(
                showsCountBadge: showsCountBadge,
                isPointerInside: isPointerInside,
                count: 1,
                reduceMotion: true,
                scale: scale
            )
            .frame(
                width: ScreenshotShelfMetrics.collapsedHandleWidth * scale,
                height: ScreenshotShelfMetrics.collapsedHandleHeight * scale
            )
            .background(Color.white)
            .environment(\.colorScheme, .light)

        let renderer = ImageRenderer(content: view)
        renderer.scale = 4
        renderer.isOpaque = true

        guard let image = renderer.cgImage else {
            throw HandleRenderError.imageUnavailable
        }
        let bitmap = NSBitmapImageRep(cgImage: image)
        guard let pngData = bitmap.representation(using: .png, properties: [:]) else {
            throw HandleRenderError.pngUnavailable
        }
        return RenderedHandle(image: image, bitmap: bitmap, pngData: pngData)
    }
}

private struct RenderedHandle {
    let image: CGImage
    let bitmap: NSBitmapImageRep
    let pngData: Data

    func color(atX pixelX: Int, y pixelY: Int) -> NSColor? {
        bitmap.colorAt(x: pixelX, y: pixelY)?.usingColorSpace(.deviceRGB)
    }

    func nonWhitePixels(inX xRange: Range<Int>) -> Int {
        var count = 0
        for pixelX in xRange {
            for pixelY in 0..<bitmap.pixelsHigh where isInk(atX: pixelX, y: pixelY) {
                count += 1
            }
        }
        return count
    }

    func inkHeight(atX pixelX: Int) -> Int {
        (0..<bitmap.pixelsHigh).count { pixelY in isInk(atX: pixelX, y: pixelY) }
    }

    func nonWhiteBounds() -> CGRect? {
        var minX = bitmap.pixelsWide
        var maxX = -1
        var minY = bitmap.pixelsHigh
        var maxY = -1
        for pixelX in 0..<bitmap.pixelsWide {
            for pixelY in 0..<bitmap.pixelsHigh where isInk(atX: pixelX, y: pixelY) {
                minX = min(minX, pixelX)
                maxX = max(maxX, pixelX)
                minY = min(minY, pixelY)
                maxY = max(maxY, pixelY)
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }

    private func isInk(atX pixelX: Int, y pixelY: Int) -> Bool {
        guard let color = color(atX: pixelX, y: pixelY) else { return false }
        return color.redComponent < 0.9 || color.greenComponent < 0.9 || color.blueComponent < 0.9
    }
}

private enum HandleRenderError: Error {
    case imageUnavailable
    case pngUnavailable
}

private extension NSColor {
    /// WCAG 2.x relative luminance in sRGB.
    var relativeLuminance: CGFloat {
        guard let rgb = usingColorSpace(.sRGB) else { return 0 }
        func linear(_ component: CGFloat) -> CGFloat {
            component <= 0.04045
                ? component / 12.92
                : pow((component + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(rgb.redComponent)
            + 0.7152 * linear(rgb.greenComponent)
            + 0.0722 * linear(rgb.blueComponent)
    }

    func contrastRatio(against other: NSColor) -> CGFloat {
        let first = relativeLuminance
        let second = other.relativeLuminance
        let lighter = max(first, second)
        let darker = min(first, second)
        return (lighter + 0.05) / (darker + 0.05)
    }
}
