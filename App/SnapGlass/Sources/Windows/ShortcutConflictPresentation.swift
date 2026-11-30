import SharedKit
import SwiftUI

/// Shared visual language for shortcut conflicts.
///
/// The onboarding guide and Settings both need the same badge, color, and
/// explanation; keeping one copy prevents the two surfaces from drifting apart
/// as the detection sources change.
enum ShortcutConflictPresentation {
    /// The small status icon shown beside a shortcut recorder.
    struct Badge {
        /// SF Symbol for the conflict state.
        let symbol: String
        /// Warning color shared by icon and text.
        let tint: Color
        /// Localization key naming the conflict.
        let labelKey: String
    }

    /// The explanation shown under the affected row.
    struct Message {
        /// Already-localized sentence, including the conflicting action name.
        let text: String
        /// Warning color shared by icon and text.
        let tint: Color
    }

    /// Resolves the badge for a conflict, or `nil` when the shortcut is usable.
    ///
    /// `ShortcutConflict.none` and `Optional.none` share a name, so the optional
    /// is unwrapped before switching; otherwise `.none` would bind to the
    /// optional case and hide real conflicts.
    ///
    /// - Parameter conflict: The detected conflict.
    /// - Returns: The badge to draw, if any.
    static func badge(for conflict: ShortcutConflict?) -> Badge? {
        guard let conflict else { return nil }
        switch conflict {
        case .none, .unknown:
            return nil
        case .duplicateInApp:
            return Badge(
                symbol: "exclamationmark.triangle.fill",
                tint: .orange,
                labelKey: "Duplicate shortcut"
            )
        case .systemReserved:
            return Badge(
                symbol: "exclamationmark.triangle.fill",
                tint: .orange,
                labelKey: "Reserved by macOS"
            )
        case .takenByAnotherApp:
            return Badge(
                symbol: "exclamationmark.triangle.fill",
                tint: .orange,
                labelKey: "Used by another app"
            )
        }
    }

    /// Resolves the explanation for a conflict, or `nil` when there is none.
    ///
    /// - Parameter conflict: The detected conflict.
    /// - Returns: The message to draw under the row, if any.
    static func message(for conflict: ShortcutConflict?) -> Message? {
        guard let conflict else { return nil }
        switch conflict {
        case .duplicateInApp(let action):
            // The action name is a localization key, so it has to be localized
            // before being substituted into the sentence.
            return Message(
                text: String(
                    format: AppLocalization.string("Already used by %@."),
                    AppLocalization.string(action)
                ),
                tint: .orange
            )
        case .systemReserved:
            return Message(
                text: AppLocalization.string("macOS reserves this combination. Choose another one."),
                tint: .orange
            )
        case .takenByAnotherApp:
            // "May not work" rather than "will not work": the other app may have
            // quit and left the registration behind.
            return Message(
                text: AppLocalization.string(
                    "Another app may already use this combination, so it may not work."
                ),
                tint: .orange
            )
        case .none, .unknown:
            return nil
        }
    }
}
