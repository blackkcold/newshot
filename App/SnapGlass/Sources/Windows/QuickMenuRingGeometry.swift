import CoreGraphics
import SharedKit

/// Ring geometry shared by the compact preview and the spacious editor.
///
/// Slot positions come from ``FogMenuLayout/slots(count:style:)``, so slot 0 is
/// at the top and positions increase clockwise exactly as they do in the real
/// menu. Only the visual radii are adapted to the available square; the angles
/// are never changed.
struct QuickMenuRingGeometry {
    /// Side length of the square stage.
    let diameter: CGFloat
    /// Visual tokens derived for this stage.
    let style: FogMenuVisualStyle
    /// Ring slots in index order.
    let slots: [FogMenuSlot]

    /// Builds geometry for a stage of `diameter` points.
    ///
    /// - Parameters:
    ///   - diameter: Side length of the square stage in points.
    ///   - itemCount: Number of visible actions.
    ///   - size: The user's ring-size choice, used to scale the preview.
    init(diameter: CGFloat, itemCount: Int, size: FogMenuSize) {
        let safeDiameter = diameter.isFinite ? max(diameter, 1) : 1
        let sizeScale = size.scale.isFinite && size.scale > 0 ? size.scale : 1
        let padding = max(8, safeDiameter * 0.06)
        let maximumOuter = max(1, safeDiameter / 2 - padding)

        var itemSize = min(max(safeDiameter * 0.17, 20), 56) * sizeScale
        var ringRadius = safeDiameter * 0.30 * sizeScale
        let outerRadius = ringRadius + itemSize / 2
        if outerRadius > maximumOuter {
            let fit = maximumOuter / outerRadius
            itemSize *= fit
            ringRadius *= fit
        }

        let visualStyle = FogMenuVisualStyle(
            panelDiameter: safeDiameter,
            ringRadius: ringRadius,
            itemSize: itemSize,
            hitSize: max(44, itemSize * 1.28),
            iconPointSize: max(11, itemSize * 0.45),
            deadZoneRadius: max(8, ringRadius * 0.48),
            outerActivationRadius: ringRadius + max(itemSize * 0.8, 12)
        )
        self.diameter = safeDiameter
        self.style = visualStyle
        self.slots = FogMenuLayout.slots(count: itemCount, style: visualStyle)
    }

    /// Center of the square stage in its own coordinates.
    var center: CGPoint {
        CGPoint(x: diameter / 2, y: diameter / 2)
    }
}
