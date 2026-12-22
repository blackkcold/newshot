// swiftlint:disable file_length
import Foundation

/// UserDefaults keys shared by the app and feature modules.
public enum PreferenceKeys {
    /// Whether Return inserts a newline instead of committing an annotation.
    public static let editorEnterInsertsNewline = "editor_enterInsertsNewline"
    /// Folder the editor's Save panel opens in; absent means "system default".
    public static let editorSaveDirectory = "editor_saveDirectory"
    /// Whether the annotation inspector stays visible beside the canvas.
    public static let editorInspectorVisible = "editor_inspectorVisible"
    /// Last share-appearance style enabled in the editor, as JSON.
    public static let editorMockupLastStyleJSON = "editor_mockupLastStyleJSON"
    /// Draw share appearance directly on the editor canvas.
    public static let editorShareCanvasPreview = "editor_shareCanvasPreview"
    /// Whether the app launches at login.
    public static let launchAtLogin = "general_launchAtLogin"
    /// App language identifier; `system` follows the macOS language.
    public static let appLanguage = "general_appLanguage"
    /// Light/dark appearance override; `system` follows the macOS appearance.
    public static let appearanceMode = "appearance_mode"
    /// Whether the Settings "Get started" strip was dismissed for good.
    public static let preferencesGuideChecklistDismissed = "preferences_guideChecklistDismissed"
    /// Comma-separated section raw values already ticked in that strip.
    public static let preferencesGuideChecklistCompleted = "preferences_guideChecklistCompleted"
    /// Whether the first-enable Quick Menu demonstration was dismissed.
    public static let preferencesQuickMenuIntroSeen = "preferences_quickMenuIntroSeen"
    /// Whether the first-enable screenshot-shelf explanation was dismissed.
    public static let preferencesShelfIntroSeen = "preferences_shelfIntroSeen"

    /// Whether a finished capture opens in the editor window.
    public static let captureOpenEditor = "capture_openEditor"
    /// Whether a finished capture is copied to the clipboard.
    public static let captureCopyToClipboard = "capture_copyToClipboard"
    /// Whether the pointer is drawn into the capture.
    public static let captureIncludeCursor = "capture_includeCursor"
    /// Whether OCR runs automatically after each capture.
    public static let captureAutoOCR = "capture_autoOCR"
    /// Whether recognized OCR text is copied to the clipboard without user action.
    public static let captureCopyOCRText = "capture_copyOCRText"
    /// Interactive area-selection style, stored as a `CaptureSelectionStyle` raw value.
    public static let captureSelectionStyle = "capture_selectionStyle"
    /// Background shown while selecting an area, stored as a `CaptureOverlayMode` raw value.
    public static let captureOverlayMode = "capture_overlayMode"
    /// Whether captures keep the display's native Retina resolution.
    public static let captureHighResolution = "capture_highResolution"
    /// Whether window captures get rounded corners and a soft shadow.
    public static let captureWindowStyling = "capture_windowStyling"
    /// Whether area/fullscreen captures get a share-ready background.
    public static let captureMockupEnabled = "capture_mockupEnabled"
    /// Selected mockup template identifier.
    public static let captureMockupPreset = "capture_mockupPreset"
    /// All-display canvas layout identifier.
    public static let displayCanvasMode = "capture_displayCanvasMode"
    /// Gap between displays in compact canvas modes, in points.
    public static let displayCanvasGap = "capture_displayCanvasGap"
    /// Alignment inside compact canvas modes.
    public static let displayCanvasAlignment = "capture_displayCanvasAlignment"
    /// Saved image format for new captures, stored as an `ImageFileFormat` raw value.
    public static let captureImageFormat = "capture_imageFormat"
    /// JPEG compression quality from 0 to 1, applied when the format is JPEG.
    public static let captureJPEGQuality = "capture_jpegQuality"
    /// Number of dominant colors the color picker extracts and lists.
    public static let pickerDominantColorCount = "capture_pickerDominantColorCount"
    /// Pin shortcut override; absent means "use the code-level default".
    public static let pinSelectionShortcut = "capture_pinSelectionShortcut"
    /// Video codec used for new screen recordings.
    public static let recordingVideoCodec = "recording_videoCodec"
    /// Resolution ceiling used for new screen recordings.
    public static let recordingResolution = "recording_resolution"
    /// Frame-rate ceiling used for new screen recordings.
    public static let recordingFrameRate = "recording_frameRate"
    /// Average video bitrate used for new screen recordings.
    public static let recordingAverageVideoBitrate = "recording_averageVideoBitrate"
    /// Whether new screen recordings include system audio.
    public static let recordingSystemAudio = "recording_systemAudio"
    /// Audio sources used by audio-only recordings.
    public static let recordingAudioMode = "recording_audioMode"
    /// Audio sources used by screen recordings.
    public static let recordingScreenAudioMode = "recording_screenAudioMode"
    /// File layout used for a recording's audio output.
    public static let recordingOutputLayout = "recording_outputLayout"
    /// Whether the screenshot shelf hides while a recording is active.
    public static let recordingHideShelfWhileRecording = "recording_hideShelfWhileRecording"
    /// Optional keyboard shortcut for audio-only recordings; empty means none.
    public static let recordingAudioShortcut = "recording_audioShortcut"
    /// Whether the audio-only recording shortcut hint has been shown.
    public static let recordingShortcutHintShown = "recording_shortcutHintShown"
    /// Legacy shared destination directory. Kept for upgrade discovery only.
    public static let recordingCustomOutputDirectory = "recording_customOutputDirectory"
    /// AAC bitrate used by audio-only recordings. Also the legacy shared bitrate key.
    public static let recordingAudioBitRate = "recording_audioBitRate"
    /// Microphone input gain in decibels applied to new audio recordings.
    public static let recordingMicrophoneGainDB = "recording_microphoneGainDB"
    /// AAC bitrate used by screen recordings.
    public static let recordingScreenAudioBitRate = "recording_screenAudioBitRate"
    /// Optional user-selected destination for audio-only recordings.
    public static let recordingAudioCustomOutputDirectory = "recording_audioCustomOutputDirectory"
    /// Optional user-selected destination for screen recordings.
    public static let recordingScreenCustomOutputDirectory = "recording_screenCustomOutputDirectory"
    /// Persistent volume UUID captured when the audio destination was chosen.
    public static let recordingAudioCustomOutputVolumeUUID = "recording_audioCustomOutputVolumeUUID"
    /// Persistent volume UUID captured when the screen destination was chosen.
    public static let recordingScreenCustomOutputVolumeUUID = "recording_screenCustomOutputVolumeUUID"
    /// One-time marker proving the legacy shared values were seeded per kind.
    public static let recordingPerKindPreferencesSeeded = "recording_perKindPreferencesSeeded"
    /// Previously used recording folders, retained for export-window discovery.
    public static let recordingKnownOutputRoots = "recording_knownOutputRoots"
    /// Opacity applied to the floating recording control panel surface.
    public static let recordingHUDOpacity = "recording_hudOpacity"
    /// Whether the recording control panel restores full opacity while the pointer is inside it.
    public static let recordingHUDHoverRestore = "recording_hudHoverRestore"
    /// Whether the floating recording control panel is suppressed during recordings.
    public static let recordingHUDHidden = "recording_hudHidden"
    /// Whether a recording draws a frame around the captured area.
    public static let recordingShowCaptureFrame = "recording_showCaptureFrame"
    /// Whether a finished recording is revealed in Finder.
    public static let recordingRevealOnFinish = "recording_revealOnFinish"
    /// Screen corner used by the floating recording control panel.
    public static let recordingHUDCorner = "recording_hudCorner"

    /// Whether the fog quick menu is available.
    public static let fogMenuEnabled = "fogMenu_enabled"
    /// Number of actions shown by the fog quick menu, from four to eight.
    public static let fogMenuItemCount = "fogMenu_itemCount"
    /// Comma-separated `FogMenuActionID` raw values in display order.
    public static let fogMenuActionOrder = "fogMenu_actionOrder"
    /// Whether the user allows a one-shot desktop blur behind the quick menu.
    ///
    /// Explicit opt-in, off by default. The stored key keeps its original name so
    /// an existing choice survives the rename; only this boolean is stored, and
    /// the captured frame never reaches a preference, a file, or a log.
    public static let fogMenuBackdropBlurEnabled = "fogMenu_backgroundSamplingEnabled"
    /// Raw value of the system material chosen for the quick menu surface.
    public static let fogMenuMaterial = "fogMenu_material"
    /// Raw value of the user's overall size preset for the quick menu.
    public static let fogMenuSize = "fogMenu_size"
    /// Blur radius used by the live desktop backdrop, in points.
    public static let fogMenuBlurRadius = "fogMenu_blurRadius"

    /// Preferred OCR language; `auto` keeps the enabled-language order unchanged.
    public static let ocrLanguagePriority = "ocr_languagePriority"
    /// Languages OCR may use, in priority order, as compact language codes.
    public static let ocrEnabledLanguages = "ocr_enabledLanguages"
    /// One-time marker proving the legacy English-first language order was migrated.
    public static let ocrLanguageOrderMigrated = "ocr_languageOrderMigrated"
    /// Minimum OCR confidence from 0 to 1 before recognized text is accepted.
    public static let ocrConfidenceThreshold = "ocr_confidenceThreshold"
    /// OCR engine identifier; `vision` is the default and `tesseract` the alternative.
    public static let ocrEngine = "ocr_engine"

    /// Legacy retention policy identifier, read only when no day count exists.
    public static let historyRetentionPolicy = "history_retentionPolicy"
    /// Days a history entry is kept; 0 keeps entries indefinitely.
    public static let historyRetentionDays = "history_retentionDays"
    /// Maximum number of entries kept per history asset kind.
    public static let historyMaxItems = "history_maxItems"
    /// History storage ceiling in gigabytes.
    public static let historyStorageSize = "history_storageSize"
    /// Whether finished captures are written to history automatically.
    public static let historyAutoSave = "history_autoSave"
    /// Whether history stores OCR text with each entry.
    public static let historySaveFullText = "history_saveFullText"
    /// Default presentation of the unified History window, as a
    /// `LibraryViewMode` raw value (`grid` or `list`).
    ///
    /// Only the default is persisted. Switching the view inside the window
    /// changes that window only and is never written back.
    public static let historyDefaultViewMode = "history_defaultViewMode"
    /// Whether picked colors are recorded in the color history.
    public static let colorHistoryEnabled = "history_colorHistoryEnabled"
    /// Maximum number of colors kept in the color history.
    public static let colorHistoryMaxItems = "history_colorHistoryMaxItems"
    /// Whether the unified History library is enabled.
    public static let libraryUnifiedEnabled = "library_unified_enabled"

    /// Whether developer-only settings and diagnostics are visible.
    public static let developerMode = "dev_devMode"
    /// Whether NewShot's own overlay windows appear in still screenshots.
    ///
    /// Gated behind ``developerMode``; screen recordings stay unaffected.
    public static let devCaptureShowsOwnOverlays = "dev_captureShowsOwnOverlays"
}

/// Defaults used when a preference has not been written yet.
public enum PreferenceDefaults {
    /// Preserve Return-to-submit as the default text editing behavior.
    public static let editorEnterInsertsNewline = false
    /// Show the "Get started" strip until the user dismisses it.
    public static let preferencesGuideChecklistDismissed = false
    /// No checklist item is ticked by default.
    public static let preferencesGuideChecklistCompleted = ""
    /// The Quick Menu introduction is due the first time the feature is on.
    public static let preferencesQuickMenuIntroSeen = false
    /// The shelf introduction is due the first time the shelf is on.
    public static let preferencesShelfIntroSeen = false
    /// Show the annotation inspector by default.
    public static let editorInspectorVisible = true
    /// Draw share appearance live on the editor canvas.
    public static let editorShareCanvasPreview = true
    /// Do not launch at login by default.
    public static let launchAtLogin = false
    /// Follow the macOS language by default.
    public static let appLanguage = "system"
    /// Follow the macOS appearance by default.
    public static let appearanceMode = "system"

    /// Open finished captures in the editor by default.
    public static let captureOpenEditor = true
    /// Copy finished captures to the clipboard by default.
    public static let captureCopyToClipboard = true
    /// Leave the pointer out of captures by default.
    public static let captureIncludeCursor = false
    /// Run OCR on demand instead of after every capture by default.
    public static let captureAutoOCR = false
    /// Leave recognized text on the clipboard untouched by default.
    public static let captureCopyOCRText = false
    /// Select a rectangle by default.
    public static let captureSelectionStyle = CaptureSelectionStyle.rectangle.rawValue
    /// Keep the desktop visible during selection by default.
    public static let captureOverlayMode = CaptureOverlayMode.live.rawValue
    /// Capture at native Retina resolution by default.
    public static let captureHighResolution = true
    /// Round window corners and add a shadow by default.
    public static let captureWindowStyling = true
    /// Leave share backgrounds off by default.
    public static let captureMockupEnabled = false
    /// Use the light mockup template by default.
    public static let captureMockupPreset = "light"
    /// Lay all displays out in a horizontal strip by default.
    public static let displayCanvasMode = "compactHorizontal"
    /// Place displays edge to edge with no gap by default.
    public static let displayCanvasGap = 0.0
    /// Align displays to the start of the canvas by default.
    public static let displayCanvasAlignment = "start"
    /// Save captures as lossless PNG by default.
    public static let captureImageFormat = "png"
    /// Encode JPEGs at 90% quality by default.
    public static let captureJPEGQuality = 0.9
    /// List five dominant colors by default.
    public static let pickerDominantColorCount = 5
    /// Use H.264 for new recordings by default.
    public static let recordingVideoCodec = "h264"
    /// Limit new recordings to 1080p by default.
    public static let recordingResolution = "1080p"
    /// Record at up to 30 frames per second by default.
    public static let recordingFrameRate = 30
    /// Target 8 Mbps average video bitrate by default.
    public static let recordingAverageVideoBitrate = 8_000_000
    /// Exclude system audio from new recordings by default.
    public static let recordingSystemAudio = false
    /// Capture system audio and microphone audio by default for audio-only recordings.
    public static let recordingAudioMode = "systemAndMicrophone"
    /// Capture system audio by default for screen recordings.
    public static let recordingScreenAudioMode = "system"
    /// Mix active audio sources into one output track by default.
    public static let recordingOutputLayout = "mixed"
    /// Keep the screenshot shelf visible during recordings by default.
    public static let recordingHideShelfWhileRecording = false
    /// Define no audio-only recording shortcut by default.
    public static let recordingAudioShortcut = ""
    /// Treat the audio-only shortcut hint as not yet shown by default.
    public static let recordingShortcutHintShown = false
    /// Encode audio-only tracks at 128 kbps by default.
    public static let recordingAudioBitRate = 128_000
    /// Apply no microphone input gain by default.
    public static let recordingMicrophoneGainDB = 0.0
    /// Encode screen-recording audio tracks at 128 kbps by default.
    public static let recordingScreenAudioBitRate = 128_000
    /// Render the recording control panel surface at 85% opacity by default.
    public static let recordingHUDOpacity = 0.85
    /// Restore full panel opacity while the pointer is inside it.
    public static let recordingHUDHoverRestore = true
    /// Show the floating recording control panel by default.
    public static let recordingHUDHidden = false
    /// Draw a frame around the captured area by default.
    public static let recordingShowCaptureFrame = true
    /// Keep Finder closed when a recording finishes by default.
    public static let recordingRevealOnFinish = false
    /// Keep the recording control panel in the top-trailing corner by default.
    public static let recordingHUDCorner = "topTrailing"

    /// Offer the fog quick menu by default.
    public static let fogMenuEnabled = true
    /// Show all eight actions by default.
    public static let fogMenuItemCount = 8
    /// Follow ``FogMenuActionID/defaultOrder`` until the user rearranges the menu.
    ///
    /// Kept as the canonical comma-separated string so a fresh install reads the
    /// same value the model declares, without a second ordering source.
    public static var fogMenuActionOrder: String {
        FogMenuActionID.defaultOrder.map(\.rawValue).joined(separator: ",")
    }
    /// Keep the desktop blur off until the user turns it on in Settings.
    public static let fogMenuBackdropBlurEnabled = false
    /// Use the HUD material, the surface the menu shipped with.
    ///
    /// Follows ``FogMenuMaterial/default`` so the persisted and in-memory
    /// defaults cannot diverge.
    public static var fogMenuMaterial: String {
        FogMenuMaterial.default.rawValue
    }
    /// The calibrated live-blur radius the menu shipped with.
    public static let fogMenuBlurRadius = 18.0

    /// Choose the OCR priority language automatically by default.
    public static let ocrLanguagePriority = "auto"
    /// Enable Simplified Chinese first, then English, Traditional Chinese,
    /// Japanese and Korean by default.
    ///
    /// The first enabled language selects the Vision model under `.accurate`;
    /// putting English first made Chinese screenshots resolve to the Latin
    /// model. Chinese is the primary audience, so it leads by default.
    public static let ocrEnabledLanguages = ["zh-Hans", "en", "zh-Hant", "ja", "ko"]
    /// Accept OCR text at 80% confidence or higher by default.
    public static let ocrConfidenceThreshold = 0.8
    /// Use the Vision framework for OCR by default.
    public static let ocrEngine = "vision"

    /// Keep history for 30 days when only the legacy policy is stored.
    public static let historyRetentionPolicy = "30days"
    /// Keep history entries for 30 days by default.
    public static let historyRetentionDays = 30
    /// Keep up to 200 entries per history asset kind by default.
    public static let historyMaxItems = 200
    /// Cap history storage at 1 GB by default.
    public static let historyStorageSize = 1.0
    /// Write finished captures to history automatically by default.
    public static let historyAutoSave = true
    /// Store only the image, without OCR text, by default.
    public static let historySaveFullText = false
    /// Open the History window as a gallery by default.
    public static let historyDefaultViewMode = "grid"
    /// Record picked colors in the color history by default.
    public static let colorHistoryEnabled = true
    /// Keep up to 100 colors in the color history by default.
    public static let colorHistoryMaxItems = 100
    /// Whether the unified History library is enabled by default.
    public static let libraryUnifiedEnabled = true

    /// Hide developer settings by default.
    public static let developerMode = false
    /// Keep NewShot's own overlays out of still screenshots by default.
    public static let devCaptureShowsOwnOverlays = false
}

/// Recording kinds that own independent destination and AAC preferences.
///
/// This type is deliberately kind-agnostic: `SharedKit` must not depend on
/// `CaptureCore.RecordingKind`. The app maps its recording kind to this enum.
public enum RecordingOutputKind: String, CaseIterable, Sendable {
    /// Audio-only recordings.
    case audio
    /// Screen recordings, including their embedded audio tracks.
    case screen
}

/// Reads and updates per-kind recording destinations and seeds legacy values once.
///
/// Priority, before the one-time seed exists:
/// 1. the per-kind key;
/// 2. the legacy shared `recording_customOutputDirectory`;
/// 3. the `Movies/SnapGlass/Recordings` default.
///
/// After the seed marker exists, only the per-kind key is read. Resetting one
/// kind removes that key and returns it to the default without re-coupling the
/// other kind or the legacy key.
public enum RecordingDestinationPreferences {
    /// Maximum number of previously used folders retained for discovery.
    public static let maximumKnownDirectories = 12

    /// Returns the selected destination for `kind`, defaulting to `Movies/SnapGlass/Recordings`.
    ///
    /// In an isolated storage namespace, stored paths inside the legacy
    /// `Movies/SnapGlass` tree are ignored; explicit destinations elsewhere remain honored.
    /// This lookup never creates the directory.
    public static func directory(
        for kind: RecordingOutputKind = .screen,
        in defaults: UserDefaults = .standard,
        moviesDirectory: URL? = nil,
        namespace: ProductPaths.StorageNamespace = ProductPaths.currentStorageNamespace,
        fileManager: FileManager = .default
    ) -> URL? {
        if let customDirectory = customDirectory(
            for: kind,
            in: defaults,
            moviesDirectory: moviesDirectory,
            namespace: namespace,
            fileManager: fileManager
        ) {
            return customDirectory
        }
        guard
            let moviesDirectory = moviesDirectory
                ?? fileManager.urls(for: .moviesDirectory, in: .userDomainMask).first
        else {
            return nil
        }
        return
            moviesDirectory
            .appendingPathComponent(namespace.recordingsDirectoryName, isDirectory: true)
            .appendingPathComponent("Recordings", isDirectory: true)
    }

    /// Returns the remembered custom directory for `kind`, if one was selected.
    ///
    /// Before the one-time seed has run, the legacy shared key is still read so an
    /// upgraded user's existing folder is found. Once the marker exists, a missing
    /// per-kind key means the user reset it (or never chose one) and the legacy key
    /// is never consulted again. Isolated namespaces ignore legacy-tree paths.
    public static func customDirectory(
        for kind: RecordingOutputKind = .screen,
        in defaults: UserDefaults = .standard,
        moviesDirectory: URL? = nil,
        namespace: ProductPaths.StorageNamespace = ProductPaths.currentStorageNamespace,
        fileManager: FileManager = .default
    ) -> URL? {
        if let path = defaults.string(forKey: customDirectoryKey(for: kind)), !path.isEmpty {
            let directory = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
            return isBlockedLegacyPath(
                directory,
                namespace: namespace,
                moviesDirectory: moviesDirectory,
                fileManager: fileManager
            ) ? nil : directory
        }
        guard defaults.object(forKey: PreferenceKeys.recordingPerKindPreferencesSeeded) == nil else {
            return nil
        }
        guard let legacyDirectory = legacyCustomDirectory(in: defaults) else { return nil }
        return isBlockedLegacyPath(
            legacyDirectory,
            namespace: namespace,
            moviesDirectory: moviesDirectory,
            fileManager: fileManager
        ) ? nil : legacyDirectory
    }

    /// Remembers a user-selected directory without creating it or moving files.
    ///
    /// Also records the folder for export-window discovery, including after it is
    /// later changed or reset. Isolated namespaces ignore blocked legacy paths
    /// without overwriting an existing valid preference.
    public static func setCustomDirectory(
        _ directory: URL,
        for kind: RecordingOutputKind = .screen,
        in defaults: UserDefaults = .standard,
        moviesDirectory: URL? = nil,
        namespace: ProductPaths.StorageNamespace = ProductPaths.currentStorageNamespace,
        fileManager: FileManager = .default
    ) {
        guard directory.isFileURL else { return }
        let standardized = directory.standardizedFileURL
        guard
            !isBlockedLegacyPath(
                standardized,
                namespace: namespace,
                moviesDirectory: moviesDirectory,
                fileManager: fileManager
            )
        else {
            return
        }
        seedLegacySharedValuesIfNeeded(
            in: defaults,
            moviesDirectory: moviesDirectory,
            namespace: namespace,
            fileManager: fileManager
        )
        defaults.set(standardized.path, forKey: customDirectoryKey(for: kind))
        let volumeKey = customDirectoryVolumeUUIDKey(for: kind)
        if let volumeUUID = RecordingVolumeIdentityPolicy.volumeUUIDString(for: standardized),
            !RecordingVolumeIdentityPolicy.isStaleVolumesMountPoint(standardized)
        {
            defaults.set(volumeUUID, forKey: volumeKey)
        } else {
            // A reserved /Volumes directory that looks like a stale mount point
            // must not capture the current (system) UUID and bypass the guard.
            defaults.removeObject(forKey: volumeKey)
        }
        rememberDirectory(
            standardized,
            in: defaults,
            moviesDirectory: moviesDirectory,
            namespace: namespace,
            fileManager: fileManager
        )
    }

    /// Returns the persistent volume UUID captured when the custom folder was chosen.
    ///
    /// `nil` means the setting predates UUID capture, the volume does not report a
    /// persistent UUID, the custom folder is not currently set, or an isolated
    /// namespace ignores a legacy stored path. Callers must not treat a missing
    /// value as a mismatch.
    public static func customDirectoryVolumeUUID(
        for kind: RecordingOutputKind = .screen,
        in defaults: UserDefaults = .standard,
        moviesDirectory: URL? = nil,
        namespace: ProductPaths.StorageNamespace = ProductPaths.currentStorageNamespace,
        fileManager: FileManager = .default
    ) -> String? {
        let pathKey = customDirectoryKey(for: kind)
        guard let path = defaults.string(forKey: pathKey), !path.isEmpty else {
            return nil
        }
        let directory = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
        guard
            !isBlockedLegacyPath(
                directory,
                namespace: namespace,
                moviesDirectory: moviesDirectory,
                fileManager: fileManager
            )
        else {
            return nil
        }
        guard let value = defaults.string(forKey: customDirectoryVolumeUUIDKey(for: kind)),
            !value.isEmpty
        else {
            return nil
        }
        return value
    }

    /// Clears the custom directory for `kind` and restores the Movies default.
    ///
    /// The folder stays in the discovery list so existing recordings remain
    /// visible; the legacy keys are never removed.
    public static func reset(
        for kind: RecordingOutputKind = .screen,
        in defaults: UserDefaults = .standard,
        moviesDirectory: URL? = nil,
        namespace: ProductPaths.StorageNamespace = ProductPaths.currentStorageNamespace,
        fileManager: FileManager = .default
    ) {
        seedLegacySharedValuesIfNeeded(
            in: defaults,
            moviesDirectory: moviesDirectory,
            namespace: namespace,
            fileManager: fileManager
        )
        defaults.removeObject(forKey: customDirectoryKey(for: kind))
        defaults.removeObject(forKey: customDirectoryVolumeUUIDKey(for: kind))
    }

    /// Copies legacy shared values into per-kind keys exactly once.
    ///
    /// New values already present are never overwritten. The marker is written
    /// last, after every value has been computed and applied. Legacy keys are
    /// retained for upgrade discovery; isolated namespaces skip blocked legacy paths.
    public static func seedLegacySharedValuesIfNeeded(
        in defaults: UserDefaults = .standard,
        moviesDirectory: URL? = nil,
        namespace: ProductPaths.StorageNamespace = ProductPaths.currentStorageNamespace,
        fileManager: FileManager = .default
    ) {
        guard defaults.object(forKey: PreferenceKeys.recordingPerKindPreferencesSeeded) == nil else {
            return
        }

        var pending: [String: Any] = [:]
        let rawLegacyPath = legacyCustomDirectoryPath(in: defaults)
        let legacyDirectory = rawLegacyPath.map {
            URL(fileURLWithPath: $0, isDirectory: true).standardizedFileURL
        }
        let acceptedLegacyPath: String?
        if let rawLegacyPath, let legacyDirectory,
            !isBlockedLegacyPath(
                legacyDirectory,
                namespace: namespace,
                moviesDirectory: moviesDirectory,
                fileManager: fileManager
            )
        {
            acceptedLegacyPath = rawLegacyPath
        } else {
            acceptedLegacyPath = nil
        }
        if let acceptedLegacyPath {
            for kind in RecordingOutputKind.allCases {
                let key = customDirectoryKey(for: kind)
                if defaults.object(forKey: key) == nil {
                    pending[key] = acceptedLegacyPath
                }
            }
        }
        // Audio keeps the legacy bitrate key as its own key; screen gets a copy.
        if defaults.object(forKey: PreferenceKeys.recordingScreenAudioBitRate) == nil,
            let legacyBitRate = defaults.object(forKey: PreferenceKeys.recordingAudioBitRate) as? NSNumber
        {
            pending[PreferenceKeys.recordingScreenAudioBitRate] = legacyBitRate.intValue
        }

        for (key, value) in pending {
            defaults.set(value, forKey: key)
        }
        if let legacyDirectory, acceptedLegacyPath != nil {
            rememberDirectory(
                legacyDirectory,
                in: defaults,
                moviesDirectory: moviesDirectory,
                namespace: namespace,
                fileManager: fileManager
            )
        }
        defaults.set(true, forKey: PreferenceKeys.recordingPerKindPreferencesSeeded)
    }

    /// Returns every folder worth scanning for completed recordings.
    ///
    /// Includes previously used folders and the legacy shared custom folder, even
    /// after the user changes or resets the current destination. This list is for
    /// discovery only; it never changes where new recordings are written.
    /// Isolated namespaces exclude paths inside the legacy `Movies/SnapGlass` tree.
    public static func knownDirectories(
        in defaults: UserDefaults = .standard,
        moviesDirectory: URL? = nil,
        namespace: ProductPaths.StorageNamespace = ProductPaths.currentStorageNamespace,
        fileManager: FileManager = .default
    ) -> [URL] {
        var standardizedPaths: [String] = []

        func append(_ path: String?) {
            guard let path, !path.isEmpty else { return }
            let standardizedURL = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
            guard
                !isBlockedLegacyPath(
                    standardizedURL,
                    namespace: namespace,
                    moviesDirectory: moviesDirectory,
                    fileManager: fileManager
                )
            else {
                return
            }
            let standardized = standardizedURL.path
            guard !standardizedPaths.contains(standardized) else { return }
            standardizedPaths.append(standardized)
        }

        for path in defaults.stringArray(forKey: PreferenceKeys.recordingKnownOutputRoots) ?? [] {
            append(path)
        }
        append(legacyCustomDirectoryPath(in: defaults))
        return standardizedPaths.map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    /// Records a folder for export-window discovery without creating it.
    public static func rememberDirectory(
        _ directory: URL,
        in defaults: UserDefaults = .standard,
        moviesDirectory: URL? = nil,
        namespace: ProductPaths.StorageNamespace = ProductPaths.currentStorageNamespace,
        fileManager: FileManager = .default
    ) {
        guard directory.isFileURL else { return }
        let standardized = directory.standardizedFileURL
        guard
            !isBlockedLegacyPath(
                standardized,
                namespace: namespace,
                moviesDirectory: moviesDirectory,
                fileManager: fileManager
            )
        else {
            return
        }
        let path = standardized.path
        var paths = (defaults.stringArray(forKey: PreferenceKeys.recordingKnownOutputRoots) ?? [])
            .filter { !$0.isEmpty && $0 != path }
        paths.insert(path, at: 0)
        if paths.count > maximumKnownDirectories {
            paths.removeLast(paths.count - maximumKnownDirectories)
        }
        let storedPaths = defaults.stringArray(forKey: PreferenceKeys.recordingKnownOutputRoots) ?? []
        if paths != storedPaths {
            defaults.set(paths, forKey: PreferenceKeys.recordingKnownOutputRoots)
        }
    }

    /// Returns the legacy shared custom directory, if one was selected.
    private static func legacyCustomDirectory(in defaults: UserDefaults) -> URL? {
        guard let path = legacyCustomDirectoryPath(in: defaults) else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
    }

    private static func legacyCustomDirectoryPath(in defaults: UserDefaults) -> String? {
        guard let path = defaults.string(forKey: PreferenceKeys.recordingCustomOutputDirectory),
            !path.isEmpty
        else {
            return nil
        }
        return path
    }

    private static func isBlockedLegacyPath(
        _ url: URL,
        namespace: ProductPaths.StorageNamespace,
        moviesDirectory: URL?,
        fileManager: FileManager
    ) -> Bool {
        guard namespace.isIsolated else { return false }
        let movies =
            moviesDirectory
            ?? fileManager.urls(for: .moviesDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser
            .appendingPathComponent("Movies", isDirectory: true)
        let legacyRoot =
            movies
            .appendingPathComponent(
                ProductPaths.StorageNamespace.legacy.recordingsDirectoryName,
                isDirectory: true
            )
            .standardizedFileURL
        let candidate = url.standardizedFileURL
        let resolvedCandidate = resolvedPath(for: candidate, fileManager: fileManager)
        let resolvedLegacyRoot = resolvedPath(for: legacyRoot, fileManager: fileManager)
        for (candidateURL, legacyURL) in [
            (candidate, legacyRoot),
            (resolvedCandidate, legacyRoot),
            (candidate, resolvedLegacyRoot),
            (resolvedCandidate, resolvedLegacyRoot),
        ] {
            let candidatePath = normalizedPath(candidateURL)
            let legacyPath = normalizedPath(legacyURL)
            if candidatePath == legacyPath || candidatePath.hasPrefix(legacyPath + "/") {
                return true
            }
        }
        return false
    }

    private static func resolvedPath(for url: URL, fileManager: FileManager) -> URL {
        var probe = url.standardizedFileURL
        var suffix: [String] = []
        while !fileManager.fileExists(atPath: probe.path), probe.path != "/" {
            suffix.insert(probe.lastPathComponent, at: 0)
            probe.deleteLastPathComponent()
        }
        var resolved = probe.resolvingSymlinksInPath()
        for component in suffix {
            resolved.appendPathComponent(component)
        }
        return resolved.standardizedFileURL
    }

    private static func normalizedPath(_ url: URL) -> String {
        let path = url.standardizedFileURL.path.lowercased()
        if path.count > 1, path.hasSuffix("/") {
            return String(path.dropLast())
        }
        return path
    }

    private static func customDirectoryKey(for kind: RecordingOutputKind) -> String {
        switch kind {
        case .audio: PreferenceKeys.recordingAudioCustomOutputDirectory
        case .screen: PreferenceKeys.recordingScreenCustomOutputDirectory
        }
    }

    private static func customDirectoryVolumeUUIDKey(for kind: RecordingOutputKind) -> String {
        switch kind {
        case .audio: PreferenceKeys.recordingAudioCustomOutputVolumeUUID
        case .screen: PreferenceKeys.recordingScreenCustomOutputVolumeUUID
        }
    }
}

/// Top-edge anchors supported by the floating screenshot shelf.
///
/// The shelf always hangs from the top edge, just below the menu bar. Legacy
/// `bottom*` values are normalized to `.top` when read by `ScreenshotShelfPreferences`.
public enum ScreenshotShelfAnchor: String, CaseIterable, Sendable {
    case topLeading
    case top
    case topTrailing
    /// Left screen edge, vertically centred. The panel stacks its cards downward.
    case leading
    /// Right screen edge, vertically centred. The panel stacks its cards downward.
    case trailing

    /// Horizontal placement within the usable screen.
    public enum HorizontalPlacement: Sendable {
        case leading
        case center
        case trailing
    }

    /// Horizontal placement of the shelf: leading, centered, or trailing on the usable screen.
    public var horizontalPlacement: HorizontalPlacement {
        switch self {
        case .topLeading: .leading
        case .top: .center
        case .topTrailing: .trailing
        case .leading, .trailing: .center
        }
    }

    /// Which screen edge the shelf is attached to.
    public var edge: ScreenshotShelfEdge {
        switch self {
        case .leading: .leading
        case .trailing: .trailing
        case .topLeading, .top, .topTrailing: .top
        }
    }

    /// True when the panel grows sideways and stacks its cards in a column.
    public var isVertical: Bool { edge != .top }

    /// Localization key used by the Settings position picker.
    public var localizationKey: String {
        switch self {
        case .topLeading: "Top Left"
        case .top: "Top Center"
        case .topTrailing: "Top Right"
        case .leading: "Left Edge"
        case .trailing: "Right Edge"
        }
    }
}

/// The screen edge a shelf is attached to.
public enum ScreenshotShelfEdge: String, CaseIterable, Sendable {
    case top
    case leading
    case trailing
}

/// How the screenshot shelf looks while it is idle.
///
/// Both appearances share the same expand/collapse lifecycle, card row, and drag behaviour; only
/// the always-visible idle surface and the surface the panel grows out of differ.
public enum ScreenshotShelfIdleAppearance: String, CaseIterable, Sendable {
    /// The shipping hanging rail: a short horizontal line under the menu bar.
    case rail
    /// An edge tongue whose top corners flare into the surface it hangs from.
    ///
    /// The tongue needs a horizontal edge to grow out of; the side anchors always use it.
    case tongue

    /// Localization key used by the Settings appearance picker.
    public var localizationKey: String {
        switch self {
        case .rail: "Rail"
        case .tongue: "Tongue"
        }
    }
}

/// The material the shelf's glass is made of.
///
/// The shelf used to be a light board (`.menu` with an emphasized, lightened fill). Over a dark
/// desktop that reads as a grey sticker rather than as something the desktop is seen through, so
/// the default is now clear glass that takes its colour from what is behind it.
public enum ScreenshotShelfMaterial: String, CaseIterable, Sendable {
    /// Thin glass that follows the system appearance and the real backdrop behind the window.
    case auto
    /// The clear treatment; after the wallpaper-tone chain was removed it resolves like `auto`.
    /// Kept as its own case so saved preferences and the Light option stay stable.
    case clear
    /// Dense glass that keeps a forced dark tint, whatever the backdrop is.
    case solid

    /// Localization key used by the Settings material picker.
    ///
    /// The keys predate the tone split and stay stable so existing translations and saved raw
    /// values keep working; only the displayed names changed to Auto / Light / Dark.
    public var localizationKey: String {
        switch self {
        case .auto: "Glass: automatic"
        case .clear: "Glass: clear"
        case .solid: "Glass: solid"
        }
    }
}

/// How the shelf's tongue surface is drawn.
///
/// All styles share the same outline and geometry; only the surface treatment differs. The glass
/// engine decides whether the system Liquid Glass or the custom vibrancy glass draws it: material
/// and shadow stay meaningful on both, while Frost requires the custom engine.
///
/// `menuBar` is the wallpaper-only treatment: a snapshot of the desktop's Wallpaper window is
/// drawn inside the shelf window and blurred with `.withinWindow`, so app windows behind the shelf
/// never enter the material. It deliberately does not use the window-server backdrop.
public enum ScreenshotShelfSurfaceStyle: String, CaseIterable, Sendable {
    /// Glass; the engine chooses the system or custom renderer.
    case glass
    /// Legacy raw value for the system glass; resolved as `glass` with the system engine.
    case liquidGlass
    /// Wallpaper-only blur, matching the menu bar's backdrop; available on every supported macOS.
    case menuBar

    /// Localization key used by the Settings surface picker.
    public var localizationKey: String {
        switch self {
        case .glass: "Shelf surface: glass"
        case .liquidGlass: "Shelf surface: liquid glass"
        case .menuBar: "Shelf surface: menu bar"
        }
    }

    /// The styles the Settings picker offers.
    ///
    /// `.liquidGlass` stays only as a legacy raw value: the glass engine decides whether the
    /// system material or the custom vibrancy engine draws it, so a second surface option would
    /// duplicate the same choice.
    public static var selectableCases: [Self] { [.glass, .menuBar] }
}

/// Which renderer draws the glass tongue.
///
/// `auto` uses the system Liquid Glass when the OS can draw it and the requested look does not
/// need the custom engine; otherwise it falls back to the custom vibrancy glass. The custom
/// engine is the only one that can control the blur radius and the dense solid material.
public enum ScreenshotShelfGlassEngine: String, CaseIterable, Sendable {
    /// Use the system material when it can honor the current look; fall back to custom otherwise.
    case auto
    /// Always draw the custom vibrancy glass so material, Frost, and shadow stay adjustable.
    case custom

    /// Localization key used by the Settings engine picker.
    public var localizationKey: String {
        switch self {
        case .auto: "Glass engine: automatic"
        case .custom: "Glass engine: custom"
        }
    }
}

/// Interactive area-selection styles supported by the capture overlay.
public enum CaptureSelectionStyle: String, CaseIterable, Sendable {
    /// Axis-aligned rectangle with resize handles.
    case rectangle
    /// Freehand closed path that produces a transparent PNG.
    case freeform
}

/// Background behavior used while selecting an area to capture.
public enum CaptureOverlayMode: String, CaseIterable, Sendable {
    /// Keep the overlay transparent so the current desktop remains visible.
    case live
    /// Display the frame captured immediately before the overlay appeared.
    case snapshot
}
// swiftlint:enable file_length
