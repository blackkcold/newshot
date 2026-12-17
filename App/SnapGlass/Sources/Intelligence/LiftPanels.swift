import AppKit
import QuartzCore
import SwiftUI

/// Private floating window used by every lift surface.
///
/// It never joins a screenshot: `sharingType` is forced to `.none` on every order, without the
/// developer override that ordinary overlays accept. It also registers with the recording
/// exclusion registry once it has a real window number.
@MainActor
final class LiftSurfacePanel: NSPanel {
    /// Set when the user explicitly asked to operate this surface with the keyboard.
    var acceptsKeyboard = false
    var keyHandler: ((NSEvent) -> Bool)?

    init(contentRect: CGRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        hidesOnDeactivate = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        isMovable = false
        isMovableByWindowBackground = false
        animationBehavior = .none
        isReleasedWhenClosed = false
        collectionBehavior = [
            .canJoinAllSpaces,
            .ignoresCycle,
            .stationary,
            .fullScreenAuxiliary,
        ]
        sharingType = .none
        acceptsMouseMovedEvents = true
    }

    override var canBecomeKey: Bool { acceptsKeyboard }
    override var canBecomeMain: Bool { false }

    override func orderFrontRegardless() {
        super.orderFrontRegardless()
        // No showcase or developer exception: temporary content is never a documentation subject.
        if sharingType != .none { sharingType = .none }
        RecordingWindowExclusionRegistry.shared.register(self)
        TransientSurfaceRegistry.shared.register(
            self,
            privacy: .neverShared,
            restoresOnResume: false
        )
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, let keyHandler, keyHandler(event) {
            return
        }
        super.sendEvent(event)
    }
}

/// A hosting view that accepts the first click.
///
/// The lift card never activates the app or takes key focus just to be used; without this, the
/// first click on Copy would only activate the panel and the user would have to click again.
@MainActor
final class LiftHostingView<Content: View>: NSHostingView<Content> {
    /// Pointer crossing for surfaces that must not rely on SwiftUI hover in a non-key panel.
    var onPointerInside: ((Bool) -> Void)?
    private var pointerTrackingArea: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let pointerTrackingArea {
            removeTrackingArea(pointerTrackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        pointerTrackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        onPointerInside?(true)
        super.mouseEntered(with: event)
    }

    override func mouseExited(with event: NSEvent) {
        onPointerInside?(false)
        super.mouseExited(with: event)
    }
}

/// Owns one panel and its hosting view for the lifetime of one surface.
///
/// Presenting again replaces the root view in place; closing tears the hosting view down so a
/// dismissed part picker or review board cannot keep a decoded image alive.
@MainActor
final class LiftPanelPresenter<Content: View> {
    private var panel: LiftSurfacePanel?
    private var hosting: LiftHostingView<Content>?
    private var hideGeneration: UInt64 = 0
    var keyHandler: ((NSEvent) -> Bool)? {
        didSet { panel?.keyHandler = keyHandler }
    }
    /// Pointer crossing for the surface this presenter owns.
    var onPointerInside: ((Bool) -> Void)? {
        didSet { hosting?.onPointerInside = onPointerInside }
    }

    var isVisible: Bool { panel?.isVisible == true }

    var frame: CGRect? { panel?.frame }

    func present(
        root: Content,
        frame: CGRect,
        acceptsKeyboard: Bool = false,
        reduceMotion: Bool
    ) {
        hideGeneration &+= 1
        let panel = self.panel ?? makePanel()
        self.panel = panel
        if let hosting {
            hosting.rootView = root
        } else {
            let hosting = LiftHostingView(rootView: root)
            hosting.wantsLayer = true
            hosting.layer?.backgroundColor = NSColor.clear.cgColor
            hosting.onPointerInside = onPointerInside
            panel.contentView = hosting
            self.hosting = hosting
        }
        panel.acceptsKeyboard = acceptsKeyboard
        panel.keyHandler = keyHandler
        panel.setFrame(frame, display: true)
        hosting?.layoutSubtreeIfNeeded()

        if !panel.isVisible {
            panel.alphaValue = reduceMotion ? 1 : 0
            panel.orderFrontRegardless()
            if !reduceMotion {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.12
                    context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    panel.animator().alphaValue = 1
                }
            }
        } else {
            panel.alphaValue = 1
        }
        if acceptsKeyboard, panel.isVisible {
            panel.makeKey()
        }
    }

    func updateFrame(_ frame: CGRect) {
        guard let panel, panel.frame != frame else { return }
        panel.setFrame(frame, display: true)
    }

    /// Hides without destroying the session. Suppression and Space changes use this.
    func hide(reduceMotion: Bool) {
        guard let panel, panel.isVisible else { return }
        hideGeneration &+= 1
        let generation = hideGeneration
        if reduceMotion {
            panel.orderOut(nil)
            return
        }
        NSAnimationContext.runAnimationGroup(
            { context in
                context.duration = 0.10
                context.timingFunction = CAMediaTimingFunction(name: .easeIn)
                panel.animator().alphaValue = 0
            },
            completionHandler: { [weak self] in
                guard let self, self.hideGeneration == generation else { return }
                self.panel?.orderOut(nil)
            }
        )
    }

    func setKeyboard(_ accepts: Bool) {
        guard let panel else { return }
        panel.acceptsKeyboard = accepts
        if accepts {
            panel.makeKey()
        } else {
            panel.resignKey()
        }
    }

    /// Ends the surface for good. Used by clear, expiry and lock-screen boundaries.
    func close() {
        hideGeneration &+= 1
        if let panel {
            TransientSurfaceRegistry.shared.unregister(panel)
        }
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
        hosting = nil
    }

    private func makePanel() -> LiftSurfacePanel {
        let panel = LiftSurfacePanel(contentRect: CGRect(origin: .zero, size: CGSize(width: 1, height: 1)))
        panel.keyHandler = keyHandler
        return panel
    }
}
