import CoreGraphics

/// The alpha ramp that fades a wallpaper blur from the seam toward the inner edge.
///
/// SurfaceKit's Core Image compositor uses this ramp. At the seam the material is fully present,
/// so the shelf meets the menu bar's own backdrop; toward the inner edge the mask fades and
/// reveals the sharp wallpaper below. That is what turns a uniform pane into a gradient blur.
///
/// The values are deliberately one pure type: the live Core Image mask and the Settings preview
/// scene both read them, so the preview cannot drift from the shipping surface.
public struct ScreenshotShelfBlurFade: Equatable, Sendable {
    /// Alpha at the seam (the screen or menu-bar edge), 0...1.
    public var seamAlpha: CGFloat
    /// Alpha at the middle stop, 0...1.
    public var midAlpha: CGFloat
    /// Alpha at the inner edge, 0...1.
    public var innerAlpha: CGFloat
    /// Where the middle stop sits, as a fraction of the surface's depth, 0...1.
    public var midLocation: CGFloat

    /// The shipping Menu Bar fade: strongest at the bar, clearing toward the inner edge.
    public static let menuBar = ScreenshotShelfBlurFade()

    /// Creates a fade ramp.
    public init(
        seamAlpha: CGFloat = 1,
        midAlpha: CGFloat = 0.86,
        innerAlpha: CGFloat = 0.35,
        midLocation: CGFloat = 0.45
    ) {
        self.seamAlpha = seamAlpha
        self.midAlpha = midAlpha
        self.innerAlpha = innerAlpha
        self.midLocation = midLocation
    }

    /// Returns the mask alpha at `fraction` of the way from the seam (0) to the inner edge (1).
    ///
    /// Inputs outside `0...1` are clamped, and a NaN falls back to the seam. The two linear
    /// segments keep the top crisp and let the lower half melt into the wallpaper.
    public func alpha(at fraction: CGFloat) -> CGFloat {
        let clamped = fraction.isNaN ? 0 : min(max(fraction, 0), 1)
        guard midLocation > 0, midLocation < 1 else { return seamAlpha }
        if clamped <= midLocation {
            return seamAlpha + (midAlpha - seamAlpha) * (clamped / midLocation)
        }
        return midAlpha + (innerAlpha - midAlpha) * ((clamped - midLocation) / (1 - midLocation))
    }
}
