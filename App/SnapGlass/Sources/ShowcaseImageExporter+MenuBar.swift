#if DEBUG
    import AppKit
    import SharedKit
    import SurfaceKit
    import SwiftUI

    extension ShowcaseImageExporter {
        /// A documentation image for the Menu Bar surface, rendered through the shared preview
        /// renderer at the real tongue scale.
        static func menuBarSurfacePreview(
            expanded: Bool,
            dark: Bool = false
        ) -> NSImage? {
            let preview = ShelfLivePreview(
                idleAppearance: .tongue,
                material: .auto,
                surfaceStyle: .menuBar,
                castsShadow: false,
                blurRadius: SurfaceMetrics.menuBarBlurRadius,
                shadowStrength: 1,
                cardHeight: PreferenceDefaults.screenshotShelfCardHeight,
                imageOpacity: PreferenceDefaults.screenshotShelfImageOpacity,
                isExpanded: Binding.constant(expanded)
            )
            .frame(
                width: ShelfLivePreview.canvasWidth,
                height: ShelfLivePreview.canvasHeight
            )
            .scaleEffect(1 / ShelfLivePreview.scale)
            .frame(
                width: ShelfLivePreview.canvasWidth / ShelfLivePreview.scale,
                height: ShelfLivePreview.canvasHeight / ShelfLivePreview.scale
            )
            let size = CGSize(
                width: ShelfLivePreview.canvasWidth / ShelfLivePreview.scale,
                height: ShelfLivePreview.canvasHeight / ShelfLivePreview.scale
            )
            return hostedImage(
                preview,
                size: size,
                appearance: NSAppearance(named: dark ? .darkAqua : .aqua)
            )
        }
    }
#endif
