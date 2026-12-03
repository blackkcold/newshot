import SwiftUI

/// Resolves one arrow-key move over the identifiers of the items currently on
/// screen.
///
/// The list and the gallery share this rule so both move the same way:
/// left/right step one item, up/down step one visual row. For the list a row is
/// one item, so callers pass `columns: 1`.
///
/// - Parameters:
///   - itemIDs: Visible item identifiers in display order.
///   - currentID: Identifier of the current selection, if any.
///   - direction: Arrow key pressed by the user.
///   - columns: Number of items per gallery row; `1` for the list.
/// - Returns: The identifier to select, or `nil` when there is nothing to move
///   to or the direction is unknown.
func libraryMoveTargetID(
    in itemIDs: [String],
    from currentID: String?,
    direction: MoveCommandDirection,
    columns: Int
) -> String? {
    guard !itemIDs.isEmpty else { return nil }

    let step = max(1, columns)
    let currentIndex = currentID.flatMap { itemIDs.firstIndex(of: $0) }
    let targetIndex: Int
    switch direction {
    case .left:
        targetIndex = max(0, (currentIndex ?? 0) - 1)
    case .right:
        targetIndex = min(itemIDs.count - 1, (currentIndex ?? -1) + 1)
    case .up:
        targetIndex = max(0, (currentIndex ?? step) - step)
    case .down:
        targetIndex = min(itemIDs.count - 1, (currentIndex ?? -step) + step)
    @unknown default:
        return nil
    }
    return itemIDs[targetIndex]
}
