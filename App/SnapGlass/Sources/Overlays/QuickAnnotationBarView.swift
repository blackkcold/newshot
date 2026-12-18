import AppKit

/// Inline single-line text entry for the capture overlay.
final class QuickTextInputField: NSTextField, NSTextFieldDelegate {
    var onCommit: ((String) -> Void)?
    var onCancel: (() -> Void)?

    init(placeholder: String) {
        super.init(frame: .zero)
        delegate = self
        isBordered = true
        bezelStyle = .roundedBezel
        font = .systemFont(ofSize: 13, weight: .medium)
        textColor = .white
        drawsBackground = true
        backgroundColor = NSColor.black.withAlphaComponent(0.66)
        focusRingType = .none
        placeholderString = placeholder
        placeholderAttributedString = NSAttributedString(
            string: placeholder,
            attributes: [
                .foregroundColor: NSColor.white.withAlphaComponent(0.6),
                .font: NSFont.systemFont(ofSize: 13),
            ]
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func control(
        _ control: NSControl,
        textView: NSTextView,
        doCommandBy commandSelector: Selector
    ) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            onCommit?(stringValue)
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            onCancel?()
            return true
        }
        return false
    }
}
