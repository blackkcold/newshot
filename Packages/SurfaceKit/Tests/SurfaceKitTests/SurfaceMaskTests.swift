import CaptureCore
import CoreGraphics
import SharedKit
import Testing

@testable import SurfaceKit

@Suite("Surface mask")
struct SurfaceMaskTests {
    @Test func gradientPointsFollowTheAttackEdge() {
        let top = SurfaceScene(style: .menuBar, shape: .collapsed)
        let topPoints = SurfaceMask.gradientPoints(for: top)
        #expect(topPoints.start == CGPoint(x: 0, y: 0))
        #expect(topPoints.end == CGPoint(x: 0, y: 19.2))

        let leading = SurfaceScene(style: .menuBar, shape: .collapsed, edge: .leading)
        let leadingPoints = SurfaceMask.gradientPoints(for: leading)
        #expect(leadingPoints.start == CGPoint(x: 0, y: 0))
        #expect(leadingPoints.end == CGPoint(x: 19.2, y: 0))

        let trailing = SurfaceScene(style: .menuBar, shape: .collapsed, edge: .trailing)
        let trailingPoints = SurfaceMask.gradientPoints(for: trailing)
        #expect(trailingPoints.start == CGPoint(x: 19.2, y: 0))
        #expect(trailingPoints.end == CGPoint(x: 0, y: 0))
    }

    @Test func pathContainsTheCentreAndFillsTheBounds() {
        let scene = SurfaceScene(style: .menuBar, shape: .collapsed)
        let path = SurfaceMask.path(for: scene)
        let bounds = path.boundingBox
        #expect(abs(bounds.width - 209) < 0.001)
        #expect(abs(bounds.height - 19.2) < 0.001)
        #expect(path.contains(CGPoint(x: 104.5, y: 9.6)))
    }

    @Test func insetPathShrinksTheOutline() {
        let scene = SurfaceScene(style: .menuBar, shape: .collapsed)
        let path = SurfaceMask.insetPath(for: scene, by: 2)
        let bounds = path.boundingBox
        #expect(abs(bounds.width - 205) < 0.001)
        #expect(abs(bounds.height - 15.2) < 0.001)
    }
}
