import Foundation
import SharedKit

/// Reads the persisted default presentation of the unified library window.
///
/// The default applies when the History window opens. Switching the view inside
/// the window is intentionally session-only, so this type never writes a value
/// observed from the window's picker; only Settings stores it.
public enum LibraryViewModePreference {
    /// Returns the configured default, falling back to the gallery for a missing
    /// or unknown value.
    ///
    /// A new install has no stored key and therefore opens as a gallery, which is
    /// what the History window's visual browsing experience expects.
    ///
    /// - Parameter defaults: Defaults store containing the optional raw value.
    /// - Returns: The normalized view mode.
    public static func mode(in defaults: UserDefaults = .standard) -> LibraryViewMode {
        let rawValue =
            defaults.string(forKey: PreferenceKeys.historyDefaultViewMode)
            ?? PreferenceDefaults.historyDefaultViewMode
        return LibraryViewMode(rawValue: rawValue) ?? .grid
    }
}
