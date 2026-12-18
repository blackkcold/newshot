import AppKit
import SharedKit
import SwiftUI

// MARK: - CaptureActionBarView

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

    private let copyButton = FirstMouseButton()
    private let copyMenuButton = FirstMouseButton()
    private let scanButton = FirstMouseButton()
    private let editButton = FirstMouseButton()
    private let pinButton = FirstMouseButton()
    private let liftButton = FirstMouseButton()
    private let stack = NSStackView()
    private let outerStack = NSStackView()
    private let contextStack = NSStackView()
    private var contextActions: [CaptureContextAction] = []
    private var contextButtons: [FirstMouseButton] = []
    private var overflowButton: FirstMouseButton?
    private var overflowActions: [CaptureContextAction] = []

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

        stack.setViews(
            [copyButton, copyMenuButton, scanButton, editButton, pinButton, liftButton],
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

        outerStack.orientation = .vertical
        outerStack.alignment = .centerX
        outerStack.distribution = .fill
        outerStack.spacing = DS.Space.s6
        outerStack.translatesAutoresizingMaskIntoConstraints = false
        outerStack.setViews([stack], in: .top)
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
        let full = max(base, context) + DS.Space.s10 * 2
        return liftButton.isHidden ? full : max(0, full - LiftActionBarLayout.liftSlotWidth)
    }

    /// 可由 Tab 依次进入的按钮；顺序与视觉顺序一致。
    var keyNavigableButtons: [NSButton] {
        [copyButton, scanButton, editButton, pinButton, liftButton]
            .filter { !$0.isHidden } + contextButtons.filter { !$0.isHidden }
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

    private func configureActionButtons() {
        configure(
            copyButton,
            title: AppLocalization.string("Copy Image"),
            symbol: "doc.on.doc",
            toolTip: AppLocalization.string("Copy the screenshot to the clipboard"),
            action: #selector(copyImage)
        )
        copyButton.keyEquivalent = "\r"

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

    /// 同步「摘取」与下拉菜单项的可见性。
    private func updateTransientAvailability() {
        liftButton.isHidden = !(allowsTransientActions && showsLiftInline)
        needsLayout = true
        superview?.needsLayout = true
    }

    /// Shows only actions produced by local recognition; passing an empty list
    /// must leave the base bar untouched, with no empty row or placeholder.
    func setContextActions(_ actions: [CaptureContextAction]) {
        guard actions.map(\.id) != contextActions.map(\.id) else { return }
        contextActions = actions
        contextButtons.forEach { $0.removeFromSuperview() }
        contextButtons.removeAll()
        overflowButton?.removeFromSuperview()
        overflowButton = nil
        overflowActions = []

        guard !actions.isEmpty else {
            contextStack.isHidden = true
            outerStack.setViews([stack], in: .top)
            needsLayout = true
            superview?.needsLayout = true
            return
        }

        let inline = Array(actions.prefix(CaptureContextActionBuilder.maximumInlineActions))
        for (index, action) in inline.enumerated() {
            let button = FirstMouseButton()
            configure(
                button,
                title: AppLocalization.string(action.titleKey),
                symbol: action.symbolName,
                toolTip: AppLocalization.string(action.titleKey),
                action: #selector(contextButtonClicked(_:))
            )
            button.tag = index
            button.controlSize = .small
            contextStack.addArrangedSubview(button)
            contextButtons.append(button)
        }

        overflowActions = Array(actions.dropFirst(CaptureContextActionBuilder.maximumInlineActions))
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
        outerStack.setViews([stack, contextStack], in: .top)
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

    override func hitTest(_ point: NSPoint) -> NSView? {
        if let button = hitButton(at: point) {
            return button
        }
        return super.hitTest(point)
    }

    /// Button under `point` in this view's coordinates, for deferred fallback clicks.
    func hitButton(at point: NSPoint) -> NSButton? {
        ([copyButton, copyMenuButton, scanButton, editButton, pinButton, liftButton]
            + contextButtons + (overflowButton.map { [$0] } ?? []))
            .first { !$0.isHidden && $0.convert($0.bounds, to: self).contains(point) }
    }

    func performAction(at point: NSPoint) -> Bool {
        var actions: [(NSButton, () -> Void)] = [
            (copyButton, { [weak self] in self?.onCopy?() }),
            (copyMenuButton, { [weak self] in self?.showCopyMenu() }),
            (scanButton, { [weak self] in self?.onScan?() }),
            (editButton, { [weak self] in self?.onEdit?() }),
            (pinButton, { [weak self] in self?.onPin?() }),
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
        guard
            let action = actions.first(where: { button, _ in
                !button.isHidden && button.convert(button.bounds, to: self).contains(point)
            })?.1
        else {
            return false
        }
        action()
        return true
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

    @objc private func copyImage() { onCopy?() }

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

    @objc private func scanSelection() { onScan?() }
    @objc private func editScreenshot() { onEdit?() }
    @objc private func pinImage() { onPin?() }
    @objc private func liftSelection() { onLift?() }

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
            let item = NSMenuItem(
                title: AppLocalization.string(action.titleKey),
                action: #selector(contextMenuItemSelected(_:)),
                keyEquivalent: ""
            )
            item.image = NSImage(systemSymbolName: action.symbolName, accessibilityDescription: nil)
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
