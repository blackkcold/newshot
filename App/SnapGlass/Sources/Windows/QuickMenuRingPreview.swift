import CoreGraphics
import SharedKit
import SwiftUI

/// The settings-card summary: a compact ring plus the entry point into the editor.
///
/// One button wraps the drawing so the whole ring is a single, large target and
/// VoiceOver announces one "edit order" control instead of eight decorative icons.
struct QuickMenuOrderSummary: View {
    /// The current configuration.
    let configuration: FogMenuConfiguration
    /// The ring-size choice, used to scale the preview.
    let size: FogMenuSize
    /// Called when the ring is clicked.
    let onEdit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: onEdit) {
                QuickMenuRingPreview(configuration: configuration, size: size)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Edit Quick Menu Order"))
            .help(Text("Edit Quick Menu Order"))

            PreferencesCardCaption(text: "Click the ring to edit the order.")

            if hiddenCount > 0 {
                Text("Hidden actions: \(hiddenCount)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var hiddenCount: Int {
        max(0, configuration.order.count - configuration.itemCount)
    }
}

/// Compact, non-interactive ring preview shown in the Quick Menu settings card.
///
/// It uses the same slot order and angles as the real menu: slot number 1 is at
/// the top and numbers increase clockwise. The whole preview is decorative; the
/// card wraps it in one button so VoiceOver reads a single "edit order" control.
struct QuickMenuRingPreview: View {
    /// The current configuration, including visible count and order.
    let configuration: FogMenuConfiguration
    /// The ring-size choice, used to scale the preview.
    let size: FogMenuSize

    var body: some View {
        GeometryReader { proxy in
            let side = max(1, min(proxy.size.width, proxy.size.height))
            let geometry = QuickMenuRingGeometry(
                diameter: side,
                itemCount: configuration.itemCount,
                size: size
            )
            let actions = configuration.visibleActions

            ZStack {
                Circle()
                    .fill(Color.primary.opacity(0.04))
                    .frame(width: side * 0.94, height: side * 0.94)

                ForEach(Array(actions.enumerated()), id: \.element) { index, action in
                    if geometry.slots.indices.contains(index) {
                        QuickMenuRingItemLabel(
                            action: action,
                            position: index + 1,
                            itemSize: geometry.style.itemSize,
                            iconPointSize: geometry.style.iconPointSize
                        )
                        .position(geometry.slots[index].center)
                    }
                }

                Image(systemName: "pencil.circle.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.secondary)
                    .padding(4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(height: 150)
        .accessibilityHidden(true)
    }
}

/// The icon and slot number used by both the preview and the editor.
struct QuickMenuRingItemLabel: View {
    /// The action to draw.
    let action: FogMenuActionID
    /// One-based ring position.
    let position: Int
    /// Visual diameter of the icon plate.
    let itemSize: CGFloat
    /// SF Symbol point size.
    let iconPointSize: CGFloat
    /// Whether the source is being dragged and should fade.
    var dimmed = false

    var body: some View {
        let badgeSize = max(13, itemSize * 0.34)
        let badgeFontSize = max(8, badgeSize * 0.56)

        ZStack(alignment: .topTrailing) {
            Image(systemName: action.systemImageName)
                .font(.system(size: iconPointSize, weight: .medium))
                .foregroundStyle(Color.accentColor)
                .frame(width: itemSize, height: itemSize)
                .background(Circle().fill(Color.accentColor.opacity(0.12)))

            Text(verbatim: "\(position)")
                .font(.system(size: badgeFontSize, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: badgeSize, height: badgeSize)
                .background(Circle().fill(Color.accentColor))
                .offset(x: badgeSize * 0.22, y: -badgeSize * 0.22)
        }
        .opacity(dimmed ? 0.35 : 1)
        .accessibilityHidden(true)
    }
}
