import AppKit
import CaptureCore
import SwiftUI

/// The recovery policy for a local drag whose mouse-up never reached the gesture.
enum ScreenshotShelfDragWatchdog {
    static func shouldEndLocalDrag(
        previewExists: Bool,
        nativeDragExists: Bool,
        pressedMouseButtons: Int
    ) -> Bool {
        previewExists && !nativeDragExists && pressedMouseButtons == 0
    }
}

/// Owns the drag-preview window and keeps its frame in sync with the shelf's local drag state.
///
/// The window is a plain panel with one `NSImageView`. The card is baked once into a snapshot
/// (`ScreenshotShelfDragGhostRenderer`) and then only the window origin changes per pointer
/// event. There is no SwiftUI body evaluation, material compositing, or rotation update on the
/// move path.
@MainActor
final class ScreenshotShelfDragOverlayController {
    /// Identifies the bitmap currently in the panel.
    ///
    /// It deliberately lists the visual fields instead of comparing the whole
    /// `ScreenshotShelfDragOverlayContent`: the card's equality includes `thumbnailData`, which
    /// can be up to 16 MB, and this key is compared on every pointer event. The decoded
    /// thumbnail identity is included because the card's equality intentionally ignores the
    /// decoded image; without it, a thumbnail that decodes mid-drag would leave the ghost on its
    /// placeholder.
    private struct GhostKey: Equatable {
        let cardID: UUID
        let thumbnailIdentity: ObjectIdentifier?
        let imagePixelSize: CGSize
        let displayScale: CGFloat
        let scaleSourcePixelWidth: CGFloat?
        let mockupStyle: MockupStyle?
        let errorMessage: ScreenshotShelfMessage?
        let feedbackMessage: ScreenshotShelfMessage?
        let cardWidth: CGFloat
        let cardHeight: CGFloat
        let imageOpacity: Double
        let locale: Locale
        let showsHanger: Bool
        let hangerHeight: CGFloat
        let scale: CGFloat
        let colorScheme: ColorScheme
    }

    private let viewModel: ScreenshotShelfViewModel
    private let panelProvider: @MainActor () -> ScreenshotShelfPanel?
    private let isShelfVisible: @MainActor () -> Bool
    private var panel: ScreenshotShelfDragOverlayPanel?
    private var ghost: ScreenshotShelfDragGhost?
    private var ghostKey: GhostKey?
    private var ghostCardID: UUID?
    private nonisolated(unsafe) var resignObserver: NSObjectProtocol?
    private nonisolated(unsafe) var spaceObserver: NSObjectProtocol?
    private nonisolated(unsafe) var shelfOrderOutObserver: NSObjectProtocol?
    private weak var observedShelfPanel: ScreenshotShelfPanel?
    private var mouseUpWatchdog: Task<Void, Never>?

    init(
        viewModel: ScreenshotShelfViewModel,
        panel: @escaping @MainActor () -> ScreenshotShelfPanel?,
        isShelfVisible: @escaping @MainActor () -> Bool
    ) {
        self.viewModel = viewModel
        panelProvider = panel
        self.isShelfVisible = isShelfVisible
        viewModel.onDragPreviewChanged = { [weak self] preview in
            self?.update(preview)
        }
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.cancel() }
        }
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.cancel() }
        }
    }

    deinit {
        mouseUpWatchdog?.cancel()
        if let resignObserver {
            NotificationCenter.default.removeObserver(resignObserver)
        }
        if let spaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver)
        }
        if let shelfOrderOutObserver {
            NotificationCenter.default.removeObserver(shelfOrderOutObserver)
        }
    }

    func prewarm() {
        guard let shelfPanel = panelProvider() else { return }
        _ = ensurePanel(on: shelfPanel)
        // A prewarmed panel is hidden unless a drag is actually alive. This also repairs a
        // preview left visible by a terminated hand-off before the new shelf appears.
        if !viewModel.isCardDragActive {
            hide()
        }
    }

    func cancel() {
        if viewModel.dragPreview != nil {
            viewModel.cancelLocalDrag()
            NSCursor.arrow.set()
        }
        hide()
    }

    /// The bitmap the native hand-off must reuse. Returning the exact image visible under the
    /// pointer makes the local-to-native transition free of size, chrome, and appearance jumps.
    func ghost(for cardID: UUID) -> ScreenshotShelfDragGhost? {
        guard ghostCardID == cardID else { return nil }
        return ghost
    }

    private func update(_ preview: ScreenshotShelfDragPreview?) {
        let signpost = ScreenshotShelfDragSignpost.begin("GhostUpdate")
        defer { ScreenshotShelfDragSignpost.end("GhostUpdate", signpost) }

        guard let preview else {
            hide()
            return
        }
        guard isShelfVisible(),
            let shelfPanel = panelProvider(),
            let card = viewModel.layout.cards.first(where: { $0.captureID == preview.cardID })
        else {
            hide()
            viewModel.cancelLocalDrag()
            return
        }

        observeShelfPanel(shelfPanel)
        let layout = viewModel.layout
        let content = makeContent(card: card, preview: preview, layout: layout)
        let scale = shelfPanel.backingScaleFactor
        let colorScheme = Self.colorScheme(for: shelfPanel)
        guard
            let ghost = resolveGhost(
                preview: preview,
                content: content,
                scale: scale,
                colorScheme: colorScheme
            )
        else {
            hide()
            viewModel.cancelLocalDrag()
            return
        }
        guard let frame = previewFrame(preview: preview, ghost: ghost, panel: shelfPanel) else {
            hide()
            viewModel.cancelLocalDrag()
            return
        }

        let overlay = ensurePanel(on: shelfPanel)
        apply(ghost: ghost, frame: frame, scale: scale, to: overlay)
        if !overlay.isVisible {
            overlay.orderFrontRegardless()
            overlay.assertSharingType()
        }
        startMouseUpWatchdog()
    }

    private func makeContent(
        card: ScreenshotShelfCard,
        preview: ScreenshotShelfDragPreview,
        layout: ScreenshotShelfLayout
    ) -> ScreenshotShelfDragOverlayContent {
        ScreenshotShelfDragOverlayContent(
            card: card,
            cardWidth: preview.width,
            cardHeight: layout.cardHeight,
            imageOpacity: layout.imageOpacity,
            locale: layout.locale,
            showsHanger: ScreenshotShelfDragOverlayChrome.showsHanger(
                usesTongueSurface: layout.usesTongueSurface
            ),
            hangerHeight: ScreenshotShelfDragOverlayChrome.hangerHeight(
                usesTongueSurface: layout.usesTongueSurface
            )
        )
    }

    private func resolveGhost(
        preview: ScreenshotShelfDragPreview,
        content: ScreenshotShelfDragOverlayContent,
        scale: CGFloat,
        colorScheme: ColorScheme
    ) -> ScreenshotShelfDragGhost? {
        let card = content.card
        let key = GhostKey(
            cardID: card.captureID,
            thumbnailIdentity: card.decodedThumbnail.map(ObjectIdentifier.init),
            imagePixelSize: card.imagePixelSize,
            displayScale: card.displayScale,
            scaleSourcePixelWidth: card.scaleSourcePixelWidth,
            mockupStyle: card.mockupStyle,
            errorMessage: card.errorMessage,
            feedbackMessage: card.feedbackMessage,
            cardWidth: content.cardWidth,
            cardHeight: content.cardHeight,
            imageOpacity: content.imageOpacity,
            locale: content.locale,
            showsHanger: content.showsHanger,
            hangerHeight: content.hangerHeight,
            scale: scale,
            colorScheme: colorScheme
        )
        if key == ghostKey, ghostCardID == preview.cardID, let cached = ghost {
            return cached
        }

        let renderSignpost = ScreenshotShelfDragSignpost.begin("GhostRender")
        let rendered = ScreenshotShelfDragGhostRenderer.makeGhost(
            content: content,
            scale: scale,
            colorScheme: colorScheme
        )
        ScreenshotShelfDragSignpost.end("GhostRender", renderSignpost)
        guard let rendered else { return nil }
        ghost = rendered
        ghostKey = key
        ghostCardID = preview.cardID
        return rendered
    }

    private func previewFrame(
        preview: ScreenshotShelfDragPreview,
        ghost: ScreenshotShelfDragGhost,
        panel: ScreenshotShelfPanel
    ) -> CGRect? {
        let cardTopLeft = ScreenshotShelfGeometry.shelfScreenTopLeft(
            panelFrame: panel.frame,
            localX: preview.startX + preview.translation.width,
            localY: preview.startY + preview.translation.height
        )
        let frame = ScreenshotShelfGeometry.dragPreviewFrame(
            cardTopLeft: cardTopLeft,
            cardWidth: ghost.cardSize.width,
            cardHeight: ghost.cardSize.height,
            padding: ghost.padding,
            hangerHeight: ghost.hangerHeight
        )
        guard frame.width > 0, frame.height > 0 else { return nil }
        return frame
    }

    private func apply(
        ghost: ScreenshotShelfDragGhost,
        frame: CGRect,
        scale: CGFloat,
        to overlay: ScreenshotShelfDragOverlayPanel
    ) {
        let signpost = ScreenshotShelfDragSignpost.begin("FrameSet")
        defer { ScreenshotShelfDragSignpost.end("FrameSet", signpost) }

        if overlay.imageView.image !== ghost.image {
            overlay.imageView.image = ghost.image
        }

        // Snap the window origin to a device pixel so the baked 2× image stays crisp while the
        // pointer moves at fractional point coordinates.
        let resolvedScale = scale.isFinite && scale > 0 ? scale : 1
        let origin = CGPoint(
            x: (frame.origin.x * resolvedScale).rounded() / resolvedScale,
            y: (frame.origin.y * resolvedScale).rounded() / resolvedScale
        )
        if overlay.frame.size != frame.size {
            overlay.setFrame(CGRect(origin: origin, size: frame.size), display: false)
        } else if overlay.frame.origin != origin {
            overlay.setFrameOrigin(origin)
        }
    }

    private func hide() {
        stopMouseUpWatchdog()
        panel?.orderOut(nil)
        panel?.imageView.image = nil
        ghost = nil
        ghostKey = nil
        ghostCardID = nil
    }

    /// Ends a local drag whose mouse-up was delivered to another window. The shelf keeps the
    /// interaction lock until this runs, so a lost up would otherwise leave the ghost on screen
    /// and block every later drag.
    private func startMouseUpWatchdog() {
        guard mouseUpWatchdog == nil else { return }
        mouseUpWatchdog = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, !Task.isCancelled else { return }
                guard self.viewModel.dragPreview != nil else {
                    self.stopMouseUpWatchdog()
                    return
                }
                if ScreenshotShelfDragWatchdog.shouldEndLocalDrag(
                    previewExists: true,
                    nativeDragExists: self.viewModel.nativeDragCardID != nil,
                    pressedMouseButtons: NSEvent.pressedMouseButtons
                ) {
                    self.viewModel.endDrag()
                    self.hide()
                    return
                }
            }
        }
    }

    private func stopMouseUpWatchdog() {
        mouseUpWatchdog?.cancel()
        mouseUpWatchdog = nil
    }

    private func observeShelfPanel(_ shelfPanel: ScreenshotShelfPanel) {
        guard observedShelfPanel !== shelfPanel else { return }
        if let shelfOrderOutObserver {
            NotificationCenter.default.removeObserver(shelfOrderOutObserver)
        }
        observedShelfPanel = shelfPanel
        // AppKit does not expose an order-out notification for this panel type. The manager's
        // hide paths call `cancel()` explicitly; this observer is the lifetime backstop for a
        // shelf that is closed while a preview is still alive.
        shelfOrderOutObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: shelfPanel,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.cancel() }
        }
    }

    private func ensurePanel(on shelfPanel: ScreenshotShelfPanel) -> ScreenshotShelfDragOverlayPanel {
        if let panel {
            observeShelfPanel(shelfPanel)
            if panel.parent !== shelfPanel {
                panel.parent?.removeChildWindow(panel)
                shelfPanel.addChildWindow(panel, ordered: .above)
                panel.orderOut(nil)
            }
            return panel
        }
        let overlay = ScreenshotShelfDragOverlayPanel()
        shelfPanel.addChildWindow(overlay, ordered: .above)
        overlay.orderOut(nil)
        panel = overlay
        observeShelfPanel(shelfPanel)
        return overlay
    }

    private static func colorScheme(for panel: NSWindow) -> ColorScheme {
        let match = panel.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
        return match == .darkAqua ? .dark : .light
    }
}

/// The drag preview window. A card-sized, non-activating child of the shelf panel.
///
/// One `NSImageView` holds the baked card snapshot. The window has no shadow of its own (the
/// snapshot carries the card's shadow) and never becomes key or main.
@MainActor
final class ScreenshotShelfDragOverlayPanel: NSPanel {
    let imageView: NSImageView

    init() {
        imageView = NSImageView(frame: .zero)
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        hidesOnDeactivate = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        collectionBehavior = [.canJoinAllSpaces, .ignoresCycle]
        sharingType = OverlayCapturePolicy.sharingType
        ignoresMouseEvents = true
        animationBehavior = .none
        isReleasedWhenClosed = false
        acceptsMouseMovedEvents = false

        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.imageAlignment = .alignCenter
        imageView.autoresizingMask = [.width, .height]
        imageView.wantsLayer = true
        imageView.layer?.backgroundColor = NSColor.clear.cgColor
        contentView = imageView
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    override func orderFrontRegardless() {
        super.orderFrontRegardless()
        assertSharingType()
        RecordingWindowExclusionRegistry.shared.register(self)
    }

    func assertSharingType() {
        let resolved = OverlayCapturePolicy.sharingType
        if sharingType != resolved {
            sharingType = resolved
        }
    }
}
