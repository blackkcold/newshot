import Foundation

/// Reads the appearance preferences of the floating recording control panel.
public enum RecordingHUDPreferences {
    /// Allowed surface opacity range for the floating control panel.
    public static let opacityRange: ClosedRange<Double> = 0.30...1

    /// Returns the panel surface opacity, clamped to `opacityRange` and persisted when corrected.
    public static func opacity(in defaults: UserDefaults = .standard) -> Double {
        let key = PreferenceKeys.recordingHUDOpacity
        guard let storedValue = defaults.object(forKey: key) as? NSNumber else {
            return PreferenceDefaults.recordingHUDOpacity
        }
        let rawValue = storedValue.doubleValue
        let normalizedValue =
            rawValue.isNaN
            ? PreferenceDefaults.recordingHUDOpacity
            : min(max(rawValue, opacityRange.lowerBound), opacityRange.upperBound)
        if rawValue != normalizedValue {
            defaults.set(normalizedValue, forKey: key)
        }
        return normalizedValue
    }

    /// Returns whether the panel restores full opacity while hovered, defaulting to `true`.
    public static func hoverRestore(in defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: PreferenceKeys.recordingHUDHoverRestore) != nil else {
            return PreferenceDefaults.recordingHUDHoverRestore
        }
        return defaults.bool(forKey: PreferenceKeys.recordingHUDHoverRestore)
    }

    /// Returns whether the floating panel is suppressed, defaulting to `false`.
    public static func isHidden(in defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: PreferenceKeys.recordingHUDHidden) != nil else {
            return PreferenceDefaults.recordingHUDHidden
        }
        return defaults.bool(forKey: PreferenceKeys.recordingHUDHidden)
    }

    /// Returns whether a recording frame is drawn around the captured area, defaulting to `true`.
    public static func showsCaptureFrame(in defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: PreferenceKeys.recordingShowCaptureFrame) != nil else {
            return PreferenceDefaults.recordingShowCaptureFrame
        }
        return defaults.bool(forKey: PreferenceKeys.recordingShowCaptureFrame)
    }

    /// Returns whether a finished recording is revealed in Finder, defaulting to `false`.
    public static func revealsOnFinish(in defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: PreferenceKeys.recordingRevealOnFinish) != nil else {
            return PreferenceDefaults.recordingRevealOnFinish
        }
        return defaults.bool(forKey: PreferenceKeys.recordingRevealOnFinish)
    }

    /// Returns the stored panel corner identifier, defaulting to `topTrailing`.
    ///
    /// The value is validated by `CaptureCore`, which owns the corner model.
    public static func cornerIdentifier(in defaults: UserDefaults = .standard) -> String {
        guard let rawValue = defaults.string(forKey: PreferenceKeys.recordingHUDCorner),
            !rawValue.isEmpty
        else {
            return PreferenceDefaults.recordingHUDCorner
        }
        return rawValue
    }
}
