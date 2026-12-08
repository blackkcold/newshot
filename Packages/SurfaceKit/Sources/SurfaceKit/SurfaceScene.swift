import CaptureCore
import CoreGraphics
import Foundation
import SharedKit

/// The light or dark appearance a surface renders in.
public enum SurfaceColorScheme: String, CaseIterable, Sendable {
    case light
    case dark
}

/// A display-independent RGBA colour used by the renderer.
///
/// `SurfaceScene` is `Sendable`, so it cannot carry `NSColor` or an unmanaged `CGColor`.
/// The renderer converts this value to `CGColor` at the edge of the drawing code.
public struct SurfaceColor: Equatable, Sendable {
    /// The red component, in the range 0...1.
    public var red: CGFloat
    /// The green component, in the range 0...1.
    public var green: CGFloat
    /// The blue component, in the range 0...1.
    public var blue: CGFloat
    /// The alpha component, in the range 0...1.
    public var alpha: CGFloat

    /// Creates a colour from sRGB components.
    public init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    /// A fully transparent colour.
    public static let clear = SurfaceColor(red: 0, green: 0, blue: 0, alpha: 0)

    /// The sRGB colour, with a device-RGB fallback if the colour space cannot be created.
    public var cgColor: CGColor {
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        return CGColor(colorSpace: space, components: [red, green, blue, alpha])
            ?? CGColor(gray: 0, alpha: 0)
    }
}

/// The seam treatment for the Menu Bar surface.
///
/// The visible surface begins on the menu bar's bottom edge. A short, opaque bridge and a
/// fading tint give that boundary the same material temperature as the bar instead of a hard
/// step. The bridge is deliberately a value, not a drawn highlight: it must read as a
/// continuation of the bar, not as a line added to the glass.
public struct SurfaceSeamStyle: Equatable, Sendable {
    /// Height of the opaque bridge at the seam, in points.
    public var bridgeHeight: CGFloat
    /// Colour sampled from the wallpaper under the bar, if available.
    public var tint: SurfaceColor?
    /// Distance over which the tint fades into the wallpaper blur, in points.
    public var tintHeight: CGFloat

    /// Creates a seam style with an opaque bridge and an optional tint ramp.
    public init(
        bridgeHeight: CGFloat = 1.5,
        tint: SurfaceColor? = nil,
        tintHeight: CGFloat = 4
    ) {
        self.bridgeHeight = bridgeHeight
        self.tint = tint
        self.tintHeight = tintHeight
    }

    /// No seam bridge or tint.
    public static let none = SurfaceSeamStyle(bridgeHeight: 0, tint: nil, tintHeight: 0)

    /// The Menu Bar seam treatment.
    public static func menuBar(tint: SurfaceColor?) -> SurfaceSeamStyle {
        SurfaceSeamStyle(
            bridgeHeight: SurfaceMetrics.menuBarSeamBridgeHeight,
            tint: tint,
            tintHeight: SurfaceMetrics.menuBarSeamTintHeight
        )
    }
}

/// Everything a surface backend needs to draw one surface.
///
/// One scene is the whole input contract: no view reads `UserDefaults`, no renderer samples a
/// window other than the wallpaper snapshot, and live, preview, and export all speak the same
/// value. `surfaceScreenRect` and `wallpaper.screenRect` share the same AppKit-global coordinate
/// space; preview/export create a synthetic snapshot in their own canvas space.
public struct SurfaceScene: Sendable {
    /// The surface family selected in Settings.
    public var style: ScreenshotShelfSurfaceStyle
    /// The glass material selected for `.glass`; ignored by `.menuBar`.
    public var material: ScreenshotShelfMaterial
    /// The tongue outline, in its natural top-seam orientation.
    public var shape: ScreenshotShelfTongue
    /// The screen edge the tongue is attached to.
    public var edge: ScreenshotShelfEdge
    /// Whether the shelf is idle or expanded.
    public var mode: ScreenshotShelfMode
    /// The wallpaper-only snapshot for `.menuBar`.
    public var wallpaper: ShelfWallpaperSnapshot?
    /// The seam-to-inner-edge blur ramp for `.menuBar`.
    public var fade: ScreenshotShelfBlurFade?
    /// The resolved blur radius in points. `.menuBar` uses the fixed shipping value.
    public var blurRadius: CGFloat
    /// The resolved shadow. The renderer draws the surface; the caller applies this shadow.
    public var shadow: ScreenshotShelfShadow
    /// The surface's frame in the same AppKit-global space as `wallpaper.screenRect`.
    public var surfaceScreenRect: CGRect
    /// The backing scale for the rendered view or image.
    public var scale: CGFloat
    /// Whether the pointer is inside the surface.
    public var isActive: Bool
    /// The system appearance the surface renders in.
    public var colorScheme: SurfaceColorScheme
    /// Whether the system asks for reduced transparency.
    public var reduceTransparency: Bool
    /// Whether the scene is being drawn by the offscreen showcase exporter.
    public var isShowcase: Bool
    /// The seam bridge and tint for the Menu Bar surface.
    public var seam: SurfaceSeamStyle

    /// Creates a complete scene for one surface.
    public init(
        style: ScreenshotShelfSurfaceStyle,
        material: ScreenshotShelfMaterial = .auto,
        shape: ScreenshotShelfTongue,
        edge: ScreenshotShelfEdge = .top,
        mode: ScreenshotShelfMode = .expanded,
        wallpaper: ShelfWallpaperSnapshot? = nil,
        fade: ScreenshotShelfBlurFade? = nil,
        blurRadius: CGFloat = 16,
        shadow: ScreenshotShelfShadow = .none,
        surfaceScreenRect: CGRect = .zero,
        scale: CGFloat = 2,
        isActive: Bool = false,
        colorScheme: SurfaceColorScheme = .light,
        reduceTransparency: Bool = false,
        isShowcase: Bool = false,
        seam: SurfaceSeamStyle = .none
    ) {
        self.style = style
        self.material = material
        self.shape = shape
        self.edge = edge
        self.mode = mode
        self.wallpaper = wallpaper
        self.fade = fade
        self.blurRadius = blurRadius
        self.shadow = shadow
        self.surfaceScreenRect = surfaceScreenRect
        self.scale = scale
        self.isActive = isActive
        self.colorScheme = colorScheme
        self.reduceTransparency = reduceTransparency
        self.isShowcase = isShowcase
        self.seam = seam
    }

    /// The surface view's size, in points.
    ///
    /// The live view and the 0.6 scale Settings preview draw the same tongue at different sizes,
    /// so the actual surface rect wins when one is supplied. The design-size fallback keeps pure
    /// value tests and a scene built before the window exists usable.
    public var surfaceSize: CGSize {
        if surfaceScreenRect.width > 0, surfaceScreenRect.height > 0 {
            return surfaceScreenRect.size
        }
        let normalized = shape.normalized
        switch edge {
        case .top:
            return CGSize(width: normalized.width, height: normalized.height)
        case .leading, .trailing:
            return CGSize(width: normalized.height, height: normalized.width)
        }
    }

    /// The surface's local rectangle, with the seam at the top.
    public var surfaceRect: CGRect {
        CGRect(origin: .zero, size: surfaceSize)
    }

    /// Whether another scene would produce the same Core Image surface.
    ///
    /// Pointer movement updates `isPointerInside` many times per second. The Menu Bar backend
    /// does not use that flag, so the live view uses this comparison to avoid recompositing the
    /// whole surface on every mouse move. The wallpaper is compared by key and capture date; the
    /// image itself cannot be compared cheaply, and a new capture always changes the date.
    public func isRenderEquivalent(to other: SurfaceScene) -> Bool {
        style == other.style
            && material == other.material
            && shape == other.shape
            && edge == other.edge
            && mode == other.mode
            && wallpaper?.key == other.wallpaper?.key
            && wallpaper?.capturedAt == other.wallpaper?.capturedAt
            && fade == other.fade
            && blurRadius == other.blurRadius
            && shadow == other.shadow
            && surfaceScreenRect == other.surfaceScreenRect
            && scale == other.scale
            && colorScheme == other.colorScheme
            && reduceTransparency == other.reduceTransparency
            && isShowcase == other.isShowcase
            && seam == other.seam
    }
}
