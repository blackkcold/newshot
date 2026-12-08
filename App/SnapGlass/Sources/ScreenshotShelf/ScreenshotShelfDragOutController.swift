import AppKit
import CaptureCore
import ImageIO

/// The outcome of inspecting one pointer event while a shelf card is being dragged.
enum ScreenshotShelfDragOutDecision: Equatable {
    /// Keep the event flowing to the SwiftUI drag gesture.
    case passThrough
    /// The pointer left the shelf but the plaintext file is not ready yet.
    case prepareFile
    /// Everything is ready: hand the drag to a native dragging session.
    case beginSession

    static func decide(
        previewExists: Bool,
        isOutside: Bool,
        artifactExists: Bool
    ) -> ScreenshotShelfDragOutDecision {
        guard previewExists, isOutside else { return .passThrough }
        return artifactExists ? .beginSession : .prepareFile
    }
}

/// Pure geometry shared by the native hand-off and its tests.
enum ScreenshotShelfNativeDragGeometry {
    /// Resolves the card size from the current layout, not the drag-start preview.
    static func cardSize(at index: Int, layout: ScreenshotShelfLayout) -> CGSize? {
        guard layout.cards.indices.contains(index),
            layout.cardWidths.indices.contains(index)
        else { return nil }
        let width = layout.cardWidths[index]
        let height = layout.cardHeight
        guard width.isFinite, width > 0, height.isFinite, height > 0 else { return nil }
        return CGSize(width: width, height: height)
    }
}

/// Carries the drag to the system and reports when it ends.
@MainActor
final class ScreenshotShelfDraggingSource: NSObject, NSDraggingSource {
    private let onEnd: (NSDraggingSession, NSDragOperation) -> Void
    /// Set by AppKit once the session is really running. A hand-off that never reaches this point
    /// is rolled back instead of leaving the shelf interaction-locked.
    private(set) var didBegin = false

    init(onEnd: @escaping (NSDraggingSession, NSDragOperation) -> Void) {
        self.onEnd = onEnd
        super.init()
    }

    func draggingSession(
        _ session: NSDraggingSession,
        willBeginAt screenPoint: NSPoint
    ) {
        didBegin = true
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
        onEnd(session, operation)
    }
}

/// Turns the shelf's local drag gesture into a system file drag once the pointer
/// leaves the panel.
///
/// The controller is driven by `ScreenshotShelfPanel.sendEvent(_:)`: a window
/// keeps receiving `leftMouseDragged` after mouse-down even when the pointer
/// leaves its bounds, so the real `NSEvent` used to start the native session is
/// the same event the local gesture would have consumed. Once the system session
/// starts, the card keeps a source-slot ghost until the standard source callback
/// says the drag has ended.
@MainActor
final class ScreenshotShelfDragOutController {
    private weak var panel: ScreenshotShelfPanel?
    private let model: ScreenshotShelfViewModel
    private let exportStore: ScreenshotShelfDragExportStore
    private let dataProvider: (UUID) async throws -> Data?
    /// Returns the exact bitmap currently under the pointer. Reusing it for the native item
    /// makes the local-to-native hand-off free of appearance, chrome, and size jumps.
    private let dragImageProvider: @MainActor (UUID) -> ScreenshotShelfDragGhost?
    private let now: () -> Date

    private var handoffActive = false
    private var preparingCaptureID: UUID?
    private var preparationStartedAt: Date?
    private var sessionSource: ScreenshotShelfDraggingSource?
    private var handoffWatchdog: Task<Void, Never>?
    private var sessionGeneration: UInt64 = 0
    private var lastPointerLocal: CGPoint?

    /// True while a native file-drag session started from the shelf is in flight.
    var isNativeDragSessionActive: Bool { handoffActive }

    /// How long a card may wait for its plaintext copy before the next pointer
    /// event retries the preparation.
    private let preparationTimeout: TimeInterval = 1.5

    init(
        model: ScreenshotShelfViewModel,
        exportStore: ScreenshotShelfDragExportStore,
        dataProvider: @escaping (UUID) async throws -> Data?,
        dragImageProvider: @escaping @MainActor (UUID) -> ScreenshotShelfDragGhost? = { _ in nil },
        now: @escaping () -> Date = Date.init
    ) {
        self.model = model
        self.exportStore = exportStore
        self.dataProvider = dataProvider
        self.dragImageProvider = dragImageProvider
        self.now = now
    }

    deinit {
        handoffWatchdog?.cancel()
    }

    func attach(panel: ScreenshotShelfPanel) {
        self.panel = panel
    }

    /// A fresh mouse-down is the only reset point for the local-cancel latch; no
    /// global event monitor or timer is involved.
    func prepareForNewPointerDown() {
        model.resetLocalDragCancellation()
    }

    // MARK: - Event handling

    /// Handles one window event. Returns `true` when the event was consumed.
    func handle(_ event: NSEvent) -> Bool {
        guard let panel, event.window === panel else { return false }
        guard event.type == .leftMouseDragged || event.type == .leftMouseUp else { return false }
        if event.type == .leftMouseUp {
            // SwiftUI's DragGesture owns the normal end. This is the fallback for the case where
            // the panel still receives the up but the gesture has already lost it.
            if model.dragPreview != nil {
                model.endDrag()
            } else if handoffActive, sessionSource?.didBegin != true {
                rollbackHandoff()
            }
            return false
        }
        return handleDrag(event, panel: panel)
    }

    private func handleDrag(_ event: NSEvent, panel: ScreenshotShelfPanel) -> Bool {
        let preview = model.dragPreview
        // Start encoding/writing the plaintext copy as soon as the drag exists, not when the
        // pointer has already left. The write is off-main and cached, so the hand-off only has
        // to create the dragging item and start the session.
        if let preview {
            prepareIfNeeded(preview.cardID)
        }
        let pointer = panel.convertPoint(toScreen: event.locationInWindow)
        let localPointer =
            panel.contentView.map {
                localPoint(fromWindow: event.locationInWindow, in: $0)
            } ?? .zero
        let isOutside = ScreenshotShelfDragOutGeometry.isOutside(
            point: pointer,
            panelFrame: panel.frame
        )

        // In-memory lookup only. The file is verified once, immediately before the native
        // session starts, so a pointer event never stats the cache file.
        var artifact: ScreenshotShelfDragExportStore.Artifact?
        if let preview, isOutside {
            artifact = exportStore.artifact(for: preview.cardID)
        }

        let decision = ScreenshotShelfDragOutDecision.decide(
            previewExists: preview != nil,
            isOutside: isOutside,
            artifactExists: artifact != nil
        )

        switch decision {
        case .passThrough:
            if preview == nil {
                preparingCaptureID = nil
                preparationStartedAt = nil
                lastPointerLocal = nil
            } else {
                lastPointerLocal = localPointer
            }
            return false
        case .prepareFile:
            guard let preview else { return false }
            lastPointerLocal = localPointer
            prepareIfNeeded(preview.cardID)
            return false
        case .beginSession:
            guard let preview, artifact != nil else { return false }
            return beginSession(
                preview: preview,
                event: event,
                panel: panel,
                pointerLocal: localPointer
            )
        }
    }

    // MARK: - Preparation

    private func prepareIfNeeded(_ captureID: UUID) {
        guard exportStore.artifact(for: captureID) == nil else { return }
        if preparingCaptureID == captureID,
            let startedAt = preparationStartedAt,
            now().timeIntervalSince(startedAt) < preparationTimeout
        {
            return
        }

        preparingCaptureID = captureID
        preparationStartedAt = now()
        ScreenshotShelfDragSignpost.emit("PrepareStart")

        Task { [weak self] in
            defer { ScreenshotShelfDragSignpost.emit("PrepareEnd") }
            guard let self else { return }
            guard let data = try? await self.dataProvider(captureID) else { return }
            // ImageIO header parsing is cheap but still main-thread work; keep the drag-start
            // event free of it along with the write itself.
            let identifier = await Task.detached(priority: .utility) {
                ScreenshotShelfImageTypeIdentifier.identifier(for: data)
            }.value
            _ = await self.exportStore.prepare(
                captureID: captureID,
                data: data,
                sourceTypeIdentifier: identifier
            )
        }
    }

    // MARK: - Session

    @discardableResult
    private func beginSession(
        preview: ScreenshotShelfDragPreview,
        event: NSEvent,
        panel: ScreenshotShelfPanel,
        pointerLocal: CGPoint
    ) -> Bool {
        let signpost = ScreenshotShelfDragSignpost.begin("Handoff")
        defer { ScreenshotShelfDragSignpost.end("Handoff", signpost) }

        guard let view = panel.contentView,
            let card = model.layout.cards.first(where: { $0.captureID == preview.cardID })
        else {
            rollbackLocalHandoff()
            return false
        }

        // The in-memory artifact is the fast path. Verify the file once, immediately before the
        // session starts, rather than on every pointer event. If it vanished, drop it and let the
        // next event prepare a fresh copy.
        guard let artifact = exportStore.verifiedArtifact(for: preview.cardID) else {
            prepareIfNeeded(preview.cardID)
            return false
        }
        guard let ghost = dragGhost(preview: preview, card: card, panel: panel) else {
            rollbackLocalHandoff()
            return false
        }

        let item = NSDraggingItem(pasteboardWriter: artifact.url as NSURL)
        item.setDraggingFrame(
            draggingFrame(
                preview: preview,
                ghost: ghost,
                pointerLocal: pointerLocal,
                in: view
            ),
            contents: ghost.image
        )

        // A failed hand-off must not leave a native session running against a
        // local preview. When another native session already owns the state,
        // leave it alone; otherwise end the local drag cleanly.
        guard model.handOffDragToNative(cardID: preview.cardID) else {
            rollbackLocalHandoff()
            return false
        }

        handoffActive = true
        preparingCaptureID = nil
        preparationStartedAt = nil
        startNativeSession(item: item, event: event, view: view)
        return true
    }

    /// Resolves the image the native session must carry. The overlay's exact bitmap is preferred;
    /// the AppKit renderer is the fallback when the overlay has not baked one (or failed).
    private func dragGhost(
        preview: ScreenshotShelfDragPreview,
        card: ScreenshotShelfCard,
        panel: ScreenshotShelfPanel
    ) -> ScreenshotShelfDragGhost? {
        if let existing = dragImageProvider(preview.cardID) {
            return existing
        }
        let layout = model.layout
        let index = layout.cards.firstIndex(where: { $0.captureID == preview.cardID })
        let cardSize =
            index.flatMap {
                ScreenshotShelfNativeDragGeometry.cardSize(at: $0, layout: layout)
            } ?? CGSize(width: preview.width, height: layout.cardHeight)
        let content = ScreenshotShelfDragOverlayContent(
            card: card,
            cardWidth: cardSize.width,
            cardHeight: cardSize.height,
            imageOpacity: layout.imageOpacity,
            locale: layout.locale,
            showsHanger: ScreenshotShelfDragOverlayChrome.showsHanger(
                usesTongueSurface: layout.usesTongueSurface
            ),
            hangerHeight: ScreenshotShelfDragOverlayChrome.hangerHeight(
                usesTongueSurface: layout.usesTongueSurface
            )
        )
        return ScreenshotShelfDragGhostRenderer.fallback(
            content: content,
            scale: panel.backingScaleFactor
        )
    }

    private func startNativeSession(item: NSDraggingItem, event: NSEvent, view: NSView) {
        // Capture the identity before starting the session. A synchronous ended callback is still
        // accepted; a late callback from an older session is ignored because its generation no
        // longer matches.
        sessionGeneration &+= 1
        let generation = sessionGeneration
        let source = ScreenshotShelfDraggingSource { [weak self] session, operation in
            self?.finishSession(
                session: session,
                operation: operation,
                generation: generation
            )
        }
        sessionSource = source

        NSCursor.arrow.set()
        _ = view.beginDraggingSession(with: [item], event: event, source: source)

        // `beginDraggingSession` has no failure return. If AppKit never starts the session (or
        // the event is no longer valid), the hand-off state would hold the shelf interaction
        // forever. Verify that the source really began; otherwise restore the card.
        handoffWatchdog?.cancel()
        handoffWatchdog = Task { @MainActor [weak self, weak source] in
            try? await Task.sleep(for: .milliseconds(800))
            guard let self, let source, !Task.isCancelled else { return }
            guard self.handoffActive, !source.didBegin else { return }
            self.rollbackHandoff()
        }
    }

    private func rollbackHandoff() {
        handoffWatchdog?.cancel()
        handoffWatchdog = nil
        guard handoffActive else { return }
        handoffActive = false
        sessionSource = nil
        preparingCaptureID = nil
        preparationStartedAt = nil
        model.endNativeDrag()
        model.endDrag()
        NSCursor.arrow.set()
    }

    private func rollbackLocalHandoff() {
        if model.nativeDragCardID == nil {
            // Cancel, not end: the mouse may still be down and the same
            // SwiftUI gesture must not start a second local drag.
            model.cancelLocalDrag()
        }
        NSCursor.arrow.set()
    }

    private func finishSession(
        session: NSDraggingSession,
        operation: NSDragOperation,
        generation: UInt64
    ) {
        guard handoffActive, generation == sessionGeneration else { return }
        handoffActive = false
        handoffWatchdog?.cancel()
        handoffWatchdog = nil

        // The system defaults to sliding the drag image back to the hand-off
        // point on a cancelled or failed drag. Disable that slide-back; the
        // source card reappears in its unchanged slot when the ghost clears.
        if operation.isEmpty {
            session.animatesToStartingPositionsOnCancelOrFail = false
        }

        sessionSource = nil
        lastPointerLocal = nil
        model.endNativeDrag()
        model.endDrag()
        NSCursor.arrow.set()
    }

    private func draggingFrame(
        preview: ScreenshotShelfDragPreview,
        ghost: ScreenshotShelfDragGhost,
        pointerLocal: CGPoint,
        in view: NSView
    ) -> CGRect {
        // The image must replace the local ghost under the pointer. That origin is the frozen
        // drag start plus the pointer delta; the current layout only supplies the card's current
        // size. Using the current slot's startX here would make the image jump when a new
        // screenshot changes the layout mid-drag.
        let cardOrigin = CGPoint(
            x: preview.startX + preview.translation.width,
            y: preview.startY + preview.translation.height
        )
        // `lastPointerLocal` and this card origin come from the same previous event, so their
        // difference is the grab point inside the card.
        let rawGrabOffset: CGPoint
        if let lastPointerLocal {
            rawGrabOffset = CGPoint(
                x: lastPointerLocal.x - cardOrigin.x,
                y: lastPointerLocal.y - cardOrigin.y
            )
        } else {
            rawGrabOffset = CGPoint(
                x: ghost.cardSize.width / 2,
                y: ghost.cardSize.height / 2
            )
        }
        // A size change can shrink the card under the original grab point. Clamp so the image
        // stays under the pointer without jumping.
        let grabOffset = CGPoint(
            x: min(max(rawGrabOffset.x, 0), ghost.cardSize.width),
            y: min(max(rawGrabOffset.y, 0), ghost.cardSize.height)
        )

        // `ghost.cardOrigin` is the card's top-left inside the image. Subtract it as well so the
        // pointer lands on the same point of the card in the native image.
        let imageOrigin = CGPoint(
            x: pointerLocal.x - grabOffset.x - ghost.cardOrigin.x,
            y: pointerLocal.y - grabOffset.y - ghost.cardOrigin.y
        )
        return viewRect(
            fromTopLeft: CGRect(origin: imageOrigin, size: ghost.size),
            in: view
        )
    }

    private func localPoint(fromWindow point: NSPoint, in view: NSView) -> CGPoint {
        let converted = view.convert(point, from: nil)
        guard !view.isFlipped else { return converted }
        return CGPoint(x: converted.x, y: view.bounds.height - converted.y)
    }

    /// Converts a SwiftUI top-left-origin rect into the hosting view's coordinates.
    private func viewRect(fromTopLeft rect: CGRect, in view: NSView) -> CGRect {
        guard !view.isFlipped else { return rect }
        return CGRect(
            x: rect.minX,
            y: view.bounds.height - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }

    private static func typeIdentifier(for data: Data) -> String? {
        ScreenshotShelfImageTypeIdentifier.identifier(for: data)
    }
}
