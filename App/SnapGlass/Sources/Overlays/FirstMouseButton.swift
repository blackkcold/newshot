import AppKit

/// A button on a non-activating overlay that accepts the first click even before
/// the panel becomes key. Without this, an inactive accessory app spends the
/// first click on activation and the visible control appears unresponsive.
final class FirstMouseButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}

/// A selectable payload field on the same overlay with the same first-click contract.
final class FirstMouseTextField: NSTextField {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}
