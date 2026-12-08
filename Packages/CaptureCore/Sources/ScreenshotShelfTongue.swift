import CoreGraphics

/// The shelf's idle shape: a rounded slab whose top edge lies exactly on the surface it hangs from.
///
/// The shape is not a capsule or a bump. Its top-left and top-right corners are **inverted
/// fillets** — quarter circles whose centres sit on the top edge — so the outline leaves the
/// attachment surface tangentially, flares out to the full width at that surface, and turns down
/// into the side edges. That tangential junction is what makes the slab read as part of the
/// surface rather than as a sticker applied to it.
///
/// The bottom corners are ordinary convex radii of the same size, which leaves
/// `height - topRadius - bottomRadius` points of straight side.
///
/// Geometry source: `悬浮截图架 demo.figcraft`, node 16 (`209 × 32`, top radius 14, bottom radius
/// 14) and nodes 32 / 33 (the expanded panel's 10 pt inverted fillets). The shipping idle slab
/// keeps the design's 209 pt width but is scaled to 60 % of its thickness: `209 × 19.2` with
/// 8.4 pt radii. The quarter circles are built from cubic Bézier segments with the standard
/// `0.5523` circle constant, which keeps the endpoint tangents exact to within floating-point
/// noise (≈0.004 pt radial error at radius 8.4).
public struct ScreenshotShelfTongue: Equatable, Sendable {
    /// Cubic control-point distance that approximates a quarter circle.
    private static let circleConstant: CGFloat = 0.552_284_749_831

    /// Full width at the attachment surface.
    public var width: CGFloat
    /// Distance from the attachment surface to the bottom edge.
    public var height: CGFloat
    /// Radius of the inverted (outward-flaring) top corners.
    public var topRadius: CGFloat
    /// Radius of the ordinary bottom corners.
    public var bottomRadius: CGFloat

    /// Creates a tongue in points.
    public init(width: CGFloat, height: CGFloat, topRadius: CGFloat, bottomRadius: CGFloat) {
        self.width = width
        self.height = height
        self.topRadius = topRadius
        self.bottomRadius = bottomRadius
    }

    /// The idle shelf: `209 × 19.2`, both radii 8.4, leaving a 2.4 pt straight side.
    public static let collapsed = ScreenshotShelfTongue(
        width: 209,
        height: 19.2,
        topRadius: 8.4,
        bottomRadius: 8.4
    )

    /// The expanded panel's shape: the same family with 10 pt fillets.
    public static func panel(width: CGFloat, height: CGFloat) -> ScreenshotShelfTongue {
        ScreenshotShelfTongue(width: width, height: height, topRadius: 10, bottomRadius: 10)
    }

    /// The largest side radius the current size can hold.
    public var maximumRadius: CGFloat {
        max(0, min(width / 2, height / 2))
    }

    /// The same shape with radii clamped so the outline can never self-intersect.
    ///
    /// Radii that do not fit are scaled down proportionally, which keeps the top-to-bottom
    /// radius ratio (and therefore the silhouette's character) intact.
    public var normalized: Self {
        var top = max(0, topRadius)
        var bottom = max(0, bottomRadius)
        let available = max(0, height)
        let total = top + bottom
        if total > available, total > 0 {
            let scale = available / total
            top *= scale
            bottom *= scale
        }
        let limit = max(0, width / 2)
        top = min(top, limit)
        bottom = min(bottom, limit)
        return ScreenshotShelfTongue(
            width: max(0, width),
            height: max(0, height),
            topRadius: top,
            bottomRadius: bottom
        )
    }

    /// The tight rectangle the shape occupies, with its top edge on `y = 0`.
    public var boundingRect: CGRect {
        CGRect(x: 0, y: 0, width: max(0, width), height: max(0, height))
    }

    /// Outline of the shape in a top-left origin space whose `y = 0` is the attachment surface.
    ///
    /// Traversal starts at `(0, 0)`, runs clockwise along the top edge, and ends back at the
    /// origin. The two top corners leave and re-enter `y = 0` tangentially, so the junction with
    /// the surface has no corner to see.
    public var path: CGPath {
        let shape = normalized
        let path = CGMutablePath()
        let shapeWidth = shape.width
        let shapeHeight = shape.height
        let top = shape.topRadius
        let bottom = shape.bottomRadius
        let curveConstant = Self.circleConstant

        path.move(to: CGPoint(x: 0, y: 0))
        path.addLine(to: CGPoint(x: shapeWidth, y: 0))

        // Top-right inverted fillet: centre (shapeWidth, top), leaving the top edge tangentially.
        path.addCurve(
            to: CGPoint(x: shapeWidth - top, y: top),
            control1: CGPoint(x: shapeWidth - curveConstant * top, y: 0),
            control2: CGPoint(x: shapeWidth - top, y: top - curveConstant * top)
        )
        path.addLine(to: CGPoint(x: shapeWidth - top, y: shapeHeight - bottom))

        // Bottom-right convex corner: centre (shapeWidth - top - bottom, shapeHeight - bottom).
        path.addCurve(
            to: CGPoint(x: shapeWidth - top - bottom, y: shapeHeight),
            control1: CGPoint(x: shapeWidth - top, y: shapeHeight - bottom + curveConstant * bottom),
            control2: CGPoint(
                x: shapeWidth - top - bottom + curveConstant * bottom,
                y: shapeHeight
            )
        )
        path.addLine(to: CGPoint(x: top + bottom, y: shapeHeight))

        // Bottom-left convex corner: centre (top + bottom, shapeHeight - bottom).
        path.addCurve(
            to: CGPoint(x: top, y: shapeHeight - bottom),
            control1: CGPoint(x: top + bottom - curveConstant * bottom, y: shapeHeight),
            control2: CGPoint(x: top, y: shapeHeight - bottom + curveConstant * bottom)
        )
        path.addLine(to: CGPoint(x: top, y: top))

        // Top-left inverted fillet: centre (0, top), back to the origin tangentially.
        path.addCurve(
            to: CGPoint(x: 0, y: 0),
            control1: CGPoint(x: top, y: top - curveConstant * top),
            control2: CGPoint(x: curveConstant * top, y: 0)
        )
        path.closeSubpath()
        return path
    }

    /// Whether a point in the same top-left origin space falls inside the visible shape.
    ///
    /// `tolerance` widens the outline by that many points on every side so a pointer resting just
    /// outside the drawn edge still counts. The transparent corners this shape leaves inside its
    /// bounding box stay excluded, which is what keeps the panel from swallowing clicks that were
    /// meant for the app underneath.
    public func contains(_ point: CGPoint, tolerance: CGFloat = 0) -> Bool {
        let outline = path
        if outline.contains(point) {
            return true
        }
        guard tolerance > 0 else { return false }
        let widened = outline.copy(
            strokingWithWidth: tolerance * 2,
            lineCap: .round,
            lineJoin: .round,
            miterLimit: 2
        )
        return widened.contains(point)
    }
}
