import AppKit
import CaptureCore
import CoreGraphics
import SharedKit
import SurfaceKit
import SwiftUI

/// Renders the Menu Bar surface for the Settings preview with the shipping renderer.
///
/// The public preview canvas is 260 × 104 points at the existing 0.6 miniature scale. The scene
/// is built in **design coordinates** (the real 209/343.2 pt tongue on a 433.3 × 173.3 pt canvas)
/// and rendered at 1.2× so every material constant — 16 pt blur, 1.5 pt bridge, 4 pt tint and
/// 1.5 pt feather — is the same physical size it has on the live surface. The 2× image is then
/// displayed in the 0.6 preview frame. A design-coordinate scene also prevents the material from
/// being 1.67× too strong, which a 0.6-sized scene with unscaled constants would produce.
@MainActor
enum ShelfPreviewSurfaceRenderer {
    private static let designScale = ShelfLivePreview.scale
    private static let renderScale: CGFloat = 2 * ShelfLivePreview.scale
    private static let designCanvas = CGSize(
        width: ShelfLivePreview.canvasWidth / ShelfLivePreview.scale,
        height: ShelfLivePreview.canvasHeight / ShelfLivePreview.scale
    )
    private static let designMenuBarHeight =
        ShelfLivePreview.menuBarHeight
        / ShelfLivePreview.scale
    private static var backdrops: [Bool: CGImage] = [:]
    private static var surfaces: [String: CGImage] = [:]

    /// The design-size tongue used by the scene renderer.
    static func tongue(expanded: Bool) -> ScreenshotShelfTongue {
        let width =
            (expanded ? ShelfLivePreview.expandedWidth : ShelfLivePreview.collapsedWidth)
            / designScale
        let height =
            (expanded ? ShelfLivePreview.expandedHeight : ShelfLivePreview.collapsedHeight)
            / designScale
        let radius =
            expanded
            ? ScreenshotShelfMetrics.panelTopRadius
            : ScreenshotShelfMetrics.collapsedTongue.topRadius
        let bottomRadius =
            expanded
            ? ScreenshotShelfMetrics.panelTopRadius
            : ScreenshotShelfMetrics.collapsedTongue.bottomRadius
        return ScreenshotShelfTongue(
            width: width,
            height: height,
            topRadius: radius,
            bottomRadius: bottomRadius
        )
    }

    /// The scaled tongue used by the SwiftUI preview's frame and clip.
    static func previewTongue(expanded: Bool) -> ScreenshotShelfTongue {
        let design = tongue(expanded: expanded)
        let scale = ShelfLivePreview.scale
        return ScreenshotShelfTongue(
            width: design.width * scale,
            height: design.height * scale,
            topRadius: design.topRadius * scale,
            bottomRadius: design.bottomRadius * scale
        )
    }

    /// The surface rect in the design canvas's bottom-left coordinates.
    static func surfaceRect(expanded: Bool) -> CGRect {
        let tongue = tongue(expanded: expanded)
        return CGRect(
            x: (designCanvas.width - tongue.width) / 2,
            y: designCanvas.height - designMenuBarHeight - tongue.height,
            width: tongue.width,
            height: tongue.height
        )
    }

    static func surfaceImage(dark: Bool, expanded: Bool) -> CGImage? {
        let key = "\(dark)-\(expanded)"
        if let cached = surfaces[key] { return cached }

        guard let snapshot = snapshot(dark: dark) else { return nil }
        let tongue = tongue(expanded: expanded)
        let scene = SurfaceScene(
            style: .menuBar,
            shape: tongue,
            edge: .top,
            mode: expanded ? .expanded : .collapsed,
            wallpaper: snapshot,
            fade: .menuBar,
            blurRadius: SurfaceMetrics.menuBarBlurRadius,
            shadow: .none,
            surfaceScreenRect: surfaceRect(expanded: expanded),
            scale: renderScale,
            colorScheme: dark ? .dark : .light,
            seam: .menuBar(tint: SurfaceSeamTint.topStrip(from: snapshot))
        )
        guard let image = ScreenshotShelfSurfaceScene.renderer.makeImage(for: scene) else {
            return nil
        }
        surfaces[key] = image
        return image
    }

    private static func snapshot(dark: Bool) -> ShelfWallpaperSnapshot? {
        guard let image = backdropImage(dark: dark) else { return nil }
        let rect = CGRect(origin: .zero, size: designCanvas)
        // The synthetic snapshot has no real display. Differentiate light and dark in the key
        // and date: the blur and seam-tint caches would otherwise reuse the first appearance's
        // image for the second one and permanently pin the wrong material.
        let key = ScreenshotShelfWallpaperCacheKey(
            displayID: dark ? 1 : 0,
            sourceRect: rect,
            scale: renderScale
        )
        return ShelfWallpaperSnapshot(
            image: image,
            screenRect: rect,
            key: key,
            capturedAt: Date(timeIntervalSinceReferenceDate: dark ? 1 : 2)
        )
    }

    private static func backdropImage(dark: Bool) -> CGImage? {
        if let cached = backdrops[dark] { return cached }
        let content = PreferencesPreviewBackdrop(
            menuBarHeight: designMenuBarHeight
        )
        .frame(width: designCanvas.width, height: designCanvas.height)
        .environment(\.colorScheme, dark ? .dark : .light)
        let renderer = ImageRenderer(content: content)
        renderer.scale = renderScale
        renderer.isOpaque = true
        guard let image = renderer.cgImage else { return nil }
        backdrops[dark] = image
        return image
    }
}
