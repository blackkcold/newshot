import AppKit
import CaptureCore
import CoreGraphics
import CoreImage
import SharedKit
import Testing

@testable import SurfaceKit

@MainActor
@Suite("Core Image surface")
struct CoreImageSurfaceTests {
    @Test func renderedSurfaceCarriesTheSeamTintAndAStableEdge() throws {
        let snapshot = try makeSnapshot()
        let tint = try #require(SurfaceSeamTint.topStrip(from: snapshot))
        #expect(tint.red > 0.3)
        #expect(tint.blue > tint.red)

        let scene = SurfaceScene(
            style: .menuBar,
            shape: .collapsed,
            wallpaper: snapshot,
            fade: .menuBar,
            blurRadius: SurfaceMetrics.menuBarBlurRadius,
            surfaceScreenRect: CGRect(x: 25.5, y: 54.8, width: 209, height: 19.2),
            scale: 2,
            colorScheme: .light,
            seam: .menuBar(tint: tint)
        )
        let backend = CoreImageSurfaceBackend()
        let image = try #require(backend.makeImage(for: scene))
        #expect(image.width == 418)
        #expect(image.height == 38)

        let rep = NSBitmapImageRep(cgImage: image)
        let top = try #require(rep.colorAt(x: 209, y: 0))
        let bottom = try #require(rep.colorAt(x: 209, y: rep.pixelsHigh - 1))
        let leftEdge = try #require(rep.colorAt(x: 1, y: rep.pixelsHigh / 2))
        let inside = try #require(rep.colorAt(x: 12, y: rep.pixelsHigh / 2))

        print(
            "surface pixels top=\(top) bottom=\(bottom) left=\(leftEdge) inside=\(inside)"
        )
        // The seam bridge / tint sits at the menu-bar side; the wallpaper below is cooler/darker.
        #expect(top.redComponent > bottom.redComponent + 0.05)
        // The non-seam edge feathers into the wallpaper instead of painting a pale rim.
        #expect(abs(leftEdge.redComponent - inside.redComponent) < 0.12)
    }

    @Test func seamTintSamplesTheCentreAndIgnoresBarItems() throws {
        let width = 200
        let height = 24
        let space = CGColorSpaceCreateDeviceRGB()
        let context = try #require(
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        context.setFillColor(CGColor(red: 0.9, green: 0.9, blue: 0.9, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        // The top strip has loud red edges (like menu items) and a blue centre (the material).
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: height - 4, width: width / 4, height: 4))
        context.fill(CGRect(x: width * 3 / 4, y: height - 4, width: width / 4, height: 4))
        context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1))
        context.fill(
            CGRect(
                x: width / 4,
                y: height - 4,
                width: width / 2,
                height: 4
            )
        )
        let image = try #require(context.makeImage())
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        let snapshot = ShelfWallpaperSnapshot(
            image: image,
            screenRect: rect,
            key: ScreenshotShelfWallpaperCacheKey(
                displayID: 100,
                sourceRect: rect,
                scale: 1
            ),
            capturedAt: Date(timeIntervalSinceReferenceDate: 1)
        )
        let tint = try #require(SurfaceSeamTint.topStrip(from: snapshot))
        #expect(tint.blue > tint.red)
    }

    @Test func partialCoverageKeepsTheMaskOnTheSurfaceEdge() throws {
        let snapshot = try makePartialSnapshot()
        let scene = SurfaceScene(
            style: .menuBar,
            shape: .collapsed,
            wallpaper: snapshot,
            fade: .menuBar,
            blurRadius: SurfaceMetrics.menuBarBlurRadius,
            surfaceScreenRect: CGRect(x: 0, y: 0, width: 100, height: 20),
            scale: 2,
            colorScheme: .light,
            seam: .none
        )
        let backend = CoreImageSurfaceBackend()
        let image = try #require(backend.makeImage(for: scene))
        let rep = NSBitmapImageRep(cgImage: image)
        // The snapshot covers surface x=20..100, i.e. output x=40..200. The mask must stay
        // surface-local: the first covered columns should look like the image, not like a side
        // feather over the fallback. Translating the mask to destination.origin would make the
        // boundary darker/lighter by the mask's left feather.
        let boundary = try #require(rep.colorAt(x: 42, y: 20))
        let interior = try #require(rep.colorAt(x: 60, y: 20))
        print("partial boundary=\(boundary) interior=\(interior)")
        #expect(abs(boundary.redComponent - interior.redComponent) < 0.1)
        #expect(abs(boundary.blueComponent - interior.blueComponent) < 0.1)
    }

    @Test func missingWallpaperRendersANeutralFallback() throws {
        let scene = SurfaceScene(
            style: .menuBar,
            shape: .collapsed,
            surfaceScreenRect: CGRect(x: 0, y: 0, width: 209, height: 19.2),
            scale: 2,
            colorScheme: .light
        )
        let backend = CoreImageSurfaceBackend()
        let image = try #require(backend.makeImage(for: scene))
        let rep = NSBitmapImageRep(cgImage: image)
        let centre = try #require(rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 2))
        #expect(centre.alphaComponent > 0)
        #expect(centre.redComponent < 0.5)
    }

    private func makePartialSnapshot() throws -> ShelfWallpaperSnapshot {
        let scale: CGFloat = 2
        let width = 160
        let height = 40
        let space = CGColorSpaceCreateDeviceRGB()
        let context = try #require(
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        context.setFillColor(CGColor(red: 0.2, green: 0.35, blue: 0.6, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())
        let screenRect = CGRect(x: 20, y: 0, width: 80, height: 20)
        let key = ScreenshotShelfWallpaperCacheKey(
            displayID: 101,
            sourceRect: screenRect,
            scale: scale
        )
        return ShelfWallpaperSnapshot(
            image: image,
            screenRect: screenRect,
            key: key,
            capturedAt: Date(timeIntervalSinceReferenceDate: 3)
        )
    }

    private func makeSnapshot() throws -> ShelfWallpaperSnapshot {
        let scale: CGFloat = 2
        let width = 520
        let height = 208
        let space = CGColorSpaceCreateDeviceRGB()
        let context = try #require(
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        // The lower region is the wallpaper below the bar; the upper 30 pt is the bar's backdrop.
        context.setFillColor(
            CGColor(red: 0.18, green: 0.28, blue: 0.48, alpha: 1)
        )
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(
            CGColor(red: 0.55, green: 0.60, blue: 0.68, alpha: 1)
        )
        context.fill(CGRect(x: 0, y: height - 60, width: width, height: 60))
        // A little texture so the blur has something to do.
        context.setFillColor(
            CGColor(red: 0.72, green: 0.76, blue: 0.82, alpha: 0.35)
        )
        context.fill(CGRect(x: 40, y: 20, width: 80, height: 80))
        let image = try #require(context.makeImage())

        let screenRect = CGRect(
            x: 0,
            y: 0,
            width: CGFloat(width) / scale,
            height: CGFloat(height) / scale
        )
        let key = ScreenshotShelfWallpaperCacheKey(
            displayID: 99,
            sourceRect: screenRect,
            scale: scale
        )
        return ShelfWallpaperSnapshot(
            image: image,
            screenRect: screenRect,
            key: key,
            capturedAt: Date(timeIntervalSinceReferenceDate: 0)
        )
    }
}
