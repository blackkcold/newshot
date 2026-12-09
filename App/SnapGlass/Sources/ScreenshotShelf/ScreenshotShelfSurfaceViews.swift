import AppKit
import CaptureCore
import SharedKit
import SurfaceKit
import SwiftUI

// MARK: - Shape plumbing

/// The shared tongue outline. The App keeps the historical name; the implementation lives in
/// SurfaceKit so the Core Image mask, the glass mask, the Settings preview, and the clip cannot
/// diverge.
typealias TongueShape = SurfaceShape

/// The shelf's glass. One surface covers both tongue states, so the idle tongue and the open panel
/// are the same object at two sizes rather than two views that swap.
///
/// The surface is real vibrancy on every supported OS, clipped to the tongue outline. `glass`
/// samples the desktop behind the panel; `menuBar` is drawn by SurfaceKit's Core Image backend
/// from a wallpaper-only snapshot, so app windows behind the shelf never enter the material.
/// The surface is flattened with `.compositingGroup()` before the shadow is cast, so the shadow
/// falls outside the glass onto the window's transparent margin instead of darkening the fill
/// from the inside.
struct TongueSurface: View {
    let tongue: ScreenshotShelfTongue
    var edge: ScreenshotShelfEdge = .top
    let isActive: Bool
    var material: ScreenshotShelfMaterial = .auto
    var surfaceStyle: ScreenshotShelfSurfaceStyle = .glass
    var shadow: ScreenshotShelfShadow = .expanded
    /// Frost: the glass blur radius in points, `0...32`.
    var blurRadius: CGFloat = 16
    /// The shared scene for the wallpaper-only Menu Bar surface.
    let menuBarScene: SurfaceScene

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = TongueShape(tongue: tongue, edge: edge)
        ZStack {
            // The vibrancy view is hosted by AppKit outside SwiftUI's display list, so a
            // `.shadow` on the compositing group only sees the sub-1 % veil and paints an almost
            // invisible shadow. Draw the silhouette itself instead: it is pure SwiftUI, always
            // participates in rendering, and stays independent of what hosts the glass.
            TongueShadow(shape: shape, shadow: shadow)

            Group {
                if reduceTransparency {
                    shape.fill(Color(nsColor: .windowBackgroundColor))
                } else if surfaceStyle == .liquidGlass {
                    liquidGlass(shape)
                } else if surfaceStyle == .menuBar {
                    SurfaceHostView(
                        renderer: ScreenshotShelfSurfaceScene.renderer,
                        scene: menuBarScene
                    )
                    .allowsHitTesting(false)
                } else {
                    ShelfMaterialView(
                        edge: edge,
                        tongue: tongue,
                        material: material,
                        surfaceStyle: .glass,
                        blurRadius: blurRadius
                    )
                    // The veil is a rounding aid, not a tint: it stays below 1 % so the backdrop's
                    // own structure survives. A real tint here is what turned the glass into a slab.
                    shape.fill(Color.white.opacity(veilOpacity))
                }
            }
            .clipShape(shape)
            .overlay {
                // Liquid Glass brings its own rim and specular highlight; a second seam light
                // would read as a drawn-on edge, so it only belongs to the clear glass. The
                // pre-26 fallback is the clear glass, so it keeps the seam.
                if showsSideSeamLight, edge != .top {
                    TongueSeam(edge: edge)
                        .clipShape(shape)
                        .allowsHitTesting(false)
                }
            }
        }
    }

    /// Whether the system Liquid Glass is actually drawing the surface on this machine.
    ///
    /// The configured style alone is not enough: on macOS 13–25 the same style falls back to the
    /// clear glass, which still needs its own seam light.
    private var usesLiquidGlass: Bool {
        guard surfaceStyle == .liquidGlass else { return false }
        #if compiler(>=6.2)
            if #available(macOS 26.0, *) { return true }
        #endif
        return false
    }

    /// Whether the side seam light belongs to the current surface.
    ///
    /// The clear glass needs it because the screen edge has no menu-bar shadow. Liquid Glass has
    /// its own rim; the Menu Bar surface reads as wallpaper and must not acquire a drawn line.
    private var showsSideSeamLight: Bool {
        switch surfaceStyle {
        case .glass: true
        case .liquidGlass: !usesLiquidGlass
        case .menuBar: false
        }
    }

    /// The system's Liquid Glass on macOS 26 and later, with the clear glass as the fallback.
    ///
    /// `glassEffect` only exists in the macOS 26 SDK, so the compiler guard is as necessary as the
    /// availability check: an older SDK does not even have the symbol.
    @ViewBuilder
    private func liquidGlass(_ shape: TongueShape) -> some View {
        #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                shape
                    .fill(.clear)
                    .glassEffect(.regular, in: shape)
            } else {
                glassFallback(shape)
            }
        #else
            glassFallback(shape)
        #endif
    }

    @ViewBuilder
    private func glassFallback(_ shape: TongueShape) -> some View {
        ShelfMaterialView(
            edge: edge,
            tongue: tongue,
            material: material,
            blurRadius: blurRadius
        )
        shape.fill(Color.white.opacity(veilOpacity))
    }

    /// The pointer brightens the glass; it never changes the shadow, in either state.
    private var veilOpacity: Double {
        let base = colorScheme == .dark ? 0.008 : 0.006
        return isActive ? base + 0.012 : base
    }
}

/// The shelf's drop shadow, drawn as a blurred copy of the tongue outline.
///
/// `NSVisualEffectView` is hosted by AppKit and does not contribute its pixels to a SwiftUI
/// compositing group, so a `.shadow` modifier on that group only ever saw the sub-1 % veil.
/// This view paints the shadow independently: the material covers it inside the outline, and the
/// window's transparent band shows it outside.
private struct TongueShadow: View {
    let shape: TongueShape
    let shadow: ScreenshotShelfShadow

    var body: some View {
        shape
            .fill(Color.black.opacity(shadow.opacity))
            .blur(radius: shadow.radius, opaque: false)
            .offset(y: shadow.offsetY)
            .allowsHitTesting(false)
    }
}

/// The seam where a side-attached tongue meets the screen edge.
///
/// Top seams no longer draw a highlight: the tongue's outward top fillets meet the menu bar at
/// full width, and the bar's own shadow is the edge. A drawn line there was clipped by the bar and
/// read as a second, narrower edge. Side seams still use a 1 pt light because the screen edge has
/// no menu bar shadow; the tongue outline clips it so the ends tuck into the fillets.
private struct TongueSeam: View {
    let edge: ScreenshotShelfEdge

    var body: some View {
        GeometryReader { proxy in
            seamLight(size: proxy.size)
        }
    }

    @ViewBuilder
    private func seamLight(size: CGSize) -> some View {
        switch edge {
        case .top:
            // Top seams are defined by the menu bar's own shadow. The tongue's outward top
            // fillets meet the bar at full width; a drawn highlight here would be clipped by the
            // bar and read as a second, narrower edge.
            EmptyView()
        case .leading:
            Rectangle()
                .fill(light(start: .leading, end: .trailing))
                .frame(width: 1, height: size.height)
        case .trailing:
            Rectangle()
                .fill(light(start: .trailing, end: .leading))
                .frame(width: 1, height: size.height)
                .offset(x: max(0, size.width - 1))
        }
    }

    private func light(start: UnitPoint, end: UnitPoint) -> LinearGradient {
        LinearGradient(
            stops: [
                .init(color: .white.opacity(0.10), location: 0),
                .init(color: .clear, location: 1),
            ],
            startPoint: start,
            endPoint: end
        )
    }
}

/// Native vibrancy for the tongue, on every supported macOS version.
///
/// `.ultraThinMaterial` resolves against the key window and renders flat grey in a non-activating
/// accessory panel. An `NSVisualEffectView` with `state = .active` keeps the real backdrop, and
/// its `maskImage` follows the tongue outline so the transparent corners stay transparent.
private struct ShelfMaterialView: NSViewRepresentable {
    var edge: ScreenshotShelfEdge = .top
    /// The live outline, so the vibrancy mask follows the tongue the view actually draws.
    var tongue: ScreenshotShelfTongue = .collapsed
    var material: ScreenshotShelfMaterial = .auto
    /// Which surface is asking for the material. The clear glass samples the desktop behind the
    /// panel; the offscreen showcase samples the in-window stand-in.
    var surfaceStyle: ScreenshotShelfSurfaceStyle = .glass
    /// Frost: how many points the window-server blur spreads the desktop, `0...32`.
    var blurRadius: CGFloat = 16

    func makeNSView(context: Context) -> ShelfVibrancyView {
        let view = ShelfVibrancyView()
        apply(to: view)
        return view
    }

    func updateNSView(_ view: ShelfVibrancyView, context: Context) {
        apply(to: view)
    }

    private func apply(to view: ShelfVibrancyView) {
        view.edge = edge
        view.tongue = tongue
        view.requestedMaterial = material
        view.blurRadius = blurRadius

        // The clear glass keeps the window-server backdrop. Offscreen showcases always sample the
        // in-window stand-in desktop.
        switch ScreenshotShelfBackdrop.resolve(
            surfaceStyle: surfaceStyle,
            isShowcase: ShowcaseMode.isEnabled
        ) {
        case .desktop:
            view.blendingMode = .behindWindow
        case .window:
            view.blendingMode = .withinWindow
        }
        view.state = .active
        // `auto` and `clear` follow the system appearance; only the explicit `solid` board pins a
        // dark appearance so its dense tint stays readable over a bright desktop.
        let appearance = material == .solid ? NSAppearance(named: .darkAqua) : nil
        if view.appearance != appearance {
            view.appearance = appearance
        }
        view.isEmphasized = material == .solid
    }
}

/// `NSVisualEffectView` whose mask is the tongue outline at the current bounds.
///
/// `NSVisualEffectView` builds its effect layers on the first display pass, not when it is
/// attached, so the thin-glass path runs on a short retry ladder. `.clear` is reduced to its
/// single `gaussianBlur` filter with the tint/chameleon layers hidden; `.auto` keeps the system
/// material's tint and only has its blur radius adjusted. Both are the same mechanism
/// `FogMenuLiveBackdropView` uses, reproduced here so the shelf does not depend on that type.
/// Every step is defensive: when a `Backdrop` layer or its `gaussianBlur` filter is missing, the
/// view settles on `.titlebar`, logs once, and stays usable.
private final class ShelfVibrancyView: NSVisualEffectView {
    private let logger = Logger(category: "shelfSurface")
    /// Sibling layers hidden for `.clear`, restored when `.auto` or `.solid` takes over again.
    private var hiddenTintLayers: [CALayer] = []
    private var didLogBlurSuccess = false
    private var didLogBlurFailure = false

    var edge: ScreenshotShelfEdge = .top {
        didSet {
            guard edge != oldValue else { return }
            maskImage = nil
            needsLayout = true
        }
    }

    /// The outline to mask with. `ScreenshotShelfMetrics.collapsedTongue` is *not* a stand-in:
    /// it is the idle slab's own `209 × 19.2` outline with 8.4 pt radii, not the expanded panel's
    /// shape, and masking the panel with it would leave the cards outside the visible edge.
    var tongue: ScreenshotShelfTongue = .collapsed {
        didSet {
            guard tongue != oldValue else { return }
            maskImage = nil
            needsLayout = true
        }
    }

    /// The material the shelf asked for.
    ///
    /// The effect view resolves it to an attempt material while the live blur is being tried, and
    /// keeps the thin fallback once that attempt has failed. `solid` is never stripped: it is the
    /// explicit dense board, and stripping it would make the three materials indistinguishable.
    var requestedMaterial: ScreenshotShelfMaterial = .auto {
        didSet {
            guard requestedMaterial != oldValue else { return }
            restoreTintSiblings()
            didApplyBlur = false
            didFailBlur = false
            applyMaterialForCurrentState()
            scheduleRetries()
        }
    }

    /// Blur radius passed to the private filter, in points.
    ///
    /// A stored value rather than a literal so Frost can change it live. The private filter is
    /// already installed by then, but `applyLiveBlur()` is one-shot per backdrop (`didApplyBlur`),
    /// so the flags are reset here before reapplying: without that, moving the slider would leave
    /// the glass on its first radius for the rest of the session.
    var blurRadius: CGFloat = 16 {
        didSet {
            guard blurRadius != oldValue else { return }
            didApplyBlur = false
            didFailBlur = false
            applyMaterialForCurrentState()
            applyLiveBlur()
            scheduleRetries()
        }
    }

    private var didApplyBlur = false
    private var didFailBlur = false
    /// Invalidates an older retry ladder when the material changes again.
    private var retryGeneration = 0

    private var lastMaskSize: CGSize = .zero
    private var lastMaskEdge: ScreenshotShelfEdge?
    private var lastMaskTongue: ScreenshotShelfTongue?

    /// `.underWindowBackground` is the substrate the blur is stripped from; `.titlebar` is the
    /// thin fallback that is safe to show if the backdrop cannot be reduced.
    private var attemptMaterial: NSVisualEffectView.Material {
        requestedMaterial == .solid ? .hudWindow : .underWindowBackground
    }

    private var fallbackMaterial: NSVisualEffectView.Material {
        requestedMaterial == .solid ? .hudWindow : .titlebar
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        applyMaterialForCurrentState()
        scheduleRetries()
    }

    override func layout() {
        super.layout()
        updateMask()
        applyLiveBlur()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyLiveBlur()
    }

    /// Retries cover AppKit's first display pass, where the backdrop is born.
    ///
    /// The ladder is short on purpose: after half a second the shelf stays on its thin fallback
    /// material instead of waiting any longer. Success is one-shot; a failure is silent.
    private func scheduleRetries() {
        retryGeneration += 1
        let generation = retryGeneration
        guard requestedMaterial != .solid else { return }
        Task { @MainActor [weak self] in
            for _ in 0..<10 {
                try? await Task.sleep(for: .milliseconds(50))
                guard let self, generation == self.retryGeneration, !self.didApplyBlur else { return }
                self.layoutSubtreeIfNeeded()
                self.applyLiveBlur()
                if self.didApplyBlur { return }
            }
            guard let self, generation == self.retryGeneration, !self.didApplyBlur else { return }
            self.didFailBlur = true
            self.applyMaterialForCurrentState()
            if !self.didLogBlurFailure {
                self.didLogBlurFailure = true
                self.logger.warning(
                    "glass blur unavailable; using the titlebar fallback material"
                )
            }
        }
    }

    private func applyMaterialForCurrentState() {
        if didFailBlur {
            restoreTintSiblings()
        }
        let next = didFailBlur ? fallbackMaterial : attemptMaterial
        if material != next {
            material = next
        }
    }

    private func applyLiveBlur() {
        guard requestedMaterial != .solid else { return }
        guard !didApplyBlur, !didFailBlur, window != nil, let root = layer else { return }
        guard let backdrop = Self.firstBackdrop(in: root) else { return }
        guard let blur = Self.gaussianBlur(in: backdrop) else { return }

        // `maskImage` lives on this view and is never touched here, so the blur stays inside the
        // tongue outline and the transparent corners stay transparent.
        if requestedMaterial == .clear {
            // `.clear` is the pure window-server blur: remove the material's tint first.
            backdrop.backgroundColor = nil
            backdrop.filters = [blur]
            hiddenTintLayers = Self.hideTintSiblings(of: backdrop)
        }
        // `.auto` keeps the system material's tint; both materials share the adjustable radius.
        _ = FogMenuSetValue(blur, "inputRadius", NSNumber(value: Double(blurRadius)))
        _ = FogMenuSetValue(blur, "inputNormalizeEdges", NSNumber(value: true))
        didApplyBlur = true
        if !didLogBlurSuccess {
            didLogBlurSuccess = true
            logger.info(
                "glass blur applied material=\(requestedMaterial.rawValue) radius=\(blurRadius)"
            )
        }
    }

    /// Restores the tint layers hidden for `.clear` so `.auto` and `.solid` keep their material.
    private func restoreTintSiblings() {
        guard !hiddenTintLayers.isEmpty else { return }
        for layer in hiddenTintLayers {
            layer.isHidden = false
        }
        hiddenTintLayers.removeAll()
    }

    private static func firstBackdrop(in root: CALayer) -> CALayer? {
        var found: CALayer?
        func walk(_ layer: CALayer) {
            guard found == nil else { return }
            if NSStringFromClass(type(of: layer)).contains("Backdrop") {
                found = layer
                return
            }
            for sub in layer.sublayers ?? [] { walk(sub) }
        }
        walk(root)
        return found
    }

    private static func gaussianBlur(in backdrop: CALayer) -> Any? {
        (backdrop.filters ?? []).first {
            let name = (($0 as AnyObject).value(forKey: "name") as? String) ?? ""
            // AppKit renames duplicate CAFilters ("gaussianBlur 2") when another effect
            // view in the process already owns the base name.
            return name.hasPrefix("gaussianBlur")
        }
    }

    /// The material draws its color from leaf siblings of the backdrop.
    /// Hiding them leaves the blur alone; the backdrop itself is never hidden.
    ///
    /// The hidden layers are returned so `.clear` can restore them when `.auto` or `.solid`
    /// takes over: hiding used to be one-way, which left a later material without its tint.
    @discardableResult
    private static func hideTintSiblings(of backdrop: CALayer) -> [CALayer] {
        var hidden: [CALayer] = []
        for sibling in backdrop.superlayer?.sublayers ?? [] where sibling !== backdrop {
            if sibling.sublayers?.isEmpty ?? true, !sibling.isHidden {
                sibling.isHidden = true
                hidden.append(sibling)
            }
        }
        return hidden
    }

    private func updateMask() {
        let size = bounds.size
        guard size.width > 0, size.height > 0 else {
            maskImage = nil
            return
        }
        guard
            size != lastMaskSize || edge != lastMaskEdge || tongue != lastMaskTongue
        else { return }
        lastMaskSize = size
        lastMaskEdge = edge
        lastMaskTongue = tongue

        let shape = TongueShape(tongue: tongue, edge: edge)
        let path = shape.path(in: CGRect(origin: .zero, size: size))
        // `NSImage(size:flipped:)` is available on macOS 13; `NSBezierPath(cgPath:)` is not.
        maskImage = NSImage(size: size, flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.addPath(path.cgPath)
            context.clip()
            context.setFillColor(NSColor.black.cgColor)
            context.fillPath()
            return true
        }
    }
}

/// Low-opacity source-slot placeholder shown for the whole drag session.
///
/// It deliberately has no gesture, menu, or hit testing: the dragged card is the
/// system/local drag image, and this view only marks where it came from.
struct ScreenshotShelfSourceGhostView: View {
    let card: ScreenshotShelfCard
    let cardWidth: CGFloat
    let cardHeight: CGFloat

    private let cornerRadius: CGFloat = 8

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(.quaternary)

            if let image = card.decodedThumbnail {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFill()
                    .frame(width: cardWidth, height: cardHeight)
                    .clipped()
            }
        }
        .frame(width: cardWidth, height: cardHeight)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .opacity(0.30)
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    Color.secondary.opacity(0.55),
                    style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                )
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
