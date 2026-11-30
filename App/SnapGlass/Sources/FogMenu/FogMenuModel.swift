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
    /// Geometry, fade, and durations in use for this presentation.
    let style: FogMenuVisualStyle
    /// Resolved animation and surface decisions for this presentation.
    let effects: FogMenuResolvedEffects
    /// Locale injected into the SwiftUI tree so in-view literals localize.
    let locale: Locale

    /// Creates a model for one presentation.
    ///
    /// - Parameters:
    ///   - items: Items in ring order; unavailable items keep their slot.
    ///   - style: Visual tokens, already fitted to the display.
    ///   - effects: Accessibility-resolved animation and surface decisions.
    ///   - locale: Locale for in-view localization.
    init(
        items: [FogMenuItem],
        style: FogMenuVisualStyle,
        effects: FogMenuResolvedEffects,
        locale: Locale
    ) {
        self.items = items
        self.style = style
        self.effects = effects
        self.locale = locale
        self.highlightedIndex = nil
        self.isPresented = false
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
        setHighlight(
            FogMenuLayout.highlightedIndex(
                at: point,
                center: panelCenter,
                count: items.count,
                style: style
            )
        )
    }
}
