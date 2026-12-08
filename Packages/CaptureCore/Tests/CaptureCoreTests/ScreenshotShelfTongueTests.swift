import CoreGraphics
import Testing

@testable import CaptureCore

struct ScreenshotShelfTongueTests {
    private let tongue = ScreenshotShelfTongue.collapsed

    @Test func collapsedShapeMatchesTheCompactDesign() {
        #expect(tongue.width == 209)
        #expect(tongue.height == 19.2)
        #expect(tongue.topRadius == 8.4)
        #expect(tongue.bottomRadius == 8.4)
        #expect(abs(tongue.height - tongue.topRadius - tongue.bottomRadius - 2.4) < 0.0001)
    }

    @Test func boundingBoxCoversExactlyTheNominalSize() {
        let box = tongue.path.boundingBoxOfPath
        #expect(abs(box.minX) < 0.01)
        #expect(abs(box.minY) < 0.01)
        #expect(abs(box.maxX - tongue.width) < 0.01)
        #expect(abs(box.maxY - tongue.height) < 0.01)
    }

    @Test func outlineLeavesTheSeamTangentially() {
        let path = tongue.path
        var points: [(kind: String, values: [CGPoint])] = []
        path.applyWithBlock { element in
            let outlineElement = element.pointee
            switch outlineElement.type {
            case .moveToPoint:
                points.append(("move", [outlineElement.points[0]]))
            case .addLineToPoint:
                points.append(("line", [outlineElement.points[0]]))
            case .addQuadCurveToPoint:
                points.append(("quad", [outlineElement.points[0], outlineElement.points[1]]))
            case .addCurveToPoint:
                points.append(
                    ("cubic", [outlineElement.points[0], outlineElement.points[1], outlineElement.points[2]]))
            case .closeSubpath:
                points.append(("close", []))
            @unknown default:
                points.append(("other", []))
            }
        }

        // move (0,0) → line (209,0) → first cubic is the top-right inverted fillet.
        #expect(points.count > 3)
        #expect(points[0].kind == "move")
        #expect(points[1].kind == "line")
        #expect(points[2].kind == "cubic")

        let start = points[1].values[0]
        let firstControl = points[2].values[0]
        // A horizontal handle at the seam start means the outline leaves the surface at 0°, i.e.
        // no corner. This is the single property that separates this shape from a bump.
        #expect(abs(firstControl.y - start.y) < 0.0001)
        #expect(firstControl.x < start.x)

        // The last cubic must arrive back at the origin with a horizontal handle too.
        #expect(points[points.count - 2].kind == "cubic")
        let lastControl = points[points.count - 2].values[1]
        let end = points[points.count - 2].values[2]
        #expect(abs(end.x) < 0.0001)
        #expect(abs(end.y) < 0.0001)
        #expect(abs(lastControl.y - end.y) < 0.0001)
        #expect(lastControl.x > end.x)
    }

    @Test func widthNarrowsFromTheSeamToTheShoulder() {
        // Below the seam the silhouette is bounded by the inverted fillet, so it must narrow
        // monotonically from the full width at y = 0 to width - 2 * topRadius at y = topRadius.
        let shape = tongue
        func inside(_ pointX: CGFloat, _ pointY: CGFloat) -> Bool {
            shape.contains(CGPoint(x: pointX, y: pointY), tolerance: 0)
        }

        #expect(inside(shape.width / 2, 0.5))
        #expect(inside(shape.width / 2, shape.topRadius))
        #expect(inside(shape.width / 2, shape.height - 0.5))

        // Left edge at a few heights, measured from the quarter circle.
        for offsetY in stride(from: 1.0 as CGFloat, through: shape.topRadius - 1.5, by: 2.0) {
            let boundary =
                (shape.topRadius * shape.topRadius
                - (shape.topRadius - offsetY) * (shape.topRadius - offsetY)).squareRoot()
            #expect(
                !inside(boundary - 1.5, offsetY),
                "y \(offsetY) should be outside at x \(boundary - 1.5)"
            )
            #expect(
                inside(boundary + 1.5, offsetY),
                "y \(offsetY) should be inside at x \(boundary + 1.5)"
            )
        }

        // The straight side starts at the shoulder and runs to the bottom corner.
        #expect(!inside(shape.topRadius - 1, shape.topRadius + 2))
        #expect(inside(shape.topRadius + 1, shape.topRadius + 2))
    }

    @Test func transparentCornersStayOutsideTheShape() {
        // These are the pixels the shape leaves free inside its bounding box; the panel must not
        // swallow clicks there.
        for point in [
            CGPoint(x: 2, y: 2),
            CGPoint(x: 207, y: 2),
            CGPoint(x: 2, y: tongue.height - 2),
            CGPoint(x: 207, y: tongue.height - 2),
        ] {
            #expect(!tongue.contains(point, tolerance: 0), "\(point)")
        }
    }

    @Test func toleranceWidensTheEdgeButNotTheCorners() {
        let justOutside = CGPoint(x: 7.9, y: 9.6)
        #expect(!tongue.contains(justOutside, tolerance: 0))
        #expect(tongue.contains(justOutside, tolerance: 3))
        // Tolerance widens the edge but must not turn the bounding box into a hit area.
        #expect(!tongue.contains(CGPoint(x: 2, y: 2), tolerance: 1))
    }

    @Test func normalizedClampsRadiiThatWouldSelfIntersect() {
        let tall = ScreenshotShelfTongue(width: 40, height: 10, topRadius: 14, bottomRadius: 14)
        let fixed = tall.normalized
        #expect(fixed.topRadius + fixed.bottomRadius <= fixed.height + 0.0001)
        #expect(fixed.topRadius == 5)
        #expect(fixed.bottomRadius == 5)

        let wide = ScreenshotShelfTongue(width: 10, height: 40, topRadius: 14, bottomRadius: 14)
        #expect(wide.normalized.topRadius == 5)
        #expect(wide.normalized.bottomRadius == 5)

        let negative = ScreenshotShelfTongue(width: 100, height: 20, topRadius: -4, bottomRadius: 8)
        #expect(negative.normalized.topRadius == 0)
        #expect(negative.normalized.bottomRadius == 8)
    }

    @Test func panelShapeKeepsTheSameFamilyWithTenPointFillets() {
        let panel = ScreenshotShelfTongue.panel(width: 320, height: 113)
        #expect(panel.topRadius == 10)
        #expect(panel.bottomRadius == 10)
        #expect(panel.height - panel.topRadius - panel.bottomRadius == 93)
    }
}
