import Foundation
import LibraryCore

@MainActor
extension LibraryViewModel {
    // MARK: - Section state

    func selectSection(_ newSection: LibrarySection) {
        section = newSection
        selectedItemID = nil
        isInspectorPresented = false
        cancelSelection()
        // Colours, recoverable material and the Trash are not part of the
        // searchable library, so the content surface steps aside instead of
        // showing a scope that can never match.
        if searchMode == .content,
            newSection == .colors || newSection == .recoverable || newSection == .recentlyDeleted
        {
            searchMode = .titles
            searchModeChanged()
        }
        if newSection == .colors {
            Task { await loadColors() }
        }
        if newSection == .recentlyDeleted {
            Task { await loadTrash() }
        }
        if newSection == .screenshots {
            // These criteria never apply to screenshots, so leaving them active
            // would show chips for a filter that cannot change the list.
            var screenshotsOnlyFilter = filter
            screenshotsOnlyFilter.duration = .any
            screenshotsOnlyFilter.status = .any
            filter = screenshotsOnlyFilter
        }
        // Sections no longer force a presentation. Every media section keeps
        // whichever view (gallery or list) the window is currently using, so
        // moving between All, Favourites, Screenshots, Audio and Video never
        // reshuffles the user's layout.
    }

    /// Whether a modal sheet already owns the History window's presentation.
    var hasPresentedSheet: Bool {
        isShowingDeleteSheet
            || isShowingExportSheet
            || isShowingMergeSheet
            || isShowingRecoverableSheet
            || isShowingStorageSheet
            || isShowingIndexSheet
    }

    /// Whether the section can meaningfully narrow by recording length or
    /// publication status.
    ///
    /// These criteria have no meaning for screenshots, so the header only offers
    /// them in the recording sections instead of hiding screenshots in All.
    var supportsRecordingFilters: Bool {
        section == .audio || section == .video
    }

    func count(for section: LibrarySection) -> Int {
        switch section {
        case .all:
            return allItems.count
        case .favourites:
            return allItems.filter { $0.isFavourite }.count
        case .screenshots:
            return screenshots.count
        case .audio:
            return recordingGroups.filter { $0.kind == .audio }.count
        case .video:
            return recordingGroups.filter { $0.kind == .screen }.count
        case .colors:
            return colorEntries.count
        case .recoverable:
            return recoverable.count
        case .recentlyDeleted:
            return trashEntries.count
        }
    }

    // MARK: - Selection

    var selectionItems: [LibraryCore.LibraryItem] {
        allItems.filter { selection.contains($0.id) }
    }

    var selectionCount: Int { selection.count }
    var selectionByteSize: Int64 {
        selectionItems.reduce(Int64(0)) { $0 + ($1.byteSize ?? 0) }
    }
    var hasScreenshotSelection: Bool {
        selectionItems.contains { $0.mediaKind == .screenshot }
    }
    var hasRecordingSelection: Bool {
        selectionItems.contains { $0.recordingGroup != nil }
    }

    /// Moves the browsing cursor to `id` without opening details.
    ///
    /// If a stale details state survived while nothing was selected (for
    /// example an item disappeared between renders), drop it first so the next
    /// selection cannot pop a panel or sheet the user did not ask for.
    func selectItem(_ id: String) {
        if isInspectorPresented, selectedItem == nil {
            isInspectorPresented = false
        }
        selectedItemID = id
    }

    func handleClick(_ item: LibraryCore.LibraryItem) {
        if isSelecting {
            toggleSelection(item.id)
            return
        }
        // A single click only moves the selection cursor. Details stay closed
        // until the user asks for them, so browsing a gallery never spawns a
        // panel or a sheet on every click.
        selectItem(item.id)
    }

    /// Selects `item` and opens its details in the wide panel or narrow sheet.
    func presentDetails(for item: LibraryCore.LibraryItem) {
        selectedItemID = item.id
        isInspectorPresented = true
    }

    /// Toggles the details surface for the current selection, if any.
    func toggleDetails() {
        guard selectedItem != nil else { return }
        isInspectorPresented.toggle()
    }

    /// Re-reads the Settings default when the History window opens again.
    func applyStoredDefaultViewMode() {
        viewMode = LibraryViewModePreference.mode()
    }

    func toggleSelection(_ id: String) {
        if selection.contains(id) {
            selection.remove(id)
        } else {
            selection.insert(id)
        }
        if selection.isEmpty {
            isSelecting = false
        }
    }

    func beginSelection() {
        isSelecting = true
        if let selectedItemID {
            selection.insert(selectedItemID)
        }
    }

    func cancelSelection() {
        selection.removeAll()
        isSelecting = false
    }

    func selectAllVisible() {
        isSelecting = true
        selection = Set(filteredItems.map(\.id))
    }

    func toggleExpanded(_ group: LibraryRecordingGroup) {
        if expandedGroupIDs.contains(group.id) {
            expandedGroupIDs.remove(group.id)
        } else {
            expandedGroupIDs.insert(group.id)
        }
    }
}
