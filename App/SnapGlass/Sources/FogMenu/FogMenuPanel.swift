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
    /// The stock system material, used when the live blur is off or unavailable.
    ///
    /// It is a sibling of the hosting view rather than part of the SwiftUI tree,
    /// so the open/close opacity and scale animation never touches it.
    private var materialView: NSVisualEffectView?
    /// The live backdrop, when this OS exposes a strippable backdrop layer.
    private var liveBackdropView: FogMenuLiveBackdropView?
    /// The radial alpha mask shared by the live backdrop and the material.
    private var backdropMask: NSImage?

    /// Token for the deferred reveal scheduled by `present(at:)`.
    ///
    /// Ordering the panel out before that task runs must cancel the reveal;
    /// otherwise a close that starts in the same runloop tick would be undone
    /// by the panel showing itself again.
    private var revealToken = 0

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
        revealToken += 1
        let token = revealToken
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
            guard let self, self.revealToken == token, self.model != nil else { return }
            self.model?.isPresented = true
        }
    }

    /// Removes the panel from screen and re-asserts capture exclusion.
    ///
    /// The recording exclusion is dropped first, while the window number is
    /// still meaningful; `unregister` is keyed by that number, so it has to run
    /// before the window is ordered out.
    func orderOut() {
        // Cancel a reveal that has not run yet: this window is leaving.
        revealToken += 1
        if windowNumber > 0 {
            RecordingWindowExclusionRegistry.shared.unregister(CGWindowID(windowNumber))
        }
        super.orderOut(nil)
        assertSharingType()
    }

    /// Cancels the deferred reveal without ordering the panel out.
    ///
    /// Closing starts with a fade, so the panel is still on screen when the
    /// reveal task is due. Cancelling here keeps a dismissed menu from fading
    /// back in before `orderOut`.
    func cancelPendingReveal() {
        revealToken += 1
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

    /// Rebuilds the hosted content and the root-level material for the model.
    ///
    /// The material is a full-size sibling of the SwiftUI hosting view, not a
    /// view inside it. That placement is the point: `FogMenuView` fades and
    /// scales its content on open and close, and a material inside that tree
    /// would fade and shrink with the icons, which is what made the menu read as
    /// a separate panel instead of a fog patch on the screen.
    private func rebuildContent() {
        guard let model else {
            hostingView = nil
            materialView = nil
            liveBackdropView = nil
            backdropMask = nil
            contentView = nil
            return
        }

        let root = FogMenuView(
            model: model,
            onSelect: { [weak self] index in self?.onSelect?(index) },
            onDismiss: { [weak self] in self?.onDismiss?() }
        )

        // A rebuild replaces the whole content tree; drop the old surface
        // references so detached views are never retained.
        materialView?.removeFromSuperview()
        materialView = nil
        liveBackdropView?.removeFromSuperview()
        liveBackdropView = nil
        backdropMask = nil

        // One mask for both surfaces: the live blur and the fallback material
        // must fade out at exactly the same radius.
        let maskImage = FogMenuMask.radialAlphaImage(
            diameter: model.style.panelDiameter,
            fadeStart: model.style.surfaceFadeStart,
            fadeEnd: model.style.surfaceFadeEnd
        )
        backdropMask = maskImage

        // A transparent container, assigned first so AppKit has already sized it
        // to the panel; the children then copy its bounds and follow resizes.
        let container = NSView()
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.clear.cgColor
        contentView = container

        if model.effects.usesTranslucentSurface {
            if model.usesLiveBlur, let maskImage {
                let live = FogMenuLiveBackdropView(frame: container.bounds)
                live.blurRadius = model.blurRadius
                live.autoresizingMask = [.width, .height]
                live.maskImage = maskImage
                live.onCapability = { [weak self] available in
                    self?.handleLiveBackdropCapability(available)
                }
                container.addSubview(live)
                liveBackdropView = live
            } else if let maskImage,
                let material = makeMaterialView(
                    for: model,
                    in: container.bounds,
                    mask: maskImage
                )
            {
                container.addSubview(material)
                materialView = material
            } else {
                // The radial mask could not be rendered. A square material would
                // expose the panel edge, so keep contrast with a plain disc instead.
                container.addSubview(makeOpaqueFallbackView(in: container.bounds))
            }
        }

        let hosting = FogMenuHostingView(rootView: root)
        hosting.sizingOptions = []
        hosting.focusRingType = .none
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        hosting.frame = container.bounds
        hosting.autoresizingMask = [.width, .height]
        container.addSubview(hosting)
        hostingView = hosting
    }

    /// Swaps a failed live backdrop for the stock material, once.
    ///
    /// The material is inserted below the SwiftUI content, so the icons and the
    /// notice keep their z-order. The panel also raises the one-line notice
    /// through the model, which is the only user-visible signal of the fallback.
    private func handleLiveBackdropCapability(_ available: Bool) {
        guard let model else { return }
        if available {
            model.isUsingSystemMaterialFallback = false
            return
        }
        guard model.effects.usesTranslucentSurface, let mask = backdropMask else { return }
        liveBackdropView?.removeFromSuperview()
        liveBackdropView = nil
        if materialView == nil,
            let material = makeMaterialView(
                for: model,
                in: contentView?.bounds ?? .zero,
                mask: mask
            )
        {
            if let hostingView {
                contentView?.addSubview(material, positioned: .below, relativeTo: hostingView)
            } else {
                contentView?.addSubview(material)
            }
            materialView = material
        }
        model.isUsingSystemMaterialFallback = true
    }

    /// Builds the masked system material that sits behind all content.
    ///
    /// - Parameters:
    ///   - model: The presentation the material belongs to.
    ///   - bounds: The container bounds the material must fill.
    ///   - mask: The shared radial alpha mask.
    /// - Returns: The configured material view, or `nil` when the surface is
    ///   opaque or the radial mask cannot be rendered.
    private func makeMaterialView(
        for model: FogMenuModel,
        in bounds: NSRect,
        mask: NSImage
    ) -> NSVisualEffectView? {
        // Reduced transparency keeps the opaque disc drawn by `FogMenuView`.
        guard model.effects.usesTranslucentSurface else { return nil }

        let material = NSVisualEffectView()
        material.blendingMode = .behindWindow
        material.material = model.material.visualEffectMaterial
        material.state = .active
        material.isEmphasized = false
        material.wantsLayer = true
        material.maskImage = mask
        material.frame = bounds
        material.autoresizingMask = [.width, .height]
        return material
    }

    /// Builds a plain opaque disc for the case where the mask cannot be drawn.
    ///
    /// - Parameter bounds: The container bounds the disc must fill.
    /// - Returns: A layer-backed view filled with the window background color.
    private func makeOpaqueFallbackView(in bounds: NSRect) -> NSView {
        let fallback = NSView(frame: bounds)
        fallback.wantsLayer = true
        fallback.autoresizingMask = [.width, .height]
        fallback.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        fallback.layer?.cornerRadius = bounds.width / 2
        return fallback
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
