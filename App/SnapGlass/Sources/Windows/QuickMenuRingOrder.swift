import Combine
import CoreGraphics
import SharedKit

/// One action with its position in the full eight-action order.
struct QuickMenuOrderEntry: Identifiable, Equatable {
    /// Position in the full order, zero-based.
    let index: Int
    /// The action at this position.
    let action: FogMenuActionID

    /// Stable identity for SwiftUI lists.
    var id: FogMenuActionID { action }
}

/// A valid drop area in the order editor.
enum QuickMenuOrderTarget: Equatable {
    /// A visible slot, indexed from the top clockwise.
    case ringSlot(Int)
    /// A hidden row, indexed in the full order.
    case hiddenItem(Int)

    /// Position in the full eight-action order.
    var orderIndex: Int {
        switch self {
        case let .ringSlot(index):
            return index
        case let .hiddenItem(index):
            return index
        }
    }
}

/// The drag in progress, held only in memory until the pointer is released.
struct QuickMenuDragState: Equatable {
    /// The action being dragged.
    let action: FogMenuActionID
    /// Where the drag started.
    let origin: QuickMenuOrderTarget
    /// The order before the drag, used to recompute every preview from scratch.
    let baseOrder: [FogMenuActionID]
    /// Pointer position in the editor's coordinate space.
    var location: CGPoint
    /// The slot or row currently under the pointer.
    var target: QuickMenuOrderTarget?
    /// The order the editor renders while the drag is active.
    var previewOrder: [FogMenuActionID]
}

/// Editing state for the Quick Menu ring order.
///
/// Every drag only changes ``drag``; ``configuration`` is written exactly once
/// when the pointer is released over a valid target. Hidden items can be sorted
/// among themselves; moving an action across the visible/hidden boundary swaps
/// the two actions instead of changing ``itemCount``.
@MainActor
final class QuickMenuRingOrderModel: ObservableObject {
    /// The committed configuration; the settings card persists it through its binding.
    @Published private(set) var configuration: FogMenuConfiguration
    /// The in-memory drag preview, or `nil` when nothing is being dragged.
    @Published private(set) var drag: QuickMenuDragState?
    /// Whether at least one reorder can be undone with Command-Z.
    @Published private(set) var canUndo = false

    /// Called once after each committed change, including undo.
    ///
    /// The settings card assigns this to its configuration binding, so a drop
    /// writes the preference exactly once instead of on every drag update.
    var onConfigurationChange: ((FogMenuConfiguration) -> Void)?

    private var undoStack: [FogMenuConfiguration] = []
    private static let maximumUndoDepth = 50

    /// Creates an editor model from the settings card's working copy.
    ///
    /// - Parameter configuration: The configuration to edit; it is sanitized first.
    init(configuration: FogMenuConfiguration) {
        self.configuration = configuration.sanitized()
    }

    /// Number of actions the menu currently shows.
    var itemCount: Int { configuration.itemCount }

    /// Whether a drag is in progress.
    var isDragging: Bool { drag != nil }

    /// The action currently being dragged, if any.
    var draggedAction: FogMenuActionID? { drag?.action }

    /// The order to render: the drag preview while dragging, the committed order otherwise.
    var displayOrder: [FogMenuActionID] {
        drag?.previewOrder ?? configuration.order
    }

    /// Visible actions with their ring positions.
    var visibleEntries: [QuickMenuOrderEntry] {
        let order = displayOrder
        return (0..<min(itemCount, order.count)).map { index in
            QuickMenuOrderEntry(index: index, action: order[index])
        }
    }

    /// Hidden actions with their positions in the full order.
    var hiddenEntries: [QuickMenuOrderEntry] {
        let order = displayOrder
        let start = min(max(itemCount, 0), order.count)
        return (start..<order.count).map { index in
            QuickMenuOrderEntry(index: index, action: order[index])
        }
    }

    /// Position of an action in the committed full order, zero-based.
    ///
    /// - Parameter action: The action to locate.
    /// - Returns: Its index, or `nil` when it is not in the order.
    func orderIndex(of action: FogMenuActionID) -> Int? {
        configuration.order.firstIndex(of: action)
    }

    /// Starts a drag and captures the order it started from.
    ///
    /// - Parameters:
    ///   - action: The action being dragged.
    ///   - origin: The slot or hidden row the drag started from.
    ///   - location: Pointer position in the editor's coordinate space.
    func beginDrag(action: FogMenuActionID, origin: QuickMenuOrderTarget, location: CGPoint) {
        guard drag == nil else { return }
        let order = configuration.order
        let index = origin.orderIndex
        guard order.indices.contains(index), order[index] == action else { return }

        drag = QuickMenuDragState(
            action: action,
            origin: origin,
            baseOrder: order,
            location: location,
            target: nil,
            previewOrder: order
        )
    }

    /// Updates the in-memory preview without writing the configuration.
    ///
    /// - Parameters:
    ///   - location: Pointer position in the editor's coordinate space.
    ///   - target: The slot or row under the pointer, or `nil` outside a valid area.
    func updateDrag(location: CGPoint, target: QuickMenuOrderTarget?) {
        guard var activeDrag = drag else { return }
        activeDrag.location = location
        activeDrag.target = target
        activeDrag.previewOrder = previewOrder(for: activeDrag, target: target)
        drag = activeDrag
    }

    /// Finishes a drag, committing only a valid, changed order.
    ///
    /// - Parameter target: The slot or row under the pointer when it was released.
    /// - Returns: `true` when a new order was committed.
    @discardableResult
    func endDrag(target: QuickMenuOrderTarget?) -> Bool {
        guard let activeDrag = drag else { return false }
        let finalOrder = previewOrder(for: activeDrag, target: target)
        drag = nil
        guard finalOrder != configuration.order else { return false }
        commit(order: finalOrder)
        return true
    }

    /// Abandons the drag without writing anything.
    func cancelDrag() {
        drag = nil
    }

    /// Moves an action directly to a zero-based position in the full order.
    ///
    /// Moving within the visible ring or within the hidden list inserts and
    /// shifts. Crossing between them swaps the two actions so ``itemCount``
    /// never changes.
    ///
    /// - Parameters:
    ///   - action: The action to move.
    ///   - position: Zero-based destination in the full order.
    func move(_ action: FogMenuActionID, toPosition position: Int) {
        cancelDrag()
        let order = configuration.order
        guard order.indices.contains(position),
            let sourceIndex = order.firstIndex(of: action),
            sourceIndex != position
        else { return }

        let sourceIsVisible = sourceIndex < itemCount
        let targetIsVisible = position < itemCount
        let newOrder: [FogMenuActionID]
        if sourceIsVisible == targetIsVisible {
            let range = sourceIsVisible ? 0..<itemCount : itemCount..<order.count
            newOrder = Self.moving(from: sourceIndex, to: position, within: range, in: order)
        } else {
            newOrder = Self.swapping(from: sourceIndex, to: position, in: order)
        }
        commit(order: newOrder)
    }

    /// Restores the previous committed order, if any.
    func undo() {
        if isDragging {
            cancelDrag()
            return
        }
        guard let previous = undoStack.popLast() else { return }
        configuration = previous
        canUndo = !undoStack.isEmpty
        onConfigurationChange?(previous)
    }

    private func commit(order: [FogMenuActionID]) {
        let updated = FogMenuConfiguration(
            isEnabled: configuration.isEnabled,
            itemCount: configuration.itemCount,
            order: order
        ).sanitized()
        guard updated != configuration else { return }

        undoStack.append(configuration)
        if undoStack.count > Self.maximumUndoDepth {
            undoStack.removeFirst(undoStack.count - Self.maximumUndoDepth)
        }
        configuration = updated
        canUndo = true
        onConfigurationChange?(updated)
    }

    /// Computes a preview from the drag's original order, never from the previous preview.
    private func previewOrder(
        for activeDrag: QuickMenuDragState,
        target: QuickMenuOrderTarget?
    ) -> [FogMenuActionID] {
        guard let target else { return activeDrag.baseOrder }

        let sourceIndex = activeDrag.origin.orderIndex
        let targetIndex = target.orderIndex
        let order = activeDrag.baseOrder
        guard order.indices.contains(sourceIndex),
            order.indices.contains(targetIndex),
            sourceIndex != targetIndex
        else { return order }

        switch (activeDrag.origin, target) {
        case (.ringSlot(_), .ringSlot(_)):
            return Self.moving(
                from: sourceIndex,
                to: targetIndex,
                within: 0..<itemCount,
                in: order
            )
        case (.hiddenItem(_), .hiddenItem(_)):
            return Self.moving(
                from: sourceIndex,
                to: targetIndex,
                within: itemCount..<order.count,
                in: order
            )
        default:
            return Self.swapping(from: sourceIndex, to: targetIndex, in: order)
        }
    }

    private static func moving(
        from sourceIndex: Int,
        to targetIndex: Int,
        within range: Range<Int>,
        in order: [FogMenuActionID]
    ) -> [FogMenuActionID] {
        guard range.contains(sourceIndex), range.contains(targetIndex) else { return order }
        var result = order
        let action = result.remove(at: sourceIndex)
        result.insert(action, at: targetIndex)
        return result
    }

    private static func swapping(
        from sourceIndex: Int,
        to targetIndex: Int,
        in order: [FogMenuActionID]
    ) -> [FogMenuActionID] {
        guard order.indices.contains(sourceIndex),
            order.indices.contains(targetIndex),
            sourceIndex != targetIndex
        else { return order }
        var result = order
        result.swapAt(sourceIndex, targetIndex)
        return result
    }
}
