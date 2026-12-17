import AppKit
import Foundation
import LibraryCore

// MARK: - Content search orchestration

@MainActor
extension LibraryViewModel {
    // MARK: - Corpus

    /// Everything this library may hand to the on-device index.
    ///
    /// Protected screenshots and recordings that are offline or incomplete are
    /// filtered out here, once, so no later count, excerpt or suggestion can
    /// quote them. This list is independent of the user's section, date and
    /// type filters.
    var derivedCorpus: [LibraryCore.LibraryItem] {
        let shots = unfilteredScreenshots.map(LibraryCore.LibraryItem.screenshot)
        let recordings = recordingGroups.map(LibraryCore.LibraryItem.recording)
        return (shots + recordings).filter(libraryAllowsContent)
    }

    /// Items the window knows about, whether or not they may be searched.
    var derivedLibraryCount: Int {
        unfilteredScreenshots.count + recordingGroups.count
    }

    /// The search scope: what the user can see, narrowed to what may be read.
    ///
    /// Both halves matter. The visible half keeps "only my library" honest under
    /// the current section and filters; the readable half keeps protected,
    /// offline and unfinished items out of the candidate set entirely, so a hit
    /// can never quote them even if an older index pass still holds them.
    var contentScopeItems: [LibraryCore.LibraryItem] {
        scopeItems.filter(libraryAllowsContent)
    }

    /// Replaces the indexed corpus with the whole legal set.
    ///
    /// Never call this with `filteredItems`: narrowing the list on screen must
    /// not tell the library that the hidden rows are gone.
    func syncDerivedCorpus() {
        derived.update(items: derivedCorpus, libraryCount: derivedLibraryCount)
    }

    // MARK: - Query

    /// Runs the content query after the input settles.
    ///
    /// A marked (composing) input method run is skipped: sending it would search
    /// half a word and then search again when the candidate is committed.
    func contentQueryChanged() {
        guard searchMode == .content else { return }
        guard !isComposingText else { return }
        searchTask?.cancel()
        let query = searchText
        let items = contentScopeItems
        searchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled, let self else { return }
            self.derived.search(rawQuery: query, in: items)
        }
    }

    /// Re-runs the current query without debounce, for a filter or preference
    /// change the user already committed.
    func restartContentSearch() {
        guard searchMode == .content else { return }
        searchTask?.cancel()
        derived.search(rawQuery: searchText, in: contentScopeItems)
    }

    func searchModeChanged() {
        selectedHitID = nil
        evidence.stop()
        // The batch bar belongs to rows the content surface does not draw.
        cancelSelection()
        if searchMode == .titles {
            derived.reset()
            searchTextChanged()
        } else {
            derived.refreshAvailability()
            restartContentSearch()
        }
    }

    /// Leaves the content surface without losing the typed query, so the
    /// ordinary lookup can answer the same words.
    func switchToTitleSearch() {
        guard searchMode != .titles else { return }
        searchMode = .titles
        searchModeChanged()
    }

    func preferencesChanged() {
        derived.refreshAvailability()
        guard searchMode == .content else { return }
        restartContentSearch()
    }

    // MARK: - Scope text

    /// "This library · Last 7 days · 38 of 40 items".
    var contentScopeSummary: String {
        var parts = [AppLocalization.string("This library")]
        if section != .all {
            parts.append(Self.sectionName(section))
        }
        if filter.favouritesOnly {
            parts.append(AppLocalization.string("Favourites"))
        }
        parts.append(
            AppLocalization.string(
                "%@ of %@ items",
                String(contentScopeItems.count),
                String(derivedLibraryCount)
            )
        )
        return parts.joined(separator: " · ")
    }

    /// Header subtitle while the content surface is open.
    var contentCountText: String {
        switch derived.phase {
        case .results:
            return AppLocalization.string("%@ matches", String(derived.hits.count))
        case .searching:
            return AppLocalization.string("Searching this library…")
        case .off:
            return AppLocalization.string("Content search is off")
        case .noResults:
            return AppLocalization.string("No matches in this library")
        case .idle:
            return derived.status.coverageText
        }
    }

    // MARK: - Opening a hit

    /// Positions one result at its original place.
    ///
    /// The hit must still belong to the results on screen and to the current
    /// scope: a late answer for an older query, or a row the user has filtered
    /// away, may not move the window or start playing.
    func openContentHit(_ hit: DerivedHit, autoplay: Bool) async {
        // A row from the current result list, or a passage the title-evidence
        // sheet just probed for the item on screen. Anything else is stale.
        let isCurrentResult = derived.hits.contains { $0.id == hit.id }
        let isEvidenceForSelection = hit.item.id == selectedItemID
        guard isCurrentResult || isEvidenceForSelection else {
            showToast(
                AppLocalization.string("These results are out of date. Search again."),
                type: .info
            )
            return
        }
        guard contentScopeItems.contains(where: { $0.id == hit.item.id }) else {
            showToast(
                AppLocalization.string("This item is no longer in the current filter."),
                type: .info
            )
            return
        }

        // A line or a passage is stored against the revision of the item the
        // index read. The hit carries that snapshot, so comparing it with the
        // row on screen is enough: if the media changed since the query, the old
        // rectangle would point at the wrong words, so it is not drawn at all.
        if hit.rect != nil || hit.passage != nil,
            let current = allItems.first(where: { $0.id == hit.item.id }),
            LibraryDerivedBridge.revision(of: current)
                != LibraryDerivedBridge.revision(of: hit.item)
        {
            evidence.stop()
            showToast(
                AppLocalization.string(
                    "This item changed since the search, so the old position is not shown."
                ),
                type: .info,
                actionLabel: AppLocalization.string("Search again"),
                action: { [weak self] in
                    self?.restartContentSearch()
                }
            )
            return
        }

        selectedHitID = hit.id
        selectedItemID = hit.item.id
        isInspectorPresented = true
        await evidence.open(hit: hit, autoplay: autoplay)
    }

    // MARK: - Maintenance

    func rebuildIndex(scope: LibraryRebuildScope) {
        guard FlowPreferences.shared.localIndex else {
            showToast(
                AppLocalization.string("Turn on content search in Settings › Intelligence first."),
                type: .info
            )
            return
        }
        let count = scope.items(in: derivedCorpus, selection: selection).count
        guard count > 0 else {
            showToast(
                AppLocalization.string("There is nothing in this range to rebuild."),
                type: .info
            )
            return
        }
        derived.rebuild(scope: scope, in: derivedCorpus, selection: selection)
        showToast(
            AppLocalization.string(
                "Rebuilding %@ items on this Mac",
                String(count)
            )
        )
    }

    /// Re-reads coverage for the status sheet.
    func refreshIndexStatus() {
        derived.refreshStatus(items: derivedCorpus, libraryCount: derivedLibraryCount)
    }

    /// Opens details with the name's evidence already expanded.
    func presentTitleEvidence(for item: LibraryCore.LibraryItem) {
        selectedItemID = item.id
        isInspectorPresented = true
        pendingTitleEvidenceItemID = item.id
    }

    /// Keeps the suggestion the row shows, as the user's own name.
    func keepSuggestedTitle(for item: LibraryCore.LibraryItem) {
        derived.keepSuggestedTitle(for: item)
        showToast(AppLocalization.string("Name kept"))
    }

    func clearContentIndex() {
        evidence.stop()
        selectedHitID = nil
        derived.clearIndex()
        showToast(AppLocalization.string("Search data cleared"), type: .info)
    }

    // MARK: - Titles

    /// Stops any future suggestion for this row and keeps what it shows now.
    ///
    /// Only a menu item reaches this. It is not a one-way door: the same menu
    /// offers "Resume automatic naming", and a name the user already kept stays
    /// on the row.
    func stopAutomaticTitle(for item: LibraryCore.LibraryItem) {
        derived.stopAutomaticTitle(for: item)
        showToast(
            AppLocalization.string("Automatic naming is off for this item."),
            type: .info,
            actionLabel: AppLocalization.string("Resume automatic naming"),
            action: { [weak self] in
                self?.resumeAutomaticTitle(for: item)
            }
        )
    }

    /// Turns automatic naming back on for a row the user had switched off.
    func resumeAutomaticTitle(for item: LibraryCore.LibraryItem) {
        LibraryDerivedBridge.resumeAutomaticTitle(for: item)
        // Redraw the badge and the menu now; a name the layer produces arrives
        // later through `derivedLibraryTitlesDidChange`.
        derived.noteTitleChange()
        showToast(AppLocalization.string("Automatic naming is on again for this item."))
    }

    /// Drops the user's own name and the suggestion, back to type and date.
    func restoreDefaultTitle(for item: LibraryCore.LibraryItem) async {
        guard let group = item.recordingGroup else { return }
        if let manualGroupID = group.manualGroupID {
            _ = await metadataStore.updateGroup(id: manualGroupID, title: nil)
        } else {
            await metadataStore.setDisplayName(nil, for: group.sessionID)
        }
        if let index = recordingGroups.firstIndex(where: { $0.id == group.id }) {
            recordingGroups[index] = recordingGroups[index].withTitle("")
        }
        derived.markManualEdit(for: item)
        showToast(AppLocalization.string("Name reset to type and date"))
    }

    // MARK: - Helpers

    /// A composing input method owns the field until the candidate is committed.
    private var isComposingText: Bool {
        guard let editor = NSApp.keyWindow?.firstResponder as? NSTextView else { return false }
        return editor.hasMarkedText()
    }

    private static func sectionName(_ section: LibrarySection) -> String {
        switch section {
        case .all: return AppLocalization.string("All")
        case .favourites: return AppLocalization.string("Favourites")
        case .screenshots: return AppLocalization.string("Screenshots")
        case .audio: return AppLocalization.string("Audio")
        case .video: return AppLocalization.string("Video")
        case .colors: return AppLocalization.string("Colors")
        case .recoverable: return AppLocalization.string("Incomplete Recordings")
        case .recentlyDeleted: return AppLocalization.string("Recently Deleted")
        }
    }
}
