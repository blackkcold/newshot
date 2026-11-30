import AppKit
import SharedKit

/// A command the fog menu decodes from one key-down event.
///
/// Kept as a pure value plus a pure decoder, like the screenshot shelf's
/// `ScreenshotShelfKeyboardCommand`: the mapping can be read and changed without
/// touching the controller's state machine.
enum FogMenuKeyCommand: Equatable {
    /// Close without running an action.
    case dismiss
    /// Move the highlight to the slot nearest a direction.
    case direction(FogMenuDirection)
    /// Move the highlight by a number of slots.
    case step(Int)
    /// Confirm the current highlight.
    case confirm
    /// Confirm a numbered slot directly.
    case slot(Int)

    /// Decodes a key-down event, or `nil` when the menu must not consume it.
    ///
    /// `Esc` is checked before everything else. Command, option, and control
    /// combinations are left to the system and to the frontmost app.
    ///
    /// - Parameter event: The key-down event from the local monitor.
    /// - Returns: The command, or `nil` for keys that must pass through.
    static func command(for event: NSEvent) -> FogMenuKeyCommand? {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if modifiers.contains(.command) || modifiers.contains(.control) || modifiers.contains(.option) {
            return nil
        }
        if let command = specialCommand(keyCode: event.keyCode, modifiers: modifiers) {
            return command
        }
        guard let characters = event.charactersIgnoringModifiers else { return nil }
        return characterCommand(characters: characters, modifiers: modifiers)
    }

    /// Decodes navigation and confirmation keys by physical key code.
    ///
    /// Key codes are used for arrows, Tab, Return, and Escape because they are
    /// layout-independent; typed characters are not.
    ///
    /// - Parameters:
    ///   - keyCode: Physical key code.
    ///   - modifiers: Modifier flags already cleared of device-dependent bits.
    /// - Returns: The command, or `nil` for any other key.
    private static func specialCommand(
        keyCode: UInt16,
        modifiers: NSEvent.ModifierFlags
    ) -> FogMenuKeyCommand? {
        switch keyCode {
        case 53: return .dismiss
        case 123: return .direction(.left)
        case 124: return .direction(.right)
        case 125: return .direction(.down)
        case 126: return .direction(.upward)
        case 48: return .step(modifiers.contains(.shift) ? -1 : 1)
        case 36, 76: return .confirm
        default: return nil
        }
    }

    /// Decodes space, digits, and a fallback Tab from the typed characters.
    ///
    /// - Parameters:
    ///   - characters: `charactersIgnoringModifiers` of the event.
    ///   - modifiers: Modifier flags already cleared of device-dependent bits.
    /// - Returns: The command, or `nil` for any other key.
    private static func characterCommand(
        characters: String,
        modifiers: NSEvent.ModifierFlags
    ) -> FogMenuKeyCommand? {
        if characters == " " { return .confirm }
        if characters == "\t" { return .step(modifiers.contains(.shift) ? -1 : 1) }
        if let number = Int(characters),
            (1...FogMenuConfiguration.maximumItemCount).contains(number)
        {
            return .slot(number - 1)
        }
        return nil
    }
}
