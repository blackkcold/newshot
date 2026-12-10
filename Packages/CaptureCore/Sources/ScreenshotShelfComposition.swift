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

/// A menu bar window read from the WindowServer for one display.
///
/// The sample keeps the window's own height and whether it is on screen on purpose: an
/// auto-hidden menu bar is parked above the display, where the converted bottom is the screen
/// top rather than the bar's future bottom. Callers must use `height` for that case.
public struct ScreenshotShelfMenuBarSample: Equatable, Sendable {
    /// Bottom edge in AppKit screen coordinates.
    public var bottom: CGFloat
    /// Height of the menu bar window in points.
    public var height: CGFloat
    /// Whether the bar currently sits at the display's top edge.
    public var isOnScreen: Bool

    /// Creates a sample from one WindowServer menu bar window.
    ///
    /// - Parameters:
    ///   - bottom: The window's bottom edge in AppKit screen coordinates.
    ///   - height: The window's height in points.
    ///   - isOnScreen: Whether the window is placed at the display's top edge.
    public init(bottom: CGFloat, height: CGFloat, isOnScreen: Bool) {
        self.bottom = bottom
        self.height = height
        self.isOnScreen = isOnScreen
    }
}

extension ScreenshotShelfGeometry {
    /// The highest panel top a top-anchored shelf may use on a screen.
    ///
    /// The rail and the tongue must share this value: the rail hangs from it directly, while the
    /// tongue's visible top starts on the real bar bottom. It resolves four states in order:
    ///
    /// 1. A sample that is on screen: use its bottom, capped by `visibleFrame.maxY` so a stale
    ///    sample can never push the shelf above the usable area.
    /// 2. A sample that is hidden (auto-hide or a full-screen Space): its converted bottom is the
    ///    screen top, so use the bar's real height instead of the window position.
    /// 3. No sample and a visible bar: `visibleFrame` already ends at the bar bottom.
    /// 4. No sample and no visible bar: the main display reserves the menu-bar reveal band, while
    ///    a secondary display without a bar keeps its full height.
    ///
    /// - Parameters:
    ///   - visibleFrame: The screen's usable frame.
    ///   - screenFrame: The screen's full frame.
    ///   - menuBar: The WindowServer menu bar sample for this display, when one was read.
    ///   - isMainDisplay: Whether this is the display whose origin is `(0, 0)`.
    ///   - fallbackRevealHeight: The top safe-area inset plus one point, used to size the
    ///     reveal band when the bar is hidden and no sample can be read.
    /// - Returns: The topmost panel edge, or `.zero` for invalid frames.
    public static func shelfTopLimit(
        visibleFrame: CGRect,
        screenFrame: CGRect,
        menuBar: ScreenshotShelfMenuBarSample?,
        isMainDisplay: Bool,
        fallbackRevealHeight: CGFloat
    ) -> CGFloat {
        guard visibleFrame.minX.isFinite,
            visibleFrame.minY.isFinite,
            visibleFrame.width.isFinite,
            visibleFrame.height.isFinite,
            screenFrame.minX.isFinite,
            screenFrame.minY.isFinite,
            screenFrame.width.isFinite,
            screenFrame.height.isFinite,
            screenFrame.maxY.isFinite,
            visibleFrame.width > 0,
            visibleFrame.height > 0,
            screenFrame.height > 0
        else { return .zero }

        let hasVisibleBar = visibleFrame.maxY < screenFrame.maxY - 1

        if let menuBar,
            menuBar.bottom.isFinite,
            menuBar.height.isFinite,
            menuBar.height >= 1,
            menuBar.height <= 64
        {
            if menuBar.isOnScreen {
                return min(menuBar.bottom, visibleFrame.maxY)
            }
            // A hidden bar is parked above the display; the height is the only reliable value.
            // When a visible bar is also reported, never let the hidden height put the shelf
            // above what the visible frame already exposes (1–5 pt notches otherwise overlap).
            let hiddenTop = screenFrame.maxY - menuBar.height
            if hasVisibleBar {
                return min(hiddenTop, visibleFrame.maxY)
            }
            return max(visibleFrame.minY, hiddenTop)
        }

        if hasVisibleBar {
            return visibleFrame.maxY
        }
        if isMainDisplay {
            let reveal =
                fallbackRevealHeight.isFinite ? max(0, fallbackRevealHeight) : 28
            return max(visibleFrame.minY, screenFrame.maxY - max(28, reveal))
        }
        return visibleFrame.maxY
    }
}
