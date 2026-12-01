import SharedKit
import SwiftUI

/// One icon on the fog ring.
///
/// The icon has no border and no backing plate in the normal presentation: the
/// glow and the scale are the only highlight, and the center label names the
/// action. At high contrast a thin focus ring is added so "pointed at" survives
/// the stronger scrim. An unavailable action stays in its slot and dims;
/// pointing at it still shows a lighter focus halo and the center label names
/// the reason. Confirming it reports to the controller, which keeps the menu
/// open and announces why it cannot run.
///
/// The button exposes the platform disabled state for unavailable actions, so
/// assistive technology reads the reason and cannot activate them.
///
/// The button exists for keyboard and accessibility activation of runnable
/// actions. Mouse clicks are resolved by the pointer layer in `FogMenuView`, so
/// VoiceOver's `AXPress` never depends on the pointer arming state.
struct FogMenuItemView: View {
    /// The action and its resolved availability.
    let item: FogMenuItem
    /// Whether this slot is pointed at or selected with the keyboard.
    let isFocused: Bool
    /// Whether any slot is pointed at, so the others dim.
    let hasHighlight: Bool
    /// Visual tokens for this presentation.
    let style: FogMenuVisualStyle
    /// Resolved animation decisions for this presentation.
    let effects: FogMenuResolvedEffects
    /// Readable icon color for the current surface.
    let foregroundColor: Color
    /// Halo color for the current surface.
    let glowColor: Color
    /// Called when an available icon is activated by keyboard or VoiceOver.
    let onSelect: () -> Void

    var body: some View {
        Button(action: confirm) {
            icon
        }
        .buttonStyle(.plain)
        .disabled(!item.isAvailable)
        .frame(width: style.hitSize, height: style.hitSize)
        .contentShape(Circle())
        .animation(.easeOut(duration: effects.hoverDuration), value: isFocused)
        .animation(.easeOut(duration: effects.hoverDuration), value: hasHighlight)
        .accessibilityLabel(Text(LocalizedStringKey(item.action.localizationKey)))
        .accessibilityValue(accessibilityValue)
        .accessibilityHint(accessibilityHint)
    }

    /// Runs the action.
    ///
    /// The controller still verifies availability because the pointer layer and
    /// the keyboard path reach it directly; an unavailable action is announced,
    /// never executed.
    private func confirm() {
        onSelect()
    }

    /// The icon, its soft halo, and the state-dependent opacity/saturation.
    ///
    /// High contrast keeps the same geometry but makes the halo stronger and
    /// crisper and adds a thin focus ring, so "pointed at" survives a darker
    /// scrim without turning the icon into a button plate.
    private var icon: some View {
        ZStack {
            if isFocused {
                Circle()
                    .fill(glowColor.opacity(haloOpacity))
                    .frame(width: style.itemSize * haloDiameterScale, height: style.itemSize * haloDiameterScale)
                    .blur(radius: haloBlurRadius)
            }

            if isFocused && effects.isHighContrast {
                Circle()
                    .stroke(glowColor.opacity(item.isAvailable ? 0.65 : 0.40), lineWidth: 1.5)
                    .frame(width: style.itemSize * 1.15, height: style.itemSize * 1.15)
            }

            Image(systemName: item.action.systemImageName)
                .font(.system(size: style.iconPointSize, weight: .medium))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(foregroundColor)
                .opacity(iconOpacity)
                .saturation(iconSaturation)
                .scaleEffect(iconScale)
        }
        .frame(width: style.hitSize, height: style.hitSize)
    }

    /// Halo strength: the usable action gets the full halo, the unavailable one
    /// keeps a fainter ring so "pointed at" never reads as "ready to run".
    private var haloOpacity: Double {
        if !item.isAvailable { return effects.isHighContrast ? 0.16 : 0.10 }
        return effects.isHighContrast ? 0.28 : 0.18
    }

    /// Halo size relative to the icon; high contrast tightens it around the glyph.
    private var haloDiameterScale: CGFloat {
        effects.isHighContrast ? 1.30 : 1.45
    }

    /// Halo softness; high contrast keeps a harder edge.
    private var haloBlurRadius: CGFloat {
        effects.isHighContrast ? 4 : 10
    }

    /// Opacity for the focused, dimmed, resting, and unavailable states.
    ///
    /// A focused unavailable item rises to `dimOpacity` — brighter than its
    /// resting `unavailableOpacity`, never as bright as a runnable icon.
    /// High contrast raises every floor without changing which state is brightest.
    private var iconOpacity: Double {
        if !item.isAvailable {
            let resting = effects.isHighContrast ? max(style.unavailableOpacity, 0.45) : style.unavailableOpacity
            return isFocused ? max(resting, style.dimOpacity) : resting
        }
        if isFocused { return 1 }
        if effects.isHighContrast {
            return hasHighlight ? max(style.dimOpacity, 0.62) : max(style.restOpacity, 0.96)
        }
        return hasHighlight ? style.dimOpacity : style.restOpacity
    }

    /// Saturation drops for unavailable icons and for the non-highlighted rest.
    ///
    /// High contrast keeps most of the color so dimming never becomes the only
    /// signal, and the unavailable state stays visibly less saturated.
    private var iconSaturation: Double {
        if !item.isAvailable {
            return effects.isHighContrast ? 0.5 : (isFocused ? 0.45 : 0.2)
        }
        if isFocused { return 1 }
        if effects.isHighContrast { return hasHighlight ? 0.85 : 1 }
        return hasHighlight ? 0.25 : 1
    }

    /// Highlight scale; always `1` when motion is reduced or the action cannot run.
    private var iconScale: CGFloat {
        isFocused && item.isAvailable ? effects.highlightScale : 1
    }

    /// VoiceOver value: the unavailable reason, or an empty value when usable.
    private var accessibilityValue: Text {
        guard let reason = item.unavailableReason else { return Text(verbatim: "") }
        return Text(LocalizedStringKey(reason.localizationKey))
    }

    /// VoiceOver hint: only a runnable action promises that Return runs it.
    private var accessibilityHint: Text {
        item.isAvailable ? Text("Press Return to run") : Text(verbatim: "")
    }
}
