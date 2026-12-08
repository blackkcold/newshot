import AppKit
import SharedKit
import SwiftUI

@MainActor
final class ScreenshotShelfPanel: NSPanel {
    let hostingView: ShelfHostingView
    /// Installed by the manager once the drag export store exists.
    var dragOutController: ScreenshotShelfDragOutController?
    /// True while the shelf takes keystrokes; also gates `canBecomeKey`.
    var isKeyboardMode = false
    /// Set by the keyboard controller while keyboard mode is active.
    var keyHandler: ((NSEvent) -> Bool)?

    init(contentRect: CGRect, model: ScreenshotShelfViewModel) {
        hostingView = ShelfHostingView(rootView: ScreenshotShelfView(model: model))
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        // Just above the menu bar: the shelf may hang over it while the pointer must still reach
        // the status items. `.screenSaver` would additionally swallow drag-and-drop targets.
        // The shelf hangs *below* the menu bar; its two-point transparent seam cap is hidden by
        // the bar, and raising the level would paint a darker band across it instead. `.floating`
        // is the level the rail shipped on.
        level = .floating
        hidesOnDeactivate = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        collectionBehavior = [
            .canJoinAllSpaces,
            .ignoresCycle,
            .stationary,
            .fullScreenAuxiliary,
        ]
        sharingType = OverlayCapturePolicy.sharingType
        acceptsMouseMovedEvents = true
        contentView = hostingView
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
    }

    /// Routes pointer events through the drag-out controller before SwiftUI sees them.
    ///
    /// A window keeps receiving `leftMouseDragged` after mouse-down even when the
    /// pointer leaves its bounds, which is what lets a local shelf drag become a
    /// system file drag mid-gesture.
    override func sendEvent(_ event: NSEvent) {
        if isKeyboardMode, event.type == .keyDown, keyHandler?(event) == true {
            return
        }
        if event.type == .leftMouseDown {
            dragOutController?.prepareForNewPointerDown()
        }
        if dragOutController?.handle(event) == true {
            return
        }
        super.sendEvent(event)
    }

    override var canBecomeKey: Bool { isKeyboardMode }
    override var canBecomeMain: Bool { false }

    override func orderFrontRegardless() {
        super.orderFrontRegardless()
        assertSharingType()
        RecordingWindowExclusionRegistry.shared.register(self)
    }

    /// Borderless shelf windows must be able to start and end a slide just outside the screen.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    /// Re-assert capture exclusion after every ordering operation.
    func assertSharingType() {
        let resolved = OverlayCapturePolicy.sharingType
        if sharingType != resolved {
            sharingType = resolved
        }
    }

    func prepareForDisplay() {
        hostingView.layoutSubtreeIfNeeded()
        hostingView.displayIfNeeded()
    }

    /// Converts a screen point into the hosting view's top-left origin space.
    func shelfPoint(fromScreen point: NSPoint) -> CGPoint {
        hostingView.shelfPoint(fromScreen: point)
    }
}

/// Hosting view that owns native pointer tracking and limits mouse handling to the shelf band.
///
/// The window server routes pointer events to the whole window frame before AppKit sees them, so
/// transparent pixels still swallow clicks from the app underneath. `hitTest` only decides which
/// view inside this window handles the event; it cannot pass the click through. Keeping the frame
/// tight to the drawn content is therefore the only reliable way to reduce pointer interference.
///
/// A native `.activeAlways` tracking area is the source of truth for hover because SwiftUI
/// `onHover` is unreliable on a non-key accessory panel.
final class ShelfHostingView: NSHostingView<ScreenshotShelfView> {
    private var trackingArea: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [
                .mouseEnteredAndExited,
                .mouseMoved,
                .cursorUpdate,
                .activeAlways,
                .inVisibleRect,
            ],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        // Record the location first: the manager uses it as the origin for the dwell tolerance.
        let point = updatePointer(with: event)
        let layout = rootView.model.layout
        // The tight window still has transparent pixels outside the rounded corners. A hover that
        // starts there must not count, or the dwell could open the shelf from beside it.
        rootView.model.setPointerInside(
            layout.containsShelfPoint(point, tolerance: ScreenshotShelfLayout.hitTolerance)
        )
    }

    override func mouseExited(with event: NSEvent) {
        rootView.model.setPointerInside(false)
        rootView.model.setPointerLocation(nil)
        NSCursor.arrow.set()
    }

    override func mouseMoved(with event: NSEvent) {
        let point = updatePointer(with: event)
        let layout = rootView.model.layout
        if layout.containsShelfPoint(point, tolerance: ScreenshotShelfLayout.hitTolerance) {
            rootView.model.setPointerInside(true)
            rootView.model.pointerMoved(to: point)
        } else {
            rootView.model.setPointerInside(false)
        }
    }

    override func cursorUpdate(with event: NSEvent) {
        updatePointer(with: event)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let localPoint = swiftUIPoint(from: point)
        let layout = rootView.model.layout
        // Only the drawn outline is a mouse target. The transparent corners the tongue leaves
        // inside its bounding box — and, when open, the shadow margins — stay out of the way.
        guard layout.containsShelfPoint(localPoint, tolerance: ScreenshotShelfLayout.hitTolerance) else { return nil }
        return super.hitTest(point)
    }

    /// Converts a screen point into the hosting view's top-left origin space.
    func shelfPoint(fromScreen point: NSPoint) -> CGPoint {
        var local = convert(point, from: nil)
        if !isFlipped { local.y = bounds.height - local.y }
        return local
    }

    @discardableResult
    private func updatePointer(with event: NSEvent) -> CGPoint {
        let point = swiftUIPoint(fromWindow: event.locationInWindow)
        rootView.model.setPointerLocation(point)

        let layout = rootView.model.layout
        if layout.mode == .collapsed {
            NSCursor.pointingHand.set()
        } else if cardBand.contains(point) {
            NSCursor.openHand.set()
        } else {
            NSCursor.arrow.set()
        }
        return point
    }

    private func swiftUIPoint(from point: NSPoint) -> CGPoint {
        var local = convert(point, from: superview)
        if !isFlipped {
            local.y = bounds.height - local.y
        }
        return local
    }

    private func swiftUIPoint(fromWindow point: NSPoint) -> CGPoint {
        var local = convert(point, from: nil)
        if !isFlipped {
            local.y = bounds.height - local.y
        }
        return local
    }

    private var cardBand: CGRect {
        let layout = rootView.model.layout
        guard layout.panelSize.width > 0, layout.panelSize.height > 0 else {
            return bounds
        }
        return layout.cardBand
    }

}
