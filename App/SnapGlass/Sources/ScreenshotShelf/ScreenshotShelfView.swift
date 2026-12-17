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
    /// Honor the system's motion preference for the badge's appearance.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
    /// The content is at most 50×12 and must stay inside the 56×14 handle window. When the
    /// count badge is hidden, the remaining rail centers in that window, so the shelf keeps
    /// its visual center without changing the frame or the hit area.
    private var railCollapsedView: some View {
        ScreenshotShelfHandleContent(
            showsCountBadge: layout.showsCountBadge,
            isPointerInside: model.isPointerInside,
            count: layout.cards.count,
            reduceMotion: reduceMotion
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { model.perform(.expand) }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(Text("Screenshot Shelf"))
        .accessibilityValue(Text("\(layout.cards.count)"))
        .accessibilityAction { model.perform(.expand) }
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
            if LiftWorkspace.shared.hasContent {
                Button {
                    _ = LiftWorkspace.shared.showCurrent()
                } label: {
                    Label("Current Lift", systemImage: "rectangle.portrait.and.arrow.right")
                }
                Divider()
            }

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
        // Only the Menu Bar surface consumes a scene; building one for the glass would allocate
        // a wallpaper snapshot mask that nothing reads.
        let scene: SurfaceScene? =
            layout.surfacePlan.engine == .menuBar
            ? ScreenshotShelfSurfaceScene.scene(
                layout: layout,
                wallpaper: model.wallpaper,
                scale: 2,
                colorScheme: resolvedColorScheme == .dark ? .dark : .light,
                isShowcase: ShowcaseMode.isEnabled
            )
            : nil
        return TongueSurface(
            tongue: layout.surfaceShape,
            edge: layout.anchor.edge,
            isActive: model.isPointerInside,
            material: layout.material,
            engine: layout.surfacePlan.engine,
            // The idle slab keeps its contact shadow; the expanded panel keeps the wide lifted
            // one. Menu Bar resolves to no shadow, and so does the user's switch.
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
        if LiftWorkspace.shared.hasContent {
            Button {
                _ = LiftWorkspace.shared.showCurrent()
            } label: {
                Label("Current Lift", systemImage: "rectangle.portrait.and.arrow.right")
            }
            Divider()
        }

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
            isInteractive: ghostCardID != card.captureID,
            onLift: { model.perform(.lift(card.captureID)) }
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
