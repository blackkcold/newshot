import AppKit
import CaptureCore
import SharedKit
import SurfaceKit
import SwiftUI

/// The screenshot shelf's content.
///
/// Two idle appearances share one expand/collapse lifecycle and one card row:
///
/// - `.rail` is the shipping hanging rail: a hairline, a thread-and-ring per card, an inline action
///   menu, and a compact capsule handle while idle. Its window is the visible layout area.
/// - `.tongue` is the edge tongue: an inverted-fillet slab that sits on the seam and grows into the
///   panel. Its window keeps transparent room around the glass so the shadow is drawn outside it.
///
/// The view never decides which appearance to use; `layout.effectiveIdleAppearance` already did.
struct ScreenshotShelfView: View {
    @ObservedObject var model: ScreenshotShelfViewModel
    /// In-place tutorial hint published by onboarding progress.
    @StateObject private var tutorialHints = TutorialHints.shared
    /// Set when the strip should stop drawing for this appearance.
    @State private var isTutorialStripHidden = false
    /// The window's own appearance, left untouched for the rail.
    @Environment(\.colorScheme) private var systemColorScheme

    private static let coordinateSpaceName = "screenshot-shelf"
    /// Fade for surfaces that must follow the pointer.
    private static let pointerResponse = Animation.easeOut(duration: 0.12)
    /// How the cards land when the shelf grows into a panel.
    private static let cardDeal = Animation.spring(response: 0.34, dampingFraction: 0.82)
    /// Delay between consecutive cards, in seconds.
    private static let cardStagger = 0.04

    private var layout: ScreenshotShelfLayout { model.layout }
    private var metrics: ScreenshotShelfMetrics { layout.metrics }

    /// The appearance the content must render in.
    ///
    /// Content follows the system appearance. The glass no longer measures the wallpaper, so there
    /// is no separate "backdrop tone" to match and nothing here may flip the content's polarity.
    private var resolvedColorScheme: ColorScheme {
        systemColorScheme
    }

    var body: some View {
        GeometryReader { proxy in
            content(windowSize: proxy.size)
        }
        .coordinateSpace(name: Self.coordinateSpaceName)
        .environment(\.locale, layout.locale)
        // Kept explicit: both surfaces render in the system appearance, never a measured tone.
        .environment(\.colorScheme, resolvedColorScheme)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Recent Screenshots"))
        // T3: drawn as an overlay, not as part of the stack. The panel frame is
        // computed by `ScreenshotShelfGeometry` and asserted in tests; inserting a row
        // into the layout would invalidate those measurements and clip the cards.
        .overlay(alignment: .top) {
            if tutorialHints.activeHint == .shelf, !isTutorialStripHidden, layout.mode != .collapsed {
                ScreenshotShelfTutorialStrip {
                    finishTutorialStrip()
                }
                .transition(.opacity)
                .task {
                    // The strip covers the top edge of the first card, so it must not
                    // stay: six seconds is the plan's budget for noticing it.
                    try? await Task.sleep(for: .seconds(6))
                    guard !Task.isCancelled else { return }
                    finishTutorialStrip()
                }
            }
        }
        .onChange(of: tutorialHints.activeHint) { hint in
            if hint != .shelf {
                isTutorialStripHidden = false
            }
        }
    }

    /// Ends the shelf hint for good.
    ///
    /// All three exits — the close button, the timeout, and a drop — complete the
    /// step: the hint had its chance to be read, and re-showing it on every shelf
    /// opening would turn a one-time explanation into a permanent obstruction.
    private func finishTutorialStrip() {
        isTutorialStripHidden = true
        tutorialHints.completeShelfHint()
    }

    @ViewBuilder
    private func content(windowSize: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            if layout.usesTongueSurface {
                tongueSurface(in: windowSize)
            }

            if layout.mode == .collapsed {
                if layout.usesTongueSurface {
                    tongueIdle(in: windowSize)
                } else {
                    railCollapsedView
                }
            } else {
                if layout.usesTongueSurface {
                    tongueExpandedView
                } else {
                    railExpandedView
                }
            }
        }
        .frame(width: windowSize.width, height: windowSize.height, alignment: .topLeading)
        .contentShape(Rectangle())
    }

    // MARK: - Rail

    /// The collapsed state is a compact handle that stays visible and expands once the pointer
    /// rests on it. It is deliberately small: the always-on-top panel routes pointer events for
    /// its whole frame, so every unused margin would steal clicks from the app underneath.
    ///
    /// The content below is 50×12 and must stay inside the 56×14 handle window.
    private var railCollapsedView: some View {
        HStack(spacing: 4) {
            collapsedRail
            collapsedCountBadge
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { model.perform(.expand) }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(Text("Screenshot Shelf"))
        .accessibilityValue(Text("\(layout.cards.count)"))
        .accessibilityAction { model.perform(.expand) }
        .animation(.easeOut(duration: 0.14), value: model.isPointerInside)
    }

    /// A miniature of the expanded rail so the collapsed shelf still reads as the same object.
    private var collapsedRail: some View {
        let opacity = model.isPointerInside ? 0.46 : 0.26
        let thickness: CGFloat = model.isPointerInside ? 2.5 : 2
        return ZStack {
            Capsule()
                .fill(Color.primary.opacity(opacity))
                .frame(width: 32, height: thickness)
            HStack(spacing: 0) {
                Capsule()
                    .fill(Color.primary.opacity(opacity))
                    .frame(width: 1.5, height: 5)
                Spacer(minLength: 0)
                Capsule()
                    .fill(Color.primary.opacity(opacity))
                    .frame(width: 1.5, height: 5)
            }
            .frame(width: 33)
        }
        .frame(width: 34, height: 8)
    }

    /// The count stays visible while idle, as it always did on the rail.
    private var collapsedCountBadge: some View {
        Text("\(layout.cards.count)")
            .font(.system(size: 8, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.35), radius: 0.5)
            .frame(width: 12, height: 12)
            .background(Circle().fill(Color.accentColor))
            .overlay {
                Circle()
                    .strokeBorder(Color.white.opacity(model.isPointerInside ? 0.35 : 0), lineWidth: 0.5)
            }
            .scaleEffect(model.isPointerInside ? 1.06 : 1)
    }

    private var railColor: Color {
        Color.primary.opacity(model.isPointerInside ? 0.35 : 0.18)
    }

    /// The rail line and its two end caps, exactly as the pre-tongue shelf drew them.
    private var rail: some View {
        let railY = metrics.railLineY
        let lineWidth = max(0, metrics.visualWidth(cardWidths: layout.cardWidths) - metrics.endMenuWidth)
        return ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(railColor)
                .frame(width: lineWidth, height: 1)
                .offset(x: metrics.shadowInset, y: railY)

            Rectangle()
                .fill(railColor)
                .frame(width: 1, height: 5)
                .offset(x: metrics.shadowInset, y: railY - 2)

            Rectangle()
                .fill(railColor)
                .frame(width: 1, height: 5)
                .offset(x: metrics.shadowInset + max(0, lineWidth - 1), y: railY - 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.15), value: model.isPointerInside)
    }

    private var railExpandedView: some View {
        ZStack(alignment: .topLeading) {
            rail
            revealedCardItems
            revealedSourceGhost
            endMenu
        }
        .accessibilityElement(children: .contain)
    }

    private var endMenu: some View {
        Menu {
            Button {
                model.perform(.beginKeyboardMode)
            } label: {
                Label("Keyboard Mode", systemImage: "keyboard")
            }
            .disabled(layout.cards.isEmpty)

            Button {
                model.perform(.clear)
            } label: {
                Label("Clear Shelf", systemImage: "trash")
            }
            .disabled(layout.cards.isEmpty)

            Button {
                model.perform(.hide)
            } label: {
                Label("Hide Screenshot Shelf", systemImage: "xmark")
            }
        } label: {
            ZStack {
                Circle()
                    .fill(.ultraThinMaterial)
                    .frame(width: 22, height: 22)
                    .overlay {
                        Circle()
                            .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5)
                    }
                Image(systemName: "ellipsis")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.primary)
                    // A whisper of shadow keeps the glyph legible on both the dark blur and the
                    // thin light fallback; the colour still follows the system appearance.
                    .shadow(color: .black.opacity(0.38), radius: 1, x: 0, y: 0.5)
            }
            .frame(width: 28, height: 28)
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .opacity(model.isPointerInside ? 1 : 0.35)
        .padding(.trailing, metrics.shadowInset)
        .padding(.top, metrics.topInset + 1)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .zIndex(200)
        .help(Text("Screenshot Shelf Actions"))
        .accessibilityLabel(Text("Screenshot Shelf Actions"))
    }

    // MARK: - Tongue

    /// The glass surface, centred on the window's seam.
    ///
    /// The expanded window is wider than the glass by `shadowInset` on the non-seam sides; the
    /// idle window is the slab plus the transparent seam cap and contact-shadow band. The shape is
    /// positioned from the *window* size so it stays centred while the window and the surface
    /// animate at different moments.
    private func tongueSurface(in windowSize: CGSize) -> some View {
        let rect = tongueSurfaceRect(in: windowSize)
        let scene = ScreenshotShelfSurfaceScene.scene(
            layout: layout,
            wallpaper: model.wallpaper,
            scale: 2,
            colorScheme: resolvedColorScheme == .dark ? .dark : .light,
            isShowcase: ShowcaseMode.isEnabled
        )
        return TongueSurface(
            tongue: layout.surfaceShape,
            edge: layout.anchor.edge,
            isActive: model.isPointerInside,
            material: layout.material,
            surfaceStyle: layout.surfaceStyle,
            // The idle slab keeps its 1 pt contact shadow; the expanded panel keeps the wide
            // lifted one. Liquid Glass resolves to no shadow, and so does the user's switch.
            shadow: layout.resolvedShadow,
            blurRadius: layout.resolvedBlurRadius,
            menuBarScene: scene
        )
        .frame(width: rect.width, height: rect.height)
        .offset(x: rect.minX, y: rect.minY)
        .allowsHitTesting(false)
    }

    private func tongueSurfaceRect(in windowSize: CGSize) -> CGRect {
        let shape = layout.surfaceShape
        switch layout.anchor.edge {
        case .top:
            return CGRect(
                x: max(0, (windowSize.width - shape.width) / 2),
                y: layout.glassRect.minY,
                width: shape.width,
                height: shape.height
            )
        case .leading:
            return CGRect(
                x: 0,
                y: max(0, (windowSize.height - shape.width) / 2),
                width: shape.height,
                height: shape.width
            )
        case .trailing:
            return CGRect(
                x: max(0, windowSize.width - shape.height),
                y: max(0, (windowSize.height - shape.width) / 2),
                width: shape.height,
                height: shape.width
            )
        }
    }

    /// The idle tongue carries no content on purpose; only the hover count sits inside it.
    private func tongueIdle(in windowSize: CGSize) -> some View {
        let rect = tongueSurfaceRect(in: windowSize)
        return
            countBadge
            .frame(width: rect.width, height: rect.height, alignment: .trailing)
            .offset(x: rect.minX, y: rect.minY)
            .onTapGesture { model.perform(.expand) }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(Text("Screenshot Shelf"))
            .accessibilityValue(Text("\(layout.cards.count)"))
            .accessibilityAction { model.perform(.expand) }
            .animation(Self.pointerResponse, value: model.isPointerInside)
    }

    @ViewBuilder
    private var countBadge: some View {
        if !layout.cards.isEmpty {
            Text("\(layout.cards.count)")
                .font(.system(size: 8, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.35), radius: 0.5)
                .frame(width: 16, height: 16)
                .background(Circle().fill(Color.accentColor))
                .padding(.trailing, 10)
                .opacity(model.isPointerInside ? 1 : 0)
                .scaleEffect(model.isPointerInside ? 1 : 0.82)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private var tongueExpandedView: some View {
        ZStack(alignment: .topLeading) {
            revealedCardItems
            revealedSourceGhost
        }
        .contextMenu { shelfMenu }
    }

    /// Keyboard mode, clearing, and hiding used to live behind a "⋯" button in the panel's top
    /// corner. The tongue has no such rail, so the same actions hang off a right-click.
    @ViewBuilder
    private var shelfMenu: some View {
        Button {
            model.perform(.beginKeyboardMode)
        } label: {
            Label("Keyboard Mode", systemImage: "keyboard")
        }
        .disabled(layout.cards.isEmpty)

        Button {
            model.perform(.clear)
        } label: {
            Label("Clear Shelf", systemImage: "trash")
        }
        .disabled(layout.cards.isEmpty)

        Button {
            model.perform(.hide)
        } label: {
            Label("Hide Screenshot Shelf", systemImage: "xmark")
        }
    }

    // MARK: - Cards

    private var ghostCardID: UUID? {
        model.ghostCardID
    }

    @ViewBuilder
    private var sourceGhost: some View {
        if let ghostCardID,
            let index = layout.cards.firstIndex(where: { $0.captureID == ghostCardID }),
            index < layout.cardWidths.count
        {
            ScreenshotShelfSourceGhostView(
                card: layout.cards[index],
                cardWidth: layout.cardWidths[index],
                cardHeight: layout.cardHeight
            )
            .frame(width: layout.cardWidths[index], height: layout.cardHeight)
            .offset(
                x: layout.cardOrigin(index).x,
                y: layout.cardOrigin(index).y
            )
            .zIndex(100)
        }
    }

    /// The row opacity that keeps the cards inside the glass while the tongue grows.
    ///
    /// The rail never hides its row: it crossfades instead of morphing, so there is no moment
    /// when its window is already full size but its glass is not.
    private var cardRowOpacity: Double {
        guard layout.usesTongueSurface else { return 1 }
        return model.isCardRowVisible ? 1 : 0
    }

    private var revealedCardItems: some View {
        cardItems
            .opacity(cardRowOpacity)
            .animation(.easeOut(duration: 0.12), value: model.isCardRowVisible)
    }

    private var revealedSourceGhost: some View {
        sourceGhost
            .opacity(cardRowOpacity)
            .animation(.easeOut(duration: 0.12), value: model.isCardRowVisible)
    }

    /// Cards are placed at explicit panel-local origins. One origin function is shared by the
    /// layout, the hit test, the source ghost, the drag gesture, and the showcase exporter.
    @ViewBuilder
    private var cardItems: some View {
        ForEach(layout.cards) { card in
            if let index = layout.cards.firstIndex(where: { $0.id == card.id }),
                index < layout.cardWidths.count
            {
                let origin = layout.cardOrigin(index)
                cardView(
                    card,
                    index: index,
                    isHovered: ghostCardID == nil && hoveredCardID == card.captureID
                )
                .frame(width: layout.cardWidths[index], height: layout.cardHeight)
                .opacity(ghostCardID == card.captureID ? 0 : 1)
                .accessibilityHidden(ghostCardID == card.captureID)
                .zIndex(Double(index))
                // The tongue fades its whole row in once the glass is nearly settled, so a
                // per-card move would double the entrance and break the reveal timing. The rail
                // keeps its deal: 40 ms apart, one card at a time.
                .transition(cardEntryTransition(index: index))
                .offset(x: origin.x, y: origin.y)
                .gesture(dragGesture(for: card, index: index))
            }
        }
    }

    /// Entrance and exit motion for one card, chosen by the surface the shelf draws.
    ///
    /// - Parameter index: Position of the card in display order.
    /// - Returns: The rail's staggered deal, or a plain fade for the tongue.
    private func cardEntryTransition(index: Int) -> AnyTransition {
        guard !layout.usesTongueSurface else { return .opacity }
        return .asymmetric(
            insertion: .move(edge: .top)
                .combined(with: .opacity)
                .animation(
                    Self.cardDeal
                        .delay(Double(index) * Self.cardStagger)
                ),
            removal: .move(edge: .bottom)
                .combined(with: .opacity)
                .animation(
                    Animation.easeIn(duration: 0.18)
                        .delay(Double(index) * Self.cardStagger * 0.5)
                )
        )
    }

    private var hoveredCardID: UUID? {
        // While a drag owns the pointer the shelf must not recompute per-card hover geometry.
        // `dragGhostCardID` also hides the dragged card, but a stale point could still lift a
        // neighbour, so the drag state wins outright.
        guard ghostCardID == nil,
            layout.mode == .expanded,
            let point = model.pointerLocation
        else { return nil }
        for (index, card) in layout.cards.enumerated() where index < layout.cardWidths.count {
            let origin = layout.cardOrigin(index)
            let rect = CGRect(
                x: origin.x,
                y: origin.y,
                width: layout.cardWidths[index],
                height: layout.cardHeight
            )
            if rect.contains(point) {
                return card.captureID
            }
        }
        return nil
    }

    private func cardView(_ card: ScreenshotShelfCard, index: Int, isHovered: Bool) -> some View {
        ScreenshotShelfCardView(
            card: card,
            cardWidth: layout.cardWidths[index],
            cardHeight: layout.cardHeight,
            imageOpacity: layout.imageOpacity,
            isHovered: isHovered,
            isDragging: ghostCardID == card.captureID,
            canMoveLeft: index > 0,
            canMoveRight: index < layout.cards.count - 1,
            onOpen: { model.perform(.edit(card.captureID)) },
            onCopy: { model.perform(.copy(card.captureID)) },
            onPin: { model.perform(.pin(card.captureID)) },
            onShareAppearance: { model.perform(.inspectMockup(card.captureID)) },
            onRemove: { model.perform(.remove(card.captureID)) },
            onMoveLeft: { model.perform(.move(card.captureID, max(0, index - 1))) },
            onMoveRight: {
                model.perform(.move(card.captureID, min(layout.cards.count - 1, index + 1)))
            },
            showsHanger: !layout.usesTongueSurface,
            railEmphasis: model.isPointerInside,
            isInteractive: ghostCardID != card.captureID
        )
        .overlay {
            if model.focusedCaptureID == card.captureID {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: 2)
                    .padding(-3)
                    .allowsHitTesting(false)
            }
        }
    }

    private func dragGesture(for card: ScreenshotShelfCard, index: Int) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(Self.coordinateSpaceName))
            .onChanged { value in
                // A native hand-off clears dragPreview but keeps the interaction
                // locked; a cancelled local drag must also stay cancelled until
                // the gesture ends or a fresh mouse-down resets the latch.
                guard model.nativeDragCardID == nil, !model.isLocalDragCancelled else { return }
                if model.dragPreview == nil {
                    NSCursor.closedHand.set()
                    let origin = layout.cardOrigin(index)
                    model.beginDrag(
                        cardID: card.captureID,
                        startIndex: index,
                        startX: origin.x,
                        startY: origin.y,
                        width: layout.cardWidths[index]
                    )
                }
                guard var drag = model.dragPreview else { return }
                drag.translation = value.translation
                model.updateDrag(drag)
            }
            .onEnded { _ in
                // The native source callback owns cleanup once a system drag
                // session started. A local release always keeps the order.
                guard model.nativeDragCardID == nil else { return }
                NSCursor.arrow.set()
                model.endDrag()
            }
    }
}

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
private struct TongueSurface: View {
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
            // Liquid Glass brings its own rim and specular highlight; a second seam light would
            // read as a drawn-on edge, so it only belongs to the clear glass. The pre-26 fallback
            // is the clear glass, so it keeps the seam.
            if showsSideSeamLight, edge != .top {
                TongueSeam(edge: edge)
                    .clipShape(shape)
                    .allowsHitTesting(false)
            }
        }
        // Flatten before casting. Without this the shadow is painted through the translucent fill
        // and leaves the dim band inside the glass that this surface exists to avoid. The idle
        // slab gets a 1 pt contact shadow; the expanded panel keeps the wide lifted one.
        .compositingGroup()
        .shadow(
            color: .black.opacity(shadow.opacity),
            radius: shadow.radius,
            x: 0,
            y: shadow.y
        )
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
/// attached, so the thin-glass path runs on a short retry ladder. On success the material is
/// reduced to its single `gaussianBlur` filter with the tint/chameleon layers hidden, which leaves
/// a plain window-server blur — the same mechanism `FogMenuLiveBackdropView` uses, reproduced here
/// so the shelf does not depend on that type. Every step is defensive: whenever a `Backdrop` layer
/// or its `gaussianBlur` filter is missing, the view settles on `.titlebar` and nothing is logged,
/// prompted, or blocked.
private final class ShelfVibrancyView: NSVisualEffectView {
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
        }
    }

    private func applyMaterialForCurrentState() {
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
        backdrop.backgroundColor = nil
        backdrop.filters = [blur]
        _ = FogMenuSetValue(blur, "inputRadius", NSNumber(value: Double(blurRadius)))
        _ = FogMenuSetValue(blur, "inputNormalizeEdges", NSNumber(value: true))
        Self.hideTintSiblings(of: backdrop)
        didApplyBlur = true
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
    private static func hideTintSiblings(of backdrop: CALayer) {
        for sibling in backdrop.superlayer?.sublayers ?? [] where sibling !== backdrop {
            if sibling.sublayers?.isEmpty ?? true {
                sibling.isHidden = true
            }
        }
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
private struct ScreenshotShelfSourceGhostView: View {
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
