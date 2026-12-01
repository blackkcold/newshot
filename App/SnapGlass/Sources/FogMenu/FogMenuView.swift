import SharedKit
import SwiftUI

/// The radial fog menu content.
///
/// Layout contract: this view is a square of `model.style.panelDiameter` and
/// uses panel-local coordinates — origin at the top-left, `y` growing downwards,
/// slot 0 at the top. The panel positions the window in AppKit coordinates; this
/// view never sees that space.
///
/// The view is pure presentation. It reports a confirmed slot through
/// `onSelect` and a cancel click through `onDismiss`, and owns only the
/// "pointer has moved far enough to arm" state. Hover and click are resolved by
/// the same layout function, so the highlight and the click always agree.
///
/// The translucent surface is not drawn here: it is a system material at the
/// panel's root layer, so it appears immediately instead of fading and scaling
/// with this view's content. Only the reduced-transparency opaque disc lives in
/// this tree.
struct FogMenuView: View {
    /// Presentation state for this opening.
    @ObservedObject var model: FogMenuModel
    /// Called with the slot index the user confirmed.
    let onSelect: (Int) -> Void
    /// Called when the click cancels instead of selecting a slot.
    let onDismiss: () -> Void

    /// `false` until the pointer has moved more than four points after opening.
    @State private var isPointerArmed = false
    /// Pointer position of the first hover event, in panel-local coordinates.
    @State private var armingOrigin: CGPoint?

    /// The four-point arming threshold, squared for a cheap comparison.
    private static let armingDistanceSquared: CGFloat = 4 * 4

    var body: some View {
        let slots = model.slots

        ZStack {
            opaqueSurface

            ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
                if index < slots.count {
                    FogMenuItemView(
                        item: item,
                        isFocused: model.highlightedIndex == index,
                        hasHighlight: model.highlightedIndex != nil,
                        style: model.style,
                        effects: model.effects,
                        foregroundColor: foregroundColor,
                        glowColor: glowColor,
                        onSelect: { onSelect(index) }
                    )
                    .position(x: slots[index].center.x, y: slots[index].center.y)
                }
            }

            centerLabel
            systemMaterialNotice
        }
        .frame(width: model.style.panelDiameter, height: model.style.panelDiameter)
        .overlay { pointerLayer }
        .opacity(model.isPresented ? 1 : 0)
        .scaleEffect(model.isPresented ? 1 : closedScale)
        .animation(presentationAnimation, value: model.isPresented)
        .environment(\.locale, model.locale)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Quick Menu"))
    }

    // MARK: - Surface

    /// The opaque disc used when the system material is unavailable.
    ///
    /// The translucent surface itself is built by `FogMenuPanel` at the window
    /// root, outside this view's presentation animation. When reduced
    /// transparency asks for an opaque surface, the panel hides that material
    /// and this disc supplies the background instead, so contrast never depends
    /// on a blur that accessibility settings turned off.
    @ViewBuilder
    private var opaqueSurface: some View {
        if !model.effects.usesTranslucentSurface {
            Circle()
                .fill(Color(nsColor: .windowBackgroundColor))
                .mask(narrowFadeMask)
                .frame(width: model.style.panelDiameter, height: model.style.panelDiameter)
                .allowsHitTesting(false)
        }
    }

    /// Four-percent feather used by the opaque fallback.
    private var narrowFadeMask: some View {
        RadialGradient(
            gradient: Gradient(stops: [
                .init(color: .black, location: 0),
                .init(color: .black, location: 0.96),
                .init(color: .clear, location: 1),
            ]),
            center: .center,
            startRadius: 0,
            endRadius: model.style.panelDiameter / 2
        )
    }

    /// Icon and label color that stays readable on the current surface.
    ///
    /// The live backdrop cannot report a luminance without capturing pixels, so
    /// the material rule stays: the HUD material is dark by contract and keeps
    /// white, while `underWindowBackground` follows the system appearance and
    /// needs the semantic label color. The opaque fallback uses that same color.
    private var foregroundColor: Color {
        guard model.effects.usesTranslucentSurface else { return Color(nsColor: .labelColor) }
        return model.material == .hudWindow ? .white : Color(nsColor: .labelColor)
    }

    /// Highlight halo color; mirrors the icon so it is visible on both surfaces.
    private var glowColor: Color {
        foregroundColor
    }

    // MARK: - Center label

    /// The name of the pointed-at action, plus its reason when unavailable.
    @ViewBuilder
    private var centerLabel: some View {
        if let item = model.highlightedItem {
            VStack(spacing: 3) {
                Text(LocalizedStringKey(item.action.localizationKey))
                    .font(.system(size: model.style.labelFontSize, weight: .semibold))
                    .foregroundStyle(foregroundColor)
                    .lineLimit(1)

                if let reason = item.unavailableReason {
                    Text(LocalizedStringKey(reason.localizationKey))
                        .font(.system(size: max(10, model.style.labelFontSize - 2)))
                        .foregroundStyle(
                            foregroundColor.opacity(model.effects.isHighContrast ? 1 : 0.85)
                        )
                        .lineLimit(3)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(width: model.style.labelMaxWidth)
            .position(x: model.panelCenter.x, y: model.panelCenter.y)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    // MARK: - Blur fallback

    /// Passive notice shown while the desktop blur is unavailable.
    ///
    /// It sits inside the center dead zone, so it cannot compete with a ring
    /// item, and it is plain text on the same surface as the labels: no modal,
    /// no toast, nothing that interrupts a fast open/close. Missing permission,
    /// self-exclusion, and capture failures share one line that carries no
    /// window, application, or screen content.
    @ViewBuilder
    private var systemMaterialNotice: some View {
        if model.isUsingSystemMaterialFallback {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Image(systemName: "info.circle")
                    .font(.system(size: max(10, model.style.labelFontSize - 2)))
                Text("Blur unavailable. Using the system material.")
                    .font(.system(size: max(10, model.style.labelFontSize - 2)))
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
            }
            .foregroundStyle(foregroundColor.opacity(model.effects.isHighContrast ? 1 : 0.85))
            .frame(width: model.style.labelMaxWidth)
            .position(
                x: model.panelCenter.x,
                y: model.panelCenter.y + model.style.deadZoneRadius * 0.74
            )
            .allowsHitTesting(false)
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: - Pointer

    /// Transparent full-panel layer that owns pointer input.
    ///
    /// It sits above the icons on purpose. Mouse input is resolved from the
    /// click position with the same geometry as hover, so a click can neither
    /// dismiss while the center label names a slot nor run a highlight that has
    /// gone stale. The icon buttons stay in the accessibility tree: VoiceOver's
    /// `AXPress` goes straight to the button and never passes this layer, so the
    /// four-point arming rule cannot block an assistive selection.
    private var pointerLayer: some View {
        Color.clear
            .contentShape(Rectangle())
            .onContinuousHover(coordinateSpace: .local) { phase in
                switch phase {
                case .active(let point):
                    handleHover(at: point)
                case .ended:
                    model.setHighlight(nil)
                }
            }
            .gesture(
                SpatialTapGesture(coordinateSpace: .local)
                    .onEnded { value in handleClick(at: value.location) }
            )
            .accessibilityHidden(true)
    }

    /// Resolves a click at its actual position, never from the stored highlight.
    ///
    /// A click before the four-point arming threshold, inside the center dead
    /// zone, or outside the activation ring only closes the menu. Resolving
    /// here keeps the click and the highlight on one geometry: whatever the
    /// center label names at that point is what the click does.
    ///
    /// - Parameter point: Click position in panel-local coordinates.
    private func handleClick(at point: CGPoint) {
        guard isPointerArmed, let index = model.slotIndex(at: point) else {
            onDismiss()
            return
        }
        onSelect(index)
    }

    /// Arms the pointer after four points of movement, then resolves the slot.
    ///
    /// Arming exists because the panel is clamped into the screen: without it a
    /// pointer that happens to land on an icon at the clamped position would
    /// highlight and activate something the user never aimed at. Until the
    /// threshold is crossed nothing is highlighted, and a click only dismisses.
    ///
    /// - Parameter point: Hover position in panel-local coordinates.
    private func handleHover(at point: CGPoint) {
        guard isPointerArmed else {
            guard let origin = armingOrigin else {
                armingOrigin = point
                model.setHighlight(nil)
                return
            }
            let deltaX = point.x - origin.x
            let deltaY = point.y - origin.y
            guard deltaX * deltaX + deltaY * deltaY > Self.armingDistanceSquared else {
                model.setHighlight(nil)
                return
            }
            isPointerArmed = true
            model.highlight(at: point, armed: true)
            return
        }
        model.highlight(at: point, armed: true)
    }

    // MARK: - Presentation

    /// Scale the panel shrinks to while closing; no scaling when motion is reduced.
    private var closedScale: CGFloat {
        model.effects.openDuration > 0 ? 0.94 : 1
    }

    /// Open or close animation, resolved once by the controller.
    private var presentationAnimation: Animation {
        let duration = model.isPresented ? model.effects.openDuration : model.effects.closeDuration
        return .easeOut(duration: duration)
    }
}
