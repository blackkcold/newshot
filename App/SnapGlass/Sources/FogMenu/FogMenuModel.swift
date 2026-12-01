import Foundation
import SharedKit
import SwiftUI

/// Presentation state for one open fog quick menu.
///
/// The controller builds a fresh model for every presentation and throws it
/// away after the panel is ordered out, so nothing survives between openings:
/// no stale highlight, no leftover animation state. The model owns no business
/// logic — it maps pointer positions to a slot index and nothing else.
@MainActor
final class FogMenuModel: ObservableObject {
    /// One item per visible action, in configuration order.
    @Published var items: [FogMenuItem]
    /// Index of the pointed-at slot, or `nil` inside the dead zone.
    @Published var highlightedIndex: Int?
    /// Drives the open/close appearance; set by the panel.
    @Published var isPresented: Bool
    /// Whether the live desktop blur is requested for this presentation.
    ///
    /// The panel attempts the private backdrop when this is true. If the OS does
    /// not expose a strippable layer, the panel falls back to ``material`` and
    /// raises ``isUsingSystemMaterialFallback``.
    let usesLiveBlur: Bool
    /// Geometry, fade, and durations in use for this presentation.
    let style: FogMenuVisualStyle
    /// Resolved animation and surface decisions for this presentation.
    let effects: FogMenuResolvedEffects
    /// The system material used when the live blur is off or unavailable.
    let material: FogMenuMaterial
    /// Radius passed to the live blur, in points.
    let blurRadius: CGFloat
    /// Locale injected into the SwiftUI tree so in-view literals localize.
    let locale: Locale
    /// Whether the live backdrop is unavailable and the material is in use.
    ///
    /// Set by the panel when the private layer tree cannot be stripped, so the
    /// view can show a passive "system material" state. It is never a modal or a
    /// toast, and it stays `false` while the live blur is on its way or already
    /// shown.
    @Published var isUsingSystemMaterialFallback: Bool

    /// Creates a model for one presentation.
    ///
    /// - Parameters:
    ///   - items: Items in ring order; unavailable items keep their slot.
    ///   - style: Visual tokens, already fitted to the display.
    ///   - effects: Accessibility-resolved animation and surface decisions.
    ///   - locale: Locale for in-view localization.
    ///   - material: The stored system material for the fallback.
    ///   - blurRadius: Live-blur radius for this presentation, in points.
    ///   - usesLiveBlur: Whether the live desktop blur was requested.
    init(
        items: [FogMenuItem],
        style: FogMenuVisualStyle,
        effects: FogMenuResolvedEffects,
        locale: Locale,
        material: FogMenuMaterial,
        blurRadius: CGFloat = FogMenuPreferences.defaultBlurRadius,
        usesLiveBlur: Bool = false
    ) {
        self.items = items
        self.style = style
        self.effects = effects
        self.material = material
        self.blurRadius = blurRadius
        self.usesLiveBlur = usesLiveBlur
        self.locale = locale
        self.highlightedIndex = nil
        self.isPresented = false
        self.isUsingSystemMaterialFallback = false
    }

    /// The item under the pointer, if the index is still valid.
    var highlightedItem: FogMenuItem? {
        guard let index = highlightedIndex, items.indices.contains(index) else { return nil }
        return items[index]
    }

    /// Panel-local center, shared by geometry and the center label.
    var panelCenter: CGPoint {
        CGPoint(x: style.panelDiameter / 2, y: style.panelDiameter / 2)
    }

    /// Slot centers and hit frames for the current item count.
    var slots: [FogMenuSlot] {
        FogMenuLayout.slots(count: items.count, style: style)
    }

    /// Selects a slot, rejecting out-of-range indices.
    ///
    /// The guard matters after the item list changes: a stale index must never
    /// index into the new array.
    ///
    /// - Parameter index: Slot index, or `nil` to clear the highlight.
    func setHighlight(_ index: Int?) {
        let resolved = index.flatMap { items.indices.contains($0) ? $0 : nil }
        guard highlightedIndex != resolved else { return }
        highlightedIndex = resolved
    }

    /// Resolves the slot at a panel-local point without changing the highlight.
    ///
    /// Hover and click share this function, so a click can never act on a
    /// highlight that no longer matches the pointer. The dead zone, the outer
    /// activation radius, and the nearest-angle rule all live in one place.
    ///
    /// - Parameter point: Pointer position in panel-local coordinates (origin top-left, y down).
    /// - Returns: The nearest slot index, or `nil` inside the dead zone / outside the ring.
    func slotIndex(at point: CGPoint) -> Int? {
        FogMenuLayout.highlightedIndex(
            at: point,
            center: panelCenter,
            count: items.count,
            style: style
        )
    }

    /// Maps a panel-local pointer position to the nearest slot.
    ///
    /// - Parameters:
    ///   - point: Pointer position in panel-local coordinates (origin top-left, y down).
    ///   - armed: `false` until the pointer has moved far enough after opening.
    func highlight(at point: CGPoint, armed: Bool) {
        guard armed else {
            setHighlight(nil)
            return
        }
        setHighlight(slotIndex(at: point))
    }
}
