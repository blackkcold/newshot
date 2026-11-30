import SharedKit
import SwiftUI

/// One icon on the fog ring.
///
/// The icon has no border and no backing plate: the glow and the scale are the
/// only highlight, and the center label names the action. An unavailable action
/// stays in its slot and dims; confirming it reports to the controller, which
/// keeps the menu open and announces why the action cannot run.
struct FogMenuItemView: View {
    /// The action and its resolved availability.
    let item: FogMenuItem
    /// Whether this item is the pointed-at available action.
    let isHighlighted: Bool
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
    /// Called when an available icon is clicked.
    let onSelect: () -> Void

    var body: some View {
        Button(action: confirm) {
            icon
        }
        .buttonStyle(.plain)
        .frame(width: style.hitSize, height: style.hitSize)
        .contentShape(Circle())
        .animation(.easeOut(duration: effects.hoverDuration), value: isHighlighted)
        .animation(.easeOut(duration: effects.hoverDuration), value: hasHighlight)
        .accessibilityLabel(Text(LocalizedStringKey(item.action.localizationKey)))
        .accessibilityValue(accessibilityValue)
        .accessibilityHint(Text("Press Return to run"))
    }

    /// Runs the action, or asks the controller to explain why it cannot.
    ///
    /// The controller decides availability: an unavailable slot keeps the menu
    /// open, moves the highlight to itself, and announces the reason.
    private func confirm() {
        onSelect()
    }

    /// The icon, its soft halo, and the state-dependent opacity/saturation.
    private var icon: some View {
        ZStack {
            if isHighlighted {
                Circle()
                    .fill(glowColor.opacity(0.18))
                    .frame(width: style.itemSize * 1.45, height: style.itemSize * 1.45)
                    .blur(radius: 10)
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

    /// Opacity for the four states: unavailable, highlighted, dimmed, resting.
    private var iconOpacity: Double {
        if !item.isAvailable { return style.unavailableOpacity }
        if isHighlighted { return 1 }
        return hasHighlight ? style.dimOpacity : style.restOpacity
    }

    /// Saturation drops for unavailable icons and for the non-highlighted rest.
    private var iconSaturation: Double {
        if !item.isAvailable { return 0.2 }
        if isHighlighted { return 1 }
        return hasHighlight ? 0.25 : 1
    }

    /// Highlight scale; always `1` when motion is reduced.
    private var iconScale: CGFloat {
        isHighlighted ? effects.highlightScale : 1
    }

    /// VoiceOver value: the unavailable reason, or an empty value when usable.
    private var accessibilityValue: Text {
        guard let reason = item.unavailableReason else { return Text(verbatim: "") }
        return Text(LocalizedStringKey(reason.localizationKey))
    }
}
