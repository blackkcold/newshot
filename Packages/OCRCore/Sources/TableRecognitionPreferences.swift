import CoreGraphics
import Foundation
import SharedKit

/// Resolves the persisted table engine choice to a real local engine.
///
/// Unsupported or unknown stored values resolve to the automatic local chain
/// without showing a broken engine in the UI.
public enum TableRecognitionPreferences {
    /// Creates the local engine catalog for the current Mac. Offline packs are
    /// included only when a verified provider returns installed models.
    public static func catalog(
        offlineModels: any OfflineTableModelProviding = EmptyOfflineTableModelProvider()
    ) -> TableEngineCatalog {
        let document: (any TableStructureEngine)?
        if #available(macOS 26.0, *) {
            document = DocumentTableStructureEngine()
        } else {
            document = nil
        }
        return TableEngineCatalog(
            offlineModels: offlineModels,
            documentEngine: document,
            ruledGridEngine: RuledGridTableStructureEngine(),
            borderlessEngine: BorderlessTableStructureEngine()
        )
    }

    /// Returns the available choices and the sanitized selected raw value.
    public static func selection(
        defaults: UserDefaults = .standard,
        offlineModels: any OfflineTableModelProviding = EmptyOfflineTableModelProvider()
    ) -> (choices: [TableEngineChoice], selectedRawValue: String) {
        let choices = catalog(offlineModels: offlineModels).choices()
        let rawValue =
            defaults.string(forKey: PreferenceKeys.tableRecognitionEngine)
            ?? PreferenceDefaults.tableRecognitionEngine
        let selected =
            choices.contains { $0.rawValue == rawValue }
            ? rawValue
            : TableStructureEngineID.automatic.rawValue
        return (choices, selected)
    }

    /// Resolves the stored preference to an actual local engine.
    public static func makeEngine(
        defaults: UserDefaults = .standard,
        offlineModels: any OfflineTableModelProviding = EmptyOfflineTableModelProvider()
    ) -> any TableStructureEngine {
        let selection = selection(defaults: defaults, offlineModels: offlineModels)
        return catalog(offlineModels: offlineModels).makeEngine(
            for: selection.selectedRawValue
        )
    }

    /// Persists a choice only when it exists in the available catalog.
    public static func set(
        _ rawValue: String,
        defaults: UserDefaults = .standard,
        offlineModels: any OfflineTableModelProviding = EmptyOfflineTableModelProvider()
    ) {
        let choices = catalog(offlineModels: offlineModels).choices()
        if choices.contains(where: { $0.rawValue == rawValue }) {
            defaults.set(rawValue, forKey: PreferenceKeys.tableRecognitionEngine)
        } else {
            defaults.set(
                PreferenceDefaults.tableRecognitionEngine,
                forKey: PreferenceKeys.tableRecognitionEngine
            )
        }
    }
}

/// Lightweight capture-time table presence check shared by capture surfaces.
public enum TableStructureDetection {
    /// Returns true when the image contains a credible ruled table grid with at
    /// least two rows and two columns. OCR/text fallback is combined by callers.
    public static func hasRuledTable(in image: CGImage) -> Bool {
        guard let geometry = RuledGridDetector.detect(in: image) else { return false }
        return geometry.rowCount >= 2 && geometry.columnCount >= 2
    }
}
