import CoreGraphics
import SharedKit

// Side-attached, collapsed, and drag-preview placement for `ScreenshotShelfGeometry`.
//
// These are extensions of the same public enum, so the API surface is unchanged; the split keeps
// each file inside the length budget.

extension ScreenshotShelfGeometry {
    /// Computes the panel frame for a shelf attached to the left or right screen edge.
    ///
    /// The panel stacks its cards in a column. The window keeps its transparent shadow room on the
    /// inner side and above/below the glass, while the seam side stays flush with the screen edge.
    /// Its glass is never shorter than the idle tongue, otherwise the tongue would stick out of
    /// the panel it is supposed to grow into.
    ///
    /// - Parameters:
    ///   - visibleFrame: Usable screen frame.
    ///   - cardWidths: Widths of the cards in the column.
    ///   - cardHeight: Configured card height in points.
    ///   - edge: Left or right screen edge.
    ///   - metrics: Shared shelf layout constants.
    /// - Returns: The panel frame, or `.zero` for invalid input.
    public static func verticalPanelFrame(
        visibleFrame: CGRect,
        cardWidths: [CGFloat],
        cardHeight: CGFloat,
        edge: ScreenshotShelfEdge,
        metrics: ScreenshotShelfMetrics = .tongue
    ) -> CGRect {
        guard visibleFrame.minX.isFinite,
            visibleFrame.minY.isFinite,
            visibleFrame.width.isFinite,
            visibleFrame.height.isFinite,
            visibleFrame.width > 0,
            visibleFrame.height > 0,
            cardHeight.isFinite,
            cardHeight > 0,
            !cardWidths.isEmpty,
            edge != .top
        else { return .zero }

        let minimumSurfaceWidth = ScreenshotShelfMetrics.collapsedTongue.height
        let minimumSurfaceHeight = ScreenshotShelfMetrics.collapsedTongue.width
        guard visibleFrame.width >= minimumSurfaceWidth + metrics.shadowInset,
            visibleFrame.height >= minimumSurfaceHeight + metrics.shadowInset * 2
        else { return .zero }

        let widest = cardWidths.max() ?? 0
        let surfaceWidth = max(
            widest + metrics.surfaceSidePad * 2,
            minimumSurfaceWidth
        )
        let width = min(surfaceWidth + metrics.shadowInset, visibleFrame.width)

        let columnHeight =
            metrics.panelTopPad
            + cardHeight * CGFloat(cardWidths.count)
            + metrics.cardSpacing * CGFloat(max(0, cardWidths.count - 1))
            + max(metrics.surfaceBottomPad, ScreenshotShelfMetrics.panelTopRadius)
        let surfaceHeight = max(columnHeight, minimumSurfaceHeight)
        let height = min(surfaceHeight + metrics.shadowInset * 2, visibleFrame.height)
        guard width > 0, height > 0 else { return .zero }

        let originX = edge == .leading ? visibleFrame.minX : visibleFrame.maxX - width
        let proposedY = visibleFrame.midY - height / 2
        let originY = min(max(proposedY, visibleFrame.minY), visibleFrame.maxY - height)
        return CGRect(x: originX, y: originY, width: width, height: height)
    }

    /// The idle tongue window for a side-attached shelf.
    ///
    /// The tongue is `19.2 pt` thick and `209 pt` long, centred on the panel, plus
    /// `shadowAllowance` points of transparent room on the inner side for its contact shadow. The
    /// seam side stays flush with the panel, so the window only grows inward.
    ///
    /// - Parameters:
    ///   - panelFrame: The expanded side panel's frame.
    ///   - edge: Left or right screen edge.
    ///   - metrics: Shared shelf layout constants.
    ///   - shadowAllowance: Transparent room inside the seam for the tongue's contact shadow.
    /// - Returns: The collapsed window frame, or `.zero` for invalid input.
    public static func verticalCollapsedFrame(
        panelFrame: CGRect,
        edge: ScreenshotShelfEdge,
        metrics: ScreenshotShelfMetrics = .tongue,
        shadowAllowance: CGFloat = 2
    ) -> CGRect {
        guard panelFrame.width > 0, panelFrame.height > 0, edge != .top else { return .zero }
        let tongue = ScreenshotShelfMetrics.collapsedTongue
        let width = max(1, min(tongue.height + shadowAllowance, panelFrame.width))
        let height = max(1, min(tongue.width, panelFrame.height))
        let originX = edge == .leading ? panelFrame.minX : panelFrame.maxX - width
        return CGRect(
            x: originX,
            y: panelFrame.midY - height / 2,
            width: width,
            height: height
        )
    }

    /// Converts a point in the shelf panel's top-left-origin SwiftUI space to AppKit screen
    /// coordinates (origin bottom-left).
    ///
    /// - Parameters:
    ///   - panelFrame: The shelf panel's screen frame.
    ///   - localX: Horizontal offset from the panel's leading edge.
    ///   - localY: Vertical offset from the panel's top edge, in SwiftUI's y-down space.
    /// - Returns: The point in screen coordinates, or `.zero` for non-finite input.
    public static func shelfScreenTopLeft(
        panelFrame: CGRect,
        localX: CGFloat,
        localY: CGFloat
    ) -> CGPoint {
        guard panelFrame.minX.isFinite,
            panelFrame.maxY.isFinite,
            localX.isFinite,
            localY.isFinite
        else { return .zero }

        return CGPoint(
            x: panelFrame.minX + localX,
            y: panelFrame.maxY - localY
        )
    }

    /// Frame for the standalone drag-preview window.
    ///
    /// `cardTopLeft` is in AppKit screen coordinates (origin bottom-left). The preview window
    /// leaves `padding` on every side and reserves `hangerHeight` above the card so the baked
    /// shadow and the rail hanger cannot be clipped by the preview window itself.
    ///
    /// - Parameters:
    ///   - cardTopLeft: Screen position of the dragged card's top-left corner.
    ///   - cardWidth: Width of the card.
    ///   - cardHeight: Height of the card.
    ///   - padding: Transparent margin around the card.
    ///   - hangerHeight: Extra room above the card for the rail hanger.
    /// - Returns: A frame in screen coordinates, or `.zero` for invalid input.
    public static func dragPreviewFrame(
        cardTopLeft: CGPoint,
        cardWidth: CGFloat,
        cardHeight: CGFloat,
        padding: CGFloat,
        hangerHeight: CGFloat
    ) -> CGRect {
        guard cardTopLeft.x.isFinite,
            cardTopLeft.y.isFinite,
            cardWidth.isFinite,
            cardHeight.isFinite,
            padding.isFinite,
            hangerHeight.isFinite,
            cardWidth > 0,
            cardHeight > 0,
            padding >= 0,
            hangerHeight >= 0
        else { return .zero }

        return CGRect(
            x: cardTopLeft.x - padding,
            y: cardTopLeft.y - padding - cardHeight,
            width: cardWidth + padding * 2,
            height: cardHeight + hangerHeight + padding * 2
        )
    }
}
