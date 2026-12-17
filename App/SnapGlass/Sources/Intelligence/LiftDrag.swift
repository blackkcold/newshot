import AppKit
import SwiftUI

/// Transparent drag surface laid over the card preview.
///
/// A new press is a new gesture: the payload is resolved, then encoded, only after the pointer has
/// actually moved. Holding a press across an `await` never continues an old drag, and a content
/// change that lands after the gesture started simply refuses to begin.
struct LiftDragView: NSViewRepresentable {
    let provider: @MainActor (UUID) -> LiftPayload?
    let onEnded: @MainActor (UUID, LiftDragOutcome) -> Void
    let onUnavailable: @MainActor () -> Void

    func makeNSView(context: Context) -> LiftDragNSView {
        let view = LiftDragNSView()
        view.configure(provider: provider, onEnded: onEnded, onUnavailable: onUnavailable)
        return view
    }

    func updateNSView(_ view: LiftDragNSView, context: Context) {
        view.configure(provider: provider, onEnded: onEnded, onUnavailable: onUnavailable)
    }
}

@MainActor
final class LiftDragNSView: NSView, NSDraggingSource {
    private var provider: (@MainActor (UUID) -> LiftPayload?)?
    private var onEnded: (@MainActor (UUID, LiftDragOutcome) -> Void)?
    private var onUnavailable: (@MainActor () -> Void)?
    private var gestureID: UUID?
    private var dragStarted = false
    private var mouseDownPoint: CGPoint?

    override var isFlipped: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func configure(
        provider: @escaping @MainActor (UUID) -> LiftPayload?,
        onEnded: @escaping @MainActor (UUID, LiftDragOutcome) -> Void,
        onUnavailable: @escaping @MainActor () -> Void
    ) {
        self.provider = provider
        self.onEnded = onEnded
        self.onUnavailable = onUnavailable
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownPoint = convert(event.locationInWindow, from: nil)
        gestureID = nil
        dragStarted = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard !dragStarted, let start = mouseDownPoint else { return }
        let point = convert(event.locationInWindow, from: nil)
        let deltaX = point.x - start.x
        let deltaY = point.y - start.y
        guard (deltaX * deltaX + deltaY * deltaY).squareRoot() >= 4 else { return }

        let id = UUID()
        guard let payload = provider?(id), let writer = pasteboardWriter(for: payload) else {
            onUnavailable?()
            mouseDownPoint = nil
            return
        }

        let draggingItem = NSDraggingItem(pasteboardWriter: writer)
        let previewImage = dragImage(for: payload)
        draggingItem.setDraggingFrame(bounds, contents: previewImage)
        gestureID = id
        dragStarted = true
        let session = beginDraggingSession(with: [draggingItem], event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
        session.draggingFormation = .none
    }

    override func mouseUp(with event: NSEvent) {
        mouseDownPoint = nil
        gestureID = nil
    }

    func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        .copy
    }

    func draggingSession(
        _ session: NSDraggingSession,
        endedAt screenPoint: NSPoint,
        operation: NSDragOperation
    ) {
        defer {
            dragStarted = false
            mouseDownPoint = nil
            gestureID = nil
        }
        guard let gestureID else { return }
        onEnded?(gestureID, operation.isEmpty ? .notAccepted : .copied)
    }

    private func pasteboardWriter(for payload: LiftPayload) -> NSPasteboardItem? {
        let item = NSPasteboardItem()
        switch payload.content {
        case let .text(text):
            guard item.setString(text, forType: .string) else { return nil }
        case let .image(pngData, _, _):
            guard item.setData(pngData, forType: .png) else { return nil }
        }
        return item
    }

    private func dragImage(for payload: LiftPayload) -> NSImage {
        guard let image = payload.image else {
            return NSImage(size: NSSize(width: 96, height: 32))
        }
        let size = NSSize(width: max(1, image.width), height: max(1, image.height))
        return NSImage(cgImage: image, size: size)
    }
}
