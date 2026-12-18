import AnnotationCore
import AppKit
import SharedKit

/// Lightweight tools shown next to a frozen area selection. They are only a
/// capture-time convenience; everything maps onto the same AnnotationNode model
/// used by the full editor.
enum QuickAnnotationTool: String, CaseIterable {
    case select
    case arrow
    case rect
    case ellipse
    case pen
    case highlight
    case text

    var titleKey: String {
        switch self {
        case .select: "Select"
        case .arrow: "Arrow"
        case .rect: "Rectangle"
        case .ellipse: "Ellipse"
        case .pen: "Pen"
        case .highlight: "Highlight"
        case .text: "Text"
        }
    }

    var symbolName: String {
        switch self {
        case .select: "cursorarrow"
        case .arrow: "arrow.up.right"
        case .rect: "rectangle"
        case .ellipse: "circle"
        case .pen: "pencil.tip"
        case .highlight: "highlighter"
        case .text: "textformat"
        }
    }
}

struct QuickAnnotationState {
    var tool: QuickAnnotationTool = .select
    var nodes: [AnnotationNode] = []
    var undoStack: [[AnnotationNode]] = []
    var redoStack: [[AnnotationNode]] = []
    var draft: AnnotationNode?
    var dragStart: CGPoint?
    var dragPoints: [CGPoint] = []
    var colorIndex = 0
    var widthIndex = 1

    private static let palette: [CGColor] = [
        CGColor(red: 0.94, green: 0.20, blue: 0.22, alpha: 1),
        CGColor(red: 1.00, green: 0.54, blue: 0.20, alpha: 1),
        CGColor(red: 1.00, green: 0.82, blue: 0.20, alpha: 1),
        CGColor(red: 0.22, green: 0.80, blue: 0.45, alpha: 1),
        CGColor(red: 0.19, green: 0.48, blue: 0.96, alpha: 1),
        CGColor(gray: 0.96, alpha: 1),
    ]
    private static let widths: [CGFloat] = [2, 4, 6]

    var color: CGColor { Self.palette[colorIndex % Self.palette.count] }
    var lineWidth: CGFloat { Self.widths[widthIndex % Self.widths.count] }
    var widthTitle: String { ["S", "M", "L"][widthIndex % 3] }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    mutating func cycleColor() {
        colorIndex = (colorIndex + 1) % Self.palette.count
    }

    mutating func cycleWidth() {
        widthIndex = (widthIndex + 1) % Self.widths.count
    }

    mutating func commit(_ node: AnnotationNode) {
        undoStack.append(nodes)
        if undoStack.count > 100 { undoStack.removeFirst() }
        nodes.append(node)
        redoStack.removeAll()
    }

    mutating func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(nodes)
        nodes = previous
    }

    mutating func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(nodes)
        nodes = next
    }
}

/// Compact vertical rail matching the capture HUD, not a second editor window.
final class QuickAnnotationBarView: NSVisualEffectView {
    var onSelectTool: ((QuickAnnotationTool) -> Void)?
    var onUndo: (() -> Void)?
    var onRedo: (() -> Void)?
    var onCycleColor: (() -> Void)?
    var onCycleWidth: (() -> Void)?
    var onMoreEdit: (() -> Void)?

    private let stack = NSStackView()
    private var toolButtons: [QuickAnnotationTool: FirstMouseButton] = [:]
    private let colorButton = FirstMouseButton()
    private let widthButton = FirstMouseButton()
    private let undoButton = FirstMouseButton()
    private let redoButton = FirstMouseButton()
    private let moreButton = FirstMouseButton()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        material = .hudWindow
        blendingMode = .behindWindow
        appearance = NSAppearance(named: .darkAqua)
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.masksToBounds = true

        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 3
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 5),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -5),
        ])

        for tool in QuickAnnotationTool.allCases {
            let button = FirstMouseButton()
            configureIcon(
                button,
                symbol: tool.symbolName,
                label: AppLocalization.string(tool.titleKey),
                action: #selector(toolClicked(_:))
            )
            button.tag = QuickAnnotationTool.allCases.firstIndex(of: tool) ?? 0
            toolButtons[tool] = button
            stack.addArrangedSubview(button)
        }

        stack.addArrangedSubview(divider)
        configureIcon(
            colorButton,
            symbol: "circle.fill",
            label: AppLocalization.string("Annotation color"),
            action: #selector(colorClicked)
        )
        stack.addArrangedSubview(colorButton)
        configureIcon(
            widthButton,
            symbol: "line.3.horizontal",
            label: AppLocalization.string("Stroke width"),
            action: #selector(widthClicked)
        )
        stack.addArrangedSubview(widthButton)
        stack.addArrangedSubview(divider)
        configureIcon(
            undoButton,
            symbol: "arrow.uturn.backward",
            label: AppLocalization.string("Undo (⌘Z)"),
            action: #selector(undoClicked)
        )
        stack.addArrangedSubview(undoButton)
        configureIcon(
            redoButton,
            symbol: "arrow.uturn.forward",
            label: AppLocalization.string("Redo (⇧⌘Z)"),
            action: #selector(redoClicked)
        )
        stack.addArrangedSubview(redoButton)
        stack.addArrangedSubview(divider)
        configureIcon(
            moreButton,
            symbol: "square.and.pencil",
            label: AppLocalization.string("Edit in full editor"),
            action: #selector(moreClicked)
        )
        stack.addArrangedSubview(moreButton)

        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(AppLocalization.string("Quick annotations"))
        update(tool: .select, color: QuickAnnotationState().color, widthTitle: "M", canUndo: false, canRedo: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    private var divider: NSView {
        let view = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.heightAnchor.constraint(equalToConstant: 1).isActive = true
        view.widthAnchor.constraint(equalToConstant: 22).isActive = true
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.14).cgColor
        return view
    }

    private func configureIcon(_ button: FirstMouseButton, symbol: String, label: String, action: Selector) {
        button.bezelStyle = .inline
        button.isBordered = false
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        button.imagePosition = .imageOnly
        button.target = self
        button.action = action
        button.toolTip = label
        button.setAccessibilityLabel(label)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(equalToConstant: 30).isActive = true
        button.heightAnchor.constraint(equalToConstant: 30).isActive = true
        button.contentTintColor = .white
    }

    func update(
        tool: QuickAnnotationTool,
        color: CGColor,
        widthTitle: String,
        canUndo: Bool,
        canRedo: Bool
    ) {
        for (key, button) in toolButtons {
            let active = key == tool
            button.contentTintColor = active ? NSColor.white : NSColor.white.withAlphaComponent(0.72)
            button.wantsLayer = true
            button.layer?.cornerRadius = 6
            button.layer?.backgroundColor =
                active
                ? NSColor(srgbRed: 109 / 255, green: 96 / 255, blue: 232 / 255, alpha: 0.70).cgColor
                : NSColor.clear.cgColor
        }
        colorButton.contentTintColor = NSColor(cgColor: color) ?? .white
        widthButton.title = widthTitle
        widthButton.imagePosition = .noImage
        widthButton.font = .systemFont(ofSize: 11, weight: .semibold)
        undoButton.isEnabled = canUndo
        redoButton.isEnabled = canRedo
        undoButton.contentTintColor = canUndo ? .white : NSColor.white.withAlphaComponent(0.35)
        redoButton.contentTintColor = canRedo ? .white : NSColor.white.withAlphaComponent(0.35)
        widthButton.contentTintColor = .white
        moreButton.contentTintColor = .white
    }

    var fittingWidth: CGFloat { stack.fittingSize.width + 10 }
    var fittingHeight: CGFloat { stack.fittingSize.height + 12 }

    func hitButton(at point: NSPoint) -> NSButton? {
        let buttons: [NSButton] =
            Array(toolButtons.values) + [colorButton, widthButton, undoButton, redoButton, moreButton]
        return buttons.first { button in
            button.isEnabled && button.convert(button.bounds, to: self).contains(point)
        }
    }

    func performAction(at point: NSPoint) -> Bool {
        guard let button = hitButton(at: point) as? FirstMouseButton else { return false }
        button.performClick(nil)
        return true
    }

    @objc private func toolClicked(_ sender: NSButton) {
        let tools = QuickAnnotationTool.allCases
        guard tools.indices.contains(sender.tag) else { return }
        onSelectTool?(tools[sender.tag])
    }

    @objc private func colorClicked() { onCycleColor?() }
    @objc private func widthClicked() { onCycleWidth?() }
    @objc private func undoClicked() { onUndo?() }
    @objc private func redoClicked() { onRedo?() }
    @objc private func moreClicked() { onMoreEdit?() }
}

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
