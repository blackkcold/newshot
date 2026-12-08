import CaptureCore
import CoreGraphics
import SharedKit
import SurfaceKit

/// Builds the shared surface scene from the shelf's layout and wallpaper snapshot.
///
/// This is the only place the App reads the Menu Bar surface's fixed blur/shadow and the seam
/// tint. The live view, the Settings preview, and the showcase all consume the same value.
@MainActor
enum ScreenshotShelfSurfaceScene {
    /// The live/offscreen renderer.
    ///
    /// Only `.menuBar` is registered here in this step. The clear glass and Liquid Glass paths
    /// stay on their existing views; `SurfaceViewFactoryBackend` is the reserved adapter for the
    /// next migration, so the scene, renderer, and catalog do not change when they move.
    static let renderer = SurfaceRenderer(
        backends: [.menuBar: CoreImageSurfaceBackend()]
    )

    static func scene(
        layout: ScreenshotShelfLayout,
        wallpaper: ShelfWallpaperSnapshot?,
        surfaceScreenRect: CGRect = .zero,
        scale: CGFloat = 2,
        colorScheme: SurfaceColorScheme,
        reduceTransparency: Bool = false,
        isShowcase: Bool = false
    ) -> SurfaceScene {
        let isMenuBar = layout.surfaceStyle == .menuBar
        let tint =
            isMenuBar
            ? wallpaper.flatMap { SurfaceSeamTint.topStrip(from: $0) }
            : nil
        return SurfaceScene(
            style: layout.surfaceStyle,
            material: layout.material,
            shape: layout.surfaceShape,
            edge: layout.anchor.edge,
            mode: layout.mode,
            wallpaper: wallpaper,
            fade: isMenuBar ? .menuBar : nil,
            blurRadius: layout.resolvedBlurRadius,
            shadow: layout.resolvedShadow,
            surfaceScreenRect: surfaceScreenRect,
            scale: scale,
            isActive: false,
            colorScheme: colorScheme,
            reduceTransparency: reduceTransparency,
            isShowcase: isShowcase,
            seam: isMenuBar ? .menuBar(tint: tint) : .none
        )
    }
}
