import CoreGraphics
import SharedKit

/// Layout constants shared by the shelf panel, its SwiftUI content, and Settings previews.
///
/// The shelf has two idle appearances that share the same lifecycle but not the same geometry:
///
/// - `.rail` is the shipping hanging rail. Its window is the whole layout area, the card row is
///   inset by `shadowInset`, and the rail/thread/ring live in the top padding band.
/// - `.tongue` is the edge tongue. While idle its window is the `209 × 19.2` slab plus a 2 pt
///   transparent band below it for the contact shadow; once expanded the window adds transparent
///   room around the glass so the drop shadow is never clipped, and the card row keeps
///   `surfaceSidePad` / `surfaceBottomPad` away from its edge.
///
/// Every preset is a value, so a caller cannot mix a rail layout with a tongue surface.
public struct ScreenshotShelfMetrics: Equatable, Sendable {
    /// Which idle appearance these constants describe.
    public var appearance: ScreenshotShelfIdleAppearance

    /// Transparent room above the rail for the thread, ring, and shadow. Rail only.
    public var topInset: CGFloat
    /// Vertical room reserved for the rail, thread, and ring above the card. Rail only.
    public var railZone: CGFloat
    /// Gap between the rail zone and the top edge of the card. Rail only.
    public var railGap: CGFloat
    /// Distance from the attachment surface down to the card row. Tongue only.
    public var panelTopPad: CGFloat

    /// Transparent room on the sides of the visible surface.
    ///
    /// Rail: the whole window margin (the cards are inset by it). Tongue: room outside the glass
    /// for the card shadows.
    public var shadowInset: CGFloat
    /// Transparent room below the visible surface for the hover shadow.
    public var shadowBottomInset: CGFloat
    /// Breathing room between the card row and the glass edge. Tongue only.
    public var surfaceSidePad: CGFloat
    /// Breathing room below the card row inside the glass. Tongue only.
    public var surfaceBottomPad: CGFloat

    /// Distance from the visible screen edge to the visual content.
    public var screenMargin: CGFloat
    /// Horizontal gap between cards.
    public var cardSpacing: CGFloat
    /// Trailing room reserved for an inline action affordance.
    public var endMenuWidth: CGFloat
    /// Maximum displayed card width before cropping a very wide capture.
    public var maxCardWidth: CGFloat
    /// Minimum preferred card width; the fitter may go lower on extremely narrow displays.
    public var minCardWidth: CGFloat

    /// Ring diameter shared by the rail, card hanger, and drag preview.
    public static let ringDiameter: CGFloat = 6
    /// Length of the thread between the ring and the attachment dot.
    public static let threadLength: CGFloat = 15
    /// Diameter of the dot where the thread meets the card.
    public static let attachmentDotDiameter: CGFloat = 2
    /// Total hanger height above the card's top edge.
    public static let hangerHeight: CGFloat = ringDiameter + threadLength + attachmentDotDiameter
    /// Distance from the card's top edge to the ring centre.
    public static let ringCenterAboveCard: CGFloat = hangerHeight - ringDiameter / 2

    /// Vertical offset of the rail line below `topInset`.
    public static let railLineOffset: CGFloat = 2
    /// Width of the collapsed rail handle window.
    ///
    /// Kept tight to the drawn handle so the always-on-top window swallows as little pointer
    /// input as possible.
    public static let collapsedHandleWidth: CGFloat = 56
    /// Height of the collapsed rail handle window.
    public static let collapsedHandleHeight: CGFloat = 14

    /// The idle tongue's shape. `209 × 19.2` with 8.4 pt fillets, scaled down from the design file.
    public static let collapsedTongue = ScreenshotShelfTongue.collapsed
    /// How far the window's top edge sits above the menu bar.
    ///
    /// The tongue itself must start exactly at the menu bar's bottom edge: its 8.4 pt top
    /// fillets are widest at `y = 0`, and clipping even one point makes the visible top edge
    /// several points narrower. The window therefore extends this far behind the bar with a
    /// transparent, full-width strip; the strip hides the compositor hairline without touching
    /// the tongue outline.
    public static let tongueSeamCap: CGFloat = 2

    /// The idle tongue's window height.
    ///
    /// 2 pt transparent seam cap + 19.2 pt visible glass + 2.8 pt contact-shadow band. The
    /// integer height keeps the window's top edge from being rounded into the menu bar.
    public static let tongueCollapsedWindowHeight: CGFloat = 24

    /// Transparent band below the idle tongue's visible glass inside its 24 pt window.
    public static let tongueCollapsedBottomInset: CGFloat = 2.8
    /// The glass can never be narrower than the idle tongue, or the tongue would stick out of it.
    public static let minimumPanelWidth: CGFloat = ScreenshotShelfTongue.collapsed.width
    /// Radius of the expanded panel's inverted top corners.
    public static let panelTopRadius: CGFloat = 10

    /// Blur radius of a lifted card's shadow, in points.
    public static let hoverShadowRadius: CGFloat = 12
    /// Downward offset of a lifted card's shadow, in points.
    public static let hoverShadowYOffset: CGFloat = 5
    /// How far a hovered card rises above its resting position, in points.
    public static let hoverLiftOffset: CGFloat = 3
    /// Room the strongest hover shadow needs below the card, before the safety margin.
    public static let hoverShadowBottomExtent: CGFloat = 22

    /// The shipping hanging rail, restored byte-for-byte from the pre-tongue implementation.
    public static let rail = ScreenshotShelfMetrics(
        appearance: .rail,
        topInset: 8,
        railZone: 16,
        railGap: 6,
        panelTopPad: 0,
        shadowInset: 16,
        shadowBottomInset: 24,
        surfaceSidePad: 0,
        surfaceBottomPad: 0,
        screenMargin: 16,
        cardSpacing: 12,
        endMenuWidth: 28
    )

    /// The edge tongue: a `209 × 19.2` idle slab that grows into the `320 × 113` design panel.
    ///
    /// The idle window is the slab plus a 2 pt transparent seam cap above it and a 2.8 pt
    /// contact-shadow band below it. The expanded window keeps 20 pt of transparent room on the
    /// sides and below the glass — the value boring.notch uses — so the drop shadow is drawn
    /// outside the glass instead of inside it. Inside the glass, the cards keep 6 pt of side room
    /// and 7 pt below, the design file's values.
    public static let tongue = ScreenshotShelfMetrics(
        appearance: .tongue,
        topInset: 0,
        railZone: 0,
        railGap: 0,
        panelTopPad: 16,
        shadowInset: 20,
        shadowBottomInset: 20,
        surfaceSidePad: 6,
        surfaceBottomPad: 7,
        screenMargin: 16,
        cardSpacing: 4,
        endMenuWidth: 0
    )

    /// The Menu Bar surface has no drop shadow, so its window does not reserve the glass shadow
    /// room. Keeping the panel tight to the visible surface removes the invisible click trap that
    /// the clear glass needs for its lifted shadow.
    public static let menuBar = ScreenshotShelfMetrics(
        appearance: .tongue,
        topInset: 0,
        railZone: 0,
        railGap: 0,
        panelTopPad: 16,
        shadowInset: 0,
        shadowBottomInset: 0,
        surfaceSidePad: 6,
        surfaceBottomPad: 7,
        screenMargin: 16,
        cardSpacing: 4,
        endMenuWidth: 0
    )

    /// Returns the preset for an idle appearance.
    ///
    /// - Parameter appearance: The idle appearance the shelf will present.
    /// - Returns: The matching preset.
    public static func preset(for appearance: ScreenshotShelfIdleAppearance) -> Self {
        switch appearance {
        case .rail: rail
        case .tongue: tongue
        }
    }

    /// Creates layout metrics in points; the defaults match the shipping hanging rail.
    public init(
        appearance: ScreenshotShelfIdleAppearance = .rail,
        topInset: CGFloat = 8,
        railZone: CGFloat = 16,
        railGap: CGFloat = 6,
        panelTopPad: CGFloat = 0,
        shadowInset: CGFloat = 16,
        shadowBottomInset: CGFloat = 24,
        surfaceSidePad: CGFloat = 0,
        surfaceBottomPad: CGFloat = 0,
        screenMargin: CGFloat = 16,
        cardSpacing: CGFloat = 12,
        endMenuWidth: CGFloat = 28,
        maxCardWidth: CGFloat = 220,
        minCardWidth: CGFloat = 56
    ) {
        self.appearance = appearance
        self.topInset = topInset
        self.railZone = railZone
        self.railGap = railGap
        self.panelTopPad = panelTopPad
        self.shadowInset = shadowInset
        self.shadowBottomInset = shadowBottomInset
        self.surfaceSidePad = surfaceSidePad
        self.surfaceBottomPad = surfaceBottomPad
        self.screenMargin = screenMargin
        self.cardSpacing = cardSpacing
        self.endMenuWidth = endMenuWidth
        self.maxCardWidth = maxCardWidth
        self.minCardWidth = minCardWidth
    }

    /// Distance from the panel's top edge to the card's top edge.
    public var cardTopOffset: CGFloat {
        switch appearance {
        case .rail: topInset + railZone + railGap
        case .tongue: panelTopPad
        }
    }

    /// Panel-local y of the rail line.
    ///
    /// The rail hangs one thread's ring centre above the cards, so this value and
    /// `cardTopOffset - ringCenterAboveCard` are the same number by construction.
    public var railLineY: CGFloat {
        topInset + Self.railLineOffset
    }

    /// Height of the panel window for a given card height.
    ///
    /// - Parameter cardHeight: Height of a shelf card in points.
    /// - Returns: The window height, including the transparent shadow margin.
    public func panelHeight(cardHeight: CGFloat) -> CGFloat {
        switch appearance {
        case .rail:
            cardTopOffset + cardHeight + shadowBottomInset
        case .tongue:
            // The bottom corners are convex radii of `panelTopRadius`, so the glass must keep at
            // least that much room below the cards or the row would sit in the rounded corner.
            // The seam cap is window-only: it sits above the visible glass, behind the menu bar.
            Self.tongueSeamCap
                + panelTopPad + cardHeight + max(surfaceBottomPad, Self.panelTopRadius)
                + shadowBottomInset
        }
    }

    /// Width of the visible card row for the supplied card widths.
    public func visualWidth(cardWidths: [CGFloat]) -> CGFloat {
        guard !cardWidths.isEmpty else { return 0 }
        return cardWidths.reduce(0, +)
            + cardSpacing * CGFloat(max(0, cardWidths.count - 1))
            + endMenuWidth
    }

    /// Width of the visible glass surface, before the transparent shadow margin.
    ///
    /// The tongue's side edge is not its bounding box: below the inverted fillets the outline runs
    /// `panelTopRadius` inside it, so the glass must pay for both that radius and the card's
    /// breathing room or the row would cross the visible edge. The idle tongue only gets wider.
    /// The rail's window already is its own visible area, so its surface width is the content
    /// width.
    public func surfaceWidth(cardWidths: [CGFloat]) -> CGFloat {
        let visual = visualWidth(cardWidths: cardWidths)
        switch appearance {
        case .rail: return visual
        case .tongue:
            return max(
                Self.minimumPanelWidth,
                visual + (Self.panelTopRadius + surfaceSidePad) * 2
            )
        }
    }

    /// Width of the transparent panel window that hosts the visible content.
    public func panelWidth(cardWidths: [CGFloat]) -> CGFloat {
        surfaceWidth(cardWidths: cardWidths) + shadowInset * 2
    }

    /// Height of the visible glass surface for a window of `panelHeight`.
    public func surfaceHeight(panelHeight: CGFloat) -> CGFloat {
        switch appearance {
        case .rail:
            max(0, panelHeight - shadowBottomInset)
        case .tongue:
            max(0, panelHeight - shadowBottomInset - Self.tongueSeamCap)
        }
    }

    /// The expanded panel's outline for a given surface size.
    public func panelTongue(width: CGFloat, height: CGFloat) -> ScreenshotShelfTongue {
        ScreenshotShelfTongue(
            width: width,
            height: height,
            topRadius: min(Self.panelTopRadius, height / 2),
            bottomRadius: min(Self.panelTopRadius, height / 2)
        )
    }

    /// The rectangle a card row may occupy without crossing the drawn glass outline.
    ///
    /// `glassRect` is the outline's *bounding box*, not the outline. Below the inverted top
    /// fillets the tongue's sides run `panelTopRadius` inside that box, and the bottom radius
    /// pulls the last `panelTopRadius` points in as well, so a row centred on the box puts each
    /// card corner outside the visible glass. Insetting the edges where the outline curves gives
    /// the row a rectangle whose corners are inside the outline at any card height.
    ///
    /// A top shelf is inset left, right, and bottom; its seam edge stays flush because the glass
    /// meets the surface there and the cards start at `panelTopPad`, which is larger than the
    /// radius. A side shelf is the same outline turned a quarter turn: the curves are the two ends
    /// of its length, so only top and bottom move and the column keeps the full thickness.
    ///
    /// The rail has no glass, so its band is its window unchanged.
    ///
    /// - Parameters:
    ///   - size: The panel window's size in points.
    ///   - edge: The screen edge the shelf is attached to.
    ///   - inset: Transparent margin on the non-seam sides; defaults to `glassInset`.
    ///   - topInset: Transparent seam cap on the attachment side; defaults to `0`.
    ///   - bottomInset: Transparent margin on the inner bottom side; defaults to `0`.
    /// - Returns: The card band in panel-local (top-left origin) space.
    public func cardBand(
        inPanelOf size: CGSize,
        edge: ScreenshotShelfEdge = .top,
        inset: CGFloat? = nil,
        topInset: CGFloat = 0,
        bottomInset: CGFloat = 0
    ) -> CGRect {
        let glass = glassRect(
            inPanelOf: size,
            edge: edge,
            inset: inset,
            topInset: topInset,
            bottomInset: bottomInset
        )
        guard appearance == .tongue, glass.width > 0, glass.height > 0 else { return glass }
        let radius = min(Self.panelTopRadius, min(glass.width / 2, glass.height / 2))
        switch edge {
        case .top:
            return CGRect(
                x: glass.minX + radius,
                y: glass.minY,
                width: max(0, glass.width - radius * 2),
                height: max(0, glass.height - radius)
            )
        case .leading:
            // A side shelf is the same outline turned a quarter turn: the rounded ends are the
            // top and bottom of the glass, and the inner edge is straight, so only the ends move.
            return CGRect(
                x: glass.minX,
                y: glass.minY + radius,
                width: glass.width,
                height: max(0, glass.height - radius * 2)
            )
        case .trailing:
            return CGRect(
                x: glass.minX,
                y: glass.minY + radius,
                width: glass.width,
                height: max(0, glass.height - radius * 2)
            )
        }
    }

    /// Horizontal origin of the card row inside the glass, in panel-local space.
    ///
    /// The row is centred inside the card band, not the glass bounding box and not pushed to a
    /// fixed padding: the tongue's side edge runs `panelTopRadius` inside the box, so centring on
    /// the box would push a card corner through the drawn outline. A single 100 pt card in the
    /// 209 pt minimum panel therefore sits at 74.5 pt instead of the old 6 pt, which used to leave
    /// it visibly left of centre.
    ///
    /// - Parameters:
    ///   - band: The card band produced by `cardBand(inPanelOf:edge:)`.
    ///   - cardWidths: Widths of the visible cards, in display order.
    /// - Returns: The leading edge of the first card.
    public func cardRowLeading(in band: CGRect, cardWidths: [CGFloat]) -> CGFloat {
        let visual = visualWidth(cardWidths: cardWidths)
        return band.minX + max(0, (band.width - visual) / 2)
    }

    /// Transparent margin between the window and the visible glass on the non-seam sides.
    ///
    /// The rail's window *is* its visible area, so it has no glass margin; the tongue keeps
    /// `shadowInset` of room outside the glass so its drop shadow is never clipped.
    public var glassInset: CGFloat {
        switch appearance {
        case .rail: 0
        case .tongue: shadowInset
        }
    }

    /// The visible glass rectangle inside a panel window, in panel-local (top-left origin) space.
    ///
    /// This is the single source for "where the glass is": the card row, the outline, the hit
    /// test, and the documentation renderer all read it. The window is larger than the glass by
    /// `inset` on every non-seam side, and the seam side stays flush with the window so the
    /// glass cannot drift away from the surface it hangs from.
    ///
    /// The collapsed window is tight to the tongue except for the transparent seam cap above the
    /// glass and the contact-shadow band below it, so callers pass `inset: 0` there; a tight window
    /// also has no shadow room on the other sides, which is why the top and bottom margins are
    /// separate parameters instead of following the supplied inset.
    ///
    /// - Parameters:
    ///   - size: The window's size in points.
    ///   - edge: The screen edge the shelf is attached to.
    ///   - inset: Transparent margin on the non-seam sides; defaults to `glassInset`.
    ///   - topInset: Transparent seam cap on the attachment side. Tongue windows use this to
    ///     keep the shape's top fillets outside the menu bar's clip.
    ///   - bottomInset: Transparent margin on the inner bottom side. A positive `inset` still
    ///     floors it at `shadowBottomInset` so the expanded panel never loses its shadow room.
    /// - Returns: The glass rectangle, or `.zero` for an empty window.
    public func glassRect(
        inPanelOf size: CGSize,
        edge: ScreenshotShelfEdge = .top,
        inset: CGFloat? = nil,
        topInset: CGFloat = 0,
        bottomInset: CGFloat = 0
    ) -> CGRect {
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else {
            return .zero
        }
        // The rail's window is its glass. Its cards, hit test, and previews have always been
        // measured from the whole window, and that behavior must not change.
        guard appearance == .tongue else { return CGRect(origin: .zero, size: size) }

        let inset = max(0, inset ?? glassInset)
        let resolvedTop = max(0, topInset)
        // A tight window has no transparent room for a drop shadow unless the caller asks for the
        // collapsed tongue's contact band; an expanded window always keeps its shadow room.
        let resolvedBottom = max(bottomInset, inset > 0 ? shadowBottomInset : 0)
        switch edge {
        case .top:
            return CGRect(
                x: inset,
                y: resolvedTop,
                width: max(0, size.width - inset * 2),
                height: max(0, size.height - resolvedTop - resolvedBottom)
            )
        case .leading:
            // The seam side extends outside the window by the cap; only the inner side pays the
            // bottom margin.
            return CGRect(
                x: resolvedTop,
                y: inset,
                width: max(0, size.width - resolvedTop - resolvedBottom),
                height: max(0, size.height - inset * 2)
            )
        case .trailing:
            return CGRect(
                x: resolvedBottom,
                y: inset,
                width: max(0, size.width - resolvedTop - resolvedBottom),
                height: max(0, size.height - inset * 2)
            )
        }
    }
}

/// Geometry helpers for the single, chromeless screenshot-shelf panel.
public enum ScreenshotShelfGeometry {
    /// Fits card widths into the usable screen while preserving each capture's relative width.
    ///
    /// Very wide cards are capped first. If the row still does not fit, every width is scaled
    /// down; extremely narrow displays may go below `minCardWidth` so the panel never overflows.
    ///
    /// - Parameters:
    ///   - naturalWidths: Widths derived from each capture's aspect ratio at the configured height.
    ///   - availableWidth: Full width of the usable screen frame.
    ///   - metrics: Shared shelf layout constants.
    /// - Returns: Widths for the visible cards, or an empty array when no usable row fits.
    public static func fittedCardWidths(
        naturalWidths: [CGFloat],
        availableWidth: CGFloat,
        metrics: ScreenshotShelfMetrics
    ) -> [CGFloat] {
        guard availableWidth.isFinite, availableWidth > 0,
            !naturalWidths.isEmpty
        else { return [] }

        let validWidths = naturalWidths.filter { $0.isFinite && $0 > 0 }
        guard validWidths.count == naturalWidths.count else { return [] }

        // The rail's window margin *is* its screen margin, so counting both would subtract the
        // same 16 pt twice. The tongue places its glass `screenMargin` from the edge and then adds
        // shadow room and glass padding outside the cards, so all three stack.
        let outerInset: CGFloat
        switch metrics.appearance {
        case .rail:
            outerInset = metrics.screenMargin
        case .tongue:
            outerInset = metrics.screenMargin + metrics.shadowInset + metrics.surfaceSidePad
        }
        let contentLimit =
            availableWidth
            - outerInset * 2
            - metrics.endMenuWidth
            - metrics.cardSpacing * CGFloat(max(0, validWidths.count - 1))
        guard contentLimit.isFinite, contentLimit >= 1 else { return [] }

        let capped = validWidths.map {
            min(max($0, metrics.minCardWidth), metrics.maxCardWidth)
        }
        let total = capped.reduce(0, +)
        guard total > 0 else { return [] }
        guard total > contentLimit else { return capped }

        let scale = contentLimit / total
        return capped.map { max(1, $0 * scale) }
    }

    /// Computes the panel frame for the requested screen anchor.
    ///
    /// The rail keeps its original placement: its top edge is 8 pt below the usable top (16 pt
    /// screen margin minus 8 pt top inset) and the rail line is inset from there. The tongue's
    /// visible top edge sits exactly on the menu bar's bottom edge; its window extends
    /// `tongueSeamCap` points above that edge behind the bar, so the top fillets are never clipped.
    ///
    /// - Parameters:
    ///   - visibleFrame: Usable screen frame already excluding the menu bar, Dock, and notch.
    ///   - cardWidths: Fitted widths returned by `fittedCardWidths`.
    ///   - cardHeight: Configured card height in points.
    ///   - anchor: Requested screen anchor.
    ///   - metrics: Shared shelf layout constants.
    ///   - seamBottom: Actual menu bar bottom for a top tongue. When `nil`, the usable frame's
    ///     top edge is used.
    /// - Returns: Panel frame bounded by `visibleFrame`; `.zero` for invalid geometry.
    public static func panelFrame(
        visibleFrame: CGRect,
        cardWidths: [CGFloat],
        cardHeight: CGFloat,
        anchor: ScreenshotShelfAnchor,
        metrics: ScreenshotShelfMetrics = .rail,
        seamBottom: CGFloat? = nil
    ) -> CGRect {
        guard visibleFrame.minX.isFinite,
            visibleFrame.minY.isFinite,
            visibleFrame.width.isFinite,
            visibleFrame.height.isFinite,
            visibleFrame.width > 0,
            visibleFrame.height > 0,
            cardHeight.isFinite,
            cardHeight > 0,
            !cardWidths.isEmpty
        else { return .zero }

        switch metrics.appearance {
        case .rail:
            // A frame that cannot even hold the action menu and shadow inset is not a usable shelf.
            let minimumWidth = metrics.shadowInset * 2 + metrics.endMenuWidth
            let minimumHeight = metrics.cardTopOffset + metrics.shadowBottomInset + 1
            guard visibleFrame.width >= minimumWidth,
                visibleFrame.height >= minimumHeight
            else { return .zero }
        case .tongue:
            // The glass may not be narrower than the idle tongue, and the window needs its
            // transparent shadow margin on top of that.
            let minimumWidth = ScreenshotShelfMetrics.minimumPanelWidth + metrics.shadowInset * 2
            let minimumHeight =
                ScreenshotShelfMetrics.collapsedTongue.height
                + ScreenshotShelfMetrics.tongueSeamCap
                + metrics.shadowBottomInset
            guard visibleFrame.width >= minimumWidth,
                visibleFrame.height >= minimumHeight
            else { return .zero }
        }

        let width = min(metrics.panelWidth(cardWidths: cardWidths), visibleFrame.width)
        let height = min(metrics.panelHeight(cardHeight: cardHeight), visibleFrame.height)
        guard width > 0, height > 0 else { return .zero }

        let proposedX: CGFloat
        switch anchor.horizontalPlacement {
        case .leading:
            proposedX = visibleFrame.minX + metrics.screenMargin - metrics.shadowInset
        case .center:
            proposedX = visibleFrame.midX - width / 2
        case .trailing:
            proposedX = visibleFrame.maxX - metrics.screenMargin + metrics.shadowInset - width
        }
        let clampedX = min(max(proposedX, visibleFrame.minX), visibleFrame.maxX - width)

        let highestTop: CGFloat
        switch metrics.appearance {
        case .rail:
            highestTop = visibleFrame.maxY
        case .tongue:
            // The window extends above the real menu bar bottom; the tongue's shape starts at
            // that bottom, so the top fillets are never clipped by the bar.
            highestTop = (seamBottom ?? visibleFrame.maxY) + ScreenshotShelfMetrics.tongueSeamCap
        }
        let panelTop: CGFloat
        switch metrics.appearance {
        case .rail:
            panelTop = visibleFrame.maxY - metrics.screenMargin + metrics.topInset
        case .tongue:
            panelTop = highestTop
        }
        let proposedY = panelTop - height
        let clampedY = min(max(proposedY, visibleFrame.minY), highestTop - height)

        return CGRect(x: clampedX, y: clampedY, width: width, height: height)
    }

    /// Converts a WindowServer `Menubar` window bottom into AppKit screen coordinates.
    ///
    /// `CGWindowListCopyWindowInfo` reports bounds in a top-left-origin space whose origin is the
    /// main display's top-left. `visibleFrame.maxY` usually matches this value, but on notched
    /// displays the menu bar window can extend one point below it. Anchoring to the actual window
    /// is what keeps the tongue's top edge on the bar instead of one point inside it.
    ///
    /// - Parameters:
    ///   - mainScreenMaxY: The main display's `frame.maxY` in AppKit coordinates.
    ///   - menuBarBounds: The `kCGWindowBounds` rectangle of the `Menubar` window.
    /// - Returns: The menu bar's bottom edge in AppKit coordinates.
    public static func menuBarBottom(
        mainScreenMaxY: CGFloat,
        menuBarBounds: CGRect
    ) -> CGFloat {
        mainScreenMaxY - menuBarBounds.maxY
    }

    /// Reserves room for an auto-hidden menu bar that can reappear over the shelf.
    ///
    /// `visibleFrame` normally already excludes a visible menu bar. When it is set to auto-hide,
    /// macOS can report a `visibleFrame` equal to the display frame; in that case a shelf that
    /// floats inside the screen must stay clear of the 28 pt menu-bar reveal. A shelf that hangs
    /// off the edge keeps its seam where the edge is, so it opts out with
    /// `reservingMenuBarReveal: false`.
    ///
    /// - Parameters:
    ///   - visibleFrame: The screen's usable frame.
    ///   - screenFrame: The screen's full frame.
    ///   - reservingMenuBarReveal: Whether to subtract the auto-hidden menu-bar band.
    /// - Returns: The frame the shelf may use.
    public static func effectiveVisibleFrame(
        visibleFrame: CGRect,
        screenFrame: CGRect,
        reservingMenuBarReveal: Bool = true
    ) -> CGRect {
        guard visibleFrame.width.isFinite,
            visibleFrame.height.isFinite,
            screenFrame.width.isFinite,
            screenFrame.height.isFinite
        else { return .zero }

        var frame = visibleFrame
        if reservingMenuBarReveal, frame.maxY >= screenFrame.maxY - 1 {
            frame.size.height = max(0, frame.height - 28)
        }
        frame.size.height = min(frame.height, screenFrame.maxY - frame.minY)
        return frame
    }

    /// The compact always-visible idle surface that replaces the shelf while it is idle.
    ///
    /// The collapsed tongue window is a fixed 24 pt: a 2 pt transparent seam cap above the
    /// visible glass, the `209 × 19.2` shape, and a 2.8 pt transparent contact-shadow band below
    /// it. The visible top edge stays on the expanded frame's top edge minus the cap, so opening
    /// and closing never moves the seam. The rail keeps its own handle height.
    ///
    /// - Parameters:
    ///   - expandedFrame: The expanded panel frame.
    ///   - metrics: Shared shelf layout constants; selects the handle or the tongue.
    ///   - shadowAllowance: Transparent room below the rail handle. Tongue uses its fixed window.
    /// - Returns: A frame with the same `maxY` and `midX`, or `.zero` for invalid input.
    public static func collapsedFrame(
        expandedFrame: CGRect,
        metrics: ScreenshotShelfMetrics = .rail,
        shadowAllowance: CGFloat = 2
    ) -> CGRect {
        guard expandedFrame.minX.isFinite,
            expandedFrame.minY.isFinite,
            expandedFrame.width.isFinite,
            expandedFrame.height.isFinite,
            expandedFrame.width > 0,
            expandedFrame.height > 0
        else { return .zero }

        switch metrics.appearance {
        case .rail:
            let width = min(ScreenshotShelfMetrics.collapsedHandleWidth, expandedFrame.width)
            let height = min(ScreenshotShelfMetrics.collapsedHandleHeight, expandedFrame.height)
            return CGRect(
                x: expandedFrame.midX - width / 2,
                y: expandedFrame.maxY - height,
                width: width,
                height: height
            )
        case .tongue:
            let tongue = ScreenshotShelfMetrics.collapsedTongue
            let width = max(1, min(tongue.width, expandedFrame.width))
            let height = max(
                1,
                min(ScreenshotShelfMetrics.tongueCollapsedWindowHeight, expandedFrame.height)
            )
            return CGRect(
                x: expandedFrame.midX - width / 2,
                y: expandedFrame.maxY - height,
                width: width,
                height: height
            )
        }
    }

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

        let x = edge == .leading ? visibleFrame.minX : visibleFrame.maxX - width
        let proposedY = visibleFrame.midY - height / 2
        let y = min(max(proposedY, visibleFrame.minY), visibleFrame.maxY - height)
        return CGRect(x: x, y: y, width: width, height: height)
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
        let x = edge == .leading ? panelFrame.minX : panelFrame.maxX - width
        return CGRect(
            x: x,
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
