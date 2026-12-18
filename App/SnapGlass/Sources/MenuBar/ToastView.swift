import AppKit
import SharedKit
import SwiftUI

/// A view that displays a toast notification.
///
/// Uses `.ultraThinMaterial` for a Liquid Glass effect.
public struct ToastView: View {
    /// The message to display.
    let message: ToastMessage

    /// The toast's icon, message, and optional action button.
    public var body: some View {
        HStack(spacing: DS.Space.s12) {
            Image(systemName: iconName)
                .foregroundColor(iconColor)
                .font(DS.Typography.icon)
                .accessibilityHidden(true)

            Text(message.message)
                .font(DS.Typography.toast)
                .foregroundColor(.primary)

            if let actionLabel = message.actionLabel, let action = message.action {
                Button(actionLabel) {
                    action()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(.horizontal, DS.Space.s16)
        .padding(.vertical, DS.Space.s12)
        .glassSurface(
            RoundedRectangle(cornerRadius: DS.Corner.c12, style: .continuous),
            elevation: .overlay
        )
    }

    /// The SF Symbol name for the toast type.
    private var iconName: String {
        switch message.type {
        case .success: return "checkmark.circle.fill"
        case .error: return "xmark.circle.fill"
        case .info: return "info.circle.fill"
        }
    }

    /// The color for the toast icon.
    private var iconColor: Color {
        switch message.type {
        case .success: return .green
        case .error: return .red
        case .info: return .blue
        }
    }
}

// MARK: - Toast Modifier

/// A view modifier that overlays a toast notification.
public struct ToastModifier: ViewModifier {
    /// The binding to the toast message.
    @Binding var toast: ToastMessage?
    /// The edge of the container where the toast appears.
    var edge: Edge = .top

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Overlays the toast on the modified content and animates it in and out.
    public func body(content: Content) -> some View {
        ZStack(alignment: edge == .top ? .top : .bottom) {
            content

            if let toast = toast {
                ToastView(message: toast)
                    .transition(.move(edge: edge).combined(with: .opacity))
                    .padding(Edge.Set(edge), DS.Space.s20)
                    .zIndex(100)
            }
        }
        .animation(
            reduceMotion ? nil : .spring(response: DS.Motion.slow, dampingFraction: 0.7),
            value: toast != nil
        )
    }
}

public extension View {
    /// Adds a toast notification overlay to the view.
    ///
    /// - Parameters:
    ///   - message: A binding to the toast message to display.
    ///   - edge: The edge of the container where the toast appears. Defaults to `.top`.
    /// - Returns: A view with the toast overlay.
    func toast(message: Binding<ToastMessage?>, edge: Edge = .top) -> some View {
        modifier(ToastModifier(toast: message, edge: edge))
    }
}

// MARK: - Windowless Failure Feedback

/// The toast content shown by ``SnapshotFailurePanel``.
private struct SnapshotFailureToastView: View {
    let message: ToastMessage
    let locale: Locale

    var body: some View {
        ToastView(message: message)
            .environment(\.locale, locale)
            // Leave room inside the transparent panel for the glass elevation shadow
            // without relying on a rectangular AppKit window shadow.
            .padding(16)
            .accessibilityElement(children: .contain)
    }
}

/// A hosting view that accepts the first click on a non-activating panel.
@MainActor
final class SnapshotFailureHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Shows a retryable static snapshot failure toast on its own.
///
/// The panel never activates the app or takes key focus. It sits on the visible area of the
/// screen under the pointer, replaces any previous failure, dismisses itself after the same
/// delay as an actionable toast, and is registered as a never-shared private surface so it
/// cannot enter the next screenshot even in developer or showcase modes.
@MainActor
final class SnapshotFailurePanel: NSPanel {
    /// How long the failure stays before dismissing itself.
    static let displayDuration: Duration = .seconds(6)

    private static let cardMaxWidth: CGFloat = 520
    private static let shadowInset: CGFloat = 16
    private static let screenMargin: CGFloat = 8

    private let hostingView: SnapshotFailureHostingView<SnapshotFailureToastView>
    private var dismissalTask: Task<Void, Never>?
    private var activeMessageID: UUID?
    private var onRetry: (@MainActor () -> Void)?

    init() {
        let initialMessage = ToastMessage(message: "", type: .error)
        let hosting = SnapshotFailureHostingView(
            rootView: SnapshotFailureToastView(
                message: initialMessage,
                locale: AppLocalization.locale()
            )
        )
        hostingView = hosting
        super.init(
            contentRect: CGRect(x: 0, y: 0, width: 1, height: 1),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        isMovable = false
        isMovableByWindowBackground = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        sharingType = .none
        hosting.focusRingType = .none
        // Keep AppKit from publishing a minimum content size computed at zero width.
        hosting.sizingOptions = []
        hosting.autoresizingMask = [.width, .height]
        contentView = hosting
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    override func orderFrontRegardless() {
        super.orderFrontRegardless()
        // The failure prompt is a private surface: never allow it into a screenshot.
        if sharingType != .none { sharingType = .none }
        TransientSurfaceRegistry.shared.register(
            self,
            privacy: .neverShared,
            restoresOnResume: false
        )
    }

    /// Shows the failure on the screen under the pointer, replacing any earlier failure.
    ///
    /// - Parameters:
    ///   - message: The localized error message.
    ///   - actionLabel: The localized retry label.
    ///   - onRetry: Invoked once for the current presentation when Retry is clicked.
    func present(
        message: String,
        actionLabel: String,
        onRetry: @escaping @MainActor () -> Void
    ) {
        dismissalTask?.cancel()
        dismissalTask = nil

        let messageID = UUID()
        let toast = ToastMessage(
            id: messageID,
            message: message,
            type: .error,
            actionLabel: actionLabel,
            action: { [weak self] in self?.retry(ifMessageID: messageID) }
        )
        activeMessageID = messageID
        self.onRetry = onRetry

        let locale = AppLocalization.locale()
        hostingView.rootView = SnapshotFailureToastView(message: toast, locale: locale)
        applyAppearance()

        let visible =
            Self.screenUnderPointer()?.visibleFrame
            ?? CGRect(x: 0, y: 0, width: 1_440, height: 900)
        let maxPanelWidth = min(
            Self.cardMaxWidth + 2 * Self.shadowInset,
            max(1, visible.width - 2 * Self.screenMargin)
        )
        let probe = NSHostingController(
            rootView: SnapshotFailureToastView(message: toast, locale: locale)
        )
        let ideal = probe.sizeThatFits(in: CGSize(width: 10_000, height: 10_000))
        let measured =
            ideal.width > maxPanelWidth
            ? probe.sizeThatFits(in: CGSize(width: maxPanelWidth, height: 10_000))
            : ideal
        let size = CGSize(
            width: max(1, min(measured.width, maxPanelWidth)),
            height: max(1, min(measured.height, max(1, visible.height - 2 * Self.screenMargin)))
        )
        setFrame(Self.panelFrame(for: size, in: visible), display: false)
        hostingView.needsDisplay = true
        orderFrontRegardless()

        dismissalTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: Self.displayDuration)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            self?.dismiss(ifMessageID: messageID)
        }
    }

    /// Hides the failure immediately and ignores any pending dismissal or retry callback.
    func dismiss() {
        guard activeMessageID != nil else { return }
        dismissalTask?.cancel()
        dismissalTask = nil
        activeMessageID = nil
        onRetry = nil
        orderOut(nil)
        TransientSurfaceRegistry.shared.unregister(self)
    }

    private func retry(ifMessageID messageID: UUID) {
        guard activeMessageID == messageID else { return }
        let retryAction = onRetry
        dismiss()
        retryAction?()
    }

    private func dismiss(ifMessageID messageID: UUID) {
        guard activeMessageID == messageID else { return }
        dismiss()
    }

    private func applyAppearance() {
        let rawValue =
            UserDefaults.standard.string(forKey: PreferenceKeys.appearanceMode)
            ?? PreferenceDefaults.appearanceMode
        switch AppearanceMode(rawValue: rawValue) ?? .system {
        case .system:
            appearance = nil
        case .light:
            appearance = NSAppearance(named: .aqua)
        case .dark:
            appearance = NSAppearance(named: .darkAqua)
        }
    }

    private static func screenUnderPointer() -> NSScreen? {
        let location = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(location) }
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

    private static func panelFrame(for size: CGSize, in visible: CGRect) -> CGRect {
        let margin = screenMargin
        let width = min(size.width, max(1, visible.width - 2 * margin))
        let height = min(size.height, max(1, visible.height - 2 * margin))
        let centeredX = visible.midX - width / 2
        let originX = min(
            max(centeredX, visible.minX + margin),
            max(visible.minX + margin, visible.maxX - margin - width)
        )
        return CGRect(x: originX, y: visible.minY + margin, width: width, height: height)
    }
}
