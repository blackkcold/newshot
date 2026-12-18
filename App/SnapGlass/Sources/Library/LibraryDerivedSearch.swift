import Combine
import Foundation
import LibraryCore

/// The library window's only writer into the shared on-device index.
///
/// Three rules keep the surface honest:
///
/// - `update(items:)` always receives the whole legal corpus for this library,
///   never the rows a filter happens to leave on screen.
/// - One search runs at a time. A late answer for an older query is dropped by
///   generation instead of replacing newer results.
/// - Results for an item disappear the moment that item is invalidated, so a
///   query that lands after a delete cannot surface text from it.
@MainActor
final class LibraryDerivedSearch: ObservableObject {
    @Published private(set) var phase: LibraryContentPhase = .idle
    @Published private(set) var hits: [DerivedHit] = []
    @Published private(set) var status = LibraryIndexStatus()
    /// Query the visible hits belong to.
    @Published private(set) var query = ""
    /// Bumped on every search, rebuild and reset. A hit is only opened while the
    /// generation it was produced from is still the current one.
    @Published private(set) var queryGeneration: UInt64 = 0
    /// Bumped when a row's effective title changes outside a corpus refresh, so
    /// the list redraws the visible name without moving the row or the cursor.
    @Published private(set) var titleRevision: UInt64 = 0

    private var searchTask: Task<Void, Never>?

    // MARK: - Corpus

    /// Replaces the indexed corpus with the full legal set for this library.
    ///
    /// - Parameters:
    ///   - items: Every item that may be searched. Callers pass the whole legal
    ///     corpus, never a filtered subset.
    ///   - libraryCount: Total items the window shows, so the coverage line can
    ///     explain the ones that are excluded instead of pretending they do not
    ///     exist.
    func update(items: [LibraryCore.LibraryItem], libraryCount: Int) {
        DerivedLibrary.shared.update(items: items)
        refreshStatus(items: items, libraryCount: libraryCount)
    }

    /// Re-reads how far this Mac got with each item.
    ///
    /// Called after an update and while the index sheet is open, so the coverage
    /// line can move without the user guessing.
    func refreshStatus(items: [LibraryCore.LibraryItem], libraryCount: Int? = nil) {
        var processed = 0
        var failed = 0
        for item in items {
            switch DerivedLibrary.shared.status(for: item.id)?.state {
            case .some(.complete), .some(.partial):
                processed += 1
            case .some(.failed):
                failed += 1
            default:
                break
            }
        }
        var next = status
        next.eligibleCount = items.count
        next.libraryCount = max(libraryCount ?? status.libraryCount, items.count)
        next.processedCount = processed
        next.failedCount = failed
        status = next
    }

    /// Stops the index from answering for `items` before their originals move.
    ///
    /// Deleting must not depend on this succeeding: a failure only makes the
    /// derived library refuse to answer, which is the conservative state.
    func invalidate(_ items: [LibraryCore.LibraryItem]) {
        guard !items.isEmpty else { return }
        DerivedLibrary.shared.invalidate(items)
        let ids = Set(items.map(\.id))
        hits.removeAll { ids.contains($0.item.id) }
        if hits.isEmpty, phase == .results { phase = .noResults }
    }

    // MARK: - Search

    /// Searches `items` for `rawQuery`.
    ///
    /// `items` is the current library scope — the user's section and filters
    /// applied, nothing else. Passing the scope is what makes "only my library"
    /// true even though the index may hold older ranges.
    func search(rawQuery: String, in items: [LibraryCore.LibraryItem]) {
        searchTask?.cancel()
        searchTask = nil
        queryGeneration &+= 1
        let generation = queryGeneration
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        query = trimmed

        guard FlowPreferences.shared.localIndex else {
            hits = []
            phase = .off
            return
        }
        guard !trimmed.isEmpty else {
            hits = []
            phase = .idle
            return
        }

        hits = []
        phase = .searching
        searchTask = Task { [weak self] in
            let results = await DerivedLibrary.shared.search(trimmed, in: items)
            guard let self, !Task.isCancelled, generation == self.queryGeneration else { return }
            self.hits = results
            self.phase = results.isEmpty ? .noResults : .results
        }
    }

    /// Re-evaluates whether content search is allowed at all.
    func refreshAvailability() {
        guard !FlowPreferences.shared.localIndex else { return }
        searchTask?.cancel()
        searchTask = nil
        queryGeneration &+= 1
        hits = []
        phase = .off
    }

    /// Drops results when the user leaves the content surface.
    func reset() {
        searchTask?.cancel()
        searchTask = nil
        queryGeneration &+= 1
        hits = []
        query = ""
        phase = FlowPreferences.shared.localIndex ? .idle : .off
    }

    // MARK: - Maintenance

    /// Rebuilds the asked range and re-runs the current query against `items`.
    ///
    /// Only this method ever passes a subset to the index, and only because the
    /// user chose that range in the status sheet.
    func rebuild(
        scope: LibraryRebuildScope,
        in items: [LibraryCore.LibraryItem],
        selection: Set<String>
    ) {
        let target = scope.items(in: items, selection: selection)
        guard !target.isEmpty else { return }
        DerivedLibrary.shared.rebuild(target)
        status.lastRebuild = LibraryRebuildRecord(
            scope: scope,
            itemCount: target.count,
            date: Date()
        )
        if !query.isEmpty {
            search(rawQuery: query, in: items)
        }
    }

    /// Empties the on-device index, including the suggested and kept titles in
    /// the derived overlay. Originals and the ordinary metadata stay.
    func clearIndex() {
        DerivedLibrary.shared.clear()
        searchTask?.cancel()
        searchTask = nil
        queryGeneration &+= 1
        hits = []
        query = ""
        phase = FlowPreferences.shared.localIndex ? .idle : .off
        status.lastRebuild = nil
    }

    // MARK: - Titles

    /// Effective suggested title, or `nil` when the user's own name wins.
    func title(for item: LibraryCore.LibraryItem) -> String? {
        DerivedLibrary.shared.title(for: item)
    }

    /// Records that the user took this row over, so no later suggestion may
    /// replace it. A cleared name stays cleared instead of being refilled.
    func markManualEdit(for item: LibraryCore.LibraryItem) {
        DerivedLibrary.shared.manualEdit(item)
        forgetHits(for: item.id)
        titleRevision &+= 1
    }

    /// Stops suggestions for one row; a kept name stays visible.
    ///
    /// Explicit action only — never reached from a drawing pass.
    func stopAutomaticTitle(for item: LibraryCore.LibraryItem) {
        LibraryDerivedBridge.stopAutomaticTitle(for: item)
        forgetHits(for: item.id)
        titleRevision &+= 1
    }

    /// Keeps the current suggestion as the user's own name.
    ///
    /// The value lives in the encrypted overlay, never in
    /// `recording-library.json`, and it is marked manual so a rebuild cannot
    /// overwrite it.
    func keepSuggestedTitle(for item: LibraryCore.LibraryItem) {
        guard let title = librarySuggestedTitle(item) else { return }
        DerivedLibrary.shared.setManualTitle(title, for: item)
        forgetHits(for: item.id)
        titleRevision &+= 1
    }

    /// Bumps the visible revision after the shared layer reports a new title.
    func noteTitleChange() {
        titleRevision &+= 1
    }

    private func forgetHits(for itemID: String) {
        hits.removeAll { $0.item.id == itemID }
        if hits.isEmpty, phase == .results { phase = .noResults }
    }

    /// Passages that support the row's current suggestion.
    ///
    /// The shared layer exposes a title but not the candidates it was built
    /// from, so this asks the same index for the title inside that one item.
    /// An empty answer is a real answer: the name was assembled without text
    /// the window may quote back.
    func titleEvidence(for item: LibraryCore.LibraryItem) async -> [DerivedHit] {
        // Only a live suggestion has candidates to show. A name the user kept
        // or typed is theirs, so quoting words back at them would be noise.
        guard let title = librarySuggestedTitle(item) else { return [] }
        return await DerivedLibrary.shared.search(title, in: [item])
    }
}
