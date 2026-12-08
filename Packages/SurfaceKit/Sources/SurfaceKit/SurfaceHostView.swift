import AppKit
import SwiftUI

/// The only view the App needs for a shelf surface.
///
/// The renderer creates the backend's live view once and the wrapper forwards subsequent scenes
/// to it. The view is not clipped or shadowed here: the backend owns the outline, and the caller
/// applies the resolved shadow so it cannot darken the translucent fill from the inside.
@MainActor
public struct SurfaceHostView: NSViewRepresentable {
    /// The renderer that owns the registered backends.
    public let renderer: SurfaceRenderer
    /// The scene to draw.
    public let scene: SurfaceScene

    /// Creates a host view for a scene.
    public init(renderer: SurfaceRenderer, scene: SurfaceScene) {
        self.renderer = renderer
        self.scene = scene
    }

    /// Creates the backend's live view for the scene.
    public func makeNSView(context: Context) -> NSView {
        renderer.makeView(for: scene)
    }

    /// Forwards a new scene to the live view.
    public func updateNSView(_ nsView: NSView, context: Context) {
        (nsView as? SurfaceSceneUpdating)?.update(scene: scene)
    }
}
