import CoreGraphics
import Foundation

/// One of the four cardinal directions used by the arrow keys.
public enum FogMenuDirection: CaseIterable, Sendable {
    /// Up on screen.
    case upward
    /// Right on screen.
    case right
    /// Down on screen.
    case down
    /// Left on screen.
    case left
}

/// One icon position on the ring.
///
/// Coordinates are panel-local with the origin at the top-left and `y`
/// increasing downwards — the same space SwiftUI uses for ``FogMenuView``.
/// Slot 0 sits at the top and indices increase clockwise.
public struct FogMenuSlot: Equatable, Sendable {
    /// Position in the ring, starting at the top.
    public let index: Int
    /// Angle in radians in the flipped panel space (`-π/2` is up).
    public let angle: CGFloat
    /// Icon center in panel-local coordinates.
    public let center: CGPoint
    /// Hit area centered on ``center``.
    public let frame: CGRect

    /// Creates a slot.
    ///
    /// - Parameters:
    ///   - index: Position in the ring.
    ///   - angle: Angle in radians in the flipped panel space.
    ///   - center: Icon center in panel-local coordinates.
    ///   - frame: Hit area centered on `center`.
    public init(index: Int, angle: CGFloat, center: CGPoint, frame: CGRect) {
        self.index = index
        self.angle = angle
        self.center = center
        self.frame = frame
    }
}

/// Pure geometry for the radial menu.
///
/// Coordinate contract, used by every function here and by the controller:
/// - The panel is a square of `style.panelDiameter`, so the local center is
///   `(diameter / 2, diameter / 2)`.
/// - Panel-local coordinates have the origin at the top-left and `y` increasing
///   downwards (SwiftUI). AppKit screen coordinates have the origin at the
///   bottom-left; only ``clampedOrigin(preferredCenter:panelSize:visibleFrame:margin:)``
///   works in that space, and it returns a bottom-left origin.
/// - Slot 0 is at the top; `angle = -π/2 + i · 2π / n` increases clockwise.
///
/// All trigonometry is done in `Double` and converted back to `CGFloat`, so the
/// result does not depend on platform-specific `CGFloat` math overloads.
public enum FogMenuLayout {
    /// Angles for `count` evenly spaced slots, clockwise from the top.
    ///
    /// - Parameters:
    ///   - count: Number of slots; non-positive returns an empty array.
    ///   - startingAngle: Angle of slot 0; `-π/2` is straight up.
    /// - Returns: One angle per slot, in radians.
    public static func angles(count: Int, startingAngle: CGFloat = -.pi / 2) -> [CGFloat] {
        guard count > 0, startingAngle.isFinite else { return [] }
        let step = 2 * Double.pi / Double(count)
        let start = Double(startingAngle)
        return (0..<count).map { index in
            CGFloat(start + Double(index) * step)
        }
    }

    /// Computes every slot center and hit frame for `count` icons.
    ///
    /// - Parameters:
    ///   - count: Number of visible actions; non-positive returns an empty array.
    ///   - style: The style supplying diameter, ring radius, and hit size.
    /// - Returns: Slots in index order.
    public static func slots(count: Int, style: FogMenuVisualStyle) -> [FogMenuSlot] {
        guard count > 0, style.panelDiameter.isFinite, style.panelDiameter > 0,
            style.ringRadius.isFinite, style.ringRadius >= 0
        else { return [] }

        let center = CGPoint(x: style.panelDiameter / 2, y: style.panelDiameter / 2)
        let hitSize = style.hitSize > 0 ? style.hitSize : style.itemSize

        return angles(count: count).enumerated().map { index, angle in
            let radians = Double(angle)
            let slotCenter = CGPoint(
                x: center.x + CGFloat(cos(radians) * Double(style.ringRadius)),
                y: center.y + CGFloat(sin(radians) * Double(style.ringRadius))
            )
            let frame = CGRect(
                x: slotCenter.x - hitSize / 2,
                y: slotCenter.y - hitSize / 2,
                width: hitSize,
                height: hitSize
            )
            return FogMenuSlot(index: index, angle: angle, center: slotCenter, frame: frame)
        }
    }

    /// The slot the pointer points at, or `nil` inside the dead zone / outside the ring.
    ///
    /// This is a nearest-angle decision, not a sector hit test: there are no
    /// sector boundaries anywhere in the interaction.
    ///
    /// - Parameters:
    ///   - point: Pointer position in panel-local coordinates.
    ///   - center: Panel center in the same space.
    ///   - count: Number of slots.
    ///   - style: Style supplying the two radii.
    /// - Returns: The nearest slot index, or `nil` when no slot should highlight.
    public static func highlightedIndex(
        at point: CGPoint,
        center: CGPoint,
        count: Int,
        style: FogMenuVisualStyle
    ) -> Int? {
        guard count > 0,
            point.x.isFinite, point.y.isFinite,
            center.x.isFinite, center.y.isFinite
        else { return nil }

        let deltaX = Double(point.x - center.x)
        let deltaY = Double(point.y - center.y)
        let distance = (deltaX * deltaX + deltaY * deltaY).squareRoot()
        guard distance.isFinite else { return nil }
        guard distance >= Double(style.deadZoneRadius),
            distance <= Double(style.outerActivationRadius)
        else { return nil }
        guard deltaX != 0 || deltaY != 0 else { return nil }

        let start = -Double.pi / 2
        let step = 2 * Double.pi / Double(count)
        var offset = (atan2(deltaY, deltaX) - start).truncatingRemainder(dividingBy: 2 * Double.pi)
        if offset < 0 {
            offset += 2 * Double.pi
        }
        // `rounded()` can reach `count` for a point just above slot 0; the modulo
        // folds it back onto slot 0 instead of returning an out-of-range index.
        return Int((offset / step).rounded()) % count
    }

    /// Wraps a highlight index by `delta` steps.
    ///
    /// - Parameters:
    ///   - index: Current index, or `nil` when nothing is highlighted.
    ///   - delta: Steps to move; positive is clockwise.
    ///   - count: Number of slots; non-positive returns `0`.
    /// - Returns: An index in `0..<count`.
    public static func nextIndex(from index: Int?, delta: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        guard let index else {
            return delta >= 0 ? 0 : count - 1
        }
        return ((index + delta) % count + count) % count
    }

    /// The slot closest to a cardinal direction.
    ///
    /// With four or eight actions the direction maps exactly; with six it picks
    /// the nearest slot, which is the documented approximation.
    ///
    /// - Parameters:
    ///   - direction: The requested direction.
    ///   - count: Number of slots; non-positive returns `0`.
    /// - Returns: The nearest slot index.
    public static func directionIndex(for direction: FogMenuDirection, count: Int) -> Int {
        guard count > 0 else { return 0 }

        let target: Double
        switch direction {
        case .upward: target = -Double.pi / 2
        case .right: target = 0
        case .down: target = Double.pi / 2
        case .left: target = Double.pi
        }

        let start = -Double.pi / 2
        let step = 2 * Double.pi / Double(count)
        var offset = (target - start).truncatingRemainder(dividingBy: 2 * Double.pi)
        if offset < 0 {
            offset += 2 * Double.pi
        }
        return Int((offset / step).rounded()) % count
    }

    /// Places a square panel around a preferred center without crossing the usable area.
    ///
    /// Each axis is handled independently. When the panel cannot fit with the
    /// margin — the display is smaller than the panel — that axis centers the
    /// panel and allows equal overflow; otherwise the center is clamped so the
    /// panel keeps `margin` from both edges.
    ///
    /// - Parameters:
    ///   - preferredCenter: Desired panel center in AppKit screen coordinates.
    ///   - panelSize: Panel size in points.
    ///   - visibleFrame: Usable area in the same coordinate space.
    ///   - margin: Space kept free between the panel and the usable area.
    /// - Returns: The panel's bottom-left origin, or `.zero` for invalid input.
    public static func clampedOrigin(
        preferredCenter: CGPoint,
        panelSize: CGSize,
        visibleFrame: CGRect,
        margin: CGFloat
    ) -> CGPoint {
        guard panelSize.width.isFinite, panelSize.height.isFinite,
            panelSize.width > 0, panelSize.height > 0,
            preferredCenter.x.isFinite, preferredCenter.y.isFinite,
            visibleFrame.minX.isFinite, visibleFrame.minY.isFinite,
            visibleFrame.maxX.isFinite, visibleFrame.maxY.isFinite,
            visibleFrame.width > 0, visibleFrame.height > 0,
            margin.isFinite
        else { return .zero }

        let safeMargin = max(0, margin)
        let centerX = clampedAxisCenter(
            preferred: preferredCenter.x,
            length: panelSize.width,
            lower: visibleFrame.minX,
            upper: visibleFrame.maxX,
            margin: safeMargin
        )
        let centerY = clampedAxisCenter(
            preferred: preferredCenter.y,
            length: panelSize.height,
            lower: visibleFrame.minY,
            upper: visibleFrame.maxY,
            margin: safeMargin
        )
        return CGPoint(x: centerX - panelSize.width / 2, y: centerY - panelSize.height / 2)
    }

    /// Clamps one axis of the panel center.
    ///
    /// - Parameters:
    ///   - preferred: Desired center on this axis.
    ///   - length: Panel length on this axis.
    ///   - lower: Usable-area minimum on this axis.
    ///   - upper: Usable-area maximum on this axis.
    ///   - margin: Space kept free on both ends.
    /// - Returns: A center that keeps the panel inside the area, or the area's
    ///   center when the panel cannot fit.
    private static func clampedAxisCenter(
        preferred: CGFloat,
        length: CGFloat,
        lower: CGFloat,
        upper: CGFloat,
        margin: CGFloat
    ) -> CGFloat {
        guard upper - lower >= length + 2 * margin else {
            return (lower + upper) / 2
        }
        let minimum = lower + margin + length / 2
        let maximum = upper - margin - length / 2
        return min(max(preferred, minimum), maximum)
    }
}
