import AppKit
import CoreGraphics
import SharedKit

/// The window surface the controller talks to.
///
/// The controller never knows about `NSPanel`; it orders a surface in and out
/// and asks it to re-assert capture exclusion. This keeps the state machine
/// independent from AppKit and from the menu's SwiftUI content.
@MainActor
protocol FogMenuSurface: AnyObject {
    /// Whether the surface is currently on screen.
    var isVisible: Bool { get }
    /// Whether the surface is the app's current key window.
    ///
    /// The controller requires this positive answer before consuming keys;
    /// `NSWindow` already implements it, so a panel conforms without extra code.
    var isKeyWindow: Bool { get }
    /// The model rendered inside the surface; assigning rebuilds the content.
    var model: FogMenuModel? { get set }
    /// Called when the user confirms a slot, with the slot index.
    var onSelect: ((Int) -> Void)? { get set }
    /// Called when the user dismisses by clicking empty space.
    var onDismiss: (() -> Void)? { get set }
    /// Shows the surface with its bottom-left corner at `origin`.
    func present(at origin: CGPoint)
    /// Removes the surface from screen.
    func orderOut()
    /// Cancels a reveal scheduled by `present(at:)` without ordering the surface out.
    func cancelPendingReveal()
    /// Re-applies the capture-exclusion sharing type.
    func assertSharingType()
}

/// The deep-fog surface is a live backdrop at the panel's root layer.
///
/// `FogMenuPanel` builds the surface itself so the blur is never part of the
/// SwiftUI presentation animation; the mask and fade geometry it needs live
/// below. The material picker remains the fallback when the live backdrop is
/// off or unavailable on this OS.

extension FogMenuMaterial {
    /// The AppKit material this candidate maps to.
    ///
    /// Both values are public semantic materials; the mapping is one-to-one so a
    /// preference cannot select something the preview does not render.
    var visualEffectMaterial: NSVisualEffectView.Material {
        switch self {
        case .hudWindow: .hudWindow
        case .underWindowBackground: .underWindowBackground
        }
    }
}

/// The radial fade contract shared by the material mask and the opaque fallback.
///
/// Both layers must start fading and disappear at the same radius. Keeping the
/// math here means a style change — including `fadeEnd < 1` — cannot make one
/// surface end at a different radius than the other.
enum FogMenuFadeGeometry {
    /// A fade range resolved to fractions of the panel radius.
    struct Fade: Equatable {
        /// Fraction of the radius where the fade starts.
        let start: CGFloat
        /// Fraction of the radius where the surface is fully transparent.
        let end: CGFloat
    }

    /// Normalizes a fade range into `0...1` with `start <= end` and a non-zero span.
    ///
    /// - Parameters:
    ///   - fadeStart: Requested fade start.
    ///   - fadeEnd: Requested fully transparent position.
    /// - Returns: A usable fade range.
    static func resolved(fadeStart: CGFloat, fadeEnd: CGFloat) -> Fade {
        let end = min(max(fadeEnd.isFinite ? fadeEnd : 1, 0.01), 1)
        let start = min(max(fadeStart.isFinite ? fadeStart : 0, 0), end)
        return Fade(start: start, end: end)
    }

    /// Radius in the drawing space where the fade reaches full transparency.
    ///
    /// - Parameters:
    ///   - diameter: Side length of the square surface in the drawing space.
    ///   - fade: Resolved fade range.
    /// - Returns: The end radius, never negative.
    static func endRadius(diameter: CGFloat, fade: Fade) -> CGFloat {
        max(0, diameter.isFinite ? diameter : 0) / 2 * fade.end
    }

    /// Gradient location, in `0...1` of the end radius, where the fade starts.
    ///
    /// - Parameter fade: Resolved fade range.
    /// - Returns: A location strictly below `1`.
    static func startLocation(fade: Fade) -> CGFloat {
        min(fade.start / fade.end, 0.999)
    }
}

/// Draws the radial alpha mask that shapes the fog.
///
/// The mask is white with an alpha ramp: fully opaque to `fadeStart`, then a
/// linear fade to fully transparent at `fadeEnd`. Beyond `fadeEnd` the context
/// stays clear, so the square panel corners are invisible without any stroke.
///
/// Rendering is main-actor bound (AppKit image use) and memoized on the three
/// inputs, because SwiftUI updates the representable on every highlight change.
@MainActor
enum FogMenuMask {
    private struct CacheKey: Equatable {
        let diameter: CGFloat
        let fadeStart: CGFloat
        let fadeEnd: CGFloat
    }

    private static var cachedKey: CacheKey?
    private static var cachedImage: NSImage?

    /// Returns the radial alpha mask for a panel size and fade range.
    ///
    /// - Parameters:
    ///   - diameter: Panel side length in points.
    ///   - fadeStart: Fade-out start as a fraction of the panel radius.
    ///   - fadeEnd: Fully transparent position as a fraction of the radius.
    /// - Returns: A point-sized mask image, or `nil` for invalid input.
    static func radialAlphaImage(diameter: CGFloat, fadeStart: CGFloat, fadeEnd: CGFloat) -> NSImage? {
        guard diameter.isFinite, diameter > 0,
            fadeStart.isFinite, fadeEnd.isFinite,
            fadeEnd > 0
        else { return nil }

        let key = CacheKey(diameter: diameter, fadeStart: fadeStart, fadeEnd: fadeEnd)
        if key == cachedKey {
            return cachedImage
        }
        let image = render(diameter: diameter, fadeStart: fadeStart, fadeEnd: fadeEnd)
        cachedKey = key
        cachedImage = image
        return image
    }

    private static func render(diameter: CGFloat, fadeStart: CGFloat, fadeEnd: CGFloat) -> NSImage? {
        // Draw at 2x so the fade edge stays smooth on Retina; the image is
        // attached at point size below.
        let scale: CGFloat = 2
        let pixelSize = max(1, Int((diameter * scale).rounded(.up)))
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil,
                width: pixelSize,
                height: pixelSize,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else { return nil }

        let fade = FogMenuFadeGeometry.resolved(fadeStart: fadeStart, fadeEnd: fadeEnd)
        let startLocation = FogMenuFadeGeometry.startLocation(fade: fade)
        let radius = FogMenuFadeGeometry.endRadius(diameter: CGFloat(pixelSize), fade: fade)
        let center = CGPoint(x: CGFloat(pixelSize) / 2, y: CGFloat(pixelSize) / 2)

        let colors =
            [
                CGColor(red: 1, green: 1, blue: 1, alpha: 1),
                CGColor(red: 1, green: 1, blue: 1, alpha: 1),
                CGColor(red: 1, green: 1, blue: 1, alpha: 0),
            ] as CFArray
        let locations: [CGFloat] = [0, startLocation, 1]
        guard
            let gradient = CGGradient(
                colorsSpace: colorSpace,
                colors: colors,
                locations: locations
            )
        else { return nil }

        context.drawRadialGradient(
            gradient,
            startCenter: center,
            startRadius: 0,
            endCenter: center,
            endRadius: radius,
            options: []
        )
        guard let cgImage = context.makeImage() else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: diameter, height: diameter))
    }
}
