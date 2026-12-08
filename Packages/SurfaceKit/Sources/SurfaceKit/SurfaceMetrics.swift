import CoreGraphics

/// Fixed shipping values for the Menu Bar surface.
///
/// These are not preferences: the Menu Bar surface must match the system bar, so its blur,
/// seam bridge, and edge feather are constants. The Settings Frost and Shadow controls stay
/// stored for the glass surface but are not read for `.menuBar`.
public enum SurfaceMetrics {
    /// The fixed wallpaper blur, in points.
    public static let menuBarBlurRadius: CGFloat = 16
    /// The seam bridge height, in points.
    public static let menuBarSeamBridgeHeight: CGFloat = 1.5
    /// The distance over which the seam tint fades into the wallpaper, in points.
    public static let menuBarSeamTintHeight: CGFloat = 4
    /// The non-seam edge feather, in points.
    public static let menuBarEdgeFeather: CGFloat = 1.5
}
