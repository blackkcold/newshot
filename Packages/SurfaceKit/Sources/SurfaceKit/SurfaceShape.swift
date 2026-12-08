import CaptureCore
import SharedKit
import SwiftUI

/// A `ScreenshotShelfTongue` scaled to whatever rectangle SwiftUI hands it.
///
/// This is the same outline the shelf has always drawn, moved into the shared rendering core so
/// the Core Image mask, the system-material mask, the Settings preview, and the showcase exporter
/// cannot drift. The tongue's own size is the design size; `path(in:)` rescales it so one value can
/// draw the idle slab and the grown panel during an animated size change.
public struct SurfaceShape: InsettableShape {
    /// The tongue outline in its design orientation.
    public var tongue: ScreenshotShelfTongue
    /// The screen edge the shape is attached to.
    public var edge: ScreenshotShelfEdge
    /// The inset applied to the outline, in points.
    public var insetAmount: CGFloat

    /// Creates a shape for a tongue and edge.
    public init(
        tongue: ScreenshotShelfTongue,
        edge: ScreenshotShelfEdge = .top,
        insetAmount: CGFloat = 0
    ) {
        self.tongue = tongue
        self.edge = edge
        self.insetAmount = insetAmount
    }

    /// The fillet radii animate while the shape grows; the size comes from the view's frame.
    public var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(tongue.topRadius, tongue.bottomRadius) }
        set {
            tongue.topRadius = newValue.first
            tongue.bottomRadius = newValue.second
        }
    }

    /// Returns the outline scaled to `rect`.
    public func path(in rect: CGRect) -> Path {
        let target = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard target.width > 0, target.height > 0 else { return Path() }
        var scaled = tongue
        let vertical = edge != .top
        scaled.width = vertical ? target.height : target.width
        scaled.height = vertical ? target.width : target.height
        scaled.topRadius = max(0, tongue.topRadius - insetAmount)
        scaled.bottomRadius = max(0, tongue.bottomRadius - insetAmount)
        let natural = Path(scaled.normalized.path)
        // The shape is authored with its seam on the top edge. A side shelf turns it a quarter
        // turn so the same outline hangs off a vertical edge; the right edge mirrors it.
        let transform: CGAffineTransform
        switch edge {
        case .top:
            transform = CGAffineTransform(translationX: target.minX, y: target.minY)
        case .leading:
            transform = CGAffineTransform(
                a: 0, b: -1, c: 1, d: 0,
                tx: target.minX,
                ty: target.minY + scaled.width
            )
        case .trailing:
            transform = CGAffineTransform(
                a: 0, b: -1, c: -1, d: 0,
                tx: target.minX + target.width,
                ty: target.minY + scaled.width
            )
        }
        return natural.applying(transform)
    }

    /// Returns a copy inset by `amount` points.
    public func inset(by amount: CGFloat) -> SurfaceShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }
}
