import AppKit
import SharedKit
import SwiftUI

// MARK: - CaptureActionBarView

// swiftlint:disable type_body_length
/// The unified capture dock: primary actions, result-driven context actions
/// and the collapsible markup tray share one HUD surface. There is no separate
/// left annotation rail, so small selections cannot produce two overlapping
/// panels.
final class CaptureActionBarView: NSVisualEffectView {
    var onCopy: (() -> Void)?
    var onCopyOriginal: (() -> Void)?
    var onEdit: (() -> Void)?
    var onPin: (() -> Void)?
    var onScan: (() -> Void)?
    var onMockupCopy: (() -> Void)?
    var onMockupEdit: (() -> Void)?
    /// 「摘取」：临时使用本次选区，不写任何普通副作用。
    var onLift: (() -> Void)?
    /// 下拉里的「收一组」：确认摘取并直接加入当前临时组。
    var onCollectGroup: (() -> Void)?
    /// 下拉里的「问选区」：只用于一次提问，不产出可拖动的原图。
    var onAskSelection: (() -> Void)?
    /// 结果驱动的截图时动作；没有任何识别结果时不会创建按钮。
    var onContextAction: ((CaptureContextAction) -> Void)?
    /// Unified dock callbacks for the collapsible markup tray.
    var onToggleMarkup: (() -> Void)?
    var onSelectQuickTool: ((QuickAnnotationTool) -> Void)?
    var onUndoQuickAnnotation: (() -> Void)?
    var onRedoQuickAnnotation: (() -> Void)?
    var onCycleQuickColor: (() -> Void)?
    var onCycleQuickWidth: (() -> Void)?
    var onMoreQuickEdit: (() -> Void)?

    /// 「摘取」是否可用（偏好开启、非录屏、非复用会话）。
    var allowsTransientActions = false {
        didSet {
            guard oldValue != allowsTransientActions else { return }
            updateTransientAvailability()
        }
    }

    /// 「摘取」是否留在栏内原位；`false` 时只能从下拉菜单进入。
    var showsLiftInline = true {
        didSet {
            guard oldValue != showsLiftInline else { return }
            updateTransientAvailability()
        }
    }

    /// Compact mode hides verbose button titles when the screen safe area is
    /// narrower than the ideal dock width.
    private(set) var isCompact = false

    private let copyButton = FirstMouseButton()
    private let copyMenuButton = FirstMouseButton()
    /// Kept for compatibility with callers; the manual scan button is no
    /// longer in the primary row because barcode detection is part of the
    /// automatic local recognition pass.
    private let scanButton = FirstMouseButton()
    private let editButton = FirstMouseButton()
    private let pinButton = FirstMouseButton()
    private let markupToggleButton = FirstMouseButton()
    private let liftButton = FirstMouseButton()
    private let stack = NSStackView()
    private let outerStack = NSStackView()
    private let contextStack = NSStackView()
    private let markupRow = NSStackView()
    private var contextActions: [CaptureContextAction] = []
    private var contextButtons: [FirstMouseButton] = []
    private var overflowButton: FirstMouseButton?
    private var overflowActions: [CaptureContextAction] = []
    private var capabilityObserver: CaptureActionBarCapabilityObserver?
    private var markupToolButtons: [QuickAnnotationTool: FirstMouseButton] = [:]
    private let quickColorButton = FirstMouseButton()
    private let quickWidthButton = FirstMouseButton()
    private let quickUndoButton = FirstMouseButton()
    private let quickRedoButton = FirstMouseButton()
    private let quickMoreButton = FirstMouseButton()
    private var markupExpanded = false
    private var lastQuickState = QuickAnnotationState()

    static let markupTools: [QuickAnnotationTool] = [
        .arrow, .rect, .ellipse, .pen, .highlight, .text,
    ]

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)

        material = .hudWindow
        // 宿主 `AreaSelectionPanel` 是 clear + 非 opaque：窗内没有可采样的内容，
        // `.withinWindow` 只会退化成一块灰底。改用 `.behindWindow` 采桌面，
        // 与 `PinnedToolbarView` 保持一致。
        blendingMode = .behindWindow
        // HUD 恒定深色：按钮标题等语义色据此解析，浅色系统下不会变成黑字。
        appearance = NSAppearance(named: .darkAqua)
        state = .active
        wantsLayer = true
        layer?.cornerRadius = DS.Corner.c10
        layer?.masksToBounds = true

        configureActionButtons()
        configureMarkupControls()
        capabilityObserver = CaptureActionBarCapabilityObserver { [weak self] in
            guard let self else { return }
            self.setContextActions(self.contextActions)
        }

        stack.setViews(
            [copyButton, copyMenuButton, editButton, pinButton, markupToggleButton, liftButton],
            in: .leading
        )
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.distribution = .fill
        stack.spacing = DS.Space.s8
        stack.translatesAutoresizingMaskIntoConstraints = false

        contextStack.orientation = .horizontal
        contextStack.alignment = .centerY
        contextStack.distribution = .fill
        contextStack.spacing = DS.Space.s6
        contextStack.translatesAutoresizingMaskIntoConstraints = false
        contextStack.isHidden = true

        markupRow.orientation = .horizontal
        markupRow.alignment = .centerY
        markupRow.distribution = .fill
        markupRow.spacing = DS.Space.s4
        markupRow.translatesAutoresizingMaskIntoConstraints = false
        markupRow.isHidden = true

        outerStack.orientation = .vertical
        outerStack.alignment = .centerX
        outerStack.distribution = .fill
        outerStack.spacing = DS.Space.s6
        outerStack.translatesAutoresizingMaskIntoConstraints = false
        outerStack.addArrangedSubview(stack)
        outerStack.addArrangedSubview(contextStack)
        outerStack.addArrangedSubview(markupRow)
        addSubview(outerStack)

        NSLayoutConstraint.activate([
            outerStack.topAnchor.constraint(equalTo: topAnchor, constant: DS.Space.s8),
            outerStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -DS.Space.s8),
            outerStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: DS.Space.s10),
            outerStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -DS.Space.s10),
        ])

        // 默认不展示「摘取」：由选区会话按偏好、录屏状态与布局结果打开。
        liftButton.isHidden = true

        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(
            AppLocalization.string("Screenshot Actions")
        )
    }

    /// 不含「摘取」时动作栏的实测宽度。
    ///
    /// 用固定槽位宽度反推，避免在 `layout` 里为了测量临时切换可见性造成循环。
    var ordinaryFittingWidth: CGFloat {
        let base = stack.fittingSize.width
        let context = contextStack.isHidden ? 0 : contextStack.fittingSize.width
        let markup = markupRow.isHidden ? 0 : markupRow.fittingSize.width
        let full = max(base, context, markup) + DS.Space.s10 * 2
        return liftButton.isHidden ? full : max(0, full - LiftActionBarLayout.liftSlotWidth)
    }

    /// Measured size of the whole unified dock including context actions and
    /// the expanded markup tray.
    var dockFittingSize: CGSize {
        layoutSubtreeIfNeeded()
        let width =
            max(
                stack.fittingSize.width,
                contextStack.isHidden ? 0 : contextStack.fittingSize.width,
                markupRow.isHidden ? 0 : markupRow.fittingSize.width
            ) + DS.Space.s10 * 2
        let height = outerStack.fittingSize.height + DS.Space.s8 * 2
        return CGSize(width: ceil(max(width, 1)), height: ceil(max(height, 44)))
    }

    /// 可由 Tab 依次进入的按钮；顺序与视觉顺序一致。
    var keyNavigableButtons: [NSButton] {
        [copyButton, editButton, pinButton, markupToggleButton, liftButton]
            .filter { !$0.isHidden } + contextButtons.filter { !$0.isHidden }
            + (markupExpanded ? markupRow.arrangedSubviews.compactMap { $0 as? NSButton }.filter { !$0.isHidden } : [])
    }

    /// 把键盘焦点交给第 `index` 个按钮；返回是否成功。
    @discardableResult
    func focusButton(at index: Int) -> Bool {
        let buttons = keyNavigableButtons
        guard buttons.indices.contains(index) else { return false }
        window?.makeFirstResponder(buttons[index])
        return true
    }

    /// 键盘焦点是否落在动作栏按钮上。
    var hasKeyFocusInside: Bool {
        guard let responder = window?.firstResponder as? NSButton else { return false }
        return keyNavigableButtons.contains { $0 === responder }
    }

    // swiftlint:disable:next function_body_length
    private func configureActionButtons() {
        configure(
            copyButton,
            title: AppLocalization.string("Copy Image"),
            symbol: "doc.on.doc",
            toolTip: AppLocalization.string("Copy the screenshot to the clipboard"),
            action: #selector(copyImage)
        )
        copyButton.keyEquivalent = "\r"
        copyButton.setAccessibilityLabel(AppLocalization.string("Copy Image"))

        copyMenuButton.bezelStyle = .inline
        copyMenuButton.isBordered = false
        copyMenuButton.image = NSImage(
            systemSymbolName: "chevron.down",
            accessibilityDescription: AppLocalization.string("More copy options")
        )
        copyMenuButton.imagePosition = .imageOnly
        copyMenuButton.target = self
        copyMenuButton.action = #selector(showCopyMenu)
        copyMenuButton.toolTip = AppLocalization.string("More copy options")
        copyMenuButton.widthAnchor.constraint(equalToConstant: 18).isActive = true

        configure(
            scanButton,
            title: AppLocalization.string("Scan Selection"),
            symbol: "qrcode.viewfinder",
            toolTip: AppLocalization.string("Scan the selected area for a QR code or barcode"),
            action: #selector(scanSelection)
        )
        scanButton.keyEquivalent = "s"
        scanButton.title = ""
        scanButton.imagePosition = .imageOnly
        scanButton.setAccessibilityLabel(AppLocalization.string("Scan Selection"))

        configure(
            editButton,
            title: AppLocalization.string("Edit Screenshot"),
            symbol: "pencil.and.outline",
            toolTip: AppLocalization.string("Open the screenshot in the annotation editor"),
            action: #selector(editScreenshot)
        )
        editButton.keyEquivalent = "e"
        editButton.title = ""
        editButton.imagePosition = .imageOnly
        editButton.setAccessibilityLabel(AppLocalization.string("Edit Screenshot"))

        configure(
            pinButton,
            title: AppLocalization.string("Pin Image"),
            symbol: "pin",
            toolTip: AppLocalization.string("Pin the screenshot as a floating panel"),
            action: #selector(pinImage)
        )
        pinButton.title = ""
        pinButton.imagePosition = .imageOnly
        pinButton.setAccessibilityLabel(AppLocalization.string("Pin Image"))
        // The pin shortcut is matched locally by `AreaTrackingView` so it can be
        // user-configured; a `keyEquivalent` here would bypass that and shadow it.

        configure(
            markupToggleButton,
            title: AppLocalization.string("Markup"),
            symbol: "pencil.tip",
            toolTip: AppLocalization.string("Markup"),
            action: #selector(markupToggleClicked)
        )
        markupToggleButton.title = ""
        markupToggleButton.imagePosition = .imageOnly
        markupToggleButton.setAccessibilityLabel(AppLocalization.string("Markup"))

        configure(
            liftButton,
            title: AppLocalization.string("Lift"),
            symbol: "arrow.up.right.square",
            toolTip: AppLocalization.string("Lift this selection for temporary use"),
            action: #selector(liftSelection)
        )
        // 固定 64×32 目标，文字居中；不带键等，避免占用原有快捷键。
        liftButton.image = nil
        liftButton.imagePosition = .noImage
        liftButton.font = NSFont.systemFont(ofSize: DS.Typography.t14, weight: .medium)
        liftButton.setAccessibilityLabel(AppLocalization.string("Lift"))
        liftButton.setAccessibilityHelp(
            AppLocalization.string("Temporary: the lifted content is not kept after you close it.")
        )
        NSLayoutConstraint.activate([
            liftButton.widthAnchor.constraint(equalToConstant: LiftActionBarLayout.liftButtonSize.width),
            liftButton.heightAnchor.constraint(equalToConstant: LiftActionBarLayout.liftButtonSize.height),
        ])
    }

    private func configureMarkupControls() {
        for tool in Self.markupTools {
            let button = FirstMouseButton()
            configureIcon(
                button,
                symbol: tool.symbolName,
                label: AppLocalization.string(tool.titleKey),
                action: #selector(markupToolClicked(_:))
            )
            button.tag = Self.markupTools.firstIndex(of: tool) ?? 0
            button.widthAnchor.constraint(equalToConstant: 26).isActive = true
            button.heightAnchor.constraint(equalToConstant: 26).isActive = true
            markupToolButtons[tool] = button
            markupRow.addArrangedSubview(button)
        }
        configureIcon(
            quickColorButton,
            symbol: "circle.fill",
            label: AppLocalization.string("Annotation color"),
            action: #selector(quickColorClicked)
        )
        quickColorButton.widthAnchor.constraint(equalToConstant: 26).isActive = true
        quickColorButton.heightAnchor.constraint(equalToConstant: 26).isActive = true
        markupRow.addArrangedSubview(quickColorButton)

        configureIcon(
            quickWidthButton,
            symbol: "line.3.horizontal",
            label: AppLocalization.string("Stroke width"),
            action: #selector(quickWidthClicked)
        )
        quickWidthButton.title = "M"
        quickWidthButton.imagePosition = .noImage
        quickWidthButton.font = .systemFont(ofSize: 11, weight: .semibold)
        quickWidthButton.widthAnchor.constraint(equalToConstant: 28).isActive = true
        quickWidthButton.heightAnchor.constraint(equalToConstant: 26).isActive = true
        markupRow.addArrangedSubview(quickWidthButton)

        configureIcon(
            quickUndoButton,
            symbol: "arrow.uturn.backward",
            label: AppLocalization.string("Undo (⌘Z)"),
            action: #selector(quickUndoClicked)
        )
        quickUndoButton.widthAnchor.constraint(equalToConstant: 26).isActive = true
        quickUndoButton.heightAnchor.constraint(equalToConstant: 26).isActive = true
        markupRow.addArrangedSubview(quickUndoButton)

        configureIcon(
            quickRedoButton,
            symbol: "arrow.uturn.forward",
            label: AppLocalization.string("Redo (⇧⌘Z)"),
            action: #selector(quickRedoClicked)
        )
        quickRedoButton.widthAnchor.constraint(equalToConstant: 26).isActive = true
        quickRedoButton.heightAnchor.constraint(equalToConstant: 26).isActive = true
        markupRow.addArrangedSubview(quickRedoButton)

        configureIcon(
            quickMoreButton,
            symbol: "square.and.pencil",
            label: AppLocalization.string("Edit in full editor"),
            action: #selector(quickMoreClicked)
        )
        quickMoreButton.widthAnchor.constraint(equalToConstant: 26).isActive = true
        quickMoreButton.heightAnchor.constraint(equalToConstant: 26).isActive = true
        markupRow.addArrangedSubview(quickMoreButton)

        updateQuickAnnotation(state: QuickAnnotationState(), expanded: false)
    }

    private func configure(
        _ button: NSButton,
        title: String,
        symbol: String,
        toolTip: String,
        action: Selector
    ) {
        button.title = title
        button.bezelStyle = .rounded
        button.target = self
        button.action = action
        button.toolTip = toolTip
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        button.imagePosition = .imageLeading
    }

    private func configureIcon(
        _ button: NSButton,
        symbol: String,
        label: String,
        action: Selector
    ) {
        button.bezelStyle = .inline
        button.isBordered = false
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        button.imagePosition = .imageOnly
        button.target = self
        button.action = action
        button.toolTip = label
        button.setAccessibilityLabel(label)
        button.contentTintColor = .white
    }

    /// 同步「摘取」与下拉菜单项的可见性。
    private func updateTransientAvailability() {
        liftButton.isHidden = !(allowsTransientActions && showsLiftInline)
        needsLayout = true
        superview?.needsLayout = true
    }

    // MARK: - Markup tray

    func updateQuickAnnotation(state: QuickAnnotationState, expanded: Bool) {
        lastQuickState = state
        if markupExpanded != expanded {
            markupExpanded = expanded
            markupRow.isHidden = !expanded
        }
        markupToggleButton.contentTintColor =
            (expanded || state.tool != .select)
            ? NSColor(srgbRed: 109 / 255, green: 96 / 255, blue: 232 / 255, alpha: 1)
            : .white
        markupToggleButton.toolTip =
            expanded ? AppLocalization.string("Hide markup") : AppLocalization.string("Markup")
        for (tool, button) in markupToolButtons {
            let active = tool == state.tool
            button.wantsLayer = true
            button.layer?.cornerRadius = 6
            button.layer?.backgroundColor =
                active
                ? NSColor(srgbRed: 109 / 255, green: 96 / 255, blue: 232 / 255, alpha: 0.70).cgColor
                : NSColor.clear.cgColor
            button.contentTintColor = active ? .white : NSColor.white.withAlphaComponent(0.78)
        }
        quickColorButton.contentTintColor = NSColor(cgColor: state.color) ?? .white
        quickWidthButton.title = state.widthTitle
        quickUndoButton.isEnabled = state.canUndo
        quickRedoButton.isEnabled = state.canRedo
        quickUndoButton.contentTintColor = state.canUndo ? .white : NSColor.white.withAlphaComponent(0.35)
        quickRedoButton.contentTintColor = state.canRedo ? .white : NSColor.white.withAlphaComponent(0.35)
        quickMoreButton.contentTintColor = .white
        needsLayout = true
        superview?.needsLayout = true
    }

    func setCompact(_ compact: Bool) {
        guard compact != isCompact else { return }
        isCompact = compact
        applyCompactState()
    }

    private func applyCompactState() {
        copyButton.title = isCompact ? "" : AppLocalization.string("Copy Image")
        copyButton.imagePosition = isCompact ? .imageOnly : .imageLeading
        for (index, button) in contextButtons.enumerated() {
            guard contextActions.indices.contains(index) else { continue }
            let action = contextActions[index]
            button.title = isCompact ? "" : AppLocalization.string(action.titleKey)
            button.imagePosition = isCompact ? .imageOnly : .imageLeading
            button.image = NSImage(
                systemSymbolName: action.displaySymbolName,
                accessibilityDescription: nil
            )
            let title = AppLocalization.string(action.titleKey)
            let accessibleTitle =
                action.isLocked
                ? TableAutomationCopy.lockedActionTitle(title)
                : title
            button.toolTip = accessibleTitle
            button.setAccessibilityLabel(accessibleTitle)
        }
        stack.spacing = isCompact ? DS.Space.s4 : DS.Space.s8
        contextStack.spacing = isCompact ? DS.Space.s4 : DS.Space.s6
        markupRow.spacing = isCompact ? DS.Space.s2 : DS.Space.s4
        needsLayout = true
        superview?.needsLayout = true
    }

    /// Shows only actions produced by local recognition; passing an empty list
    /// must leave the base bar untouched, with no empty row or placeholder.
    func setContextActions(_ actions: [CaptureContextAction]) {
        let resolved = CaptureContextActionBuilder.refreshedForTableAvailability(
            actions,
            tableAvailable: TableAutomationGate().isAuthorized
        )
        guard resolved != contextActions else { return }
        contextActions = resolved
        contextButtons.forEach { $0.removeFromSuperview() }
        contextButtons.removeAll()
        overflowButton?.removeFromSuperview()
        overflowButton = nil
        overflowActions = []

        guard !resolved.isEmpty else {
            contextStack.isHidden = true
            needsLayout = true
            superview?.needsLayout = true
            return
        }

        let inline = Array(resolved.prefix(CaptureContextActionBuilder.maximumInlineActions))
        for (index, action) in inline.enumerated() {
            let button = FirstMouseButton()
            let title = AppLocalization.string(action.titleKey)
            let accessibleTitle =
                action.isLocked
                ? TableAutomationCopy.lockedActionTitle(title)
                : title
            configure(
                button,
                title: isCompact ? "" : title,
                symbol: action.displaySymbolName,
                toolTip: accessibleTitle,
                action: #selector(contextButtonClicked(_:))
            )
            if isCompact { button.imagePosition = .imageOnly }
            button.tag = index
            button.controlSize = .small
            button.setAccessibilityLabel(accessibleTitle)
            contextStack.addArrangedSubview(button)
            contextButtons.append(button)
        }

        overflowActions = Array(resolved.dropFirst(CaptureContextActionBuilder.maximumInlineActions))
        if !overflowActions.isEmpty {
            let button = FirstMouseButton()
            configure(
                button,
                title: AppLocalization.string("More"),
                symbol: "ellipsis.circle",
                toolTip: AppLocalization.string("More"),
                action: #selector(contextMoreClicked(_:))
            )
            button.controlSize = .small
            contextStack.addArrangedSubview(button)
            overflowButton = button
        }

        contextStack.isHidden = false
        needsLayout = true
        superview?.needsLayout = true
    }

    /// Refreshes the pin tooltip with the currently configured shortcut.
    func updatePinShortcutHint() {
        let base = AppLocalization.string("Pin the screenshot as a floating panel")
        guard let shortcut = PinSelectionShortcut.current else {
            pinButton.toolTip = base
            return
        }
        pinButton.toolTip = "\(base) (\(shortcut))"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// 识别中：按钮文案换「识别中…」并禁用，避免重复起任务。
    func setScanning(_ isScanning: Bool) {
        let label =
            isScanning
            ? AppLocalization.string("Scanning…")
            : AppLocalization.string("Scan Selection")
        scanButton.toolTip = label
        scanButton.setAccessibilityLabel(label)
        scanButton.isEnabled = !isScanning
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {}

    override func rightMouseDown(with event: NSEvent) {}

    override func hitTest(_ point: NSPoint) -> NSView? {
        if let button = hitButton(at: point) {
            return button
        }
        return super.hitTest(point)
    }

    /// Button under `point` in this view's coordinates, for deferred fallback clicks.
    func hitButton(at point: NSPoint) -> NSButton? {
        let markupButtons = markupExpanded ? markupRow.arrangedSubviews.compactMap { $0 as? NSButton } : []
        return
            ([copyButton, copyMenuButton, editButton, pinButton, markupToggleButton, liftButton]
            + contextButtons + (overflowButton.map { [$0] } ?? []) + markupButtons)
            .first { !$0.isHidden && $0.convert($0.bounds, to: self).contains(point) }
    }

    func performAction(at point: NSPoint) -> Bool {
        var actions: [(NSButton, () -> Void)] = [
            (copyButton, { [weak self] in self?.onCopy?() }),
            (copyMenuButton, { [weak self] in self?.showCopyMenu() }),
            (editButton, { [weak self] in self?.onEdit?() }),
            (pinButton, { [weak self] in self?.onPin?() }),
            (markupToggleButton, { [weak self] in self?.onToggleMarkup?() }),
        ]
        if !liftButton.isHidden {
            actions.append((liftButton, { [weak self] in self?.onLift?() }))
        }
        for (index, button) in contextButtons.enumerated() {
            actions.append(
                (
                    button,
                    { [weak self] in
                        guard let self, self.contextActions.indices.contains(index) else { return }
                        self.onContextAction?(self.contextActions[index])
                    }
                ))
        }
        if let overflowButton {
            actions.append((overflowButton, { [weak self] in self?.showContextOverflowMenu() }))
        }
        if markupExpanded {
            for tool in Self.markupTools {
                if let button = markupToolButtons[tool] {
                    actions.append((button, { [weak self] in self?.onSelectQuickTool?(tool) }))
                }
            }
            actions.append((quickColorButton, { [weak self] in self?.onCycleQuickColor?() }))
            actions.append((quickWidthButton, { [weak self] in self?.onCycleQuickWidth?() }))
            actions.append((quickUndoButton, { [weak self] in self?.onUndoQuickAnnotation?() }))
            actions.append((quickRedoButton, { [weak self] in self?.onRedoQuickAnnotation?() }))
            actions.append((quickMoreButton, { [weak self] in self?.onMoreQuickEdit?() }))
        }
        guard
            let action = actions.first(where: { button, _ in
                !button.isHidden && button.isEnabled && button.convert(button.bounds, to: self).contains(point)
            })?.1
        else {
            return false
        }
        action()
        return true
    }

    @objc private func copyImage() { onCopy?() }

    @objc private func scanSelection() { onScan?() }

    @objc private func editScreenshot() { onEdit?() }

    @objc private func pinImage() { onPin?() }

    @objc private func liftSelection() { onLift?() }

    @objc private func markupToggleClicked() { onToggleMarkup?() }

    @objc private func markupToolClicked(_ sender: NSButton) {
        guard Self.markupTools.indices.contains(sender.tag) else { return }
        onSelectQuickTool?(Self.markupTools[sender.tag])
    }

    @objc private func quickColorClicked() { onCycleQuickColor?() }

    @objc private func quickWidthClicked() { onCycleQuickWidth?() }

    @objc private func quickUndoClicked() { onUndoQuickAnnotation?() }

    @objc private func quickRedoClicked() { onRedoQuickAnnotation?() }

    @objc private func quickMoreClicked() { onMoreQuickEdit?() }

    @objc private func showCopyMenu() {
        let menu = NSMenu()
        let copyOriginal = NSMenuItem(
            title: AppLocalization.string("Copy Original"),
            action: #selector(copyOriginalFromMenu),
            keyEquivalent: ""
        )
        copyOriginal.target = self
        menu.addItem(copyOriginal)

        let copyMockup = NSMenuItem(
            title: AppLocalization.string("Copy Beautified"),
            action: #selector(copyMockupFromMenu),
            keyEquivalent: "b"
        )
        copyMockup.keyEquivalentModifierMask = []
        copyMockup.target = self
        menu.addItem(copyMockup)

        menu.addItem(.separator())
        let editMockup = NSMenuItem(
            title: AppLocalization.string("Beautify and Edit…"),
            action: #selector(editMockupFromMenu),
            keyEquivalent: ""
        )
        editMockup.target = self
        menu.addItem(editMockup)

        // 临时入口放在原项之后，保持原有顺序与功能不变。
        if allowsTransientActions {
            menu.addItem(.separator())
            if !showsLiftInline {
                let lift = NSMenuItem(
                    title: AppLocalization.string("Lift"),
                    action: #selector(liftFromMenu),
                    keyEquivalent: ""
                )
                lift.target = self
                menu.addItem(lift)
            }
            let collect = NSMenuItem(
                title: AppLocalization.string("Collect a Group"),
                action: #selector(collectFromMenu),
                keyEquivalent: ""
            )
            collect.target = self
            menu.addItem(collect)
            if TransientIntent.askOnly.hasAvailableHost {
                let ask = NSMenuItem(
                    title: AppLocalization.string("Ask About Selection"),
                    action: #selector(askFromMenu),
                    keyEquivalent: ""
                )
                ask.target = self
                menu.addItem(ask)
            }
        }

        menu.popUp(
            positioning: nil,
            at: NSPoint(x: 0, y: copyMenuButton.bounds.height + 4),
            in: copyMenuButton
        )
    }

    @objc private func copyOriginalFromMenu() { onCopyOriginal?() }
    @objc private func copyMockupFromMenu() { onMockupCopy?() }
    @objc private func editMockupFromMenu() { onMockupEdit?() }
    @objc private func liftFromMenu() { onLift?() }
    @objc private func collectFromMenu() { onCollectGroup?() }
    @objc private func askFromMenu() { onAskSelection?() }

    @objc private func contextButtonClicked(_ sender: NSButton) {
        guard contextActions.indices.contains(sender.tag) else { return }
        onContextAction?(contextActions[sender.tag])
    }

    @objc private func contextMoreClicked(_ sender: NSButton) {
        showContextOverflowMenu()
    }

    @objc private func contextMenuItemSelected(_ sender: NSMenuItem) {
        guard overflowActions.indices.contains(sender.tag) else { return }
        onContextAction?(overflowActions[sender.tag])
    }

    private func showContextOverflowMenu() {
        guard let overflowButton else { return }
        let menu = NSMenu()
        for (index, action) in overflowActions.enumerated() {
            let title = AppLocalization.string(action.titleKey)
            let item = NSMenuItem(
                title: action.isLocked ? TableAutomationCopy.lockedActionTitle(title) : title,
                action: #selector(contextMenuItemSelected(_:)),
                keyEquivalent: ""
            )
            item.image = NSImage(
                systemSymbolName: action.displaySymbolName,
                accessibilityDescription: nil
            )
            item.tag = index
            item.target = self
            menu.addItem(item)
        }
        menu.popUp(
            positioning: nil,
            at: NSPoint(x: 0, y: overflowButton.bounds.height + 4),
            in: overflowButton
        )
    }
}
// swiftlint:enable type_body_length
