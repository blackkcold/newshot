import CoreGraphics
import Foundation

/// Where the unified capture dock sits relative to the screenshot selection.
enum CaptureDockSide: String, Equatable {
    case below
    case above
    case bottomEdge
    case topEdge
}

struct CaptureChromeLayoutInput: Equatable {
    let bounds: CGRect
    let selection: CGRect
    let dockSize: CGSize
    let barcodeSize: CGSize?
    let edgeInset: CGFloat
    let anchorGap: CGFloat
    let blockMargin: CGFloat

    init(
        bounds: CGRect,
        selection: CGRect,
        dockSize: CGSize,
        barcodeSize: CGSize? = nil,
        edgeInset: CGFloat = 8,
        anchorGap: CGFloat = 12,
        blockMargin: CGFloat = 8
    ) {
        self.bounds = bounds
        self.selection = selection
        self.dockSize = dockSize
        self.barcodeSize = barcodeSize
        self.edgeInset = edgeInset
        self.anchorGap = anchorGap
        self.blockMargin = blockMargin
    }
}

struct CaptureChromeLayoutResult: Equatable {
    let dockFrame: CGRect
    let dockSide: CaptureDockSide
    /// True when the measured dock is wider/taller than the safe area and has
    /// to hide secondary labels / collapse items into overflow.
    let dockCompact: Bool
    let barcodeFrame: CGRect?
    let dockOverlapsSelection: Bool
    let barcodeOverlapsSelection: Bool
    let barcodeOverlapsDock: Bool
}

/// Pure geometry for the capture overlay: one dock, optional barcode panel,
/// screen bounds and selection. Both frames are clamped to the safe area and
/// avoid each other and the selection whenever space allows.
enum CaptureChromeLayout {
    static func resolve(_ input: CaptureChromeLayoutInput) -> CaptureChromeLayoutResult {
        let safe = input.bounds.insetBy(dx: input.edgeInset, dy: input.edgeInset)
        let dock = resolveDock(input: input, safe: safe)
        let barcode = resolveBarcode(input: input, safe: safe, dockFrame: dock.frame, side: dock.side)
        return CaptureChromeLayoutResult(
            dockFrame: dock.frame,
            dockSide: dock.side,
            dockCompact: dock.compact,
            barcodeFrame: barcode,
            dockOverlapsSelection: dock.frame.intersects(input.selection),
            barcodeOverlapsSelection: barcode?.intersects(input.selection) ?? false,
            barcodeOverlapsDock: barcode?.intersects(dock.frame) ?? false
        )
    }

    private struct DockPlacement {
        let frame: CGRect
        let side: CaptureDockSide
        let compact: Bool
    }

    private static func resolveDock(
        input: CaptureChromeLayoutInput,
        safe: CGRect
    ) -> DockPlacement {
        let width = min(max(input.dockSize.width, 1), safe.width)
        let height = min(max(input.dockSize.height, 1), safe.height)
        let compact = input.dockSize.width > safe.width || input.dockSize.height > safe.height
        let belowY = input.selection.minY - input.anchorGap - height
        let aboveY = input.selection.maxY + input.anchorGap
        let side: CaptureDockSide
        let originY: CGFloat
        if belowY >= safe.minY {
            side = .below
            originY = belowY
        } else if aboveY + height <= safe.maxY {
            side = .above
            originY = aboveY
        } else {
            let freeBelow = input.selection.minY - safe.minY
            let freeAbove = safe.maxY - input.selection.maxY
            if freeBelow >= freeAbove {
                side = .bottomEdge
                originY = safe.minY
            } else {
                side = .topEdge
                originY = safe.maxY - height
            }
        }
        let originX = clamp(
            input.selection.midX - width / 2,
            min: safe.minX,
            max: max(safe.minX, safe.maxX - width)
        )
        let frame = CGRect(
            x: originX,
            y: clamp(originY, min: safe.minY, max: max(safe.minY, safe.maxY - height)),
            width: width,
            height: height
        )
        return DockPlacement(frame: frame, side: side, compact: compact)
    }

    private static func resolveBarcode(
        input: CaptureChromeLayoutInput,
        safe: CGRect,
        dockFrame: CGRect,
        side: CaptureDockSide
    ) -> CGRect? {
        guard let inputSize = input.barcodeSize else { return nil }
        let width = min(max(inputSize.width, 1), safe.width)
        let height = min(max(inputSize.height, 1), safe.height)
        let originX = clamp(
            dockFrame.midX - width / 2,
            min: safe.minX,
            max: max(safe.minX, safe.maxX - width)
        )
        let outwardY: CGFloat
        switch side {
        case .below:
            outwardY = dockFrame.minY - input.blockMargin - height
        case .above, .bottomEdge:
            outwardY = dockFrame.maxY + input.blockMargin
        case .topEdge:
            outwardY = dockFrame.minY - input.blockMargin - height
        }
        let oppositeY =
            side == .below || side == .bottomEdge
            ? input.selection.maxY + input.anchorGap
            : input.selection.minY - input.anchorGap - height
        let candidates = [
            outwardY,
            oppositeY,
            safe.minY,
            safe.maxY - height,
            dockFrame.minY - input.blockMargin - height,
            dockFrame.maxY + input.blockMargin,
        ]
        var fallback: CGRect?
        for candidateY in candidates {
            let frame = positionedBarcode(
                x: originX,
                y: candidateY,
                width: width,
                height: height,
                safe: safe
            )
            if fallback == nil { fallback = frame }
            if !frame.intersects(dockFrame) && !frame.intersects(input.selection) {
                return frame
            }
        }
        for candidateY in candidates {
            let frame = positionedBarcode(
                x: originX,
                y: candidateY,
                width: width,
                height: height,
                safe: safe
            )
            if !frame.intersects(dockFrame) { return frame }
        }
        return fallback
    }

    private static func positionedBarcode(
        x originX: CGFloat,
        y candidateY: CGFloat,
        width: CGFloat,
        height: CGFloat,
        safe: CGRect
    ) -> CGRect {
        let originY = clamp(candidateY, min: safe.minY, max: max(safe.minY, safe.maxY - height))
        return CGRect(x: originX, y: originY, width: width, height: height)
    }

    private static func clamp(_ value: CGFloat, min minimum: CGFloat, max maximum: CGFloat) -> CGFloat {
        Swift.min(Swift.max(value, minimum), maximum)
    }
}
