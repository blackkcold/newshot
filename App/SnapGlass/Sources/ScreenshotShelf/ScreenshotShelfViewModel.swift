import AppKit
import CaptureCore
import SharedKit
import SurfaceKit
import SwiftUI

enum ScreenshotShelfMessage: Equatable {
    case localizedKey(String)
    case verbatim(String)

    func resolved(using localize: (String) -> String) -> String {
        switch self {
        case .localizedKey(let key): localize(key)
        case .verbatim(let value): value
        }
    }
}

/// The panel's show/hide phase. `mode` (expanded/collapsed) is tracked separately so a collapse
/// never masquerades as a hide.
enum ScreenshotShelfPhase {
    case hidden
    case appearing
    case visible
    case disappearing
}

/// A capture retained by the current screenshot-shelf session.
struct ScreenshotShelfCard: Identifiable, Equatable {
    let captureID: UUID
    var historyID: UUID?
    var imagePixelSize: CGSize
    let displayScale: CGFloat
    let scaleSourcePixelWidth: CGFloat?
    var thumbnailData: Data?
    var decodedThumbnail: CGImage?
    var errorMessage: ScreenshotShelfMessage?
    var feedbackMessage: ScreenshotShelfMessage?
    var mockupStyle: MockupStyle?

    var id: UUID { captureID }
    var isMockup: Bool { mockupStyle != nil }

    static func == (lhs: ScreenshotShelfCard, rhs: ScreenshotShelfCard) -> Bool {
        lhs.captureID == rhs.captureID
            && lhs.historyID == rhs.historyID
            && lhs.imagePixelSize == rhs.imagePixelSize
            && lhs.displayScale == rhs.displayScale
            && lhs.scaleSourcePixelWidth == rhs.scaleSourcePixelWidth
            && lhs.thumbnailData == rhs.thumbnailData
            && lhs.errorMessage == rhs.errorMessage
            && lhs.feedbackMessage == rhs.feedbackMessage
            && lhs.mockupStyle == rhs.mockupStyle
    }
}

/// Immutable snapshot rendered by the shelf. One assignment updates cards and geometry atomically.
struct ScreenshotShelfLayout {
    var cards: [ScreenshotShelfCard]
    var cardWidths: [CGFloat]
    var panelFrame: CGRect
    var cardHeight: CGFloat
    var imageOpacity: Double
    var locale: Locale
    var metrics: ScreenshotShelfMetrics
    var anchor: ScreenshotShelfAnchor
    var showsCountBadge: Bool = true
    var idleAppearance: ScreenshotShelfIdleAppearance = .rail
    var mode: ScreenshotShelfMode = .expanded
    /// The glass material the shelf draws with.
    var material: ScreenshotShelfMaterial = .auto
    /// How the tongue surface is drawn: glass or wallpaper-only Menu Bar.
    var surfaceStyle: ScreenshotShelfSurfaceStyle = .glass
    /// Which renderer draws the glass.
    ///
    /// Direct layouts (showcase, tests, agent probes) default to the deterministic custom engine;
    /// the manager passes the user's preference explicitly.
    var glassEngine: ScreenshotShelfGlassEngine = .custom
    /// The drop shadow the tongue surface casts.
    var shadow: ScreenshotShelfShadow = .expanded
    /// Whether the glass casts a dropshadow.
    var castsShadow: Bool = true
    /// The glass blur radius in points, `0...32`. The shipped glass uses 16.
    var blurRadius: CGFloat = CGFloat(PreferenceDefaults.screenshotShelfBlurRadius)

    /// The single decision record shared by the live surface and the Settings preview.
    var surfacePlan: ScreenshotShelfSurfacePlan {
        ScreenshotShelfSurfacePlan.make(
            style: surfaceStyle,
            material: material,
            blurRadius: blurRadius,
            shadow: shadow,
            requestedEngine: glassEngine
        )
    }

    /// The shadow the view actually draws.
    ///
    /// Menu Bar is a continuation of the menu bar, not a lifted panel: a shadow under its top
    /// edge would draw the seam the surface exists to remove. The plan resolves that to `.none`.
    var resolvedShadow: ScreenshotShelfShadow { surfacePlan.shadow }

    /// The blur the view actually uses.
    ///
    /// Menu Bar has a fixed radius that matches the system bar; the Frost slider remains stored
    /// for the glass surface and is intentionally ignored there.
    var resolvedBlurRadius: CGFloat {
        surfacePlan.engine == .menuBar
            ? SurfaceMetrics.menuBarBlurRadius
            : surfacePlan.blurRadius
    }

    static let empty = ScreenshotShelfLayout(
        cards: [],
        cardWidths: [],
        panelFrame: .zero,
        cardHeight: PreferenceDefaults.screenshotShelfCardHeight,
        imageOpacity: PreferenceDefaults.screenshotShelfImageOpacity,
        locale: .current,
        metrics: .rail,
        anchor: .top,
        showsCountBadge: PreferenceDefaults.screenshotShelfShowsCountBadge,
        idleAppearance: .rail
    )

    var panelSize: CGSize { panelFrame.size }
    var cardTopOffset: CGFloat { metrics.cardTopOffset }
    var visualWidth: CGFloat { metrics.visualWidth(cardWidths: cardWidths) }
    var isCollapsed: Bool { mode == .collapsed }

    /// The appearance actually on screen. A side-attached shelf always uses the tongue.
    var effectiveIdleAppearance: ScreenshotShelfIdleAppearance {
        anchor.isVertical ? .tongue : idleAppearance
    }

    /// Whether the shelf draws the tongue/glass surface instead of the hanging rail.
    var usesTongueSurface: Bool { effectiveIdleAppearance == .tongue }

    /// Slack around the drawn outline when deciding whether a click belongs to the shelf.
    ///
    /// Each cut corner sits about 1.8 pt inside the bounding box, so anything above that turns the
    /// transparent corners back into mouse targets. 1.5 pt still forgives a pointer that lands a
    /// hair outside the edge while keeping all four corners click-through — verified by the
    /// `shelf-*` agent scenarios, which assert production tolerance rather than a private value.
    static let hitTolerance: CGFloat = 1.5

    /// Panel-local rectangle of the visible glass. The expanded window is larger by
    /// `glassInset` on the non-seam sides so the drop shadow is not clipped; the collapsed window
    /// is the tongue plus `glassBottomInset` of transparent room on the inner side for the contact
    /// shadow. The rail's window is its own glass in either state.
    var glassRect: CGRect {
        metrics.glassRect(
            inPanelOf: panelSize,
            edge: anchor.edge,
            inset: surfaceInset,
            topInset: seamInset,
            bottomInset: glassBottomInset
        )
    }

    /// Panel-local rectangle a card row may occupy without crossing the drawn outline.
    ///
    /// `glassRect` bounds the outline; it is not the outline. The tongue's side edges sit
    /// `panelTopRadius` inside that box, so the row is centred here instead.
    var cardBand: CGRect {
        metrics.cardBand(
            inPanelOf: panelSize,
            edge: anchor.edge,
            inset: surfaceInset,
            topInset: seamInset,
            bottomInset: glassBottomInset
        )
    }

    /// Transparent margin between the window and the glass for the current mode.
    ///
    /// The idle window is the tongue plus a 2 pt band for the contact shadow, so it has no side
    /// margin; only the expanded panel pays for the shadow room around the glass.
    private var surfaceInset: CGFloat {
        mode == .collapsed ? 0 : metrics.glassInset
    }

    /// Transparent seam cap above a top-attached tongue.
    ///
    /// The shape starts below this cap, exactly at the menu bar's bottom edge. The cap is
    /// transparent and sits behind the bar; it exists so the window can overlap the bar without
    /// clipping the tongue's outward top fillets.
    private var seamInset: CGFloat {
        guard usesTongueSurface, anchor.edge == .top else { return 0 }
        return ScreenshotShelfMetrics.tongueSeamCap
    }

    /// Transparent band on the inner side of the collapsed tongue for its contact shadow.
    ///
    /// The glass stays the 209 × 19.2 design slab. The top idle window is 24 pt high with the
    /// seam cap above the glass, so its bottom band is 2.8 pt; a side tongue keeps its 2 pt band.
    /// The expanded panel already pays `shadowBottomInset`, so it needs no extra band.
    var glassBottomInset: CGFloat {
        guard mode == .collapsed && usesTongueSurface else { return 0 }
        return anchor.edge == .top
            ? ScreenshotShelfMetrics.tongueCollapsedBottomInset
            : 2
    }

    /// The outline of whatever is on screen right now: the idle tongue, or the grown panel.
    ///
    /// Both tongue states use the same shape family, so the panel can animate its own bounds and
    /// let the outline follow. The idle tongue is clamped to the glass in case a screen is too
    /// small to hold the design size.
    var surfaceShape: ScreenshotShelfTongue {
        let rect = glassRect
        let vertical = anchor.edge != .top
        let longSide = vertical ? rect.height : rect.width
        let thickness = vertical ? rect.width : rect.height
        switch mode {
        case .collapsed:
            let design = ScreenshotShelfMetrics.collapsedTongue
            return ScreenshotShelfTongue(
                width: min(design.width, longSide),
                height: min(design.height, thickness),
                topRadius: design.topRadius,
                bottomRadius: design.bottomRadius
            )
        case .expanded:
            return metrics.panelTongue(width: longSide, height: thickness)
        }
    }

    /// Whether a panel-local point (top-left origin) falls inside the drawn outline.
    ///
    /// The rail has no glass and routes pointer events for its whole window, exactly as it did
    /// before the tongue existed. The tongue is clipped to its outline so the transparent corners
    /// pass clicks through to the app underneath.
    ///
    /// - Parameters:
    ///   - point: A point in the panel's top-left-origin space.
    ///   - tolerance: Extra points around the outline that still count as a hit.
    /// - Returns: `true` when the point belongs to the shelf.
    public func containsShelfPoint(_ point: CGPoint, tolerance: CGFloat = 3) -> Bool {
        guard usesTongueSurface else { return true }
        let shape = surfaceShape
        let rect = glassRect
        let local: CGPoint
        switch anchor.edge {
        case .top:
            local = CGPoint(x: point.x - rect.minX, y: point.y - rect.minY)
        case .leading:
            local = CGPoint(
                x: shape.width - (point.y - rect.minY),
                y: point.x - rect.minX
            )
        case .trailing:
            local = CGPoint(
                x: shape.width - (point.y - rect.minY),
                y: rect.width - (point.x - rect.minX)
            )
        }
        return shape.contains(local, tolerance: tolerance)
    }

    /// Panel-local origin of a card. A horizontal row is centred inside the glass; a side-attached
    /// shelf stacks downward and centres each card on the column.
    ///
    /// The origin comes from `glassRect` and `cardRowLeading(in:cardWidths:)` only, so the card
    /// row, the hover hit test, the source ghost, the drag gesture, and the showcase exporter all
    /// move together when the window's transparent margin changes.
    ///
    /// - Parameter index: Position of the card in display order.
    /// - Returns: The card's top-left corner in the panel's top-left-origin space.
    func cardOrigin(_ index: Int) -> CGPoint {
        guard index < cardWidths.count else { return .zero }
        let rect = glassRect
        let band = cardBand
        if anchor.isVertical {
            let top =
                rect.minY
                + metrics.cardTopOffset
                + (cardHeight + metrics.cardSpacing) * CGFloat(index)
            let left = band.minX + max(0, (band.width - cardWidths[index]) / 2)
            return CGPoint(x: left, y: top)
        }
        let leading = metrics.cardRowLeading(in: band, cardWidths: cardWidths)
        return CGPoint(x: leading + startX(for: index), y: band.minY + metrics.cardTopOffset)
    }

    /// Horizontal offset of a card from the row's leading edge.
    func startX(for index: Int) -> CGFloat {
        guard index > 0 else { return 0 }
        let precedingWidth = cardWidths.prefix(index).reduce(0, +)
        return precedingWidth + metrics.cardSpacing * CGFloat(index)
    }
}

extension ScreenshotShelfLayout {
    /// Builds the renderable layout from a composed geometry solution.
    ///
    /// The constants and idle appearance come from the composition, so the view can never draw a
    /// rail layout with a tongue surface (or the other way round).
    ///
    /// - Parameters:
    ///   - composition: Fitted widths and the frames to present.
    ///   - cards: The cards in display order.
    ///   - cardHeight: Configured card height in points.
    ///   - imageOpacity: Opacity applied to card images.
    ///   - locale: Locale used for localized content inside the shelf.
    ///   - anchor: Screen anchor the composition was built for.
    ///   - mode: Expanded or collapsed presentation.
    init(
        composition: ScreenshotShelfComposition,
        cards: [ScreenshotShelfCard],
        cardHeight: CGFloat,
        imageOpacity: Double,
        locale: Locale,
        anchor: ScreenshotShelfAnchor,
        mode: ScreenshotShelfMode
    ) {
        self.init(
            cards: cards,
            cardWidths: composition.cardWidths,
            panelFrame: composition.panelFrame,
            cardHeight: cardHeight,
            imageOpacity: imageOpacity,
            locale: locale,
            metrics: composition.metrics,
            anchor: anchor,
            idleAppearance: composition.idleAppearance,
            mode: mode
        )
    }
}

/// The live drag state shared by the shelf content and the standalone drag-preview window.
///
/// The preview must live outside the shelf panel so it is not clipped by the panel's content-sized
/// window, but the SwiftUI gesture still belongs to the shelf. Keeping the state in the view model
/// gives the manager one observable source for both the source-card gap and the preview panel.
struct ScreenshotShelfDragPreview: Equatable {
    let cardID: UUID
    let startIndex: Int
    let startX: CGFloat
    /// Top of the card in panel space. `cardTopOffset` in a horizontal row, the column offset in
    /// a side-attached shelf. The drag preview uses it instead of assuming a row.
    var startY: CGFloat = 0
    let width: CGFloat
    var translation: CGSize
}

/// Actions sent from the shelf view back to the manager.
enum ScreenshotShelfAction {
    case edit(UUID)
    case inspectMockup(UUID)
    case copy(UUID)
    case pin(UUID)
    case remove(UUID)
    case clear
    case hide
    case expand
    case beginInteraction
    case endInteraction
    case move(UUID, Int)
    case lift(UUID)
    case beginKeyboardMode
}

@MainActor
protocol ScreenshotShelfViewModelDelegate: AnyObject {
    func screenshotShelfViewModel(_ model: ScreenshotShelfViewModel, perform action: ScreenshotShelfAction)
}

/// Stable observable model for the shelf panel.
///
/// The panel keeps one hosting view for the lifetime of the app. Updates replace `layout` instead of
/// rebuilding the root view, which keeps the SwiftUI identity graph stable during capture bursts.
@MainActor
final class ScreenshotShelfViewModel: ObservableObject {
    @Published var layout: ScreenshotShelfLayout
    /// The wallpaper-only snapshot for the Menu Bar surface. `nil` means no snapshot is
    /// available; the surface draws a neutral fallback rather than sampling app windows.
    @Published var wallpaper: ShelfWallpaperSnapshot?
    @Published private(set) var isPointerInside = false
    @Published private(set) var pointerLocation: CGPoint?
    /// Whether the tongue's card row is drawn. Hidden while the glass grows, revealed near the
    /// end of the spring; the rail keeps it visible.
    @Published private(set) var isCardRowVisible = true
    /// The live local-drag geometry. Not published: every pointer move updates this value, and
    /// publishing it would rebuild the whole shelf for a translation the shelf does not draw.
    /// The standalone preview is driven by `onDragPreviewChanged` instead.
    private(set) var dragPreview: ScreenshotShelfDragPreview?
    /// The card hidden behind the local drag ghost. Published once per drag, not per move.
    @Published private(set) var dragGhostCardID: UUID?
    /// Card identity that owns the source ghost while the system drag is in flight.
    @Published private(set) var nativeDragCardID: UUID?
    @Published private(set) var focusedCaptureID: UUID?

    /// The source card that must stay hidden behind the ghost for either drag phase.
    var ghostCardID: UUID? {
        dragGhostCardID ?? nativeDragCardID
    }

    /// True while either half of a card drag owns the shelf interaction.
    var isCardDragActive: Bool {
        dragPreview != nil || nativeDragCardID != nil
    }

    /// A local drag cancelled by the overlay must not restart from the still-live
    /// SwiftUI gesture. The latch is cleared by the gesture's own end or a fresh mouse-down.
    private(set) var isLocalDragCancelled = false

    weak var delegate: ScreenshotShelfViewModelDelegate?
    var onPointerInsideChanged: ((Bool) -> Void)?
    var onPointerMoved: ((CGPoint) -> Void)?
    var onDragPreviewChanged: ((ScreenshotShelfDragPreview?) -> Void)?

    init(layout: ScreenshotShelfLayout = .empty) {
        self.layout = layout
    }

    func perform(_ action: ScreenshotShelfAction) {
        delegate?.screenshotShelfViewModel(self, perform: action)
    }

    func setFocusedCapture(_ captureID: UUID?) {
        guard focusedCaptureID != captureID else { return }
        focusedCaptureID = captureID
    }

    #if DEBUG
        /// Showcase hooks for the documentation exporter. Shipping code never calls these.
        func setDragPreviewForShowcase(_ preview: ScreenshotShelfDragPreview?) {
            dragPreview = preview
            dragGhostCardID = preview?.cardID
        }

        func setPointerForShowcase(inside: Bool, location: CGPoint?) {
            isPointerInside = inside
            pointerLocation = location
        }
    #endif

    func beginDrag(cardID: UUID, startIndex: Int, startX: CGFloat, startY: CGFloat, width: CGFloat) {
        guard dragPreview == nil, nativeDragCardID == nil, !isLocalDragCancelled else { return }
        let preview = ScreenshotShelfDragPreview(
            cardID: cardID,
            startIndex: startIndex,
            startX: startX,
            startY: startY,
            width: width,
            translation: .zero
        )
        // Set the drag state before notifying the delegate: `.beginInteraction` can synchronously
        // reach system refreshes, and they must already see the drag as active or they may run a
        // synchronous WindowServer query on the first pointer event.
        dragPreview = preview
        dragGhostCardID = cardID
        delegate?.screenshotShelfViewModel(self, perform: .beginInteraction)
        onDragPreviewChanged?(preview)
    }

    func updateDrag(_ preview: ScreenshotShelfDragPreview) {
        guard dragPreview != nil else { return }
        // Translation is preview-only; publishing it would rebuild the shelf on every pointer
        // event. `onDragPreviewChanged` already carries the live geometry.
        dragPreview = preview
        onDragPreviewChanged?(preview)
    }

    /// Hands the active local drag to a system dragging session without dropping the
    /// source ghost. The interaction lock started by `beginDrag` stays held.
    @discardableResult
    func handOffDragToNative(cardID: UUID) -> Bool {
        guard dragPreview?.cardID == cardID, nativeDragCardID == nil else { return false }
        clearPointerLocation()
        nativeDragCardID = cardID
        dragGhostCardID = nil
        dragPreview = nil
        onDragPreviewChanged?(nil)
        return true
    }

    /// Ends the native phase exactly once. The real card becomes visible again in
    /// its current layout slot; the order is never changed by a drag.
    func endNativeDrag() {
        guard nativeDragCardID != nil else { return }
        clearPointerLocation()
        nativeDragCardID = nil
        delegate?.screenshotShelfViewModel(self, perform: .endInteraction)
    }

    /// Cancels a local drag from outside the gesture (app resign, space change,
    /// missing card) and prevents the same gesture from starting it again.
    func cancelLocalDrag() {
        isLocalDragCancelled = true
        clearPointerLocation()
        dragGhostCardID = nil
        guard dragPreview != nil else { return }
        dragPreview = nil
        onDragPreviewChanged?(nil)
        delegate?.screenshotShelfViewModel(self, perform: .endInteraction)
    }

    /// Called on a fresh mouse-down so a cancelled gesture cannot block the next drag.
    func resetLocalDragCancellation() {
        isLocalDragCancelled = false
    }

    func endDrag() {
        isLocalDragCancelled = false
        clearPointerLocation()
        dragGhostCardID = nil
        guard dragPreview != nil else { return }
        dragPreview = nil
        onDragPreviewChanged?(nil)
        delegate?.screenshotShelfViewModel(self, perform: .endInteraction)
    }

    /// Called by the panel's native tracking area. This is the source of truth for hover,
    /// because SwiftUI `onHover` is unreliable on a non-key accessory panel.
    func setPointerInside(_ inside: Bool) {
        guard isPointerInside != inside else { return }
        isPointerInside = inside
        onPointerInsideChanged?(inside)
    }

    func setPointerLocation(_ location: CGPoint?) {
        // Hover is not part of a drag. `mouseMoved` normally stops once a button is down, but a
        // tracking-area cursor update can still deliver a point; publishing it would rebuild the
        // whole shelf and every card's hover geometry mid-drag.
        guard !isCardDragActive, pointerLocation != location else { return }
        pointerLocation = location
    }

    /// Drops hover state without waiting for the next mouse move. Called when a drag starts or
    /// ends so a stale pre-drag pointer cannot keep a card lifted.
    func clearPointerLocation() {
        guard pointerLocation != nil else { return }
        pointerLocation = nil
    }

    /// Mirrors the manager's card-reveal state into the rendered row.
    ///
    /// Idempotent so a reconcile that runs during an animation cannot restart the fade.
    func setCardRowVisible(_ visible: Bool) {
        guard isCardRowVisible != visible else { return }
        isCardRowVisible = visible
    }

    /// Forwards pointer travel so a dwell expansion can be cancelled when the pointer moves on.
    func pointerMoved(to location: CGPoint) {
        onPointerMoved?(location)
    }
}
