import CoreGraphics
import SharedKit

/// One shelf geometry solution: fitted card widths, the presented panel, and the idle surface.
///
/// The production shelf and the agent geometry scenario both start from capture aspect ratios
/// and must arrive at identical frames. Keeping the calculation here means there is one chain to
/// change, and a probe that disagrees with the app fails its scenario instead of quietly drifting.
public struct ScreenshotShelfComposition: Equatable, Sendable {
    /// Widths of the visible cards, after capping and fitting into the usable screen.
    public var cardWidths: [CGFloat]
    /// The frame the panel actually presents: expanded panel or idle surface, depending on `mode`.
    public var panelFrame: CGRect
    /// The idle surface inside the expanded panel; equal to `panelFrame` when collapsed.
    public var tongueFrame: CGRect
    /// The constants this composition was built with.
    public var metrics: ScreenshotShelfMetrics
    /// The idle appearance this composition was built for.
    public var idleAppearance: ScreenshotShelfIdleAppearance

    /// Creates a composition from its measured frames.
    public init(
        cardWidths: [CGFloat],
        panelFrame: CGRect,
        tongueFrame: CGRect,
        metrics: ScreenshotShelfMetrics,
        idleAppearance: ScreenshotShelfIdleAppearance
    ) {
        self.cardWidths = cardWidths
        self.panelFrame = panelFrame
        self.tongueFrame = tongueFrame
        self.metrics = metrics
        self.idleAppearance = idleAppearance
    }

    /// A composition with no card row and zero frames, used when geometry rejects the input.
    public static let zero = ScreenshotShelfComposition(
        cardWidths: [],
        panelFrame: .zero,
        tongueFrame: .zero,
        metrics: .rail,
        idleAppearance: .rail
    )
}

/// Composes the screenshot shelf layout from capture aspect ratios and the usable screen frame.
public enum ScreenshotShelfComposer {
    /// Builds the same frames the shelf presents for the supplied captures.
    ///
    /// The chain is the shipping one: natural widths from each aspect ratio at the configured card
    /// height, fitted into the usable screen, then the anchor's expanded frame and the idle surface
    /// derived from it. `mode` only decides which of the two is presented.
    ///
    /// A side-attached shelf always uses the tongue surface: the rail is a horizontal line and
    /// cannot express a vertical seam.
    ///
    /// - Parameters:
    ///   - cardAspects: Width-to-height ratio of each capture, in display order.
    ///   - cardHeight: Configured card height in points.
    ///   - visibleFrame: Usable screen frame, already excluding the menu bar, Dock, and notch.
    ///   - anchor: Requested screen anchor.
    ///   - mode: Whether the shelf presents its cards or the idle surface.
    ///   - idleAppearance: The configured idle appearance.
    ///   - seamBottom: Actual menu bar bottom for a top tongue; `nil` uses `visibleFrame.maxY`.
    ///   - surfaceStyle: The selected surface treatment. Menu Bar is shadowless, so its window is
    ///     tight to the visible surface instead of reserving the glass shadow room.
    /// - Returns: The composition, or `nil` when the input yields no usable panel.
    public static func compose(
        cardAspects: [CGFloat],
        cardHeight: CGFloat,
        visibleFrame: CGRect,
        anchor: ScreenshotShelfAnchor,
        mode: ScreenshotShelfMode,
        idleAppearance: ScreenshotShelfIdleAppearance = .rail,
        seamBottom: CGFloat? = nil,
        surfaceStyle: ScreenshotShelfSurfaceStyle = .glass
    ) -> ScreenshotShelfComposition? {
        let appearance: ScreenshotShelfIdleAppearance = anchor.isVertical ? .tongue : idleAppearance
        // The surface treatment may not choose the layout family: the view paints the rail or the
        // tongue from `appearance`. Menu Bar only describes the tongue's glass; applying its tight
        // window to the rail anchors the rail to the menu bar and clips its hangers.
        let metrics = ScreenshotShelfMetrics.preset(
            for: appearance,
            surfaceStyle: surfaceStyle
        )
        let naturalWidths = cardAspects.map { cardHeight * $0 }
        let fitted = ScreenshotShelfGeometry.fittedCardWidths(
            naturalWidths: naturalWidths,
            availableWidth: visibleFrame.width,
            metrics: metrics
        )
        guard !fitted.isEmpty else { return nil }

        let expandedFrame: CGRect
        if anchor.isVertical {
            expandedFrame = ScreenshotShelfGeometry.verticalPanelFrame(
                visibleFrame: visibleFrame,
                cardWidths: fitted,
                cardHeight: cardHeight,
                edge: anchor.edge,
                metrics: metrics
            )
        } else {
            expandedFrame = ScreenshotShelfGeometry.panelFrame(
                visibleFrame: visibleFrame,
                cardWidths: fitted,
                cardHeight: cardHeight,
                anchor: anchor,
                metrics: metrics,
                seamBottom: seamBottom
            )
        }
        guard expandedFrame.width > 0, expandedFrame.height > 0 else { return nil }

        let tongueFrame: CGRect
        if anchor.isVertical {
            tongueFrame = ScreenshotShelfGeometry.verticalCollapsedFrame(
                panelFrame: expandedFrame,
                edge: anchor.edge,
                metrics: metrics,
                shadowAllowance: 2
            )
        } else {
            tongueFrame = ScreenshotShelfGeometry.collapsedFrame(
                expandedFrame: expandedFrame,
                metrics: metrics,
                shadowAllowance: 2
            )
        }

        return ScreenshotShelfComposition(
            cardWidths: fitted,
            panelFrame: mode == .collapsed ? tongueFrame : expandedFrame,
            tongueFrame: tongueFrame,
            metrics: metrics,
            idleAppearance: appearance
        )
    }
}
