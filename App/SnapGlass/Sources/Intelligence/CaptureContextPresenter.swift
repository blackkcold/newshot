import AppKit
import PlusAPI
import SharedKit
import SwiftUI

/// A compact, non-activating action strip that appears after a screenshot when
/// local recognition produced something actionable. Nothing is shown when the
/// action list is empty; it never steals focus or auto-executes an action.
struct CaptureContextFollowUpView: View {
    let actions: [CaptureContextAction]
    let onAction: (CaptureContextAction) -> Void
    let onDismiss: () -> Void
    @ObservedObject private var capability = PlusCapabilityRegistry.shared

    private var displayedActions: [CaptureContextAction] {
        CaptureContextActionBuilder.refreshedForTableAvailability(
            actions,
            tableAvailable: capability.status(for: .tableAutomation).state == .authorized
        )
    }

    private var inlineActions: [CaptureContextAction] {
        Array(displayedActions.prefix(CaptureContextActionBuilder.maximumInlineActions))
    }

    private var overflowActions: [CaptureContextAction] {
        Array(displayedActions.dropFirst(CaptureContextActionBuilder.maximumInlineActions))
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(DS.Semantic.orbitAccent)
                .accessibilityHidden(true)

            ForEach(inlineActions) { action in
                Button {
                    onAction(action)
                } label: {
                    Label(
                        LocalizedStringKey(action.titleKey),
                        systemImage: action.displaySymbolName
                    )
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .tint(DS.Semantic.orbitAccent.opacity(0.85))
                .accessibilityLabel(
                    Text(
                        verbatim: action.isLocked
                            ? TableAutomationCopy.lockedActionTitle(
                                AppLocalization.string(action.titleKey)
                            )
                            : AppLocalization.string(action.titleKey)
                    )
                )
            }

            if !overflowActions.isEmpty {
                Menu {
                    ForEach(overflowActions) { action in
                        Button {
                            onAction(action)
                        } label: {
                            Label(
                                LocalizedStringKey(action.titleKey),
                                systemImage: action.displaySymbolName
                            )
                        }
                        .accessibilityLabel(
                            Text(
                                verbatim: action.isLocked
                                    ? TableAutomationCopy.lockedActionTitle(
                                        AppLocalization.string(action.titleKey)
                                    )
                                    : AppLocalization.string(action.titleKey)
                            )
                        )
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .accessibilityLabel(Text("More"))
            }

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Close"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.55), lineWidth: 0.7)
        }
    }
}

/// First-click-aware hosting view for a non-activating action strip.
@MainActor
private final class CaptureContextHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Presents capture-time actions without touching the screenshot shelf or
/// editor workspace state. The panel is excluded from screen capture and never
/// becomes the key window.
@MainActor
final class CaptureContextPresenter: NSObject, NSWindowDelegate {
    static let shared = CaptureContextPresenter()

    private var followUpPanel: NSPanel?
    private var followUpGeneration = 0
    private var followUpDismissTask: Task<Void, Never>?
    private var reviewPanels: [ObjectIdentifier: NSPanel] = [:]
    private var lockedTablePanel: NSPanel?
    private var inlineTablePanel: NSPanel?
    private var inlineTableModel: ReviewBoardModel?

    /// Shows the result-driven action bar near the top-right of the active screen.
    /// Empty actions are ignored: no placeholder UI is created.
    func showFollowUp(
        actions: [CaptureContextAction],
        anchorRect: CGRect? = nil,
        onAction: @escaping (CaptureContextAction) -> Void
    ) {
        dismissFollowUp()
        guard !actions.isEmpty else { return }
        followUpGeneration &+= 1
        let generation = followUpGeneration

        let view = CaptureContextFollowUpView(
            actions: actions,
            onAction: { [weak self] action in
                guard let self else { return }
                self.dismissFollowUp()
                onAction(action)
            },
            onDismiss: { [weak self] in self?.dismissFollowUp() }
        )
        let hosting = CaptureContextHostingView(rootView: view)
        hosting.layoutSubtreeIfNeeded()
        let fitting = hosting.fittingSize
        let size = CGSize(width: max(260, fitting.width), height: max(44, fitting.height))

        let panel = NSPanel(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.sharingType = .none
        panel.isMovableByWindowBackground = false
        panel.contentView = hosting
        panel.setContentSize(size)

        let screen =
            anchorRect.flatMap { rect in
                NSScreen.screens.first { $0.frame.intersects(rect) }
            } ?? NSScreen.main
        let screenFrame = screen?.visibleFrame ?? .zero
        let origin = CGPoint(
            x: screenFrame.maxX - size.width - 16,
            y: screenFrame.maxY - size.height - 16
        )
        panel.setFrameOrigin(origin)
        panel.orderFrontRegardless()
        followUpPanel = panel

        followUpDismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            guard !Task.isCancelled, let self, self.followUpGeneration == generation else { return }
            self.dismissFollowUp()
        }
    }

    func dismissFollowUp() {
        followUpDismissTask?.cancel()
        followUpDismissTask = nil
        followUpPanel?.orderOut(nil)
        followUpPanel?.close()
        followUpPanel = nil
    }

    /// Opens the neutral or provider-owned locked table surface without creating
    /// a `ReviewBoardModel` or discarding an existing read-only inline draft.
    func showLockedTable(anchorRect: CGRect? = nil) {
        inlineTableModel?.syncAuthorization()
        if let panel = lockedTablePanel {
            panel.makeKeyAndOrderFront(nil)
            SystemApplicationActivationController().requestActivation()
            return
        }
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 320),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        panel.title = AppLocalization.string("Table Recognition")
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.center()
        let locked = TableAutomationLockedView(
            onClose: { [weak panel] in panel?.close() }
        )
        panel.contentView = NSHostingView(rootView: locked)
        let key = ObjectIdentifier(panel)
        reviewPanels[key] = panel
        lockedTablePanel = panel
        panel.makeKeyAndOrderFront(nil)
        SystemApplicationActivationController().requestActivation()
        _ = anchorRect
    }

    /// Opens the local table review board for a directly captured image without
    /// opening the annotation editor. Failure and empty states live in ReviewBoard.
    func showReviewBoard(images: [CGImage]) {
        guard !images.isEmpty else { return }
        guard TableAutomationGate().isAuthorized else {
            showLockedTable()
            return
        }
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 740, height: 540),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.title = AppLocalization.string("Review Table")
        panel.isReleasedWhenClosed = false
        panel.center()
        panel.delegate = self
        let board = ReviewBoard(
            images: images,
            onClose: { [weak panel] in panel?.close() },
            onEnd: nil
        )
        let hosting = NSHostingView(rootView: board)
        panel.contentView = hosting
        let key = ObjectIdentifier(panel)
        reviewPanels[key] = panel
        panel.makeKeyAndOrderFront(nil)
        SystemApplicationActivationController().requestActivation()
    }

    // MARK: - In-place table (capture-time morph)

    /// Converts the captured image at its original screen location into an
    /// editable table card. The screenshot is the visual starting point; once
    /// OCR finishes the card fades in through the lightweight particle morph.
    func showInlineTable(image: CGImage, anchorRect: CGRect? = nil) {
        guard TableAutomationGate().isAuthorized else {
            showLockedTable(anchorRect: anchorRect)
            return
        }
        dismissInlineTable()
        let model = ReviewBoardModel(images: [image], onClose: {}, onEnd: nil)
        inlineTableModel = model
        let screen =
            anchorRect.flatMap { rect in
                NSScreen.screens.first { $0.frame.intersects(rect) }
            } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? .zero
        let placement = InlineTablePanelPlacement.resolve(
            InlineTablePanelPlacement.Input(
                anchorRect: anchorRect,
                visibleFrame: visible
            )
        )
        let panel = CaptureTablePanel(
            contentRect: placement.frame,
            styleMask: [.borderless, .nonactivatingPanel, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = false
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.sharingType = .none
        panel.isMovableByWindowBackground = true
        let root = InlineTableEditorView(
            model: model,
            image: image,
            onOpenFullEditor: { [weak self] in
                guard let self else { return }
                self.dismissInlineTable()
                self.showTableEditor(model: model, image: image)
            },
            onClose: { [weak self] in self?.dismissInlineTable() }
        )
        panel.contentView = NSHostingView(rootView: root)
        panel.setFrame(placement.frame, display: false)
        panel.makeKeyAndOrderFront(nil)
        inlineTablePanel = panel
        SystemApplicationActivationController().requestActivation()
    }

    func dismissInlineTable() {
        inlineTablePanel?.orderOut(nil)
        inlineTablePanel?.close()
        inlineTablePanel = nil
        inlineTableModel = nil
    }

    /// Expands the same table draft into the full table editor; edits and model
    /// state are preserved because the same ReviewBoardModel instance is hosted.
    func showTableEditor(model: ReviewBoardModel, image: CGImage) {
        model.syncAuthorization()
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 620),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.title = AppLocalization.string("Table Editor")
        panel.isReleasedWhenClosed = false
        panel.center()
        panel.delegate = self
        let board = ReviewBoard(
            model: model,
            onClose: { [weak panel] in panel?.close() }
        )
        panel.contentView = NSHostingView(rootView: board)
        let key = ObjectIdentifier(panel)
        reviewPanels[key] = panel
        panel.makeKeyAndOrderFront(nil)
        SystemApplicationActivationController().requestActivation()
    }

    func windowWillClose(_ notification: Notification) {
        guard let panel = notification.object as? NSPanel else { return }
        let key = ObjectIdentifier(panel)
        reviewPanels.removeValue(forKey: key)
        if panel === lockedTablePanel {
            lockedTablePanel = nil
        }
        if panel === inlineTablePanel {
            inlineTablePanel = nil
            inlineTableModel = nil
        }
    }
}

@MainActor
private final class CaptureTablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
