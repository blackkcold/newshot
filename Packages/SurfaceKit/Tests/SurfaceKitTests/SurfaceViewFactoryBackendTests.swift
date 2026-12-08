import AppKit
import CaptureCore
import SharedKit
import Testing

@testable import SurfaceKit

@MainActor
@Suite("Surface view factory backend")
struct SurfaceViewFactoryBackendTests {
    @Test func returnsTheFactoryViewAndStaysLiveOnly() {
        let view = NSView()
        let backend = SurfaceViewFactoryBackend(
            capabilities: [.live, .requiresWindow]
        ) { _ in
            view
        }
        let scene = SurfaceScene(style: .glass, shape: .collapsed)

        #expect(backend.capabilities.contains(.live))
        #expect(!backend.capabilities.contains(.offscreen))
        #expect(backend.makeView(for: scene) === view)
        #expect(backend.makeImage(for: scene) == nil)
    }
}
