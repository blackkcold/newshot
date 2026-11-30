import AppKit
import SharedKit
import SwiftUI

/// The window that carries the fog quick menu.
///
/// It is a non-activating panel: it can become key so Esc, the arrow keys and
/// Return work, but it never activates SnapGlass, so the frontmost app stays
/// frontmost. Capture exclusion is re-asserted after every ordering operation,
/// because ordering can reset `sharingType`.
@MainActor
final class FogMenuPanel: NSPanel, FogMenuSurface {
    /// Presentation state rendered by the panel; assigning rebuilds the content.
    var model: FogMenuModel? {
        didSet { rebuildContent() }
    }

    /// Forwarded to the controller when the user confirms a slot.
    var onSelect: ((Int) -> Void)?
    /// Forwarded to the controller when the user clicks empty space.
    var onDismiss: (() -> Void)?

    private var hostingView: FogMenuHostingView?

    /// Creates the panel with every property that must never change per opening.
    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 1, height: 1),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        acceptsMouseMovedEvents = true
        sharingType = ShowcaseMode.isEnabled ? .readOnly : .none
    }

    /// The panel is key only while it has content to drive.
    override var canBecomeKey: Bool { model != nil }

    /// The panel never becomes the main window.
    override var canBecomeMain: Bool { false }

    /// Places the panel and brings it forward without activating the app.
    ///
    /// - Parameter origin: Bottom-left origin in AppKit screen coordinates.
    func present(at origin: CGPoint) {
        guard let model else { return }
        let diameter = model.style.panelDiameter
        setFrame(
            NSRect(x: origin.x, y: origin.y, width: diameter, height: diameter),
            display: false
        )

        orderFrontRegardless()
        // The menu may open while a SnapGlass recording is running, and every
        // app-owned panel registers itself so the recording never shows it. The
        // window number is valid only after ordering front; `register` ignores a
        // window that is not on screen.
        RecordingWindowExclusionRegistry.shared.register(self)
        assertSharingType()
        makeKey()
        assertSharingType()

        // Publishing one runloop later lets the first layout settle while the
        // view is still transparent, so the fade starts from a drawn surface.
        Task { @MainActor [weak self] in
            guard let self, self.model != nil else { return }
            self.model?.isPresented = true
        }
    }

    /// Removes the panel from screen and re-asserts capture exclusion.
    ///
    /// The recording exclusion is dropped first, while the window number is
    /// still meaningful; `unregister` is keyed by that number, so it has to run
    /// before the window is ordered out.
    func orderOut() {
        if windowNumber > 0 {
            RecordingWindowExclusionRegistry.shared.unregister(CGWindowID(windowNumber))
        }
        super.orderOut(nil)
        assertSharingType()
    }

    /// Re-applies the sharing type that keeps the panel out of SnapGlass captures.
    func assertSharingType() {
        let resolved: NSWindow.SharingType = ShowcaseMode.isEnabled ? .readOnly : .none
        if sharingType != resolved {
            sharingType = resolved
        }
    }

    /// The panel does its own clamping; AppKit must not move it to another screen.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    /// Rebuilds the hosted SwiftUI content for the current model.
    private func rebuildContent() {
        guard let model else {
            hostingView = nil
            contentView = nil
            return
        }

        let root = FogMenuView(
            model: model,
            onSelect: { [weak self] index in self?.onSelect?(index) },
            onDismiss: { [weak self] in self?.onDismiss?() }
        )
        let hosting = FogMenuHostingView(rootView: root)
        hosting.sizingOptions = []
        hosting.focusRingType = .none
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        contentView = hosting
        hostingView = hosting
    }
}

/// Hosting view that accepts the first click even if the panel never became key.
///
/// That is the documented degradation path: without keyboard focus the menu is
/// still usable with the pointer, and a click must not be spent on activating
/// the window.
final class FogMenuHostingView: NSHostingView<FogMenuView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}
