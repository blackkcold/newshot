import AppKit
import Dispatch
import Foundation

/// Owns the one temporary lift card and the one temporary group.
///
/// The workspace holds no history, no library rows and no shelf files. Capture hands it already
/// cropped pixels; the workspace decides where the card goes, what a drag publishes, and when the
/// content must be dropped. Everything here is main-actor confined.
@MainActor
final class LiftWorkspace: ObservableObject {
    static let shared = LiftWorkspace()

    @Published private(set) var card: LiftCardModel?
    @Published private(set) var collection: LiftCollectionModel?

    let cardPresenter = LiftPanelPresenter<LiftCardRootView>()
    let stripPresenter = LiftPanelPresenter<LiftStripView>()
    let pickerPresenter = LiftPanelPresenter<LiftPickerRootView>()
    let boardPresenter = LiftPanelPresenter<LiftBoardRootView>()

    private(set) var incoming: LiftIncoming?
    private(set) var activeDrag: LiftDragTicket?
    private(set) var suppressDepth = 0
    private(set) var isHiddenForSpace = false

    private var lifecycleTask: Task<Void, Never>?
    private var memoryPressureSource: DispatchSourceMemoryPressure?
    private var observers: [NSObjectProtocol] = []
    private(set) var keyboardCardID: UUID?
    private(set) var forcePreferredCardID: UUID?
    private var storedOnReuse: (@MainActor (LiftSeed) -> Void)?
    private var isPresentingConfirmation = false

    /// Whether the menu may offer "当前摘取 / 当前收集".
    var hasContent: Bool { card != nil || collection != nil }

    /// True while a capture is hiding every private surface.
    var isSuppressed: Bool { suppressDepth > 0 }

    var isSurfaceHidden: Bool { isSuppressed || isHiddenForSpace }

    /// Every Lift presenter has actually left the screen.
    ///
    /// The logical suppression flag alone is not enough to prove that a window
    /// is off-screen; sampling uses this real `isVisible` check.
    var areSurfacesActuallyHidden: Bool {
        !cardPresenter.isVisible && !stripPresenter.isVisible
            && !pickerPresenter.isVisible && !boardPresenter.isVisible
    }

    /// Records the one ticket a native drag session owns. Used by the delivery extension so the
    /// property itself stays read-only across files.
    func recordActiveDrag(_ ticket: LiftDragTicket) {
        activeDrag = ticket
    }

    /// Clears the drag ticket only if the same gesture still owns it.
    func clearActiveDrag(_ ticket: LiftDragTicket) {
        guard activeDrag == ticket else { return }
        activeDrag = nil
    }

    /// Lets the presentation extension ask for the full card while keeping the stored property
    /// read-only outside this file.
    func setPreferredCardPresentation(cardID: UUID?) {
        forcePreferredCardID = cardID
    }

    init() {
        cardPresenter.keyHandler = { [weak self] event in
            self?.handleCardKey(event) ?? false
        }
        stripPresenter.keyHandler = { [weak self] event in
            self?.handleStripKey(event) ?? false
        }
        pickerPresenter.keyHandler = { [weak self] event in
            self?.handlePickerKey(event) ?? false
        }
        boardPresenter.keyHandler = { [weak self] event in
            self?.handleBoardKey(event) ?? false
        }
        cardPresenter.onPointerInside = { [weak self] inside in
            guard let self, let card = self.card else { return }
            self.cardPointerChanged(inside, card: card)
        }
        stripPresenter.onPointerInside = { [weak self] inside in
            self?.stripPointerChanged(inside)
        }
        installObservers()
        installMemoryPressureMonitor()
    }

    // MARK: - Capture entry

    /// The documented capture → surface contract.
    func present(
        _ image: CGImage,
        seed: LiftSeed?,
        collect: Bool,
        onReuse: @escaping @MainActor (LiftSeed) -> Void
    ) {
        present(
            image,
            source: .transient(UUID()),
            seed: seed,
            collect: collect,
            onReuse: onReuse
        )
    }

    /// Shelf-originated lift. The source identity lets a removed card revoke this copy.
    func present(
        _ image: CGImage,
        source: LiftSourceIdentity,
        seed: LiftSeed?,
        collect: Bool,
        onReuse: @escaping @MainActor (LiftSeed) -> Void
    ) {
        guard FlowPreferences.shared.lift else { return }
        guard LiftBudget.pixelCount(of: image) > 0 else { return }
        storedOnReuse = onReuse
        isHiddenForSpace = false

        if collect, FlowPreferences.shared.batch {
            collectDirect(image: image, source: source, seed: seed, onReuse: onReuse)
            return
        }

        let candidate = LiftIncoming(
            image: image,
            source: source,
            seed: seed,
            onReuse: onReuse,
            receivedAt: Date(),
            collects: collect
        )
        if let card {
            // Never destroy what the user already has: the old card offers 加入 / 替换 / 取消.
            incoming = candidate
            card.offerReplacement()
            refreshSurfaces()
        } else {
            installCard(with: candidate)
            if collect {
                card?.markFeedback("Collecting is off in Settings", tone: .error)
                refreshSurfaces()
            }
        }
    }

    // MARK: - Surfaces

    /// Rebuilds every surface from the current models. Called after any state change that can
    /// move, resize, show or hide a panel.
    func refreshSurfaces() {
        guard !isSurfaceHidden else {
            hideSurfacesImmediately()
            return
        }
        presentCardSurface()
        presentStripSurface()
        presentPickerSurface()
        presentBoardSurface()
    }

    /// Hides every panel without dropping the session. Used by capture suppression and Space
    /// changes; the content stays until its own deadline.
    func hideSurfacesImmediately() {
        cardPresenter.hide(reduceMotion: true)
        stripPresenter.hide(reduceMotion: true)
        pickerPresenter.hide(reduceMotion: true)
        boardPresenter.hide(reduceMotion: true)
    }

    // MARK: - Suppression

    /// Nested suppression: the first call hides the surfaces, the last one restores them.
    func suppress() {
        suppressDepth += 1
        if suppressDepth == 1 {
            hideSurfacesImmediately()
        }
    }

    func resume() {
        guard suppressDepth > 0 else { return }
        suppressDepth -= 1
        guard suppressDepth == 0 else { return }
        refreshSurfaces()
    }

    // MARK: - Content lifecycle

    /// Drops the card and the group, including decoded pixels, queued tasks and panels.
    ///
    /// Copies already handed to another app or the pasteboard are outside this call.
    func clear() {
        lifecycleTask?.cancel()
        lifecycleTask = nil
        card?.close()
        card = nil
        collection?.invalidateAll(now: Date())
        collection = nil
        incoming = nil
        activeDrag = nil
        keyboardCardID = nil
        forcePreferredCardID = nil
        storedOnReuse = nil
        isHiddenForSpace = false
        cardPresenter.close()
        stripPresenter.close()
        pickerPresenter.close()
        boardPresenter.close()
    }

    /// The menu's single "show what is current" entry point.
    ///
    /// - Returns: `true` when something was brought back, `false` when there is nothing to show.
    @discardableResult
    func showCurrent() -> Bool {
        guard hasContent, !isSuppressed else { return false }
        isHiddenForSpace = false
        if let card {
            card.unfold(now: Date())
            forcePreferredCardID = card.id
        } else if let collection {
            collection.setStripHidden(false)
        }
        refreshSurfaces()
        return true
    }

    /// Revokes anything derived from a deleted or edited shelf card.
    func invalidateSource(_ source: LiftSourceIdentity) {
        if card?.source == source {
            closeCard()
        }
        guard let collection, collection.members.contains(where: { $0.source == source }) else {
            return
        }
        let now = Date()
        collection.invalidate(source: source, now: now)
        if collection.members.allSatisfy({ !$0.isValid }) {
            discardCollection()
        } else {
            // An open board would show the revoked picture; close it instead of redrawing a hole.
            boardPresenter.close()
            collection.setReviewing(false)
        }
        refreshSurfaces()
    }

}

@MainActor
extension LiftWorkspace {
    // MARK: - Card actions

    func selectContent(_ kind: LiftContentKind, on card: LiftCardModel) {
        card.select(kind)
        refreshSurfaces()
    }

    func requestKeyboard(for card: LiftCardModel) {
        keyboardCardID = card.id
        card.markFeedback("Keyboard · Tab moves, Esc closes", tone: .info)
        refreshSurfaces()
        cardPresenter.setKeyboard(true)
    }

    func keepAlive(_ card: LiftCardModel) {
        card.unfold(now: Date())
        card.clearFeedback()
        refreshSurfaces()
    }

    // MARK: - Group

    private func collectDirect(
        image: CGImage,
        source: LiftSourceIdentity,
        seed: LiftSeed?,
        onReuse: @escaping @MainActor (LiftSeed) -> Void
    ) {
        let now = Date()
        let collection = self.collection ?? LiftCollectionModel(now: now, seed: seed, onReuse: onReuse)
        self.collection = collection
        if let failure = collection.insert(image: image, seed: seed, source: source, now: now) {
            // The old group is untouched; the new pixels stay available on a card instead.
            let card = LiftCardModel(source: source, image: image, seed: seed, now: now)
            self.card = card
            card.markFeedback(
                collection.failureMessageKey ?? "Could not add to group",
                tone: .error
            )
        } else {
            collection.setSeed(seed, onReuse: onReuse)
        }
        startTicker()
        refreshSurfaces()
    }

    func collectCard(_ card: LiftCardModel) {
        guard FlowPreferences.shared.batch else {
            card.markFeedback("Collecting is off in Settings", tone: .error)
            refreshSurfaces()
            return
        }
        let now = Date()
        let collection =
            self.collection
            ?? LiftCollectionModel(
                now: now,
                seed: card.seed,
                onReuse: reuseClosure(for: card)
            )
        self.collection = collection
        if let failure = collection.insert(
            image: card.original,
            seed: card.seed,
            source: card.source,
            now: now
        ) {
            card.markFeedback(
                collection.failureMessageKey ?? "Could not add to group",
                tone: .error
            )
            refreshSurfaces()
            return
        }
        collection.setSeed(card.seed, onReuse: reuseClosure(for: card))
        closeCard()
    }

    func resolveReplacement(_ choice: LiftReplacementChoice) {
        guard let incoming, let card else { return }
        switch choice {
        case .cancel:
            cancelReplacement(card)
        case .replace:
            replaceReplacement(incoming, card: card)
        case .join:
            joinReplacement(incoming, card: card)
        }
        refreshSurfaces()
    }

    private func cancelReplacement(_ card: LiftCardModel) {
        incoming = nil
        card.clearReplacementOffer()
    }

    private func replaceReplacement(_ incoming: LiftIncoming, card: LiftCardModel) {
        guard incoming.collects else {
            showIncomingCard(incoming)
            return
        }
        guard FlowPreferences.shared.batch else {
            card.markFeedback("Collecting is off in Settings", tone: .error)
            self.incoming = nil
            card.clearReplacementOffer()
            return
        }
        guard insertIntoGroup(incoming, reuse: reuseClosure(for: card)) else {
            card.markFeedback(
                collection?.failureMessageKey ?? "Could not add to group",
                tone: .error
            )
            self.incoming = nil
            card.clearReplacementOffer()
            return
        }
        self.incoming = nil
        closeCard(refresh: false)
    }

    private func joinReplacement(_ incoming: LiftIncoming, card: LiftCardModel) {
        guard FlowPreferences.shared.batch else {
            card.markFeedback("Collecting is off in Settings", tone: .error)
            return
        }
        let now = Date()
        let collection =
            self.collection
            ?? LiftCollectionModel(
                now: now,
                seed: card.seed,
                onReuse: reuseClosure(for: card)
            )
        self.collection = collection
        guard
            collection.insert(
                image: card.original,
                seed: card.seed,
                source: card.source,
                now: now
            ) == nil
        else {
            card.markFeedback(
                collection.failureMessageKey ?? "Could not add to group",
                tone: .error
            )
            self.incoming = nil
            card.clearReplacementOffer()
            return
        }
        self.incoming = nil
        if incoming.collects {
            // The second lift also asked to collect; its own failure leaves the first item.
            _ = insertIntoGroup(incoming, reuse: reuseClosure(for: card))
            closeCard(refresh: false)
        } else {
            showIncomingCard(incoming)
        }
    }

    private func showIncomingCard(_ incoming: LiftIncoming) {
        let next = LiftCardModel(
            source: incoming.source,
            image: incoming.image,
            seed: incoming.seed,
            now: Date()
        )
        self.incoming = nil
        closeCard(refresh: false)
        card = next
        startTicker()
    }

    /// Inserts one incoming lift into the current or a fresh group.
    ///
    /// - Returns: `false` when the group refused it; the caller keeps whatever it already has.
    private func insertIntoGroup(
        _ incoming: LiftIncoming,
        reuse: @escaping @MainActor (LiftSeed) -> Void
    ) -> Bool {
        let now = Date()
        let collection =
            self.collection
            ?? LiftCollectionModel(
                now: now,
                seed: incoming.seed,
                onReuse: reuse
            )
        self.collection = collection
        if collection.insert(
            image: incoming.image,
            seed: incoming.seed,
            source: incoming.source,
            now: now
        ) != nil {
            collection.setFeedback(collection.failureMessageKey)
            return false
        }
        collection.setSeed(incoming.seed, onReuse: incoming.onReuse)
        return true
    }

    /// Ends the group after showing what will be dropped. Cancelling changes nothing.
    func endCollectionWithConfirmation() {
        guard collection != nil, !isPresentingConfirmation else { return }
        isPresentingConfirmation = true
        defer { isPresentingConfirmation = false }
        let alert = NSAlert()
        alert.messageText = AppLocalization.string("End this temporary group?")
        alert.informativeText = AppLocalization.string(
            "Ungrouped items are cleared from memory. Copies already dragged or copied elsewhere are not affected."
        )
        alert.addButton(withTitle: AppLocalization.string("End Group"))
        alert.addButton(withTitle: AppLocalization.string("Cancel"))
        alert.alertStyle = .warning
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        discardCollection()
        refreshSurfaces()
    }

    func discardCollection() {
        collection?.invalidateAll(now: Date())
        collection = nil
        boardPresenter.close()
        stripPresenter.close()
    }

    /// The review board already showed its own clear-consequences confirmation, so this path
    /// drops the group without a second alert. The board and the strip close with it.
    func endCollectionFromBoard() {
        guard collection != nil else { return }
        discardCollection()
        refreshSurfaces()
    }

    private func reuseClosure(for _: LiftCardModel) -> @MainActor (LiftSeed) -> Void {
        if let storedOnReuse { return storedOnReuse }
        return { _ in }
    }

    // MARK: - Card lifecycle

    private func installCard(with incoming: LiftIncoming) {
        let card = LiftCardModel(
            source: incoming.source,
            image: incoming.image,
            seed: incoming.seed,
            now: Date()
        )
        self.card = card
        self.incoming = nil
        forcePreferredCardID = nil
        startTicker()
        refreshSurfaces()
    }

    func closeCard(refresh: Bool = true) {
        card?.close()
        card = nil
        incoming = nil
        activeDrag = nil
        keyboardCardID = nil
        forcePreferredCardID = nil
        cardPresenter.close()
        pickerPresenter.close()
        if refresh {
            refreshSurfaces()
        }
        stopTickerIfEmpty()
    }

    // MARK: - Lifecycle ticker

    private func startTicker() {
        guard lifecycleTask == nil else { return }
        lifecycleTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                self.tick(now: Date())
                if !self.hasContent { return }
            }
        }
    }

    private func stopTickerIfEmpty() {
        guard !hasContent else { return }
        lifecycleTask?.cancel()
        lifecycleTask = nil
    }

    private func tick(now: Date) {
        var needsRelayout = false
        if let card {
            if card.isPointerInside || pickerPresenter.isVisible {
                card.touch(now: now)
            }
            switch card.evaluate(now: now) {
            case .expire:
                closeCard()
                return
            case .fold:
                needsRelayout = true
            case .none:
                break
            }
        }
        if let collection {
            if collection.isPointerInside || boardPresenter.isVisible {
                collection.touch(now: now)
            }
            if collection.evaluate(now: now) == .expire {
                discardCollection()
                refreshSurfaces()
                return
            }
        }
        if needsRelayout { refreshSurfaces() }
        stopTickerIfEmpty()
    }

    // MARK: - System boundaries

    fileprivate func installObservers() {
        let center = NotificationCenter.default
        observers.append(
            center.addObserver(
                forName: .flowPreferencesChanged,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.preferencesChanged() }
            }
        )
        observers.append(
            center.addObserver(
                forName: NSApplication.willTerminateNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.clear() }
            }
        )
        observers.append(
            center.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshSurfaces() }
            }
        )
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        observers.append(
            workspaceCenter.addObserver(
                forName: NSWorkspace.sessionDidResignActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                // Lock screen and account boundary: drop the pixels; unlocking never restores them.
                MainActor.assumeIsolated { self?.clear() }
            }
        )
        observers.append(
            workspaceCenter.addObserver(
                forName: NSWorkspace.screensDidSleepNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.clear() }
            }
        )
        observers.append(
            workspaceCenter.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.hasContent else { return }
                    self.isHiddenForSpace = true
                    self.hideSurfacesImmediately()
                }
            }
        )
    }

    private func preferencesChanged() {
        guard FlowPreferences.shared.lift else {
            clear()
            return
        }
        if let card, !FlowPreferences.shared.parts {
            if card.pickerKind != nil {
                card.cancelPicker()
                pickerPresenter.close()
            }
            if card.content == .subject || card.content == .region {
                card.select(.original)
            }
        }
        refreshSurfaces()
    }

    // MARK: - Memory pressure

    /// First response is to release derived caches; only critical pressure stops new members.
    fileprivate func installMemoryPressureMonitor() {
        let source = DispatchSource.makeMemoryPressureSource(
            eventMask: [.normal, .warning, .critical],
            queue: .main
        )
        source.setEventHandler { [weak self, weak source] in
            guard let self else { return }
            let events = source?.data ?? []
            MainActor.assumeIsolated { self.handleMemoryPressure(events) }
        }
        source.resume()
        memoryPressureSource = source
    }

    private func handleMemoryPressure(_ events: DispatchSource.MemoryPressureEvent) {
        guard events.contains(.warning) || events.contains(.critical) else {
            collection?.setMemoryConstrained(false)
            return
        }
        card?.trimDerivedCache()
        collection?.trimThumbnails()
        if events.contains(.critical) {
            collection?.setMemoryConstrained(true)
            card?.markFeedback("Low memory · collect or close what you need", tone: .error)
        }
    }
}
