import CoreGraphics
import Testing

@testable import CaptureCore

/// The wallpaper surface maps AppKit screen coordinates to ScreenCaptureKit's Quartz space and
/// back. These tests pin the conversion, the margin/clamp behavior, and the flipped-view draw
/// rect so the snapshot cannot drift on either display shape.
struct ScreenshotShelfWallpaperGeometryTests {
    private let mainMaxY: CGFloat = 1_080

    @Test func appKitAndQuartzConversionsRoundTrip() {
        let rects = [
            CGRect(x: 0, y: 0, width: 1_920, height: 1_080),
            CGRect(x: 788.4, y: 908, width: 343.2, height: 144),
            CGRect(x: 1_920, y: -64, width: 1_470, height: 956),
            CGRect(x: -300, y: 1_200, width: 100, height: 50),
        ]
        for rect in rects {
            let quartz = ScreenshotShelfWallpaperGeometry.quartzRect(
                fromAppKit: rect,
                mainScreenMaxY: mainMaxY
            )
            let back = ScreenshotShelfWallpaperGeometry.appKitRect(
                fromQuartz: quartz,
                mainScreenMaxY: mainMaxY
            )
            expect(back, rect)
        }
    }

    @Test func dellCaptureRectAndAppKitSnapshotRect() throws {
        let display = CGRect(x: 0, y: 0, width: 1_920, height: 1_080)
        let panel = CGRect(x: 788.4, y: 908, width: 343.2, height: 144)

        let quartz = ScreenshotShelfWallpaperGeometry.quartzRect(
            fromAppKit: panel,
            mainScreenMaxY: mainMaxY
        )
        expect(quartz, CGRect(x: 788.4, y: 28, width: 343.2, height: 144))

        let source = try #require(
            ScreenshotShelfWallpaperGeometry.sourceRect(
                panelFrame: panel,
                displayFrame: display,
                mainScreenMaxY: mainMaxY,
                margin: 8
            )
        )
        expect(source, CGRect(x: 780.4, y: 20, width: 359.2, height: 160))

        let global = ScreenshotShelfWallpaperGeometry.capturedGlobalRect(
            sourceRect: source,
            displayFrame: display
        )
        expect(global, CGRect(x: 780.4, y: 20, width: 359.2, height: 160))

        let snapshot = ScreenshotShelfWallpaperGeometry.appKitRect(
            fromQuartz: global,
            mainScreenMaxY: mainMaxY
        )
        expect(snapshot, CGRect(x: 780.4, y: 900, width: 359.2, height: 160))
    }

    @Test func captureSourceRectPixelsAlignsTheClampedCrop() throws {
        let display = CGRect(x: 0, y: 0, width: 1_920, height: 1_080)
        let panel = CGRect(x: 788.4, y: 908, width: 343.2, height: 144)

        let source = try #require(
            ScreenshotShelfWallpaperGeometry.captureSourceRect(
                panelFrame: panel,
                displayFrame: display,
                mainScreenMaxY: mainMaxY,
                margin: 8,
                scale: 2
            )
        )
        expect(source, CGRect(x: 780, y: 20, width: 360, height: 160))
    }

    @Test func builtInCaptureStaysDisplayLocal() throws {
        let display = CGRect(x: 1_920, y: 188, width: 1_470, height: 956)
        let panel = CGRect(x: 2_500, y: 717, width: 343.2, height: 144)

        let source = try #require(
            ScreenshotShelfWallpaperGeometry.sourceRect(
                panelFrame: panel,
                displayFrame: display,
                mainScreenMaxY: mainMaxY,
                margin: 8
            )
        )
        expect(source, CGRect(x: 572, y: 23, width: 359.2, height: 160))

        let global = ScreenshotShelfWallpaperGeometry.capturedGlobalRect(
            sourceRect: source,
            displayFrame: display
        )
        expect(global, CGRect(x: 2_492, y: 211, width: 359.2, height: 160))

        let snapshot = ScreenshotShelfWallpaperGeometry.appKitRect(
            fromQuartz: global,
            mainScreenMaxY: mainMaxY
        )
        expect(snapshot, CGRect(x: 2_492, y: 709, width: 359.2, height: 160))
    }

    @Test func captureClampsToTheDisplayAndRejectsDisjointPanels() throws {
        let display = CGRect(x: 0, y: 0, width: 100, height: 100)
        let panel = CGRect(x: -10, y: 90, width: 40, height: 20)

        let source = try #require(
            ScreenshotShelfWallpaperGeometry.sourceRect(
                panelFrame: panel,
                displayFrame: display,
                mainScreenMaxY: 100,
                margin: 8
            )
        )
        expect(source, CGRect(x: 0, y: 0, width: 38, height: 18))

        #expect(
            ScreenshotShelfWallpaperGeometry.sourceRect(
                panelFrame: CGRect(x: 200, y: 200, width: 50, height: 50),
                displayFrame: display,
                mainScreenMaxY: 100,
                margin: 8
            ) == nil
        )
    }

    @Test func pixelAlignmentExpandsOutwardAtEveryScale() {
        let rect = CGRect(x: 10.2, y: 20.1, width: 100.3, height: 50.4)

        let twoX = ScreenshotShelfWallpaperGeometry.pixelAligned(rect, scale: 2)
        expect(twoX, CGRect(x: 10, y: 20, width: 100.5, height: 50.5))

        let oneX = ScreenshotShelfWallpaperGeometry.pixelAligned(rect, scale: 1)
        expect(oneX, CGRect(x: 10, y: 20, width: 101, height: 51))

        #expect(oneX.minX <= rect.minX)
        #expect(oneX.minY <= rect.minY)
        #expect(oneX.maxX >= rect.maxX)
        #expect(oneX.maxY >= rect.maxY)
    }

    @Test func flippedViewImageRectAnchorsTheSnapshotToTheScreen() {
        let snapshot = CGRect(x: 780.4, y: 900, width: 359.2, height: 160)
        let surface = CGRect(x: 800, y: 920, width: 300, height: 100)

        let image = ScreenshotShelfWallpaperGeometry.imageRect(
            snapshotScreenRect: snapshot,
            surfaceScreenRect: surface
        )
        expect(image, CGRect(x: -19.6, y: -40, width: 359.2, height: 160))

        let exact = ScreenshotShelfWallpaperGeometry.imageRect(
            snapshotScreenRect: surface,
            surfaceScreenRect: surface
        )
        expect(exact, CGRect(x: 0, y: 0, width: 300, height: 100))
    }

    @Test func snapshotCoverageRejectsASurfaceOutsideTheCapture() {
        let snapshot = CGRect(x: 0, y: 0, width: 200, height: 200)

        #expect(
            ScreenshotShelfWallpaperGeometry.covers(
                CGRect(x: 10, y: 10, width: 100, height: 100),
                by: snapshot
            )
        )
        #expect(
            !ScreenshotShelfWallpaperGeometry.covers(
                CGRect(x: -10, y: 10, width: 100, height: 100),
                by: snapshot
            )
        )
        #expect(
            !ScreenshotShelfWallpaperGeometry.covers(
                CGRect(x: 150, y: 150, width: 100, height: 100),
                by: snapshot
            )
        )
    }

    private func expect(
        _ actual: CGRect,
        _ expected: CGRect,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        #expect(
            abs(actual.minX - expected.minX) < 1e-6
                && abs(actual.minY - expected.minY) < 1e-6
                && abs(actual.width - expected.width) < 1e-6
                && abs(actual.height - expected.height) < 1e-6,
            "expected \(expected), got \(actual)",
            sourceLocation: sourceLocation
        )
    }
}
