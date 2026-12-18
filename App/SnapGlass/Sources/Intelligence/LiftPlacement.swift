import AppKit
import CoreGraphics

/// Screen-space placement for the lift card, its folded badge and the group strip.
///
/// All rectangles use AppKit's bottom-left origin. Values are pure: the caller measures, this
/// decides. A screen too small for the preferred size degrades in a fixed order and never crosses
/// to another display.
enum LiftPlacement {
    static let preferredCardSize = CGSize(width: 272, height: 168)
    static let compactCardSize = CGSize(width: 192, height: 72)
    static let foldedCardSize = CGSize(width: 64, height: 64)
    static let stripSize = CGSize(width: 248, height: 44)
    static let collapsedStripSize = CGSize(width: 120, height: 36)
    static let modalSize = CGSize(width: 560, height: 360)
    static let pickerSize = CGSize(width: 560, height: 460)
    static let edgeButtonSize = CGSize(width: 44, height: 32)
    static let anchorOffset: CGFloat = 16
    static let screenMargin: CGFloat = 8
    static let avoidedPadding: CGFloat = 8
    static let pointerHotspot = CGSize(width: 24, height: 24)

    enum Tier: Equatable {
        case preferred
        case compact
        case edge
    }

    struct Resolution: Equatable {
        let frame: CGRect
        let tier: Tier
    }

    struct Request {
        let anchor: CGPoint
        let size: CGSize
        let compactSize: CGSize?
        let avoided: [CGRect]
        let screen: CGRect

        init(
            anchor: CGPoint,
            size: CGSize = LiftPlacement.preferredCardSize,
            compactSize: CGSize? = LiftPlacement.compactCardSize,
            avoided: [CGRect] = [],
            screen: CGRect
        ) {
            self.anchor = anchor
            self.size = size
            self.compactSize = compactSize
            self.avoided = avoided
            self.screen = screen
        }
    }

    /// Full resolution order: normal card beside the anchor, compact summary, edge button.
    static func resolve(_ request: Request) -> Resolution? {
        if let frame = place(
            anchor: request.anchor,
            size: request.size,
            avoiding: request.avoided,
            in: request.screen
        ) {
            return Resolution(frame: frame, tier: .preferred)
        }
        if let compactSize = request.compactSize,
            compactSize != request.size,
            let frame = place(
                anchor: request.anchor,
                size: compactSize,
                avoiding: request.avoided,
                in: request.screen
            )
        {
            return Resolution(frame: frame, tier: .compact)
        }
        if let frame = edgeButton(anchor: request.anchor, avoiding: request.avoided, in: request.screen) {
            return Resolution(frame: frame, tier: .edge)
        }
        return nil
    }

    /// Tries the four quadrants around the anchor in a fixed order and keeps the first safe one.
    ///
    /// A frame that would cover the pointer hotspot or any avoided rectangle is rejected rather
    /// than nudged onto it; a card partly over the text it describes is worse than a compact card.
    static func place(
        anchor: CGPoint,
        size: CGSize,
        avoiding avoided: [CGRect],
        in screen: CGRect
    ) -> CGRect? {
        guard size.width > 0, size.height > 0 else { return nil }
        let bounds = screen.insetBy(dx: screenMargin, dy: screenMargin)
        guard bounds.width >= size.width, bounds.height >= size.height else { return nil }

        let hotspot = CGRect(
            x: anchor.x - pointerHotspot.width / 2,
            y: anchor.y - pointerHotspot.height / 2,
            width: pointerHotspot.width,
            height: pointerHotspot.height
        )
        let padded = avoided.map { $0.insetBy(dx: -avoidedPadding, dy: -avoidedPadding) }

        let quadrants: [(right: Bool, above: Bool)] = [
            (true, true), (false, true), (true, false), (false, false),
        ]
        for quadrant in quadrants {
            let proposed = CGRect(
                x: quadrant.right
                    ? anchor.x + anchorOffset
                    : anchor.x - anchorOffset - size.width,
                y: quadrant.above
                    ? anchor.y + anchorOffset
                    : anchor.y - anchorOffset - size.height,
                width: size.width,
                height: size.height
            )
            let frame = clamp(proposed, inside: bounds)
            guard frame != .zero else { continue }
            if frame.intersects(hotspot) { continue }
            if padded.contains(where: { $0.intersects(frame) }) { continue }
            return frame
        }
        return nil
    }

    /// Small button-sized target in one corner of the safe area, used only when no card fits.
    static func edgeButton(anchor: CGPoint, avoiding avoided: [CGRect], in screen: CGRect) -> CGRect? {
        let bounds = screen.insetBy(dx: screenMargin, dy: screenMargin)
        guard bounds.width >= edgeButtonSize.width, bounds.height >= edgeButtonSize.height else {
            return nil
        }
        let corners = [
            CGPoint(x: bounds.minX, y: bounds.maxY - edgeButtonSize.height),
            CGPoint(x: bounds.maxX - edgeButtonSize.width, y: bounds.maxY - edgeButtonSize.height),
            CGPoint(x: bounds.minX, y: bounds.minY),
            CGPoint(x: bounds.maxX - edgeButtonSize.width, y: bounds.minY),
        ]
        let padded = avoided.map { $0.insetBy(dx: -avoidedPadding, dy: -avoidedPadding) }
        let ordered = corners.sorted { squaredDistance($0, anchor) < squaredDistance($1, anchor) }
        for origin in ordered {
            let frame = CGRect(origin: origin, size: edgeButtonSize)
            if padded.contains(where: { $0.intersects(frame) }) { continue }
            return frame
        }
        return nil
    }

    /// The strip follows the screen edge nearest the captured area.
    ///
    /// It never lies over the card or the avoided capture rectangle. When the full 248 × 44 strip
    /// cannot fit, the caller gets the compact count-only size instead of a cropped row.
    static func resolveStrip(
        anchor: CGPoint,
        avoided: [CGRect],
        screen: CGRect
    ) -> Resolution? {
        let bounds = screen.insetBy(dx: screenMargin, dy: screenMargin)
        let padded = avoided.map { $0.insetBy(dx: -avoidedPadding, dy: -avoidedPadding) }
        let edges = orderedEdges(for: anchor, in: bounds)

        for size in [stripSize, collapsedStripSize] {
            let tier: Tier = size == stripSize ? .preferred : .compact
            for edge in edges {
                guard let frame = stripFrame(on: edge, size: size, anchor: anchor, bounds: bounds) else {
                    continue
                }
                if padded.contains(where: { $0.intersects(frame) }) { continue }
                return Resolution(frame: frame, tier: tier)
            }
        }
        return edgeButton(anchor: anchor, avoiding: avoided, in: screen).map {
            Resolution(frame: $0, tier: .edge)
        }
    }

    private enum Edge {
        case top
        case bottom
        case leading
        case trailing
    }

    private static func orderedEdges(for anchor: CGPoint, in bounds: CGRect) -> [Edge] {
        let distances: [(Edge, CGFloat)] = [
            (.top, abs(bounds.maxY - anchor.y)),
            (.bottom, abs(anchor.y - bounds.minY)),
            (.leading, abs(anchor.x - bounds.minX)),
            (.trailing, abs(bounds.maxX - anchor.x)),
        ]
        return distances.sorted { $0.1 < $1.1 }.map(\.0)
    }

    private static func stripFrame(
        on edge: Edge,
        size: CGSize,
        anchor: CGPoint,
        bounds: CGRect
    ) -> CGRect? {
        guard bounds.width >= size.width, bounds.height >= size.height else { return nil }
        switch edge {
        case .top:
            return CGRect(
                x: clamp(anchor.x - size.width / 2, min: bounds.minX, max: bounds.maxX - size.width),
                y: bounds.maxY - size.height,
                width: size.width,
                height: size.height
            )
        case .bottom:
            return CGRect(
                x: clamp(anchor.x - size.width / 2, min: bounds.minX, max: bounds.maxX - size.width),
                y: bounds.minY,
                width: size.width,
                height: size.height
            )
        case .leading:
            return CGRect(
                x: bounds.minX,
                y: clamp(anchor.y - size.height / 2, min: bounds.minY, max: bounds.maxY - size.height),
                width: size.width,
                height: size.height
            )
        case .trailing:
            return CGRect(
                x: bounds.maxX - size.width,
                y: clamp(anchor.y - size.height / 2, min: bounds.minY, max: bounds.maxY - size.height),
                width: size.width,
                height: size.height
            )
        }
    }

    static func clamp(_ rect: CGRect, inside bounds: CGRect) -> CGRect {
        guard bounds.width > 0, bounds.height > 0 else { return .zero }
        let width = min(rect.width, bounds.width)
        let height = min(rect.height, bounds.height)
        let originX = clamp(rect.minX, min: bounds.minX, max: bounds.maxX - width)
        let originY = clamp(rect.minY, min: bounds.minY, max: bounds.maxY - height)
        return CGRect(x: originX, y: originY, width: width, height: height)
    }

    private static func clamp(_ value: CGFloat, min lower: CGFloat, max upper: CGFloat) -> CGFloat {
        guard upper >= lower else { return lower }
        return Swift.min(Swift.max(value, lower), upper)
    }

    private static func squaredDistance(_ lhs: CGPoint, _ rhs: CGPoint) -> CGFloat {
        let deltaX = lhs.x - rhs.x
        let deltaY = lhs.y - rhs.y
        return deltaX * deltaX + deltaY * deltaY
    }
}

/// Quartz (top-left global) to AppKit (bottom-left global) conversion for a capture seed.
enum LiftGeometry {
    /// The AppKit rectangle of the captured area, when its display is still attached.
    static func appKitRect(for seed: LiftSeed) -> CGRect? {
        guard let screen = screen(for: seed.displayID) else { return nil }
        let localX = seed.rect.minX - seed.displayFrame.minX
        let localY = seed.rect.minY - seed.displayFrame.minY
        return CGRect(
            x: screen.frame.minX + localX,
            y: screen.frame.maxY - localY - seed.rect.height,
            width: seed.rect.width,
            height: seed.rect.height
        )
    }

    static func screen(for displayID: CGDirectDisplayID) -> NSScreen? {
        NSScreen.screens.first { screen in
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            return number?.uint32Value == displayID
        }
    }

    /// Screen that owns a bottom-left-origin point, falling back to the main display.
    static func screen(containing point: CGPoint) -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main ?? NSScreen.screens.first
    }

    /// The card's anchor: the top-centre of the captured rect, or a safe default.
    static func anchor(for seed: LiftSeed?) -> CGPoint {
        guard let seed, let rect = appKitRect(for: seed) else {
            let screen = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
            return CGPoint(x: screen.midX, y: screen.maxY - 24)
        }
        return CGPoint(x: rect.midX, y: rect.maxY)
    }

    static func visibleFrame(containing point: CGPoint) -> CGRect {
        screen(containing: point)?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
    }
}
