import AppKit
import CaptureCore
import CoreGraphics
import SharedKit
import Testing

@testable import SurfaceKit

@MainActor
@Suite("Surface renderer")
struct SurfaceRendererTests {
    @Test func makesTheRegisteredBackendView() {
        let backend = SpyBackend()
        let renderer = SurfaceRenderer(backends: [.menuBar: backend])
        let scene = SurfaceScene(style: .menuBar, shape: .collapsed)

        let view = renderer.makeView(for: scene)

        #expect(backend.makeViewCount == 1)
        #expect(view is SpyView)
    }

    @Test func missingBackendReturnsAnEmptyView() {
        let renderer = SurfaceRenderer(backends: [:])
        let scene = SurfaceScene(style: .menuBar, shape: .collapsed)

        #expect(renderer.makeView(for: scene) is NSView)
        #expect(renderer.makeImage(for: scene) == nil)
    }

    @Test func imageRequestsReachTheBackend() {
        let backend = SpyBackend()
        let renderer = SurfaceRenderer(backends: [.menuBar: backend])
        let scene = SurfaceScene(style: .menuBar, shape: .collapsed)

        _ = renderer.makeImage(for: scene)

        #expect(backend.makeImageCount == 1)
    }
}

@MainActor
private final class SpyBackend: SurfaceBackend {
    let capabilities: SurfaceCapabilities = [.live, .offscreen]
    var makeViewCount = 0
    var makeImageCount = 0

    func makeView(for scene: SurfaceScene) -> NSView {
        makeViewCount += 1
        return SpyView()
    }

    func makeImage(for scene: SurfaceScene) -> CGImage? {
        makeImageCount += 1
        return nil
    }
}

@MainActor
private final class SpyView: NSView, SurfaceSceneUpdating {
    func update(scene: SurfaceScene) {}
}
