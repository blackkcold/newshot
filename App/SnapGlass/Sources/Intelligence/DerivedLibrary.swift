import Combine
import Foundation
import HistoryCore
import LibraryCore
import OSLog

// MARK: - Library

/// The single writer and reader of this Mac's derived titles and passages.
///
/// Everything expensive happens off the main actor: media decoding belongs to the
/// evidence reader, encryption and disk writes to ``DerivedVault``, matching to
/// ``DerivedIndex``, and admission to ``DerivedWorkGate``. This class holds the
/// visible projection, applies consent, and makes sure a deletion is honoured
/// before an original file moves.
///
/// Precedence for a visible name is fixed: a name the user wrote wins, then a
/// name the user kept or locked, then a valid local suggestion, then the library's
/// type-and-date fallback. No suggestion is ever written into
/// `recording-library.json` or into a file name.
@MainActor
final class DerivedLibrary: ObservableObject {
    /// App-wide instance.
    static let shared = DerivedLibrary()

    /// Bumped when a visible suggested title may have changed.
    ///
    /// Readers redraw the name in place; the row, the cursor and the scroll
    /// position are untouched.
    @Published private(set) var titleRevision: UInt64 = 0

    /// Whether the store refuses to answer.
    ///
    /// Set when an invalidation could not be persisted. The honest state is to
    /// stop answering until the source list is reconciled, never to serve text
    /// that may belong to a deleted item.
    @Published private(set) var isSealed = false

    /// Coverage of the items this session has processed.
    @Published private(set) var coverage: [String: DerivedCoverage] = [:]

    private let vault: DerivedVault
    private let index: DerivedIndex
    private let processor: DerivedProcessor
    private let gate: DerivedWorkGate
    private let defaults: UserDefaults
    private let logger = Logger(subsystem: "com.snapglass", category: "derived.library")

    private var consent: DerivedConsentSnapshot
    private var corpus: [String: LibraryCore.LibraryItem] = [:]
    private var scopeByItem: [String: String] = [:]
    private var titles: [String: DerivedStoredTitle] = [:]
    private var loadedScopes: Set<String> = []
    private var pendingProducts: Set<UUID> = []
    private var jobs: [String: Task<Void, Never>] = [:]
    private var jobTokens: [String: UUID] = [:]
    private var observers: [NSObjectProtocol] = []
    private var didRegisterInvalidationDoor = false
    private var attemptedThisRun: Set<String> = []

    /// Creates the shared library over its default collaborators.
    ///
    /// - Parameters:
    ///   - vault: Encrypted store.
    ///   - index: In-memory matcher.
    ///   - processor: Off-main record builder.
    ///   - gate: Admission control for heavy work.
    ///   - defaults: Defaults that remember when each consent took effect.
    private init(
        vault: DerivedVault = .shared,
        index: DerivedIndex = DerivedIndex(),
        processor: DerivedProcessor = DerivedProcessor(),
        gate: DerivedWorkGate = .shared,
        defaults: UserDefaults = .standard
    ) {
        self.vault = vault
        self.index = index
        self.processor = processor
        self.gate = gate
        self.defaults = defaults
        consent = DerivedConsentReader.current()
        installObservers()
        registerInvalidationDoor()
    }

    // MARK: Corpus

    /// Replaces the corpus this library believes it owns.
    ///
    /// The caller passes the whole legal set for the library, never the rows a
    /// filter leaves on screen. Nothing is processed here: only a newly finished
    /// product and an explicit rebuild queue work.
    ///
    /// - Parameter items: Every item that may be searched.
    func update(items: [LibraryCore.LibraryItem]) {
        var next: [String: LibraryCore.LibraryItem] = [:]
        for item in items {
            next[item.id] = item
            scopeByItem[item.id] = DerivedScope.identifier(for: item)
        }
        corpus = next
        loadScopeStateIfNeeded()
        resolvePendingProducts()
        processNewlyArrivedItems()
    }

    // MARK: Search

    /// Runs one content query over `items`.
    ///
    /// - Parameters:
    ///   - query: Words as typed.
    ///   - items: Current library scope; the caller has already applied section,
    ///     date and type filters.
    /// - Returns: Ranked hits, empty when nothing is allowed or nothing matched.
    func search(_ query: String, in items: [LibraryCore.LibraryItem]) async -> [DerivedHit] {
        guard !isSealed, consent.allowsSearch else { return [] }
        let planned = DerivedQueryPlanner.plan(query)
        guard !planned.isEmpty else { return [] }

        let requestedConsent = consent
        let scope = DerivedSearchScope(
            items: items,
            consent: requestedConsent,
            scopeByItem: scopeByItem,
            title: title(for:)
        )
        guard !scope.entries.isEmpty else { return [] }
        let matches = await index.search(
            query: planned, entries: scope.entries, consent: requestedConsent, vault: vault
        )
        guard !Task.isCancelled, !isSealed, consent == requestedConsent,
            DerivedConsentReader.current() == requestedConsent
        else { return [] }
        return scope.hits(for: matches)
    }

    // MARK: Titles

    /// The effective local suggestion for `item`, or `nil` when it must not be shown.
    ///
    /// - Parameter item: Library row being drawn.
    /// - Returns: A suggestion, or `nil` when the user's own name or the fallback wins.
    func title(for item: LibraryCore.LibraryItem) -> String? {
        guard !isSealed, !DerivedTombstones.shared.isSealed(item.id) else { return nil }
        if hasOwnName(item) { return nil }
        guard let stored = titles[item.id] else { return nil }
        switch stored.kind {
        case .suppressed:
            return nil
        case .manual:
            return stored.text
        case .auto:
            guard consent.allowsTitle, stored.isValid(under: consent) else { return nil }
            let trimmed = stored.text?.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed?.isEmpty == false ? trimmed : nil
        }
    }

    /// Records that the user took this row over.
    ///
    /// The name the row shows is now the user's: no later automatic result may
    /// replace it, and a cleared name stays cleared instead of being refilled.
    /// Any queued or running job for the item is cancelled.
    ///
    /// - Parameter item: Library row the user edited.
    func manualEdit(_ item: LibraryCore.LibraryItem) {
        let id = item.id
        cancelJob(id)
        let stored = DerivedStoredTitle(
            kind: .manual,
            text: nil,
            version: (titles[id]?.version ?? 0) + 1,
            generatedAt: nil,
            consentEpoch: consent.epoch,
            policyVersion: consent.policyVersion,
            locators: []
        )
        titles[id] = stored
        publishTitleChange()
        persistTitle(stored, for: item)
    }

    /// Stores a name the user kept from a suggestion.
    ///
    /// The value lives in the encrypted overlay, never in the ordinary metadata
    /// file, and it is marked manual so a rebuild cannot overwrite it.
    ///
    /// - Parameters:
    ///   - title: Text the user kept.
    ///   - item: Library row it belongs to.
    func setManualTitle(_ title: String, for item: LibraryCore.LibraryItem) {
        guard let sanitized = DerivedTitlePolicy.sanitize(title) else {
            manualEdit(item)
            return
        }
        let id = item.id
        cancelJob(id)
        let stored = DerivedStoredTitle(
            kind: .manual,
            text: sanitized,
            version: (titles[id]?.version ?? 0) + 1,
            generatedAt: nil,
            consentEpoch: consent.epoch,
            policyVersion: consent.policyVersion,
            locators: []
        )
        titles[id] = stored
        publishTitleChange()
        persistTitle(stored, for: item)
    }

    /// Where the name `item` shows came from, for a badge or a menu label.
    ///
    /// This applies the same precedence as ``title(for:)``, so the answer always
    /// describes what the row is actually drawing:
    ///
    /// - the user's own name in the ordinary metadata wins, and reads as
    ///   ``DerivedTitleOrigin/manual``;
    /// - a name kept from a suggestion reads as ``DerivedTitleOrigin/kept``;
    /// - a valid local suggestion reads as ``DerivedTitleOrigin/auto``;
    /// - a suppressed, locked-empty, invalid or absent record reads as
    ///   ``DerivedTitleOrigin/none``.
    ///
    /// - Parameter item: Library row being drawn.
    /// - Returns: The origin of the visible name, never `nil`.
    func titleOrigin(for item: LibraryCore.LibraryItem) -> DerivedTitleOrigin {
        guard !isSealed, !DerivedTombstones.shared.isSealed(item.id) else { return .none }
        if hasOwnName(item) { return .manual }
        guard let stored = titles[item.id] else { return .none }
        switch stored.kind {
        case .suppressed:
            return .none
        case .manual:
            return stored.origin
        case .auto:
            guard consent.allowsTitle, stored.isValid(under: consent) else { return .none }
            return stored.origin
        }
    }

    /// Lets this row take an automatic title again.
    ///
    /// The manual lock and a previous "no more suggestions" are cleared, the title
    /// version is bumped so every job already queued or running for this row is
    /// refused, and nothing is scanned now: the next finished product or rebuild is
    /// the first thing that may produce a name.
    ///
    /// A name the user already wrote is never touched. The ordinary metadata keeps
    /// its display name, and a name the user had kept from a suggestion stays
    /// visible as ``DerivedTitleOrigin/kept`` until a later result replaces it.
    ///
    /// Calling this on a row that is already open for suggestions changes nothing,
    /// so it is safe to use it as an action from a menu that is drawn repeatedly.
    ///
    /// - Parameter item: Library row the user allowed suggestions for.
    /// - Returns: Whether automatic naming may run for the row afterwards.
    @discardableResult
    func allowAutomaticTitle(for item: LibraryCore.LibraryItem) -> Bool {
        guard !isSealed else { return false }
        if isAutomaticallyTitled(item) { return consent.allowsTitle }
        let id = item.id
        cancelJob(id)
        let previous = titles[id]
        let carriedText = previous?.origin == .kept ? previous?.text : nil
        let stored = DerivedStoredTitle(
            kind: .auto,
            text: carriedText,
            version: (previous?.version ?? 0) + 1,
            // `nil` marks a carried-forward kept name; a generated result always
            // stamps its own date.
            generatedAt: nil,
            consentEpoch: consent.epoch,
            policyVersion: consent.policyVersion,
            locators: previous?.locators ?? []
        )
        titles[id] = stored
        publishTitleChange()
        persistTitle(stored, for: item)
        return automaticTitleAllowed(for: item)
    }

    /// Whether this row may take an automatic title, without changing anything.
    ///
    /// This is the query form: a menu that only needs a checkmark must call it
    /// instead of ``allowAutomaticTitle(for:)``, which clears the lock.
    ///
    /// - Parameter item: Library row being inspected.
    /// - Returns: `true` when a later result may be generated for the row.
    func automaticTitleAllowed(for item: LibraryCore.LibraryItem) -> Bool {
        guard !isSealed, consent.allowsTitle, !DerivedTombstones.shared.isSealed(item.id) else {
            return false
        }
        return isAutomaticallyTitled(item)
    }

    /// Stops or resumes automatic naming for one row.
    ///
    /// Passing `false` is the "this row keeps my name" action: a name the user
    /// kept from a suggestion stays visible, and no new result is written. Passing
    /// `true` is ``allowAutomaticTitle(for:)``.
    ///
    /// - Parameters:
    ///   - allowed: Whether the row may take automatic titles.
    ///   - item: Library row being changed.
    func setAutomaticTitleAllowed(_ allowed: Bool, for item: LibraryCore.LibraryItem) {
        if allowed {
            _ = allowAutomaticTitle(for: item)
            return
        }
        let id = item.id
        cancelJob(id)
        let previous = titles[id]
        let keptText = previous?.origin == .kept ? previous?.text : nil
        // A kept name is the user's own; suppressing suggestions must not hide it.
        let stored = DerivedStoredTitle(
            kind: keptText == nil ? .suppressed : .manual,
            text: keptText,
            version: (previous?.version ?? 0) + 1,
            generatedAt: nil,
            consentEpoch: consent.epoch,
            policyVersion: consent.policyVersion,
            locators: previous?.locators ?? []
        )
        titles[id] = stored
        publishTitleChange()
        persistTitle(stored, for: item)
    }

    // MARK: Invalidation and maintenance

    /// Stops the store from answering for `items` before their originals move.
    ///
    /// The tombstone is set synchronously, so a query that is already running
    /// cannot return text from an item the user just deleted.
    ///
    /// - Parameter items: Rows that are being deleted, replaced or removed.
    func invalidate(_ items: [LibraryCore.LibraryItem]) {
        guard !items.isEmpty else { return }
        let ids = items.map(\.id)
        DerivedTombstones.shared.seal(ids)
        applyInvalidation(ids)
    }

    /// Rebuilds the derived data for `items`.
    ///
    /// Only this method processes content the user already had; nothing scans an
    /// existing library on its own.
    ///
    /// - Parameter items: Items the user chose to rebuild.
    func rebuild(_ items: [LibraryCore.LibraryItem]) {
        guard !isSealed else { return }
        guard consent.allowsTitle || consent.allowsPassageText else { return }
        for item in items {
            guard !DerivedTombstones.shared.isSealed(item.id), isProcessable(item) else { continue }
            scheduleProcessing(item, mode: .rebuild)
        }
    }

    /// Empties the derived store. Originals and ordinary metadata stay.
    func clear() {
        for job in jobs.values { job.cancel() }
        jobs.removeAll()
        jobTokens.removeAll()
        titles.removeAll()
        coverage.removeAll()
        pendingProducts.removeAll()
        loadedScopes.removeAll()
        scopeByItem.removeAll()
        attemptedThisRun.removeAll()
        DerivedTombstones.shared.clear()
        publishTitleChange()
        Task { [weak self] in
            guard let self else { return }
            await self.index.clear()
            await self.vault.clearAll()
            self.isSealed = false
        }
    }

    /// Coverage of one item, for a status line.
    ///
    /// - Parameter itemID: Library item identifier.
    /// - Returns: Coverage, or `nil` when the item was never processed here.
    func status(for itemID: String) -> DerivedCoverage? {
        coverage[itemID]
    }

    /// Whether heavy derived work is paused right now.
    ///
    /// - Returns: `true` while a recording, low power mode, thermal pressure or a
    ///   user-visible job owns the machine.
    func workIsPaused() async -> Bool {
        await gate.isPaused()
    }
}

// MARK: - Background work and invalidation

extension DerivedLibrary {
    // MARK: Observers

    private func installObservers() {
        let center = NotificationCenter.default
        observers.append(
            center.addObserver(forName: .flowPreferencesChanged, object: nil, queue: .main) { _ in
                Task { @MainActor in DerivedLibrary.shared.refreshConsent() }
            }
        )
        observers.append(
            center.addObserver(forName: .recordingFinishedProduct, object: nil, queue: .main) { note in
                guard let product = note.object as? DerivedFinishedProduct else { return }
                Task { @MainActor in DerivedLibrary.shared.handleFinishedProduct(product) }
            }
        )
    }

    /// Claims this store's place before the first deletion of the session.
    ///
    /// The door is synchronous and its handler captures nothing, so registering
    /// here cannot race a deletion and cannot keep this class alive past the app.
    private func registerInvalidationDoor() {
        guard !didRegisterInvalidationDoor else { return }
        didRegisterInvalidationDoor = true
        DerivedInvalidationDoor.shared.register { ids, subject, _ in
            let keys = ids.map { id -> String in
                subject == .recording ? "rec:\(id.uuidString)" : "shot:\(id.uuidString)"
            }
            DerivedTombstones.shared.seal(keys)
            Task { @MainActor in DerivedLibrary.shared.applyInvalidation(keys) }
        }
    }

    /// Applies a finished product that the capture layer really published.
    ///
    /// The event is only a candidate: the corpus row is checked again, and an
    /// item that is offline, incomplete or protected never reaches the reader.
    private func handleFinishedProduct(_ product: DerivedFinishedProduct) {
        guard !isSealed, consent.allowsTitle || consent.allowsPassageText else { return }
        guard let item = corpusItem(forSessionID: product.sessionID) else {
            pendingProducts.insert(product.sessionID)
            return
        }
        guard isProcessable(item) else { return }
        scheduleProcessing(item, mode: .newProduct)
    }

    private func refreshConsent() {
        let next = DerivedConsentReader.current()
        let previous = consent
        consent = next
        guard previous != next else { return }
        logger.debug("Derived consent changed")

        if previous.index && !next.index {
            dropContent()
        } else if previous.text && !next.text {
            dropPassages()
        }
        if previous.autoTitle && !next.autoTitle {
            dropAutoTitles()
        }
        if next.isEmpty {
            for job in jobs.values { job.cancel() }
            jobs.removeAll()
            jobTokens.removeAll()
            // A name the user wrote is theirs, not derived data: it stays.
            titles = titles.filter { $0.value.kind == .manual }
            coverage.removeAll()
            Task { [weak self] in await self?.index.clear() }
        }
        publishTitleChange()
        // A new grant never scans the existing library: only a newly finished
        // product or an explicit rebuild queues work.
        resolvePendingProducts()
    }

    // MARK: Processing

    private func scheduleProcessing(
        _ item: LibraryCore.LibraryItem,
        mode: DerivedProcessor.Mode
    ) {
        let id = item.id
        guard !isSealed, !DerivedTombstones.shared.isSealed(id) else { return }
        let context = DerivedProcessor.Context(
            scopeID: scopeByItem[id] ?? DerivedScope.identifier(for: item),
            consent: consent,
            titleVersion: titles[id]?.version ?? 0,
            sourceRevision: revision(of: item)
        )
        attemptedThisRun.insert(id)
        cancelJob(id)
        let token = UUID()
        jobTokens[id] = token
        jobs[id] = Task { [weak self] in
            guard let self else { return }
            defer { self.finishJob(id, token: token) }
            do {
                let record = try await self.processor.process(item: item, mode: mode, context: context)
                try Task.checkCancellation()
                guard let record else { return }
                await self.commit(record, under: context.consent, baseVersion: context.titleVersion)
            } catch is CancellationError {
                return
            } catch {
                self.logger.debug("Derived work stopped for one item")
            }
        }
    }

    /// Drops a finished job only when it is still the current one.
    private func finishJob(_ id: String, token: UUID) {
        guard jobTokens[id] == token else { return }
        jobTokens[id] = nil
        jobs[id] = nil
    }

    private func commit(
        _ record: DerivedRecord,
        under consent: DerivedConsentSnapshot,
        baseVersion: Int
    ) async {
        guard !isSealed, !DerivedTombstones.shared.isSealed(record.itemID) else { return }
        // Re-check on the main actor, which is the single writer for this store.
        guard self.consent == consent else { return }
        guard (titles[record.itemID]?.version ?? 0) == baseVersion else { return }
        if let item = corpus[record.itemID], revision(of: item) != record.sourceRevision {
            return
        }
        // A row the user took over keeps its name. Authorised passages may still
        // land so search improves, but no generated title is written over the lock;
        // ``allowAutomaticTitle(for:)`` is the only way to clear it.
        var stored = record
        switch titles[record.itemID]?.kind {
        case .manual, .suppressed:
            stored.title = nil
        default:
            break
        }
        let key = DerivedWriteKey(
            scopeID: stored.scopeID,
            itemID: stored.itemID,
            sourceRevision: stored.sourceRevision,
            titleVersion: baseVersion,
            consentEpoch: consent.epoch,
            policyVersion: consent.policyVersion
        )
        do {
            _ = try await vault.commitIfCurrent(key: key, record: stored)
        } catch {
            logger.debug("Derived record was refused as stale or unavailable")
            return
        }
        await index.adopt(stored)
        coverage[stored.itemID] = stored.coverage
        if let title = stored.title {
            titles[stored.itemID] = title
            publishTitleChange()
        }
    }

    private func cancelJob(_ id: String) {
        jobs[id]?.cancel()
        jobs[id] = nil
        jobTokens[id] = nil
    }

    private func resolvePendingProducts() {
        guard !pendingProducts.isEmpty else { return }
        for sessionID in Array(pendingProducts) {
            guard let item = corpusItem(forSessionID: sessionID) else { continue }
            pendingProducts.remove(sessionID)
            guard isProcessable(item) else { continue }
            scheduleProcessing(item, mode: .newProduct)
        }
    }

    /// Processes material that appeared after the user allowed processing.
    ///
    /// The timestamp is written the first time a consent combination is in force,
    /// so an existing library is never scanned: only items dated after that moment
    /// are queued, and each is attempted once per run.
    private func processNewlyArrivedItems() {
        guard !isSealed, consent.allowsTitle || consent.allowsPassageText else { return }
        let enabledAt = consent.enabledAt(in: defaults)
        for item in corpus.values {
            guard item.date >= enabledAt else { continue }
            guard !DerivedTombstones.shared.isSealed(item.id) else { continue }
            guard jobs[item.id] == nil, titles[item.id] == nil else { continue }
            guard !attemptedThisRun.contains(item.id) else { continue }
            guard isProcessable(item) else { continue }
            scheduleProcessing(item, mode: .newProduct)
        }
    }

    private func corpusItem(forSessionID sessionID: UUID) -> LibraryCore.LibraryItem? {
        if let direct = corpus["rec:\(sessionID.uuidString)"] { return direct }
        return corpus.values.first { item in
            guard let group = item.recordingGroup else { return false }
            return group.memberSessionIDs.contains(sessionID)
        }
    }

    // MARK: Scope state

    private func loadScopeStateIfNeeded() {
        var wanted: Set<String> = []
        for item in corpus.values {
            let scope = scopeByItem[item.id] ?? DerivedScope.identifier(for: item)
            if !loadedScopes.contains(scope) { wanted.insert(scope) }
        }
        for scope in wanted {
            loadedScopes.insert(scope)
            Task { [weak self] in
                guard let self else { return }
                let stored = (try? await self.vault.titles(scopeID: scope)) ?? [:]
                let scopedCoverage = await self.vault.coverage(scopeID: scope)
                self.mergeScopeState(titles: stored, coverage: scopedCoverage)
            }
        }
    }

    private func mergeScopeState(
        titles stored: [String: DerivedStoredTitle],
        coverage scopedCoverage: [String: DerivedCoverage]
    ) {
        var changed = false
        for (itemID, title) in stored where corpus[itemID] != nil {
            guard !DerivedTombstones.shared.isSealed(itemID) else { continue }
            if titles[itemID] != title {
                titles[itemID] = title
                changed = true
            }
        }
        for (itemID, value) in scopedCoverage where corpus[itemID] != nil {
            coverage[itemID] = value
        }
        if changed { publishTitleChange() }
    }

    // MARK: Consent maintenance

    private func dropContent() {
        dropPassages()
    }

    private func dropPassages() {
        for job in jobs.values { job.cancel() }
        jobs.removeAll()
        jobTokens.removeAll()
        Task { [weak self] in
            guard let self else { return }
            await self.index.clear()
            await self.vault.dropPassages()
        }
    }

    private func dropAutoTitles() {
        titles = titles.filter { $0.value.kind != .auto }
        Task { [weak self] in
            await self?.vault.dropAutoTitles()
        }
    }

    // MARK: Invalidation

    private func applyInvalidation(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        var sealed = Set(ids)
        // A manual group is its own row: deleting one of its member sessions must
        // also hide the group's derived title and passages.
        for (itemID, item) in corpus {
            guard let group = item.recordingGroup else { continue }
            guard
                sealed.contains(where: { key in
                    group.memberSessionIDs.contains { "rec:\($0.uuidString)" == key }
                })
            else { continue }
            sealed.insert(itemID)
        }
        DerivedTombstones.shared.seal(sealed)
        for id in sealed { cancelJob(id) }
        titles = titles.filter { !sealed.contains($0.key) }
        coverage = coverage.filter { !sealed.contains($0.key) }
        attemptedThisRun.subtract(sealed)
        pendingProducts = Set(
            pendingProducts.filter { sessionID in
                !sealed.contains("rec:\(sessionID.uuidString)")
            })
        publishTitleChange()

        var byScope: [String: [String]] = [:]
        for id in sealed {
            guard let scope = scopeByItem[id] else { continue }
            byScope[scope, default: []].append(id)
        }
        Task { [weak self] in
            guard let self else { return }
            await self.index.remove(sealed)
            var success = true
            for (scope, itemIDs) in byScope {
                let removed = await self.vault.remove(scopeID: scope, itemIDs: itemIDs)
                success = success && removed
            }
            if !success {
                // The original deletion is never blocked by this, but the derived
                // store must not answer again until it is reconciled.
                await self.vault.seal()
                self.isSealed = true
            }
        }
    }

    // MARK: Helpers

    private func publishTitleChange() {
        titleRevision &+= 1
        NotificationCenter.default.post(name: .derivedLibraryTitlesDidChange, object: self)
    }

    private func persistTitle(_ title: DerivedStoredTitle, for item: LibraryCore.LibraryItem) {
        let scope = scopeByItem[item.id] ?? DerivedScope.identifier(for: item)
        scopeByItem[item.id] = scope
        loadedScopes.insert(scope)
        Task { [weak self] in
            guard let self else { return }
            do {
                _ = try await self.vault.storeTitle(scopeID: scope, itemID: item.id, title: title)
            } catch {
                self.logger.debug("Derived title could not be persisted")
            }
        }
    }

    private func hasOwnName(_ item: LibraryCore.LibraryItem) -> Bool {
        guard let group = item.recordingGroup else { return false }
        return !group.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Whether no lock or suppression stands in the way of a new suggestion.
    private func isAutomaticallyTitled(_ item: LibraryCore.LibraryItem) -> Bool {
        switch titles[item.id]?.kind {
        case .manual, .suppressed:
            return false
        case .auto, nil:
            return true
        }
    }

    private func isProcessable(_ item: LibraryCore.LibraryItem) -> Bool {
        guard consent.allowsTitle || consent.allowsPassageText else { return false }
        switch item {
        case .screenshot(let entry):
            return !entry.isProtected && !entry.textContent.isEmpty
        case .recording(let group):
            return group.state == .complete && !group.segments.isEmpty
        }
    }
}
