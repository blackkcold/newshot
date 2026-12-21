import Foundation

// Keys for the Intelligence page. They live beside the other feature-specific
// preference extensions so the main key list stays one screenful per feature.
extension PreferenceKeys {
    /// Whether a confirmed capture may be lifted as a temporary copy.
    public static let flowLift = "intelligence_lift"
    /// Whether the last confirmed area may be offered again on the same display.
    public static let flowReuse = "intelligence_reuse"
    /// Whether parts of a lifted capture may be selected.
    public static let flowParts = "intelligence_parts"
    /// Whether several captures may be collected into one temporary group.
    public static let flowBatch = "intelligence_batch"
    /// Whether a suggestion may be offered after a capture.
    public static let flowSuggestions = "intelligence_suggestions"
    /// Whether new recordings may be given a title on this Mac.
    public static let flowAutoTitle = "intelligence_autoTitle"
    /// Whether the library may keep a searchable local index.
    public static let flowLocalIndex = "intelligence_localIndex"
    /// Whether on-device speech recognition may be used.
    public static let flowSpeech = "intelligence_speech"
    /// Whether searchable transcripts may be persisted.
    public static let flowSearchableText = "intelligence_searchableText"
    /// Whether visual similarity features may be persisted.
    public static let flowVisualIndex = "intelligence_visualIndex"
    /// Whether chosen evidence may be sent for cloud text recognition.
    public static let flowHostedText = "intelligence_hostedText"
    /// Whether chosen evidence may be sent for cloud image analysis.
    public static let flowHostedImage = "intelligence_hostedImage"
    /// Whether the first suggestion explanation was dismissed for good.
    public static let flowSuggestionsIntroSeen = "intelligence_suggestionsIntroSeen"
    /// Persisted table structure engine choice (`automatic`, `macDocument`,
    /// `ruledGrid`, or `offline:<model-id>`).
    public static let tableRecognitionEngine = "intelligence_tableEngine"
}

extension PreferenceDefaults {
    /// Every Intelligence capability starts off, including for existing installs.
    public static let flowLift = false
    /// Reuse starts off.
    public static let flowReuse = false
    /// Parts start off.
    public static let flowParts = false
    /// Groups start off.
    public static let flowBatch = false
    /// Suggestions start off.
    public static let flowSuggestions = false
    /// Automatic titles start off.
    public static let flowAutoTitle = false
    /// The local content index starts off.
    public static let flowLocalIndex = false
    /// Speech recognition starts off.
    public static let flowSpeech = false
    /// Searchable transcripts start off.
    public static let flowSearchableText = false
    /// Visual features start off.
    public static let flowVisualIndex = false
    /// Cloud text recognition starts off.
    public static let flowHostedText = false
    /// Cloud image analysis starts off.
    public static let flowHostedImage = false
    /// The suggestion explanation is due the first time suggestions are on.
    public static let flowSuggestionsIntroSeen = false
    /// Automatic chooses the best local table structure engine.
    public static let tableRecognitionEngine = "automatic"
}
