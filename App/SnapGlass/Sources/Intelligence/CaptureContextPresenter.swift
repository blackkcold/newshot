import AppKit
import SharedKit
import SwiftUI

/// A compact, non-activating action strip that appears after a screenshot when
/// local recognition produced something actionable. Nothing is shown when the
/// action list is empty; it never steals focus or auto-executes an action.
struct CaptureContextFollowUpView: View {
    let actions: [CaptureContextAction]
    let onAction: (CaptureContextAction) -> Void
    let onDismiss: () -> Void

    private var inlineActions: [CaptureContextAction] {
        Array(actions.prefix(CaptureContextActionBuilder.maximumInlineActions))
    }

    private var overflowActions: [CaptureContextAction] {
        Array(actions.dropFirst(CaptureContextActionBuilder.maximumInlineActions))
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
                    Label(LocalizedStringKey(action.titleKey), systemImage: action.symbolName)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .tint(DS.Semantic.orbitAccent.opacity(0.85))
                .accessibilityLabel(Text(LocalizedStringKey(action.titleKey)))
            }

            if !overflowActions.isEmpty {
                Menu {
                    ForEach(overflowActions) { action in
                        Button {
                            onAction(action)
                        } label: {
                            Label(LocalizedStringKey(action.titleKey), systemImage: action.symbolName)
                        }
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

    /// Shows the result-driven action bar near the top-right of the active screen.
    /// Empty actions are ignored: no placeholder UI is created.
    func showFollowUp(
        actions: [CaptureContextAction],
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

        let screenFrame = NSScreen.main?.visibleFrame ?? .zero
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

    /// Opens the local table review board for a directly captured image without
    /// opening the annotation editor. Failure and empty states live in ReviewBoard.
    func showReviewBoard(images: [CGImage]) {
        guard !images.isEmpty else { return }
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

    func windowWillClose(_ notification: Notification) {
        guard let panel = notification.object as? NSPanel else { return }
        let key = ObjectIdentifier(panel)
        reviewPanels.removeValue(forKey: key)
    }
}
