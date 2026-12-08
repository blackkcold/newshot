import AppKit
import CaptureCore
import CoreGraphics
import CoreImage
import SharedKit

/// The wallpaper-only surface backend.
///
/// The backend consumes `ShelfWallpaperSnapshot` and never samples a window. It renders the same
/// sharp wallpaper, cached Gaussian blur, fade mask, seam bridge, and edge feather for the live
/// view, the Settings preview, and the showcase exporter, so those three paths cannot drift.
@MainActor
public final class CoreImageSurfaceBackend: SurfaceBackend {
    /// The wallpaper-only capability set: live hosting, offscreen export, and a wallpaper snapshot.
    public let capabilities: SurfaceCapabilities = [
        .live, .offscreen, .requiresWallpaperSnapshot,
    ]

    private let context: CIContext
    private let cache: SurfaceRenderCache

    /// Creates the shared Core Image context and render cache.
    public init() {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        self.context = CIContext(options: [.workingColorSpace: colorSpace])
        self.cache = SurfaceRenderCache()
    }

    /// Creates a live wallpaper surface view for the scene.
    public func makeView(for scene: SurfaceScene) -> NSView {
        CoreImageSurfaceView(scene: scene, cache: cache, context: context)
    }

    /// Renders the scene with the shared compositor.
    public func makeImage(for scene: SurfaceScene) -> CGImage? {
        SurfaceCompositor.render(scene: scene, cache: cache, context: context)
    }
}

/// A live surface that redraws the cached composite at the view's actual screen rect.
@MainActor
final class CoreImageSurfaceView: NSView, SurfaceSceneUpdating {
    private var scene: SurfaceScene
    private let cache: SurfaceRenderCache
    private let context: CIContext
    nonisolated(unsafe) private var windowObservers: [NSObjectProtocol] = []

    init(scene: SurfaceScene, cache: SurfaceRenderCache, context: CIContext) {
        self.scene = scene
        self.cache = cache
        self.context = context
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsDisplay = true
    }

    override func setFrameOrigin(_ newOrigin: NSPoint) {
        super.setFrameOrigin(newOrigin)
        needsDisplay = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        observeWindowGeometry()
        needsDisplay = true
    }

    deinit {
        for observer in windowObservers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private func observeWindowGeometry() {
        for observer in windowObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        windowObservers.removeAll()
        guard let window else { return }
        let center = NotificationCenter.default
        let names = [
            NSWindow.didMoveNotification,
            NSWindow.didResizeNotification,
            NSWindow.didChangeBackingPropertiesNotification,
        ]
        windowObservers = names.map { name in
            center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.needsDisplay = true
                }
            }
        }
    }

    func update(scene: SurfaceScene) {
        guard !scene.isRenderEquivalent(to: self.scene) else { return }
        self.scene = scene
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard NSGraphicsContext.current?.cgContext != nil else { return }
        let screenRect: CGRect
        if scene.isShowcase, scene.surfaceScreenRect.width > 0 {
            screenRect = scene.surfaceScreenRect
        } else {
            screenRect =
                window?.convertToScreen(convert(bounds, to: nil))
                ?? scene.surfaceScreenRect
        }
        var resolved = scene
        resolved.surfaceScreenRect = screenRect
        resolved.scale =
            scene.isShowcase
            ? scene.scale
            : (window?.backingScaleFactor ?? scene.scale)
        guard let image = SurfaceCompositor.render(scene: resolved, cache: cache, context: context)
        else { return }

        let nsImage = NSImage(cgImage: image, size: bounds.size)
        nsImage.draw(
            in: bounds,
            from: NSRect(origin: .zero, size: bounds.size),
            operation: NSCompositingOperation.sourceOver,
            fraction: 1,
            respectFlipped: true,
            hints: [NSImageRep.HintKey.interpolation: NSImageInterpolation.high]
        )
    }

}

/// The shared Core Image context for mask creation and seam sampling.
@MainActor
enum SurfaceCIContexts {
    static let shared: CIContext = {
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        return CIContext(options: [.workingColorSpace: colorSpace])
    }()
}

/// The per-backend image cache.
///
/// The blurred snapshot is the expensive part: it is cached until the wallpaper key or blur
/// changes. The mask changes during the tongue morph, so it is cached only for the current shape;
/// the compositor rebuilds it without recomputing the blur.
@MainActor
final class SurfaceRenderCache {
    private struct BlurKey: Hashable {
        var snapshotKey: ScreenshotShelfWallpaperCacheKey
        var capturedAt: Date
        var radius: CGFloat
    }

    private var blurs: [BlurKey: CGImage] = [:]
    private var masks: [String: CGImage] = [:]
    private var maskOrder: [String] = []
    private let maskLimit = 8

    func blurredImage(
        snapshot: ShelfWallpaperSnapshot,
        radius: CGFloat,
        context: CIContext
    ) -> CGImage? {
        let key = BlurKey(
            snapshotKey: snapshot.key,
            capturedAt: snapshot.capturedAt,
            radius: radius
        )
        if let cached = blurs[key] { return cached }

        let base = CIImage(cgImage: snapshot.image)
        let extent = base.extent
        let pixels = max(0.5, radius * snapshot.scale)
        let blurred =
            base
            .clampedToExtent()
            .applyingFilter(
                "CIGaussianBlur",
                parameters: [kCIInputRadiusKey: pixels]
            )
            .cropped(to: extent)
        let colorSpace =
            snapshot.image.colorSpace
            ?? CGColorSpace(name: CGColorSpace.sRGB)
            ?? CGColorSpaceCreateDeviceRGB()
        guard
            let image = context.createCGImage(
                blurred,
                from: extent,
                format: .RGBA8,
                colorSpace: colorSpace
            )
        else { return nil }
        if blurs.count > 4 { blurs.removeAll(keepingCapacity: true) }
        blurs[key] = image
        return image
    }

    func maskImage(scene: SurfaceScene, fade: Bool) -> CGImage? {
        let key = maskKey(scene: scene, fade: fade)
        if let cached = masks[key] { return cached }
        guard let image = SurfaceMaskImage.make(scene: scene, fade: fade) else { return nil }
        if maskOrder.count >= maskLimit, let oldest = maskOrder.first {
            maskOrder.removeFirst()
            masks.removeValue(forKey: oldest)
        }
        masks[key] = image
        maskOrder.append(key)
        return image
    }

    private func maskKey(scene: SurfaceScene, fade: Bool) -> String {
        let shape = scene.shape.normalized
        let fadePart: String
        if fade, let fade = scene.fade {
            fadePart =
                "\(fade.seamAlpha)-\(fade.midAlpha)-\(fade.innerAlpha)-\(fade.midLocation)"
        } else {
            fadePart = "none"
        }
        let size = scene.surfaceSize
        return [
            "\(shape.width)x\(shape.height)",
            "\(shape.topRadius)-\(shape.bottomRadius)",
            scene.edge.rawValue,
            "\(size.width)x\(size.height)",
            "\(scene.scale)",
            fadePart,
        ].joined(separator: "|")
    }
}

/// Builds the grayscale shape + fade mask, then feathers the non-seam edges.
@MainActor
enum SurfaceMaskImage {
    static func make(scene: SurfaceScene, fade: Bool) -> CGImage? {
        let scale = max(scene.scale, 0.5)
        let size = scene.surfaceSize
        let width = max(1, Int((size.width * scale).rounded()))
        let height = max(1, Int((size.height * scale).rounded()))
        let feather = SurfaceMetrics.menuBarEdgeFeather * scale
        let padding = max(0, Int(feather.rounded(.up)))
        let contextWidth = width + padding * 2
        let contextHeight = height + padding
        guard contextWidth > 0, contextHeight > 0 else { return nil }
        guard
            let context = makeContext(width: contextWidth, height: contextHeight),
            drawMask(
                into: context,
                scene: scene,
                fade: fade,
                scale: scale,
                padding: padding
            )
        else { return nil }
        guard let padded = context.makeImage() else { return nil }
        return featheredImage(
            from: padded,
            width: width,
            height: height,
            padding: padding,
            feather: feather
        )
    }

    private static func makeContext(width: Int, height: Int) -> CGContext? {
        CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        )
    }

    private static func drawMask(
        into context: CGContext,
        scene: SurfaceScene,
        fade: Bool,
        scale: CGFloat,
        padding: Int
    ) -> Bool {
        let contextWidth = context.width
        let contextHeight = context.height
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: contextWidth, height: contextHeight))
        context.scaleBy(x: scale, y: scale)

        let pad = CGFloat(padding) / scale
        let userHeight = CGFloat(contextHeight) / scale
        var transform = CGAffineTransform(
            a: 1, b: 0, c: 0, d: -1,
            tx: pad,
            ty: userHeight
        )
        guard let path = SurfaceMask.path(for: scene).copy(using: &transform) else { return false }
        context.addPath(path)
        context.clip()

        if fade, let fade = scene.fade {
            drawFade(fade, into: context, scene: scene, pad: pad, height: userHeight)
        } else {
            // Fill the clipped region, not the consumed path: `clip()` can leave the current
            // path empty on some Core Graphics versions, which would make the fallback mask
            // transparent even though the outline was added.
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(
                CGRect(
                    x: 0,
                    y: 0,
                    width: CGFloat(contextWidth) / scale,
                    height: CGFloat(contextHeight) / scale
                )
            )
        }
        return true
    }

    private static func drawFade(
        _ fade: ScreenshotShelfBlurFade,
        into context: CGContext,
        scene: SurfaceScene,
        pad: CGFloat,
        height: CGFloat
    ) {
        let points = gradientPoints(scene: scene, pad: pad, height: height)
        let colors =
            [
                gray(fade.seamAlpha),
                gray(fade.midAlpha),
                gray(fade.innerAlpha),
            ] as CFArray
        guard
            let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceGray(),
                colors: colors,
                locations: [0, fade.midLocation, 1]
            )
        else { return }
        context.drawLinearGradient(
            gradient,
            start: points.start,
            end: points.end,
            options: []
        )
    }

    private static func featheredImage(
        from padded: CGImage,
        width: Int,
        height: Int,
        padding: Int,
        feather: CGFloat
    ) -> CGImage? {
        var image = CIImage(cgImage: padded)
        if feather > 0.5 {
            image =
                image
                .clampedToExtent()
                .applyingFilter(
                    "CIGaussianBlur",
                    parameters: [kCIInputRadiusKey: feather]
                )
        }
        let crop = CGRect(
            x: CGFloat(padding),
            y: CGFloat(padding),
            width: CGFloat(width),
            height: CGFloat(height)
        )
        image =
            image
            .cropped(to: crop)
            .transformed(
                by: CGAffineTransform(
                    translationX: -CGFloat(padding),
                    y: -CGFloat(padding)
                )
            )
            .applyingFilter("CIMaskToAlpha")
        return SurfaceCIContexts.shared.createCGImage(
            image,
            from: CGRect(x: 0, y: 0, width: width, height: height)
        )
    }

    private static func gradientPoints(
        scene: SurfaceScene,
        pad: CGFloat,
        height: CGFloat
    ) -> (start: CGPoint, end: CGPoint) {
        let width = scene.surfaceSize.width
        switch scene.edge {
        case .top:
            return (CGPoint(x: pad, y: height), CGPoint(x: pad, y: pad))
        case .leading:
            return (CGPoint(x: pad, y: pad), CGPoint(x: pad + width, y: pad))
        case .trailing:
            return (CGPoint(x: pad + width, y: pad), CGPoint(x: pad, y: pad))
        }
    }

    private static func gray(_ alpha: CGFloat) -> CGColor {
        CGColor(
            colorSpace: CGColorSpaceCreateDeviceGray(),
            components: [min(max(alpha, 0), 1), 1]
        ) ?? CGColor(gray: 1, alpha: 1)
    }
}

/// Composes the sharp wallpaper, cached blur, fade mask, fallback, and seam treatment.
@MainActor
enum SurfaceCompositor {
    private struct Geometry {
        var wallpaper: ShelfWallpaperSnapshot
        var surface: CGRect
        var intersection: CGRect
        var scale: CGFloat
        var outputRect: CGRect
    }

    static func render(
        scene: SurfaceScene,
        cache: SurfaceRenderCache,
        context: CIContext
    ) -> CGImage? {
        let scale = max(scene.scale, 0.5)
        let size = scene.surfaceSize
        guard size.width > 0, size.height > 0 else { return nil }
        let outputRect = CGRect(
            x: 0,
            y: 0,
            width: (size.width * scale).rounded(),
            height: (size.height * scale).rounded()
        )
        let fallbackColor = fallbackColor(for: scene)
        let fallback = CIImage(color: CIColor(cgColor: fallbackColor.cgColor))
            .cropped(to: outputRect)

        guard let layout = geometry(for: scene, scale: scale, outputRect: outputRect) else {
            return fallbackImage(
                scene: scene,
                fallback: fallback,
                outputRect: outputRect,
                cache: cache,
                context: context
            )
        }

        return composited(
            scene: scene,
            geometry: layout,
            fallback: fallback,
            cache: cache,
            context: context
        )
    }

    private static func geometry(
        for scene: SurfaceScene,
        scale: CGFloat,
        outputRect: CGRect
    ) -> Geometry? {
        guard let wallpaper = scene.wallpaper else { return nil }
        let surface = scene.surfaceScreenRect
        guard surface.width > 0, surface.height > 0 else { return nil }
        let intersection = surface.intersection(wallpaper.screenRect)
        guard !intersection.isNull, intersection.width > 0, intersection.height > 0 else {
            return nil
        }
        return Geometry(
            wallpaper: wallpaper,
            surface: surface,
            intersection: intersection,
            scale: scale,
            outputRect: outputRect
        )
    }

    private static func composited(
        scene: SurfaceScene,
        geometry: Geometry,
        fallback: CIImage,
        cache: SurfaceRenderCache,
        context: CIContext
    ) -> CGImage? {
        guard
            let blurred = cache.blurredImage(
                snapshot: geometry.wallpaper,
                radius: scene.blurRadius,
                context: context
            ),
            let maskImage = cache.maskImage(scene: scene, fade: true)
        else { return nil }

        let source = CGRect(
            x: (geometry.intersection.minX - geometry.wallpaper.screenRect.minX)
                * geometry.wallpaper.scale,
            y: (geometry.intersection.minY - geometry.wallpaper.screenRect.minY)
                * geometry.wallpaper.scale,
            width: geometry.intersection.width * geometry.wallpaper.scale,
            height: geometry.intersection.height * geometry.wallpaper.scale
        ).integral
        let destination = CGRect(
            x: (geometry.intersection.minX - geometry.surface.minX) * geometry.scale,
            y: (geometry.intersection.minY - geometry.surface.minY) * geometry.scale,
            width: geometry.intersection.width * geometry.scale,
            height: geometry.intersection.height * geometry.scale
        )
        guard
            let sharp = placed(
                CIImage(cgImage: geometry.wallpaper.image).cropped(to: source),
                source: source,
                destination: destination
            ),
            let blur = placed(
                CIImage(cgImage: blurred).cropped(to: source),
                source: source,
                destination: destination
            )
        else { return nil }

        // The mask is already surface-local. `placed` puts the sharp/blur images at the
        // intersection's surface-local origin; translating the mask as well would move the fade
        // and edge feather to the intersection boundary. Keep the mask at (0,0) and let the
        // fallback cover the uncovered surface.
        let mask = CIImage(cgImage: maskImage)
        guard let blend = CIFilter(name: "CIBlendWithMask") else { return nil }
        blend.setValue(blur, forKey: kCIInputImageKey)
        blend.setValue(sharp, forKey: kCIInputBackgroundImageKey)
        blend.setValue(mask, forKey: kCIInputMaskImageKey)
        guard let blended = blend.outputImage else { return nil }

        let merged = blended.composited(over: fallback)
        let seamed = applySeam(
            to: merged,
            scene: scene,
            scale: geometry.scale,
            outputRect: geometry.outputRect
        )
        return context.createCGImage(
            seamed,
            from: geometry.outputRect,
            format: .RGBA8,
            colorSpace: geometry.wallpaper.image.colorSpace
                ?? CGColorSpace(name: CGColorSpace.sRGB)
                ?? CGColorSpaceCreateDeviceRGB()
        )
    }

    private static func placed(
        _ image: CIImage,
        source: CGRect,
        destination: CGRect
    ) -> CIImage? {
        guard source.width > 0, source.height > 0 else { return nil }
        return
            image
            .transformed(
                by: CGAffineTransform(translationX: -source.minX, y: -source.minY)
            )
            .transformed(
                by: CGAffineTransform(
                    scaleX: destination.width / source.width,
                    y: destination.height / source.height
                )
            )
            .transformed(
                by: CGAffineTransform(
                    translationX: destination.minX,
                    y: destination.minY
                )
            )
    }

    private static func fallbackImage(
        scene: SurfaceScene,
        fallback: CIImage,
        outputRect: CGRect,
        cache: SurfaceRenderCache,
        context: CIContext
    ) -> CGImage? {
        // When a Menu Bar scene has a fade, the fallback keeps the same seam-to-inner ramp instead
        // of flashing a flat pane while the first wallpaper capture is in flight.
        guard let mask = cache.maskImage(scene: scene, fade: scene.fade != nil) else {
            return nil
        }
        guard let blend = CIFilter(name: "CIBlendWithMask") else { return nil }
        blend.setValue(fallback, forKey: kCIInputImageKey)
        blend.setValue(CIImage.empty().cropped(to: outputRect), forKey: kCIInputBackgroundImageKey)
        blend.setValue(CIImage(cgImage: mask), forKey: kCIInputMaskImageKey)
        guard let output = blend.outputImage else { return nil }
        return context.createCGImage(
            output,
            from: outputRect,
            format: .RGBA8,
            colorSpace: CGColorSpace(name: CGColorSpace.sRGB)
                ?? CGColorSpaceCreateDeviceRGB()
        )
    }

    private static func applySeam(
        to image: CIImage,
        scene: SurfaceScene,
        scale: CGFloat,
        outputRect: CGRect
    ) -> CIImage {
        guard scene.edge == .top, let tint = scene.seam.tint else { return image }
        let bridge = min(max(scene.seam.bridgeHeight * scale, 0), outputRect.height)
        let tintHeight = min(max(scene.seam.tintHeight * scale, 0), outputRect.height)
        guard bridge > 0 || tintHeight > 0 else { return image }
        let color = CIColor(cgColor: tint.cgColor)
        let clear = CIColor(red: 0, green: 0, blue: 0, alpha: 0)

        var seam = image
        if bridge > 0 {
            let bridgeRect = CGRect(
                x: 0,
                y: outputRect.maxY - bridge,
                width: outputRect.width,
                height: bridge
            )
            let bridgeImage = CIImage(color: color).cropped(to: bridgeRect)
            seam = bridgeImage.composited(over: seam)
        }
        if tintHeight > 0, let gradient = CIFilter(name: "CILinearGradient") {
            let start = outputRect.maxY - bridge
            let end = max(outputRect.minY, start - tintHeight)
            gradient.setValue(CIVector(x: 0, y: start), forKey: "inputPoint0")
            gradient.setValue(CIVector(x: 0, y: end), forKey: "inputPoint1")
            gradient.setValue(color, forKey: "inputColor0")
            gradient.setValue(clear, forKey: "inputColor1")
            if let output = gradient.outputImage?.cropped(
                to: CGRect(
                    x: 0,
                    y: end,
                    width: outputRect.width,
                    height: start - end
                )
            ) {
                seam = output.composited(over: seam)
            }
        }
        return seam
    }

    private static func fallbackColor(for scene: SurfaceScene) -> SurfaceColor {
        switch scene.colorScheme {
        case .light:
            return SurfaceColor(red: 0, green: 0, blue: 0, alpha: 0.18)
        case .dark:
            return SurfaceColor(red: 1, green: 1, blue: 1, alpha: 0.12)
        }
    }
}
