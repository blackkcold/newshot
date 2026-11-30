import AppKit
import CaptureCore
import SharedKit

/// The app-side actions the fog menu can run.
///
/// The controller depends only on this protocol, so it never learns about
/// `CaptureViewModel` and its many collaborators. The view model is the single
/// implementation; there is no fake because the plan forbids test scaffolding
/// this round.
@MainActor
public protocol FogMenuActionDispatching: AnyObject {
    /// The availability snapshot taken when the menu opens.
    ///
    /// - Returns: The current capture, recording, and shelf state.
    func fogMenuAvailability() -> FogMenuAvailabilityInput

    /// Runs one action after the menu has fully left the screen.
    ///
    /// - Parameter action: The confirmed action.
    func performFogMenuAction(_ action: FogMenuActionID)
}

/// Drives one opening of the fog quick menu.
///
/// Responsibilities split cleanly: placement uses screen frames only (no
/// `NSScreen`), the surface owns the window, and this controller owns the state
/// machine, input monitors, lifecycle observers, and the guarantee that an
/// action runs only after the panel is off screen with capture exclusion applied.
@MainActor
final class FogMenuController {
    /// Where an opening currently is.
    private enum Phase {
        case closed
        case open
        case closing
    }

    /// Space kept free between the panel and the usable screen area.
    private static let placementMargin: CGFloat = 12
    /// Cap for the close fade, so a pathological style cannot stall dispatch.
    private static let maximumCloseDuration: TimeInterval = 0.18
    /// Cap for the post-`orderOut` settle, for the same reason.
    private static let maximumSettleDelay: TimeInterval = 0.06

    private let surfaceFactory: @MainActor () -> any FogMenuSurface
    private let dispatcher: @MainActor () -> (any FogMenuActionDispatching)?
    private let screenFrames: @MainActor () -> [CGRect]
    private let visibleFrames: @MainActor () -> [CGRect]
    private let mouseLocation: @MainActor () -> CGPoint
    private let reduceMotion: @MainActor () -> Bool
    private let reduceTransparency: @MainActor () -> Bool
    private let sleep: @MainActor (TimeInterval) async -> Void
    private let locale: @MainActor () -> Locale

    private var phase: Phase = .closed
    private var surface: (any FogMenuSurface)?
    private var model: FogMenuModel?
    private var didDispatch = false
    private var isDismissing = false
    private var keyboardMonitor: Any?
    private var mouseMonitor: Any?
    private var observers: [any NSObjectProtocol] = []
    private let logger = Logger(category: "fogMenu")

    /// Creates a controller.
    ///
    /// Every dependency is injected so placement, timing, and accessibility can
    /// be reasoned about in one place. The defaults read the live system.
    ///
    /// - Parameters:
    ///   - surfaceFactory: Builds a fresh surface per opening.
    ///   - dispatcher: Resolves the current action dispatcher, weakly.
    ///   - screenFrames: Display frames in the same order as `visibleFrames`.
    ///   - visibleFrames: Usable frames per display.
    ///   - mouseLocation: Pointer position in AppKit screen coordinates.
    ///   - reduceMotion: Whether the system asks for reduced motion.
    ///   - reduceTransparency: Whether the system asks for reduced transparency.
    ///   - sleep: Async delay used by the close sequence.
    ///   - locale: Locale injected into the SwiftUI tree.
    init(
        surfaceFactory: @escaping @MainActor () -> any FogMenuSurface,
        dispatcher: @escaping @MainActor () -> (any FogMenuActionDispatching)?,
        screenFrames: @escaping @MainActor () -> [CGRect] = { NSScreen.screens.map(\.frame) },
        visibleFrames: @escaping @MainActor () -> [CGRect] = { NSScreen.screens.map(\.visibleFrame) },
        mouseLocation: @escaping @MainActor () -> CGPoint = { NSEvent.mouseLocation },
        reduceMotion: @escaping @MainActor () -> Bool = {
            NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        },
        reduceTransparency: @escaping @MainActor () -> Bool = {
            NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        },
        sleep: @escaping @MainActor (TimeInterval) async -> Void = { seconds in
            try? await Task.sleep(for: .seconds(seconds))
        },
        locale: @escaping @MainActor () -> Locale = { AppLocalization.locale() }
    ) {
        self.surfaceFactory = surfaceFactory
        self.dispatcher = dispatcher
        self.screenFrames = screenFrames
        self.visibleFrames = visibleFrames
        self.mouseLocation = mouseLocation
        self.reduceMotion = reduceMotion
        self.reduceTransparency = reduceTransparency
        self.sleep = sleep
        self.locale = locale
    }

    // MARK: - Public entry points

    /// Opens the menu, or closes it when it is already open.
    func toggle() {
        switch phase {
        case .closed:
            present()
        case .open, .closing:
            dismiss(then: nil)
        }
    }

    /// Opens the menu at the pointer when the app state allows it.
    ///
    /// A capture or scrolling capture in progress is the documented reason to
    /// ignore the shortcut entirely: stacking a panel over the selection overlay
    /// would break both flows.
    func present() {
        guard phase == .closed else { return }
        guard let dispatcher = dispatcher() else {
            logger.warning("Fog menu skipped: no dispatcher")
            return
        }

        let configuration = FogMenuPreferences.load()
        let input = dispatcher.fogMenuAvailability()
        guard FogMenuPresentationPolicy.canOpen(configuration: configuration, input: input) else {
            logger.info("Fog menu skipped by presentation policy")
            return
        }

        let frames = screenFrames()
        guard !frames.isEmpty else {
            logger.warning("Fog menu skipped: no displays")
            return
        }
        let pointer = mouseLocation()
        guard pointer.x.isFinite, pointer.y.isFinite else { return }
        guard
            let displayIndex = ScreenshotShelfDisplayFollowPolicy.nearestDisplayIndex(
                for: pointer,
                displayFrames: frames
            )
        else { return }

        let screenFrame = frames[displayIndex]
        guard screenFrame.width > 0, screenFrame.height > 0,
            screenFrame.minX.isFinite, screenFrame.minY.isFinite
        else { return }

        let visible = visibleFrames()
        // A short or stale visible-frame list must not index out of bounds; the
        // screen frame is the documented fallback.
        let visibleFrame = visible.indices.contains(displayIndex) ? visible[displayIndex] : screenFrame
        let available = ScreenshotShelfGeometry.effectiveVisibleFrame(
            visibleFrame: visibleFrame,
            screenFrame: screenFrame
        )
        guard available.width > 0, available.height > 0,
            available.minX.isFinite, available.minY.isFinite
        else { return }

        let style = FogMenuVisualStyle.standard
            .fitted(in: available, margin: Self.placementMargin)
            .validated()
        let origin = FogMenuLayout.clampedOrigin(
            preferredCenter: pointer,
            panelSize: CGSize(width: style.panelDiameter, height: style.panelDiameter),
            visibleFrame: available,
            margin: Self.placementMargin
        )

        let items = FogMenuAvailabilityPolicy.items(for: configuration, input: input)
        let effects = FogMenuEffectPolicy.resolve(
            style: style,
            reduceMotion: reduceMotion(),
            reduceTransparency: reduceTransparency()
        )
        let model = FogMenuModel(
            items: items,
            style: style,
            effects: effects,
            locale: locale()
        )

        let surface = surfaceFactory()
        surface.onSelect = { [weak self] index in self?.activate(index: index) }
        surface.onDismiss = { [weak self] in self?.dismiss(then: nil) }
        surface.model = model

        self.surface = surface
        self.model = model
        didDispatch = false
        phase = .open

        surface.present(at: origin)
        installInputMonitors()
        installObservers()
        announce(
            AppLocalization.string("Quick menu, %d actions", items.count),
            priority: .medium
        )
        logger.info("Fog menu presented (actions=\(items.count), display=\(displayIndex))")
    }

    /// Runs one slot, or explains why it cannot run.
    ///
    /// An unavailable slot is never executed and never closes the menu: the
    /// highlight moves to it so the center label and VoiceOver both name the
    /// reason instead of failing silently.
    ///
    /// - Parameter index: Slot index to confirm.
    func activate(index: Int) {
        guard phase == .open, !didDispatch, let model, model.items.indices.contains(index) else {
            return
        }

        let item = model.items[index]
        guard item.isAvailable else {
            model.setHighlight(index)
            announceUnavailable(item)
            return
        }

        didDispatch = true
        let action = item.action
        dismiss { [weak self] in
            self?.dispatcher()?.performFogMenuAction(action)
        }
    }

    /// Closes the menu, then optionally runs a completion.
    ///
    /// Order is the safety contract and must not be rearranged:
    /// remove input, stop presenting, wait out the fade, `orderOut`, re-assert
    /// capture exclusion, settle at least one frame, release the surface, and
    /// only then run `completion`. Repeated calls are ignored while closing and
    /// after closing.
    ///
    /// - Parameter completion: Work to run after the panel is off screen.
    func dismiss(then completion: (() -> Void)?) {
        guard phase != .closed, !isDismissing else { return }
        isDismissing = true
        phase = .closing

        removeInputMonitors()
        removeObservers()

        let closeDuration = model?.effects.closeDuration ?? 0
        let settleDelay = model?.effects.settleDelay ?? FogMenuVisualStyle.standard.settleDelay
        model?.isPresented = false

        Task { @MainActor [weak self] in
            guard let self else { return }

            let closeDelay = min(max(closeDuration, 0), Self.maximumCloseDuration)
            if closeDelay > 0 {
                await self.sleep(closeDelay)
            }

            self.surface?.orderOut()
            self.surface?.assertSharingType()

            let settle = min(max(settleDelay, 0), Self.maximumSettleDelay)
            if settle > 0 {
                await self.sleep(settle)
            }

            // Releasing the model drops the hosted SwiftUI tree; releasing the
            // surface releases the panel window itself.
            self.surface?.model = nil
            self.surface = nil
            self.model = nil
            self.phase = .closed
            self.isDismissing = false
            completion?()
        }
    }

    // MARK: - Keyboard

    /// Handles a key while the panel is key, returning whether it was consumed.
    ///
    /// Decoding lives in `FogMenuKeyCommand`; this method only applies the result.
    ///
    /// - Parameter event: The key-down event from the local monitor.
    /// - Returns: `true` when the menu consumed the key.
    private func handleKeyDown(_ event: NSEvent) -> Bool {
        guard let command = FogMenuKeyCommand.command(for: event) else {
            // A modified key the menu does not own is another app-wide action
            // the user just invoked (a global capture or recording shortcut).
            // Close first so the menu cannot linger over that flow or be
            // captured, then let the key through unchanged.
            let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if modifiers.contains(.command) || modifiers.contains(.control) || modifiers.contains(.option) {
                dismiss(then: nil)
            }
            return false
        }
        perform(command)
        return true
    }

    /// Applies one decoded key command.
    ///
    /// - Parameter command: The command to run.
    private func perform(_ command: FogMenuKeyCommand) {
        switch command {
        case .dismiss:
            dismiss(then: nil)
        case .direction(let direction):
            highlight(direction: direction)
        case .step(let delta):
            stepHighlight(by: delta)
        case .confirm:
            activateHighlighted()
        case .slot(let index):
            activate(index: index)
        }
    }

    /// Moves the highlight to the slot nearest a cardinal direction.
    ///
    /// - Parameter direction: Requested direction.
    private func highlight(direction: FogMenuDirection) {
        guard let model else { return }
        model.setHighlight(
            FogMenuLayout.directionIndex(for: direction, count: model.items.count)
        )
    }

    /// Moves the highlight by a number of slots, wrapping around.
    ///
    /// - Parameter delta: Steps to move; positive is clockwise.
    private func stepHighlight(by delta: Int) {
        guard let model else { return }
        model.setHighlight(
            FogMenuLayout.nextIndex(
                from: model.highlightedIndex,
                delta: delta,
                count: model.items.count
            )
        )
    }

    /// Confirms the highlighted slot, if any.
    private func activateHighlighted() {
        guard let index = model?.highlightedIndex else { return }
        activate(index: index)
    }

    // MARK: - Monitors

    /// Installs the local key monitor and the global mouse monitor.
    private func installInputMonitors() {
        removeInputMonitors()

        keyboardMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            let handled = MainActor.assumeIsolated { self.handleKeyDown(event) }
            return handled ? nil : event
        }

        // A global mouse monitor sees clicks in other apps and on the desktop,
        // not inside SnapGlass; the panel's own dismiss gesture and the
        // didResignKey observer cover those. Mouse monitors do not need
        // accessibility permission.
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            Task { @MainActor in self?.dismiss(then: nil) }
        }
    }

    /// Removes both input monitors; safe to call repeatedly.
    private func removeInputMonitors() {
        if let keyboardMonitor {
            NSEvent.removeMonitor(keyboardMonitor)
            self.keyboardMonitor = nil
        }
        if let mouseMonitor {
            NSEvent.removeMonitor(mouseMonitor)
            self.mouseMonitor = nil
        }
    }

    // MARK: - Lifecycle observers

    /// Installs every observer that must close the menu without running an action.
    private func installObservers() {
        removeObservers()

        observe(NSWorkspace.didActivateApplicationNotification) { [weak self] in
            self?.dismissFromApplicationActivation()
        }
        observe(NSApplication.didResignActiveNotification) { [weak self] in
            self?.dismiss(then: nil)
        }
        observe(NSWorkspace.activeSpaceDidChangeNotification) { [weak self] in
            self?.dismiss(then: nil)
        }
        observe(NSApplication.didChangeScreenParametersNotification) { [weak self] in
            self?.dismiss(then: nil)
        }
        observe(NSWorkspace.screensDidSleepNotification) { [weak self] in
            self?.dismiss(then: nil)
        }
        observe(NSWorkspace.willSleepNotification) { [weak self] in
            self?.dismiss(then: nil)
        }
        observe(NSWorkspace.sessionDidResignActiveNotification) { [weak self] in
            self?.dismiss(then: nil)
        }
        observe(NSApplication.willTerminateNotification) { [weak self] in
            self?.dismiss(then: nil)
        }

        // The panel losing key focus means another SnapGlass window took over,
        // so the menu must not keep intercepting keys. Installed after
        // `makeKey()` so opening cannot dismiss itself. The panel is identified
        // by an `ObjectIdentifier` so the notification itself never crosses an
        // isolation boundary.
        let identity = surfaceIdentity()
        let resignToken = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let object = notification.object as AnyObject?,
                ObjectIdentifier(object) == identity
            else { return }
            Task { @MainActor in self?.dismiss(then: nil) }
        }
        observers.append(resignToken)
    }

    /// Identity of the current surface, used to match window notifications.
    ///
    /// - Returns: The surface's object identity, or `nil` when no surface exists.
    private func surfaceIdentity() -> ObjectIdentifier? {
        guard let surface else { return nil }
        return ObjectIdentifier(surface as AnyObject)
    }

    /// Dismisses when another app becomes frontmost, but not when SnapGlass is.
    ///
    /// The menu is non-activating, so its own appearance must not be read as a
    /// reason to close.
    private func dismissFromApplicationActivation() {
        let frontmost = NSWorkspace.shared.frontmostApplication
        guard frontmost?.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
        dismiss(then: nil)
    }

    /// Observes one notification and hops to the main actor for the handler.
    ///
    /// - Parameters:
    ///   - name: Notification name.
    ///   - action: Main-actor handler.
    private func observe(
        _ name: Notification.Name,
        action: @escaping @Sendable @MainActor () -> Void
    ) {
        let token = NotificationCenter.default.addObserver(
            forName: name,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in action() }
        }
        observers.append(token)
    }

    /// Removes every lifecycle observer; safe to call repeatedly.
    private func removeObservers() {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
    }

    // MARK: - Announcements

    /// Announces the reason an unavailable slot cannot run.
    ///
    /// - Parameter item: The slot the user tried to confirm.
    private func announceUnavailable(_ item: FogMenuItem) {
        let name = AppLocalization.string(item.action.localizationKey)
        guard let reason = item.unavailableReason else {
            announce(name, priority: .medium)
            return
        }
        announce(
            "\(name). \(AppLocalization.string(reason.localizationKey))",
            priority: .medium
        )
    }

    /// Posts a VoiceOver announcement; the system ignores it when VoiceOver is off.
    ///
    /// - Parameters:
    ///   - message: Text to read.
    ///   - priority: Announcement priority.
    private func announce(_ message: String, priority: NSAccessibilityPriorityLevel) {
        NSAccessibility.post(
            element: NSApplication.shared,
            notification: .announcementRequested,
            userInfo: [
                .announcement: message,
                .priority: priority.rawValue,
            ]
        )
    }
}
