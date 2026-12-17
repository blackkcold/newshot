import Foundation
import HistoryCore
import LibraryCore

@MainActor
extension LibraryViewModel {
    private static let screenshotPageSize = 200

    // MARK: - Loading

    func load() async {
        if screenshots.isEmpty, recordingGroups.isEmpty {
            isLoading = true
        }
        isRefreshing = true
        defer {
            isLoading = false
            isRefreshing = false
        }

        async let entries = loadScreenshots()
        async let snapshot = recordingService.scan()
        let loadedScreenshots = await entries
        let loadedSnapshot = await snapshot

        screenshots = loadedScreenshots
        recordingGroups = loadedSnapshot.groups
        sessionGroups = loadedSnapshot.sessionGroups
        offlineRoots = loadedSnapshot.offlineRoots
        // The index is refreshed with the whole legal set after every load, not
        // with whatever a filter happens to show.
        syncDerivedCorpus()
        // Only a full, unfiltered load can tell the user that a whole source is
        // missing. A search that happens to match nothing must not show this.
        let hasSearch = !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        showsLibraryHealthHint = !hasSearch && (screenshots.isEmpty || recordingGroups.isEmpty)
        reconcileSelectionAfterReload()
        await loadTrash()
        if let colorHistory = ColorHistoryStore.shared {
            let count = await colorHistory.count()
            colorEntries = await colorHistory.recent(limit: max(count, 1))
        }

        if !didPruneThumbnailCache {
            didPruneThumbnailCache = true
            Task { await thumbnailService.pruneCache() }
        }

        let recoverableTask = Task { [weak self] in
            guard let self else { return }
            let scanned = await RecordingRecoveryService.shared.scan(
                roots: RecordingExportRoots.current()
            )
            self.recoverable = scanned
        }
        _ = recoverableTask

        if let pendingDeepLink {
            handleDeepLink(pendingDeepLink)
        }
    }

    func handleDeepLink(_ request: LibraryDeepLink.Request) {
        if request.action == .storage {
            pendingDeepLink = nil
            isInspectorPresented = false
            isShowingExportSheet = false
            isShowingDeleteSheet = false
            isShowingMergeSheet = false
            isShowingRecoverableSheet = false
            isShowingStorageSheet = true
            return
        }
        guard let sessionID = request.sessionID,
            let group = recordingGroups.first(where: { $0.sessionID == sessionID })
        else {
            pendingDeepLink = request
            return
        }
        pendingDeepLink = nil
        section = group.kind == .audio ? .audio : .video
        selectedItemID = group.id
        expandedGroupIDs.insert(group.id)
        switch request.action {
        case .select:
            // A deep link while another sheet is open must not queue a second
            // sheet. The item stays selected; details can be opened afterwards.
            isInspectorPresented = !hasPresentedSheet
        case .merge:
            // The merge sheet is already a complete surface. Do not leave the
            // details state armed behind it: in a narrow window that would try
            // to present two sheets from the same update, and reopening details
            // after the merge sheet closed would be a surprise.
            isInspectorPresented = false
            isShowingMergeSheet = true
        case .storage:
            break
        }
    }

    func refresh() async {
        await load()
    }

    func refreshScreenshots() async {
        screenshots = await loadScreenshots()
        syncDerivedCorpus()
        closeDetailsIfSelectionIsHidden()
    }

    /// Drops a selection that no longer exists after a full reload, and closes
    /// details instead of leaving a panel or sheet pointed at a deleted item.
    private func reconcileSelectionAfterReload() {
        guard let selectedItemID else { return }
        guard !allItems.contains(where: { $0.id == selectedItemID }) else { return }
        self.selectedItemID = nil
        isInspectorPresented = false
    }

    /// A search, filter or paging refresh can hide the selected item without
    /// deleting it. Keep the selection ID (clearing the search brings it back)
    /// but close the details surface so it never floats over a list that no
    /// longer contains the item.
    func closeDetailsIfSelectionIsHidden() {
        guard isInspectorPresented, let selectedItemID else { return }
        guard !filteredItems.contains(where: { $0.id == selectedItemID }) else { return }
        isInspectorPresented = false
    }

    func searchTextChanged() {
        searchTask?.cancel()
        if searchMode == .content {
            contentQueryChanged()
            return
        }
        searchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await self?.refreshScreenshots()
        }
    }

    var canLoadMoreScreenshots: Bool {
        screenshotHasMore && !isLoadingMoreScreenshots
    }

    func loadMoreScreenshots() async {
        guard screenshotHasMore, !isLoadingMoreScreenshots,
            let history = HistoryActor.shared
        else { return }
        isLoadingMoreScreenshots = true
        defer { isLoadingMoreScreenshots = false }

        // In content mode the words belong to the index, not to the ordinary
        // history lookup, so a background refresh still loads an unfiltered page.
        let query =
            searchMode == .titles
            ? searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            : ""
        do {
            let next: [HistoryEntry]
            if query.isEmpty {
                next = try await history.page(
                    offset: screenshotOffset,
                    limit: Self.screenshotPageSize
                )
            } else {
                next = try await history.searchPage(
                    query: query,
                    offset: screenshotOffset,
                    limit: Self.screenshotPageSize
                )
            }
            screenshots.append(contentsOf: next)
            if query.isEmpty {
                unfilteredScreenshots.append(contentsOf: next)
            }
            screenshotOffset += next.count
            screenshotHasMore = next.count == Self.screenshotPageSize
            syncDerivedCorpus()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func loadScreenshots() async -> [HistoryEntry] {
        guard let history = HistoryActor.shared else {
            errorMessage = AppLocalization.string("History storage is unavailable.")
            return []
        }
        do {
            let query =
                searchMode == .titles
                ? searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                : ""
            let page: [HistoryEntry]
            if query.isEmpty {
                page = try await history.page(
                    offset: 0,
                    limit: Self.screenshotPageSize
                )
            } else {
                page = try await history.searchPage(
                    query: query,
                    offset: 0,
                    limit: Self.screenshotPageSize
                )
            }
            screenshotOffset = page.count
            screenshotHasMore = page.count == Self.screenshotPageSize
            if query.isEmpty {
                // The unfiltered page is the corpus the index may see.
                unfilteredScreenshots = page
            }
            return page
        } catch {
            errorMessage = error.localizedDescription
            return []
        }
    }

    // MARK: - Derived collections

    var allItems: [LibraryCore.LibraryItem] {
        screenshots.map(LibraryCore.LibraryItem.screenshot) + recordingGroups.map(LibraryCore.LibraryItem.recording)
    }

    /// Items the current section and filters keep, before any text query.
    ///
    /// The content search uses exactly this list as its scope, so a query can
    /// never reach past what the left column, date, type and favourite filters
    /// leave visible.
    var scopeItems: [LibraryCore.LibraryItem] {
        allItems.filter(matchesScope).sorted(by: sortComparator)
    }

    var filteredItems: [LibraryCore.LibraryItem] {
        // While the content surface is open, the typed words belong to the index
        // and the rows come from the index too. The ordinary lookup is unchanged
        // the moment the user switches back.
        guard searchMode == .titles else { return scopeItems }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return scopeItems }
        return scopeItems.filter { $0.searchText.localizedCaseInsensitiveContains(query) }
    }

    private func matchesScope(_ item: LibraryCore.LibraryItem) -> Bool {
        switch section {
        case .all:
            break
        case .favourites:
            guard item.isFavourite else { return false }
        case .screenshots:
            guard item.mediaKind == .screenshot else { return false }
        case .audio:
            guard item.mediaKind == .audio else { return false }
        case .video:
            guard item.mediaKind == .video else { return false }
        case .colors, .recoverable, .recentlyDeleted:
            return false
        }

        // Duration and status only describe recordings. Passing `nil` for a
        // screenshot skips those two criteria instead of treating it as a
        // zero-length complete recording and filtering it out.
        let group = item.recordingGroup
        return filter.matches(
            date: item.date,
            duration: group?.duration,
            status: group.map { $0.state.filterValue },
            isFavourite: item.isFavourite,
            locationPath: group?.roots.first?.path
        )
    }

    var daySections: [LibraryDaySection] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: filteredItems) { item in
            calendar.startOfDay(for: item.date)
        }
        let days = grouped.keys.sorted { lhs, rhs in
            sort == .oldest ? lhs < rhs : lhs > rhs
        }
        return days.map { day in
            LibraryDaySection(
                id: "\(day.timeIntervalSince1970)",
                date: day,
                items: (grouped[day] ?? []).sorted(by: sortComparator)
            )
        }
    }

    /// Item identifiers in the order currently drawn: day sections, then the
    /// active sort within each day. Arrow-key movement walks this list.
    var visibleItemIDs: [String] {
        daySections.flatMap { $0.items.map(\.id) }
    }

    var selectedItem: LibraryCore.LibraryItem? {
        guard let selectedItemID else { return nil }
        return allItems.first { $0.id == selectedItemID }
    }

    var selectedRecordingGroup: LibraryRecordingGroup? {
        selectedItem?.recordingGroup
    }

    var selectedScreenshot: HistoryEntry? {
        selectedItem?.screenshot
    }

    // MARK: - Sorting

    private func sortComparator(_ lhs: LibraryCore.LibraryItem, _ rhs: LibraryCore.LibraryItem) -> Bool {
        switch sort {
        case .newest:
            return lhs.date == rhs.date ? lhs.id < rhs.id : lhs.date > rhs.date
        case .oldest:
            return lhs.date == rhs.date ? lhs.id < rhs.id : lhs.date < rhs.date
        case .longest:
            return (lhs.duration ?? 0) == (rhs.duration ?? 0)
                ? lhs.date > rhs.date
                : (lhs.duration ?? 0) > (rhs.duration ?? 0)
        case .largest:
            return (lhs.byteSize ?? 0) == (rhs.byteSize ?? 0)
                ? lhs.date > rhs.date
                : (lhs.byteSize ?? 0) > (rhs.byteSize ?? 0)
        case .name:
            let left = itemTitle(lhs)
            let right = itemTitle(rhs)
            let result = left.localizedStandardCompare(right)
            return result == .orderedSame ? lhs.date > rhs.date : result == .orderedAscending
        }
    }
}
