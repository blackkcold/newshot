import Foundation

/// Pure decision for whether an automatic capture path may persist to history.
///
/// Explicit save actions do not consult this gate. Capture paths read the
/// current preference when the save is actually attempted, so toggling
/// auto-save while OCR or editor setup is still running is respected.
public enum HistoryAutomaticSaveDecision {
    /// Returns whether an automatic capture should be written to history.
    ///
    /// - Parameters:
    ///   - autoSaveEnabled: Current value of the history auto-save preference.
    ///   - requiresCopySuccess: Whether this capture path only saves after its
    ///     clipboard write succeeds (clipboard-only destinations).
    ///   - copySucceeded: Whether the capture's clipboard write succeeded.
    /// - Returns: `true` only when auto-save is enabled and any copy
    ///   prerequisite required by the capture path succeeded.
    public static func shouldPersist(
        autoSaveEnabled: Bool,
        requiresCopySuccess: Bool,
        copySucceeded: Bool
    ) -> Bool {
        guard autoSaveEnabled else { return false }
        return !requiresCopySuccess || copySucceeded
    }
}

/// Capacity outcome computed before a history save writes any files.
///
/// The decision is pure so a save can reject an all-protected store before
/// touching existing entries, then evict the chosen record only after the new
/// entry has been persisted successfully.
enum HistorySaveCapacityDecision: Sendable, Equatable {
    /// The new entry fits, or replaces an entry that already exists.
    case proceed
    /// The store is at its entry limit; evict this existing unprotected,
    /// non-favourite entry after the new entry is committed.
    case evict(UUID)
    /// The store is at its entry limit and every existing entry is favourite
    /// or protected.
    case storageFull(current: Int, max: Int)

    /// Decides how a save should handle the entry count limit.
    ///
    /// The incoming entry is never chosen as an eviction candidate, so a new
    /// entry with an older timestamp still survives its own save.
    ///
    /// - Parameters:
    ///   - existing: Entries persisted before the save begins.
    ///   - incomingID: Identifier of the entry being saved.
    ///   - maxEntries: Configured global entry limit.
    /// - Returns: The capacity action for the save.
    static func decide(
        existing: [UUID: HistoryEntry],
        incomingID: UUID,
        maxEntries: Int
    ) -> HistorySaveCapacityDecision {
        guard existing[incomingID] == nil, existing.count >= maxEntries else {
            return .proceed
        }
        let candidate = existing.values
            .filter { !$0.isFavourite && !$0.isProtected }
            .min { lhs, rhs in
                if lhs.timestamp != rhs.timestamp {
                    return lhs.timestamp < rhs.timestamp
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }
        guard let candidate else {
            return .storageFull(current: existing.count, max: maxEntries)
        }
        return .evict(candidate.id)
    }
}
