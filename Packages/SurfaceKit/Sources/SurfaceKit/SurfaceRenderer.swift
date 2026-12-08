import AppKit
import CoreGraphics
import SharedKit

/// The single entry point for live and offscreen surface rendering.
///
/// The App registers one backend per surface style. Live views ask for `makeView`; the Settings
/// preview and the showcase exporter ask for `makeImage`. Registering the same backend for both
/// paths is what keeps the preview honest.
@MainActor
public final class SurfaceRenderer {
    private let backends: [ScreenshotShelfSurfaceStyle: any SurfaceBackend]

    /// Creates a renderer from a style-to-backend map.
    public init(backends: [ScreenshotShelfSurfaceStyle: any SurfaceBackend]) {
        self.backends = backends
    }

    /// The backend registered for a style, if any.
    public func backend(for style: ScreenshotShelfSurfaceStyle) -> (any SurfaceBackend)? {
        backends[style]
    }

    /// Creates the live view for a scene.
    ///
    /// A missing backend returns an empty view instead of trapping: the caller can render a
    /// Settings preview or a showcase without registering every style.
    public func makeView(for scene: SurfaceScene) -> NSView {
        guard let backend = backends[scene.style] else { return NSView() }
        return backend.makeView(for: scene)
    }

    /// Renders a scene offscreen, or `nil` when the registered backend cannot do so.
    public func makeImage(for scene: SurfaceScene) -> CGImage? {
        backends[scene.style]?.makeImage(for: scene)
    }
}
