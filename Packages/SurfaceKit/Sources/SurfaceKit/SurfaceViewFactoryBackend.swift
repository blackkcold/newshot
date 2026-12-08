import AppKit

/// A live-only backend that delegates to an existing view factory.
///
/// This is the reserved bridge for the clear glass and Liquid Glass surfaces. Their current
/// implementations stay in the app while the interface is settled; moving them behind
/// `SurfaceBackend` later is then a change of factory, not a change of scene, renderer, or tests.
/// The factory may return an `NSView` or an `NSHostingView` of an existing SwiftUI surface.
@MainActor
public final class SurfaceViewFactoryBackend: SurfaceBackend {
    /// The capabilities reported by the wrapped factory.
    public let capabilities: SurfaceCapabilities
    private let factory: @MainActor (SurfaceScene) -> NSView

    /// Creates a backend from a capability set and a view factory.
    public init(
        capabilities: SurfaceCapabilities,
        factory: @escaping @MainActor (SurfaceScene) -> NSView
    ) {
        self.capabilities = capabilities
        self.factory = factory
    }

    /// Creates the view by calling the wrapped factory.
    public func makeView(for scene: SurfaceScene) -> NSView {
        factory(scene)
    }
}
