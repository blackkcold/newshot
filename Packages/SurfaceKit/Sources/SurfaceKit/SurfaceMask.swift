import CaptureCore
import CoreGraphics
import SharedKit

/// The pure geometry of a surface mask.
///
/// The mask image is built by the Core Image backend from these values; the system-material
/// backend uses the same path and gradient direction so the two surfaces keep the same silhouette
/// and seam orientation. Nothing here depends on AppKit or on a particular view.
public enum SurfaceMask {
    /// The tongue outline in the surface's local top-left space.
    public static func path(for scene: SurfaceScene) -> CGPath {
        SurfaceShape(tongue: scene.shape, edge: scene.edge)
            .path(in: scene.surfaceRect)
            .cgPath
    }

    /// The seam-to-inner-edge gradient line in the surface's local top-left space.
    public static func gradientPoints(for scene: SurfaceScene) -> (start: CGPoint, end: CGPoint) {
        switch scene.edge {
        case .top:
            return (CGPoint(x: 0, y: 0), CGPoint(x: 0, y: scene.surfaceSize.height))
        case .leading:
            return (CGPoint(x: 0, y: 0), CGPoint(x: scene.surfaceSize.width, y: 0))
        case .trailing:
            return (CGPoint(x: scene.surfaceSize.width, y: 0), CGPoint(x: 0, y: 0))
        }
    }

    /// The same outline inset by `amount`, used for the non-seam edge feather.
    public static func insetPath(for scene: SurfaceScene, by amount: CGFloat) -> CGPath {
        SurfaceShape(tongue: scene.shape, edge: scene.edge)
            .inset(by: amount)
            .path(in: scene.surfaceRect)
            .cgPath
    }

    /// The opaque seam bridge at the top of a top-attached surface.
    public static func seamBridgeRect(for scene: SurfaceScene) -> CGRect? {
        guard scene.edge == .top, scene.seam.bridgeHeight > 0 else { return nil }
        let height = min(scene.seam.bridgeHeight, scene.surfaceSize.height)
        guard height > 0 else { return nil }
        return CGRect(x: 0, y: 0, width: scene.surfaceSize.width, height: height)
    }

    /// The seam bridge plus the distance over which its tint fades into the blur.
    public static func seamTintRect(for scene: SurfaceScene) -> CGRect? {
        guard scene.edge == .top, scene.seam.tint != nil else { return nil }
        let height = min(scene.seam.bridgeHeight + scene.seam.tintHeight, scene.surfaceSize.height)
        guard height > 0 else { return nil }
        return CGRect(x: 0, y: 0, width: scene.surfaceSize.width, height: height)
    }
}
