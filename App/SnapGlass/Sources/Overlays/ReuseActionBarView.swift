import AppKit
import SharedKit
import SwiftUI

// MARK: - 复用选区专用小栏

/// 「再摘同处」会话里唯一的操作栏。
///
/// 这个会话不出现普通动作栏：没有取色、扫码、置顶、双击复制或普通发布。
/// 只留三件事——重新框选、加入本组、取消。
final class ReuseActionBarView: NSVisualEffectView {
    /// 清掉旧框，回到待画状态。
    var onRedraw: (() -> Void)?
    /// 明确把这一张加入当前组；未画出有效框时保持禁用。
    var onJoin: (() -> Void)?
    /// 退出复用会话，保留已收下的组员。
    var onCancel: (() -> Void)?

    private let hintLabel = NSTextField(labelWithString: "")
    private let redrawButton = FirstMouseButton()
    private let joinButton = FirstMouseButton()
    private let cancelButton = FirstMouseButton()
    private let stack = NSStackView()

    /// 是否允许加入本组；空框或几何失配时为 `false`。
    var canJoin = false {
        didSet { joinButton.isEnabled = canJoin }
    }

    /// 栏内提示（例如「本组第 2 张」「屏幕布局已变化，请重新框选」）。
    var hint: String? {
        didSet {
            hintLabel.stringValue = hint ?? ""
            hintLabel.isHidden = hint == nil
            needsLayout = true
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)

        material = .hudWindow
        blendingMode = .behindWindow
        appearance = NSAppearance(named: .darkAqua)
        state = .active
        wantsLayer = true
        layer?.cornerRadius = DS.Corner.c10
        layer?.masksToBounds = true

        configure(
            redrawButton,
            title: AppLocalization.string("Redraw Area"),
            toolTip: AppLocalization.string("Draw the area again for this group"),
            action: #selector(redraw),
            isDefault: false
        )
        configure(
            joinButton,
            title: AppLocalization.string("Add to Group"),
            toolTip: AppLocalization.string("Add the confirmed area to the current group"),
            action: #selector(join),
            isDefault: true
        )
        configure(
            cancelButton,
            title: AppLocalization.string("Cancel"),
            toolTip: AppLocalization.string("Leave this area selection and keep the group"),
            action: #selector(cancel),
            isDefault: false
        )
        joinButton.isEnabled = false

        hintLabel.font = NSFont.systemFont(ofSize: DS.Typography.t12, weight: .regular)
        hintLabel.textColor = .secondaryLabelColor
        hintLabel.lineBreakMode = .byTruncatingTail
        hintLabel.isHidden = true
        hintLabel.setAccessibilityElement(false)

        stack.setViews([hintLabel, redrawButton, joinButton, cancelButton], in: .leading)
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.distribution = .fill
        stack.spacing = DS.Space.s8
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: DS.Space.s8),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -DS.Space.s8),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: DS.Space.s10),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -DS.Space.s10),
            joinButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 96),
        ])

        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(AppLocalization.string("Reuse Area Actions"))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// 可由 Tab 依次进入的按钮。
    var keyNavigableButtons: [NSButton] {
        [redrawButton, joinButton, cancelButton].filter { !$0.isHidden && $0.isEnabled }
    }

    /// 把键盘焦点交给第 `index` 个可用按钮。
    @discardableResult
    func focusButton(at index: Int) -> Bool {
        let buttons = keyNavigableButtons
        guard buttons.indices.contains(index) else { return false }
        window?.makeFirstResponder(buttons[index])
        return true
    }

    /// 焦点是否落在本栏按钮上。
    var hasKeyFocusInside: Bool {
        guard let responder = window?.firstResponder as? NSButton else { return false }
        return [redrawButton, joinButton, cancelButton].contains { $0 === responder }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        if let button = hitButton(at: point) {
            return button
        }
        return super.hitTest(point)
    }

    /// Enabled button under `point` in this view's coordinates, for deferred fallback clicks.
    func hitButton(at point: NSPoint) -> NSButton? {
        [redrawButton, joinButton, cancelButton]
            .first {
                !$0.isHidden && $0.isEnabled
                    && $0.convert($0.bounds, to: self).contains(point)
            }
    }

    /// 按坐标补派一次点击；用于事件绕过控件直接落到遮罩的情况。
    func performAction(at point: NSPoint) -> Bool {
        let actions: [(NSButton, () -> Void)] = [
            (redrawButton, { [weak self] in self?.onRedraw?() }),
            (joinButton, { [weak self] in self?.onJoin?() }),
            (cancelButton, { [weak self] in self?.onCancel?() }),
        ]
        guard
            let action = actions.first(where: { button, _ in
                !button.isHidden && button.isEnabled
                    && button.convert(button.bounds, to: self).contains(point)
            })?.1
        else { return false }
        action()
        return true
    }

    private func configure(
        _ button: NSButton,
        title: String,
        toolTip: String,
        action: Selector,
        isDefault: Bool
    ) {
        button.title = title
        button.bezelStyle = .rounded
        button.target = self
        button.action = action
        button.toolTip = toolTip
        button.font = NSFont.systemFont(ofSize: DS.Typography.t14, weight: isDefault ? .semibold : .regular)
        // 不设 Return 键等：这个会话里 Return 不派发任何动作，
        // 只有 Tab 聚焦后按空格才触发按钮。
        button.keyEquivalent = ""
        button.setAccessibilityLabel(title)
    }

    @objc private func redraw() { onRedraw?() }
    @objc private func join() { onJoin?() }
    @objc private func cancel() { onCancel?() }
}
