import AppKit
import CoreGraphics

/// One rendering backend for a surface style.
///
/// A backend owns the live view and, when its capabilities include `.offscreen`, the image used
/// by the Settings preview and the showcase exporter. Backends never capture the screen, read
/// preferences, or manage window state; the App builds a `SurfaceScene` and hands it over.
@MainActor
public protocol SurfaceBackend: AnyObject {
    /// What this backend can do.
    var capabilities: SurfaceCapabilities { get }

    /// Creates the live view for a scene. The view must render the scene immediately.
    func makeView(for scene: SurfaceScene) -> NSView

    /// Renders the scene offscreen, or `nil` when the backend cannot reproduce its live look.
    func makeImage(for scene: SurfaceScene) -> CGImage?
}

public extension SurfaceBackend {
    func makeImage(for scene: SurfaceScene) -> CGImage? {
        nil
    }
}

/// A live surface view that can take a new scene without being recreated.
@MainActor
public protocol SurfaceSceneUpdating: AnyObject {
    func update(scene: SurfaceScene)
}
