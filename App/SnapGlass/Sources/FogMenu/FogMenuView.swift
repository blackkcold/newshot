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
/// `onSelect` and an empty-space click through `onDismiss`, and owns only the
/// "pointer has moved far enough to arm" state.
struct FogMenuView: View {
    /// Presentation state for this opening.
    @ObservedObject var model: FogMenuModel
    /// Called with the slot index when the user confirms an available icon.
    let onSelect: (Int) -> Void
    /// Called when the user clicks empty space.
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
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(perform: onDismiss)

            surfaceLayer

            ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
                if index < slots.count {
                    FogMenuItemView(
                        item: item,
                        isHighlighted: model.highlightedIndex == index && item.isAvailable,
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
        }
        .frame(width: model.style.panelDiameter, height: model.style.panelDiameter)
        .opacity(model.isPresented ? 1 : 0)
        .scaleEffect(model.isPresented ? 1 : closedScale)
        .animation(presentationAnimation, value: model.isPresented)
        .onContinuousHover(coordinateSpace: .local) { phase in
            switch phase {
            case .active(let point):
                handleHover(at: point)
            case .ended:
                model.setHighlight(nil)
            }
        }
        .environment(\.locale, model.locale)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Quick Menu"))
    }

    // MARK: - Surface

    /// The fog patch: system blur with a wide radial fade, or an opaque disc.
    @ViewBuilder
    private var surfaceLayer: some View {
        ZStack {
            if model.effects.usesTranslucentSurface {
                FogMenuBackdropView(
                    diameter: model.style.panelDiameter,
                    fadeStart: model.style.surfaceFadeStart,
                    fadeEnd: model.style.surfaceFadeEnd
                )
            } else {
                Circle()
                    .fill(Color(nsColor: .windowBackgroundColor))
                    .mask(narrowFadeMask)
            }

            // Center darkening keeps icon contrast stable over any wallpaper and
            // fades out with the same wide ramp, so it never draws an edge.
            Circle()
                .fill(Color.black.opacity(model.style.centerTintOpacity))
                .mask(wideFadeMask)
        }
        .frame(width: model.style.panelDiameter, height: model.style.panelDiameter)
        .allowsHitTesting(false)
    }

    /// Wide fade used by the fog and its center tint.
    private var wideFadeMask: some View {
        RadialGradient(
            gradient: Gradient(stops: [
                .init(color: .black, location: 0),
                .init(color: .black, location: model.style.surfaceFadeStart),
                .init(color: .clear, location: 1),
            ]),
            center: .center,
            startRadius: 0,
            endRadius: model.style.panelDiameter / 2
        )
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

    /// Icon and label color that stays readable on either surface.
    private var foregroundColor: Color {
        model.effects.usesTranslucentSurface ? .white : Color(nsColor: .labelColor)
    }

    /// Highlight halo color; mirrors the icon so it is visible on both surfaces.
    private var glowColor: Color {
        model.effects.usesTranslucentSurface ? .white : Color(nsColor: .labelColor)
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
                        .font(.system(size: max(9, model.style.labelFontSize - 2)))
                        .foregroundStyle(foregroundColor.opacity(0.85))
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(width: model.style.labelMaxWidth)
            .position(x: model.panelCenter.x, y: model.panelCenter.y)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    // MARK: - Pointer

    /// Arms the pointer after four points of movement, then resolves the slot.
    ///
    /// Arming exists because the panel is clamped into the screen: without it a
    /// pointer that happens to land on an icon at the clamped position would
    /// highlight and select something the user never aimed at.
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
