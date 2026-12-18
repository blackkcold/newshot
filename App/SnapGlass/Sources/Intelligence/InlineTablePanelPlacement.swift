import CoreGraphics
import Foundation

/// Pure placement for the floating inline table card. It anchors to the
/// capture selection's top-left corner, keeps the panel inside the visible
/// frame and preserves a minimum readable size.
enum InlineTablePanelPlacement {
    struct Input: Equatable {
        let anchorRect: CGRect?
        let visibleFrame: CGRect
        let desiredSize: CGSize
        let minimumSize: CGSize

        init(
            anchorRect: CGRect?,
            visibleFrame: CGRect,
            desiredSize: CGSize = CGSize(width: 560, height: 340),
            minimumSize: CGSize = CGSize(width: 500, height: 310)
        ) {
            self.anchorRect = anchorRect
            self.visibleFrame = visibleFrame
            self.desiredSize = desiredSize
            self.minimumSize = minimumSize
        }
    }

    struct Result: Equatable {
        let frame: CGRect
        let size: CGSize
    }

    static func resolve(_ input: Input) -> Result {
        let visible = input.visibleFrame
        let anchor = input.anchorRect
        let preferredWidth = max((anchor?.width ?? input.desiredSize.width) + 120, input.desiredSize.width)
        let preferredHeight = max((anchor?.height ?? input.desiredSize.height) + 80, input.desiredSize.height)
        let maxWidth = min(max(visible.width - 32, input.minimumSize.width), 760)
        let maxHeight = min(max(visible.height - 32, input.minimumSize.height), 560)
        let width = min(max(preferredWidth, min(input.minimumSize.width, maxWidth)), maxWidth)
        let height = min(max(preferredHeight, min(input.minimumSize.height, maxHeight)), maxHeight)
        let size = CGSize(width: width, height: height)
        let origin: CGPoint
        if let anchor {
            let rawX = anchor.minX
            let rawY = anchor.maxY - height
            origin = CGPoint(
                x: clamp(rawX, min: visible.minX + 16, max: max(visible.minX + 16, visible.maxX - width - 16)),
                y: clamp(rawY, min: visible.minY + 16, max: max(visible.minY + 16, visible.maxY - height - 16))
            )
        } else {
            origin = CGPoint(
                x: visible.midX - width / 2,
                y: visible.midY - height / 2
            )
        }
        return Result(frame: CGRect(origin: origin, size: size), size: size)
    }

    private static func clamp(_ value: CGFloat, min minimum: CGFloat, max maximum: CGFloat) -> CGFloat {
        Swift.min(Swift.max(value, minimum), maximum)
    }
}
