import AppKit
import CaptureCore
import SwiftUI

/// Draws the wallpaper-only snapshot behind the effect view.
///
/// The view reads the actual window screen rect in `draw`, not `layout.panelFrame`: during the
/// collapse morph, the show/hide slide, and the display crossfade the window rect and the target
/// layout differ. Reading the live rect keeps the wallpaper nailed to the desktop.
struct ShelfWallpaperSlice: NSViewRepresentable {
    let snapshot: ShelfWallpaperSnapshot

    func makeNSView(context: Context) -> ShelfWallpaperSliceView {
        let view = ShelfWallpaperSliceView()
        view.snapshot = snapshot
        return view
    }

    func updateNSView(_ view: ShelfWallpaperSliceView, context: Context) {
        view.snapshot = snapshot
    }
}

final class ShelfWallpaperSliceView: NSView {
    var snapshot: ShelfWallpaperSnapshot? {
        didSet {
            guard let snapshot else {
                needsDisplay = true
                return
            }
            if oldValue?.key != snapshot.key || oldValue?.capturedAt != snapshot.capturedAt {
                image = NSImage(cgImage: snapshot.image, size: snapshot.screenRect.size)
            }
            needsDisplay = true
        }
    }

    private var image: NSImage?
    /// The window whose geometry notifications are already installed. Moving to a new window
    /// registers the new one; the old registration is removed once in `deinit`, where SwiftLint
    /// requires selector-based detachment to happen.
    private weak var observedWindow: NSWindow?

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    /// The tongue morph changes this view's bounds while the window frame is fixed. Without an
    /// explicit redraw the layer would stretch the previous wallpaper bitmap with the glass.
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsDisplay = true
    }

    /// SwiftUI also moves the surface inside the window as the tongue grows sideways; the draw
    /// depends on the view's screen origin, so an origin change needs a fresh crop too.
    override func setFrameOrigin(_ newOrigin: NSPoint) {
        super.setFrameOrigin(newOrigin)
        needsDisplay = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window, observedWindow !== window else { return }
        observedWindow = window
        let center = NotificationCenter.default
        center.addObserver(
            self,
            selector: #selector(windowGeometryChanged),
            name: NSWindow.didMoveNotification,
            object: window
        )
        center.addObserver(
            self,
            selector: #selector(windowGeometryChanged),
            name: NSWindow.didResizeNotification,
            object: window
        )
        center.addObserver(
            self,
            selector: #selector(windowGeometryChanged),
            name: NSWindow.didChangeBackingPropertiesNotification,
            object: window
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func windowGeometryChanged() {
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let snapshot, let window, let image else { return }
        let surfaceScreenRect = window.convertToScreen(convert(bounds, to: nil))
        guard
            ScreenshotShelfWallpaperGeometry.covers(
                surfaceScreenRect,
                by: snapshot.screenRect
            )
        else { return }

        let rect = ScreenshotShelfWallpaperGeometry.imageRect(
            snapshotScreenRect: snapshot.screenRect,
            surfaceScreenRect: surfaceScreenRect
        )
        image.draw(
            in: rect,
            from: .zero,
            operation: .copy,
            fraction: 1,
            respectFlipped: true,
            hints: [.interpolation: NSImageInterpolation.high]
        )
    }
}
