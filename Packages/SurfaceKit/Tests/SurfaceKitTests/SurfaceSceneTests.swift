import CaptureCore
import CoreGraphics
import SharedKit
import Testing

@testable import SurfaceKit

@Suite("Surface scene")
struct SurfaceSceneTests {
    @Test func topTongueUsesTheDesignSize() {
        let scene = SurfaceScene(style: .menuBar, shape: .collapsed)
        #expect(scene.surfaceSize == CGSize(width: 209, height: 19.2))
        #expect(scene.surfaceRect == CGRect(x: 0, y: 0, width: 209, height: 19.2))
    }

    @Test func sideTongueSwapsWidthAndHeight() {
        let leading = SurfaceScene(style: .menuBar, shape: .collapsed, edge: .leading)
        #expect(leading.surfaceSize == CGSize(width: 19.2, height: 209))
        let trailing = SurfaceScene(style: .menuBar, shape: .collapsed, edge: .trailing)
        #expect(trailing.surfaceSize == CGSize(width: 19.2, height: 209))
    }

    @Test func menuBarSeamBridgeIsTopOnly() {
        let tint = SurfaceColor(red: 0.5, green: 0.6, blue: 0.7, alpha: 0.55)
        let top = SurfaceScene(
            style: .menuBar,
            shape: .collapsed,
            seam: .menuBar(tint: tint)
        )
        #expect(SurfaceMask.seamBridgeRect(for: top)?.height == 1.5)
        #expect(SurfaceMask.seamTintRect(for: top)?.height == 5.5)

        let side = SurfaceScene(
            style: .menuBar,
            shape: .collapsed,
            edge: .leading,
            seam: .menuBar(tint: tint)
        )
        #expect(SurfaceMask.seamBridgeRect(for: side) == nil)
        #expect(SurfaceMask.seamTintRect(for: side) == nil)
    }

    @Test func renderEquivalenceIgnoresPointerOnlyChanges() {
        let scene = SurfaceScene(style: .menuBar, shape: .collapsed)
        var pointerOnly = scene
        pointerOnly.isActive = true
        #expect(scene.isRenderEquivalent(to: pointerOnly))

        var resize = scene
        resize.surfaceScreenRect = CGRect(x: 0, y: 0, width: 209, height: 19.2)
        #expect(!scene.isRenderEquivalent(to: resize))

        var blur = scene
        blur.blurRadius = 20
        #expect(!scene.isRenderEquivalent(to: blur))
    }

    @Test func sceneCarriesTheResolvedContract() {
        let scene = SurfaceScene(
            style: .menuBar,
            material: .solid,
            shape: .collapsed,
            blurRadius: 16,
            shadow: .none,
            seam: .menuBar(tint: nil)
        )
        #expect(scene.style == .menuBar)
        #expect(scene.material == .solid)
        #expect(scene.blurRadius == 16)
        #expect(scene.shadow == .none)
        #expect(scene.seam.bridgeHeight == 1.5)
        #expect(scene.seam.tint == nil)
    }
}
