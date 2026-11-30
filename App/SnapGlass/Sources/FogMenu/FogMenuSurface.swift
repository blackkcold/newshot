import AppKit
import SwiftUI

/// The window surface the controller talks to.
///
/// The controller never knows about `NSPanel`; it orders a surface in and out
/// and asks it to re-assert capture exclusion. This keeps the state machine
/// independent from AppKit and from the menu's SwiftUI content.
@MainActor
protocol FogMenuSurface: AnyObject {
    /// Whether the surface is currently on screen.
    var isVisible: Bool { get }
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
    /// Re-applies the capture-exclusion sharing type.
    func assertSharingType()
}

/// The deep-fog background: a system blur masked by a wide radial alpha ramp.
///
/// No screen pixels are captured. The blur is the system's own behind-window
/// material, and the mask decides where it fades out, so the result reads as a
/// fog patch rather than a ring or a disc with an edge.
struct FogMenuBackdropView: NSViewRepresentable {
    /// Panel side length in points; also the mask size.
    let diameter: CGFloat
    /// Fade-out start as a fraction of the panel radius.
    let fadeStart: CGFloat
    /// Fully transparent position as a fraction of the panel radius.
    let fadeEnd: CGFloat

    /// Builds the blur view with the current mask.
    ///
    /// - Parameter context: SwiftUI's representable context.
    /// - Returns: A configured `NSVisualEffectView`.
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.material = .hudWindow
        view.state = .active
        view.isEmphasized = false
        view.wantsLayer = true
        view.maskImage = FogMenuMask.radialAlphaImage(
            diameter: diameter,
            fadeStart: fadeStart,
            fadeEnd: fadeEnd
        )
        return view
    }

    /// Applies style changes and refreshes the mask when its key changed.
    ///
    /// - Parameters:
    ///   - nsView: The existing blur view.
    ///   - context: SwiftUI's representable context.
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        if nsView.blendingMode != .behindWindow { nsView.blendingMode = .behindWindow }
        if nsView.material != .hudWindow { nsView.material = .hudWindow }
        if nsView.state != .active { nsView.state = .active }
        let mask = FogMenuMask.radialAlphaImage(
            diameter: diameter,
            fadeStart: fadeStart,
            fadeEnd: fadeEnd
        )
        if nsView.maskImage !== mask {
            nsView.maskImage = mask
        }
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

        let endRatio = min(max(fadeEnd, 0.01), 1)
        let startRatio = min(max(fadeStart, 0), endRatio)
        // Gradient locations run from the center (0) to `endRadius` (1), so a
        // fraction of the panel radius is divided by the end fraction.
        let startLocation = min(startRatio / endRatio, 0.999)
        let radius = CGFloat(pixelSize) / 2 * endRatio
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
