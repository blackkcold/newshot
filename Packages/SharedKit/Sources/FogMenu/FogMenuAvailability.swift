import Foundation

/// A snapshot of the app state that decides which menu actions can run.
///
/// The controller captures this once per presentation; it never re-queries the
/// app while the menu is open, so every icon keeps its position and state for
/// the whole interaction.
public struct FogMenuAvailabilityInput: Equatable, Sendable {
    /// A capture flow is running, so every capture action is unavailable.
    public var isCapturing: Bool
    /// A scrolling capture is running; it also owns the screen.
    public var isScrollCaptureActive: Bool
    /// Recording can start now (no recording, no capture).
    public var canStartRecording: Bool
    /// The user has the recent screenshot shelf turned on.
    public var isScreenshotShelfEnabled: Bool
    /// The shelf can be toggled right now (it has content and is not suppressed).
    public var canToggleScreenshotShelf: Bool
    /// The annotation editor owns the shelf, so folding it would fight the user.
    public var isScreenshotShelfBlockedByEditor: Bool

    /// Creates a snapshot.
    ///
    /// - Parameters:
    ///   - isCapturing: A capture flow is running.
    ///   - isScrollCaptureActive: A scrolling capture is running.
    ///   - canStartRecording: Recording can start now.
    ///   - isScreenshotShelfEnabled: The shelf is enabled in settings.
    ///   - canToggleScreenshotShelf: The shelf can be toggled now.
    ///   - isScreenshotShelfBlockedByEditor: The editor is suppressing the shelf.
    public init(
        isCapturing: Bool,
        isScrollCaptureActive: Bool,
        canStartRecording: Bool,
        isScreenshotShelfEnabled: Bool,
        canToggleScreenshotShelf: Bool,
        isScreenshotShelfBlockedByEditor: Bool
    ) {
        self.isCapturing = isCapturing
        self.isScrollCaptureActive = isScrollCaptureActive
        self.canStartRecording = canStartRecording
        self.isScreenshotShelfEnabled = isScreenshotShelfEnabled
        self.canToggleScreenshotShelf = canToggleScreenshotShelf
        self.isScreenshotShelfBlockedByEditor = isScreenshotShelfBlockedByEditor
    }

    /// An idle app: nothing running, every action available.
    public static let available = FogMenuAvailabilityInput(
        isCapturing: false,
        isScrollCaptureActive: false,
        canStartRecording: true,
        isScreenshotShelfEnabled: true,
        canToggleScreenshotShelf: true,
        isScreenshotShelfBlockedByEditor: false
    )
}

/// Why an action cannot run right now.
///
/// The reason is shown in the center label and read by VoiceOver; the action
/// keeps its slot either way.
public enum FogMenuUnavailableReason: String, Equatable, Sendable {
    /// A capture flow is running.
    case captureInProgress
    /// A scrolling capture is running.
    case scrollCaptureActive
    /// A recording is starting or in progress.
    case recordingBusy
    /// The screenshot shelf is disabled in settings.
    case shelfDisabled
    /// The shelf has nothing to show or is suppressed.
    case shelfUnavailable
    /// The annotation editor owns the shelf.
    case editorOpen

    /// Localization key explaining the reason.
    public var localizationKey: String {
        switch self {
        case .captureInProgress: "A capture is in progress."
        case .scrollCaptureActive: "A scrolling capture is in progress."
        case .recordingBusy: "A recording is in progress."
        case .shelfDisabled: "The screenshot shelf is turned off."
        case .shelfUnavailable: "The screenshot shelf is unavailable right now."
        case .editorOpen: "Close the editor to use the screenshot shelf."
        }
    }
}

/// One action in the menu, with its resolved state.
///
/// Unavailable items keep their index and are never filtered out, so the ring
/// geometry stays stable as app state changes.
public struct FogMenuItem: Equatable, Sendable, Identifiable {
    /// The action this item runs.
    public let action: FogMenuActionID
    /// Whether the action can run now.
    public let isAvailable: Bool
    /// Explanation when unavailable; `nil` when available.
    public let unavailableReason: FogMenuUnavailableReason?

    /// Stable identity for `ForEach`: the action never changes for a slot.
    public var id: FogMenuActionID { action }

    /// Creates an item.
    ///
    /// - Parameters:
    ///   - action: The action this item runs.
    ///   - isAvailable: Whether the action can run now.
    ///   - unavailableReason: Explanation when unavailable.
    public init(
        action: FogMenuActionID,
        isAvailable: Bool,
        unavailableReason: FogMenuUnavailableReason?
    ) {
        self.action = action
        self.isAvailable = isAvailable
        self.unavailableReason = unavailableReason
    }
}

/// Maps app state to per-action availability.
///
/// The policy is deliberately total: every action has a rule, and no rule
/// removes an item. Availability is recomputed only when the menu opens.
public enum FogMenuAvailabilityPolicy {
    /// Resolves one action against the snapshot.
    ///
    /// - Parameters:
    ///   - action: The action to resolve.
    ///   - input: The app state captured when the menu opened.
    /// - Returns: An item that keeps `action`'s identity.
    public static func item(for action: FogMenuActionID, input: FogMenuAvailabilityInput) -> FogMenuItem {
        let unavailableReason = reason(for: action, input: input)
        return FogMenuItem(
            action: action,
            isAvailable: unavailableReason == nil,
            unavailableReason: unavailableReason
        )
    }

    /// Resolves the visible actions of a configuration, in order.
    ///
    /// Unavailable actions stay in the result; the caller must never filter.
    ///
    /// - Parameters:
    ///   - configuration: The sanitized configuration.
    ///   - input: The app state captured when the menu opened.
    /// - Returns: One item per visible action, in configuration order.
    public static func items(
        for configuration: FogMenuConfiguration,
        input: FogMenuAvailabilityInput
    ) -> [FogMenuItem] {
        configuration.visibleActions.map { item(for: $0, input: input) }
    }

    private static func reason(
        for action: FogMenuActionID,
        input: FogMenuAvailabilityInput
    ) -> FogMenuUnavailableReason? {
        switch action {
        case .area, .window, .fullscreen:
            // A scroll capture owns the same screen state as a normal capture.
            if input.isCapturing { return .captureInProgress }
            if input.isScrollCaptureActive { return .scrollCaptureActive }
            return nil
        case .screenRecording, .audioRecording:
            return input.canStartRecording ? nil : .recordingBusy
        case .clipboardOCR, .history:
            // Both always open; missing clipboard content is reported by the
            // existing flow after the menu has closed.
            return nil
        case .screenshotShelf:
            // Most specific reason first, so the label explains the actual block.
            if !input.isScreenshotShelfEnabled { return .shelfDisabled }
            if input.isScreenshotShelfBlockedByEditor { return .editorOpen }
            if !input.canToggleScreenshotShelf { return .shelfUnavailable }
            return nil
        }
    }
}

/// Decides whether the menu may open for a given configuration and app state.
public enum FogMenuPresentationPolicy {
    /// Whether the global shortcut should show the menu.
    ///
    /// A capture or scroll capture in progress is the only state that blocks
    /// opening: the menu must never stack on top of the selection overlay.
    ///
    /// - Parameters:
    ///   - configuration: The current configuration.
    ///   - input: The app state at the moment the shortcut fired.
    /// - Returns: `true` when the menu may be presented.
    public static func canOpen(
        configuration: FogMenuConfiguration,
        input: FogMenuAvailabilityInput
    ) -> Bool {
        guard configuration.isEnabled else { return false }
        guard !input.isCapturing, !input.isScrollCaptureActive else { return false }
        let count = configuration.sanitized().visibleActions.count
        return (FogMenuConfiguration.minimumItemCount...FogMenuConfiguration.maximumItemCount).contains(count)
    }
}
