import AppKit
import HistoryCore
import LibraryCore
import SharedKit
import SwiftUI

// MARK: - History Preferences

// The page is one long form over a single set of retention keys; its cards share
// the same @AppStorage surface, so splitting the type would scatter the keys.
// swiftlint:disable:next type_body_length
struct HistoryPreferencesView: View {
    @AppStorage(PreferenceKeys.historyRetentionDays)
    private var storedRetentionDays = PreferenceDefaults.historyRetentionDays
    @AppStorage(PreferenceKeys.historyMaxItems)
    private var storedMaxItems = PreferenceDefaults.historyMaxItems
    @AppStorage(PreferenceKeys.historyStorageSize)
    private var storedStorageSize = PreferenceDefaults.historyStorageSize
    @AppStorage(PreferenceKeys.historyAutoSave)
    private var autoSave = PreferenceDefaults.historyAutoSave
    @AppStorage(PreferenceKeys.historySaveFullText)
    private var saveFullText = PreferenceDefaults.historySaveFullText
    @AppStorage(PreferenceKeys.colorHistoryEnabled)
    private var colorHistoryEnabled = PreferenceDefaults.colorHistoryEnabled
    @AppStorage(PreferenceKeys.colorHistoryMaxItems)
    private var storedColorHistoryMaxItems = PreferenceDefaults.colorHistoryMaxItems
    @AppStorage(PreferenceKeys.historyDefaultViewMode)
    private var storedDefaultViewMode = PreferenceDefaults.historyDefaultViewMode

    @EnvironmentObject private var router: PreferencesRouter
    @ObservedObject private var expansion = PreferencesExpansionState.shared

    @State private var maxItems = PreferenceDefaults.historyMaxItems
    @State private var retentionDays = PreferenceDefaults.historyRetentionDays
    @State private var keepIndefinitely = false
    @State private var lastFiniteRetentionDays = PreferenceDefaults.historyRetentionDays
    @State private var storageSize = PreferenceDefaults.historyStorageSize
    @State private var colorHistoryMaxItems = PreferenceDefaults.colorHistoryMaxItems
    @State private var isClearingColors = false
    @State private var pendingCleanupCount = 0
    @State private var showsCleanupConfirmation = false
    @State private var policyRequestGeneration = 0
    /// Retention changes need `HistoryActor.shared`; a failed store initialization
    /// must be surfaced instead of silently dropping the change.
    @State private var showsHistoryUnavailable = false

    // Library health is read-only until the user explicitly rebuilds metadata.
    @State private var libraryHealth: LibraryHealthReport?
    @State private var isCheckingLibraryHealth = false
    @State private var isShowingLooseMedia = false
    @State private var isConfirmingMetadataRebuild = false
    @State private var didFailMetadataRebuild = false
    @State private var metadataRebuildNotice: LocalizedStringKey?

    /// The card a search result asked for, outlined until it fades.
    @State private var highlightedCard: String?
    @State private var lastHandledJumpID: UUID?
    @StateObject private var jumpScroll = PreferencesDeferredScroll()

    private let logger = Logger(category: "preferences")

    /// Card titles double as search anchors and as the highlight key.
    private enum Card {
        static let dashboard = "Library Storage"
        static let retention = "Screenshot Retention"
        static let colorHistory = "Color History"
        static let save = "Save"
        static let historyWindow = "Library Window"
        static let libraryHealth = "Library health"
    }

    private enum Advanced {
        static var title: LocalizedStringKey { "More Library Settings" }
        static var key: String {
            PreferencesExpansionState.key(
                section: .history,
                title: "More Library Settings"
            )
        }
        /// Every card that only exists once the group is open.
        static let cardTitles: Set<String> = [Card.historyWindow, Card.libraryHealth]
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                PreferencesCardGrid {
                    dashboardCard
                        .id(Card.dashboard)
                        .preferencesSearchHighlight(highlightedCard == Card.dashboard)

                    retentionCard
                        .id(Card.retention)
                        .preferencesSearchHighlight(highlightedCard == Card.retention)

                    colorHistoryCard
                        .id(Card.colorHistory)
                        .preferencesSearchHighlight(highlightedCard == Card.colorHistory)

                    saveCard
                        .id(Card.save)
                        .preferencesSearchHighlight(highlightedCard == Card.save)

                    // Second-tier settings: the default view of the Library window,
                    // the library health check, the colour-history limit and the OCR
                    // text switch stay on this page but out of the first screen.
                    PreferencesAdvancedSection(
                        title: Advanced.title,
                        isExpanded: expansion.binding(for: Advanced.key)
                    ) {
                        VStack(spacing: PreferencesSpacing.cardGap) {
                            // The legacy history window is gallery-only, so the
                            // default view setting would be a no-op there.
                            if LibraryFeature.isEnabled {
                                libraryCard
                                    .id(Card.historyWindow)
                                    .preferencesSearchHighlight(
                                        highlightedCard == Card.historyWindow
                                    )
                            }

                            libraryHealthCard
                                .id(Card.libraryHealth)
                                .preferencesSearchHighlight(
                                    highlightedCard == Card.libraryHealth
                                )

                            if colorHistoryEnabled {
                                colorEntryLimitCard
                            }

                            if autoSave {
                                saveFullTextCard
                            }
                        }
                    }
                }
            }
            .onAppear { applyJumpIfNeeded(proxy: proxy) }
            .onChange(of: router.jumpRequest) { _ in applyJumpIfNeeded(proxy: proxy) }
            .task(id: highlightedCard) {
                guard highlightedCard != nil else { return }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.2)) {
                    highlightedCard = nil
                }
            }
        }
        .onAppear {
            keepIndefinitely = storedRetentionDays == 0
            lastFiniteRetentionDays =
                storedRetentionDays == 0
                ? PreferenceDefaults.historyRetentionDays
                : storedRetentionDays
            retentionDays = lastFiniteRetentionDays
            maxItems = storedMaxItems
            storageSize =
                UserDefaults.standard.object(forKey: PreferenceKeys.historyStorageSize) == nil
                ? PreferenceDefaults.historyStorageSize
                : storedStorageSize
            colorHistoryMaxItems = storedColorHistoryMaxItems
        }
        .alert("Apply New Retention Limits?", isPresented: $showsCleanupConfirmation) {
            Button("Cancel", role: .cancel) {
                revertPendingPolicyChange()
            }
            Button("Delete and Apply", role: .destructive) {
                commitPolicyChange()
            }
        } message: {
            Text(
                "\(pendingCleanupCount) screenshots will be permanently deleted. Favourite screenshots are kept."
            )
        }
    }

    private func applyJumpIfNeeded(proxy: ScrollViewProxy) {
        guard let request = router.jumpRequest,
            request.section == .history,
            request.id != lastHandledJumpID
        else { return }

        lastHandledJumpID = request.id
        highlightedCard = request.cardTitle

        if Advanced.cardTitles.contains(request.cardTitle) {
            expansion.setExpanded(true, for: Advanced.key)
        }

        jumpScroll.schedule {
            withAnimation(.easeInOut(duration: 0.25)) {
                proxy.scrollTo(request.cardTitle, anchor: .center)
            }
            router.jumpRequest = nil
        }
    }

    private var dashboardCard: some View {
        HistoryStorageDashboard(storageSizeGB: $storageSize) {
            requestPolicyChange()
        }
    }

    private var libraryCard: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "square.grid.2x2", title: "Library Window")

            Picker("Default view", selection: defaultViewMode) {
                Label("Gallery", systemImage: "square.grid.2x2")
                    .tag(LibraryViewMode.grid.rawValue)
                Label("List", systemImage: "list.bullet")
                    .tag(LibraryViewMode.list.rawValue)
            }
            .pickerStyle(.segmented)

            PreferencesCardCaption(
                text:
                    "Used when the Library window opens. A view switch inside the window only lasts for that window."
            )
        }
    }

    // MARK: - Library health

    /// Read-only comparison of the folders on disk with what the library reads.
    ///
    /// The card does not scan when Settings opens: counting encrypted history
    /// and every recording root is too much work for a page that is usually
    /// closed immediately. The only write it can trigger is an explicit
    /// metadata rebuild, which is confirmed first.
    private var libraryHealthCard: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "stethoscope", title: "Library health") {
                Button("Check now") {
                    Task { await checkLibraryHealth() }
                }
                .controlSize(.small)
                .disabled(isCheckingLibraryHealth)
            }

            if isCheckingLibraryHealth {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Scanning…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if let report = libraryHealth {
                healthRow(
                    "Screenshots",
                    verbatimValue: AppLocalization.string(
                        "%lld entries · %lld readable · %lld images",
                        report.screenshotEntries,
                        report.decodableScreenshots,
                        report.screenshotImages
                    )
                )

                healthRow(
                    "Recordings",
                    value: "\(report.publishedSessions) published · \(report.unpublishedSessions) pending"
                )

                HStack(spacing: 8) {
                    Text("Metadata")
                        .font(.callout)
                    Spacer(minLength: 8)
                    metadataBadge(present: report.metadataFilePresent)
                }

                if !report.looseMedia.isEmpty {
                    healthRow("Loose media", value: "\(report.looseMedia.count) file(s)")
                }

                if !report.legacySupportPaths.isEmpty {
                    healthRow("Old data", value: "\(report.legacySupportPaths.count) folder(s)")
                        .help(report.legacySupportPaths.joined(separator: "\n"))
                }

                Text(verbatim: report.supportPath)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        healthButtons(for: report)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        healthButtons(for: report)
                    }
                }
                .controlSize(.small)
            } else {
                PreferencesCardCaption(
                    text: LocalizedStringKey(
                        "Checks the screenshot history and recording folders this app reads. "
                            + "It never changes screenshots or recordings."
                    )
                )
            }

            if didFailMetadataRebuild {
                Text("The metadata file could not be rebuilt.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            if let notice = metadataRebuildNotice {
                Text(notice)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .alert("Rebuild library metadata?", isPresented: $isConfirmingMetadataRebuild) {
            Button("Cancel", role: .cancel) {}
            Button("Rebuild") {
                Task { await rebuildLibraryMetadata() }
            }
        } message: {
            Text(
                LocalizedStringKey(
                    "This creates an empty recording-library.json. Titles, favourites, tags and notes "
                        + "are not restored. Recording files are not changed. "
                        + "An existing file is backed up first."
                )
            )
        }
        .sheet(isPresented: $isShowingLooseMedia) {
            LibraryLooseMediaSheet(items: libraryHealth?.looseMedia ?? [])
        }
    }

    private func healthRow(_ label: LocalizedStringKey, value: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.callout)
            Spacer(minLength: 8)
            Text(value)
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }

    /// A health row whose value is already localized and formatted (for a multi-value format
    /// string such as `%lld entries · %lld readable · %lld images`).
    private func healthRow(_ label: LocalizedStringKey, verbatimValue: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.callout)
            Spacer(minLength: 8)
            Text(verbatim: verbatimValue)
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }

    private func metadataBadge(present: Bool) -> some View {
        Text(present ? LocalizedStringKey("present") : LocalizedStringKey("missing"))
            .font(.caption.weight(.medium))
            .foregroundStyle(present ? Color.secondary : Color.orange)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(
                (present ? Color.secondary : Color.orange).opacity(0.12),
                in: Capsule()
            )
    }

    @ViewBuilder
    private func healthButtons(for report: LibraryHealthReport) -> some View {
        Button("Reveal data folder") {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: report.supportPath)])
        }
        if !report.metadataFilePresent {
            Button("Rebuild metadata") {
                isConfirmingMetadataRebuild = true
            }
        }
        if !report.looseMedia.isEmpty {
            Button("Show loose media") {
                isShowingLooseMedia = true
            }
        }
    }

    private func checkLibraryHealth(clearsNotice: Bool = true) async {
        isCheckingLibraryHealth = true
        didFailMetadataRebuild = false
        if clearsNotice {
            metadataRebuildNotice = nil
        }
        defer { isCheckingLibraryHealth = false }

        let roots = RecordingExportRoots.current().map {
            LibraryRoot(kind: $0.kind, root: $0.root, indexURL: $0.indexURL)
        }
        libraryHealth = await LibraryHealthService(recordingRoots: roots).check()
    }

    private func rebuildLibraryMetadata() async {
        didFailMetadataRebuild = false
        metadataRebuildNotice = nil
        do {
            let outcome = try await LibraryMetadataRebuilder().rebuildIfNeeded()
            switch outcome {
            case .created:
                metadataRebuildNotice =
                    "Metadata file created. Titles, favourites, tags and notes start empty."
            case .replacedEmpty:
                metadataRebuildNotice =
                    "Metadata file rebuilt. The previous file was backed up next to it."
            case .skippedExisting:
                metadataRebuildNotice =
                    "Existing metadata already has content and was left unchanged."
            }
            await checkLibraryHealth(clearsNotice: false)
        } catch {
            didFailMetadataRebuild = true
        }
    }

    /// Display-friendly binding: an unknown stored value falls back to the
    /// default instead of leaving the picker with no selection.
    private var defaultViewMode: Binding<String> {
        Binding(
            get: {
                LibraryViewMode(rawValue: storedDefaultViewMode)?.rawValue
                    ?? PreferenceDefaults.historyDefaultViewMode
            },
            set: { storedDefaultViewMode = $0 }
        )
    }

    private var retentionCard: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "calendar", title: "Screenshot Retention") {
                Toggle("Keep indefinitely", isOn: $keepIndefinitely)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .onChange(of: keepIndefinitely) { forever in
                        if forever {
                            lastFiniteRetentionDays = retentionDays
                            requestPolicyChange()
                        } else {
                            retentionDays = max(lastFiniteRetentionDays, 1)
                            requestPolicyChange()
                        }
                    }
            }

            TriValueControl(
                title: "Maximum screenshots",
                unit: "items",
                presets: [50, 100, 200, 500, 1000],
                range: 10...5_000,
                value: maxItems
            ) { newValue in
                maxItems = newValue
                requestPolicyChange()
            }

            if !keepIndefinitely {
                Divider()

                TriValueControl(
                    title: "Retention period",
                    unit: "days",
                    presets: [7, 30, 90, 365],
                    range: 1...3_650,
                    value: retentionDays
                ) { newValue in
                    retentionDays = newValue
                    requestPolicyChange()
                }
            }

            PreferencesCardCaption(text: "Favourite screenshots are not removed by count or age limits.")
        }
        // 单独挂在保留卡上：同一视图上的两个 `.alert` 只会生效一个。
        .alert("History unavailable", isPresented: $showsHistoryUnavailable) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Check the application support folder permissions")
        }
    }

    private var saveCard: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "square.and.arrow.down", title: "Save")

            Toggle("Auto-save captures to history", isOn: $autoSave)
                .help("Automatically save screenshots and thumbnails to local encrypted history")
        }
    }

    private var saveFullTextCard: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "text.viewfinder", title: "OCR Text")

            Toggle("Save full OCR text", isOn: $saveFullText)
                .help("Store complete OCR text in encrypted history entries. Off stores an empty text field.")
        }
    }

    private var colorHistoryCard: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "eyedropper", title: "Color History")

            Toggle("Record picked colors", isOn: $colorHistoryEnabled)
                .help("Record colors copied with the area or editor color picker")

            Button(role: .destructive) {
                isClearingColors = true
            } label: {
                Label("Clear Colors", systemImage: "trash")
            }

            PreferencesCardCaption(
                text: "Colors are stored encrypted on this Mac only. Copying a color with the picker records it here."
            )
        }
        .alert("Clear Color History?", isPresented: $isClearingColors) {
            Button("Cancel", role: .cancel) {}
            Button("Clear", role: .destructive) {
                Task { await clearColorHistory() }
            }
        } message: {
            Text("This will permanently delete all color entries.")
        }
    }

    /// The colour-history limit. It lives in Advanced because most people never
    /// change it, while recording colours and clearing them stay on the first
    /// screen.
    private var colorEntryLimitCard: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "eyedropper", title: "Color History")

            TriValueControl(
                title: "Maximum color entries",
                unit: "items",
                presets: [50, 100, 200, 500],
                range: 10...5_000,
                value: colorHistoryMaxItems
            ) { newValue in
                colorHistoryMaxItems = newValue
                storedColorHistoryMaxItems = newValue
            }
        }
    }

    private func clearColorHistory() async {
        guard let colorHistory = ColorHistoryStore.shared else {
            showsHistoryUnavailable = true
            return
        }
        do {
            try await colorHistory.clear()
        } catch {
            logger.error("Failed to clear color history: \(error.localizedDescription)")
        }
    }

    /// Asks the history store how many records the pending limits would remove,
    /// and only writes the new limits after the user has decided. Limits that
    /// delete nothing are applied silently.
    private func requestPolicyChange() {
        policyRequestGeneration &+= 1
        let generation = policyRequestGeneration
        let pendingMaxItems = maxItems
        let pendingRetentionDays = keepIndefinitely ? 0 : retentionDays
        let pendingStorageSize = storageSize

        guard let history = HistoryActor.shared else {
            showsHistoryUnavailable = true
            return
        }
        Task {
            let deletions = await history.entriesPendingDeletion(
                maxItems: pendingMaxItems,
                retentionDays: pendingRetentionDays == 0 ? Int.max : pendingRetentionDays,
                maxTotalSizeBytes: UInt64((pendingStorageSize * 1024 * 1024 * 1024).rounded())
            )
            guard generation == policyRequestGeneration else { return }
            if deletions > 0 {
                pendingCleanupCount = deletions
                showsCleanupConfirmation = true
            } else {
                commitPolicyChange()
            }
        }
    }

    /// Persists the limits currently shown and applies them.
    private func commitPolicyChange() {
        storedMaxItems = maxItems
        storedRetentionDays = keepIndefinitely ? 0 : retentionDays
        storedStorageSize = storageSize

        Task {
            do {
                try await HistoryActor.shared?.reloadConfiguredPolicyAndCleanup()
            } catch {
                logger.error("Failed to apply history retention policy: \(error.localizedDescription)")
            }
        }
    }

    /// Restores the limits that were in effect before the pending change.
    private func revertPendingPolicyChange() {
        policyRequestGeneration &+= 1
        keepIndefinitely = storedRetentionDays == 0
        retentionDays =
            storedRetentionDays == 0
            ? lastFiniteRetentionDays
            : storedRetentionDays
        maxItems = storedMaxItems
        storageSize = storedStorageSize
    }
}

// MARK: - Loose media

/// Lists audio and video files that exist under a recording root but are not
/// part of the library. It only reveals them in Finder.
private struct LibraryLooseMediaSheet: View {
    let items: [LibraryLooseMedia]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: PreferencesSpacing.rowGap) {
            Text("Loose media")
                .font(.headline)
            Text(
                LocalizedStringKey(
                    "Audio and video files under the recording folders that the library does not list. "
                        + "Nothing is moved or deleted."
                )
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            if items.isEmpty {
                Text("No loose media files were found.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(items) { item in
                            HStack(spacing: 10) {
                                Image(systemName: item.kind == .audio ? "waveform" : "film")
                                    .foregroundStyle(.secondary)
                                    .frame(width: 18)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.url.lastPathComponent)
                                        .font(.callout)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Text(verbatim: detailText(for: item))
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 8)
                                Button("Reveal") {
                                    NSWorkspace.shared.activateFileViewerSelecting([item.url])
                                }
                                .controlSize(.small)
                            }
                            .padding(.vertical, 7)
                            Divider()
                        }
                    }
                }
                .frame(maxHeight: .infinity)
            }

            HStack {
                Spacer()
                Button("Done") {
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(PreferencesSpacing.pagePadding)
        .frame(width: 560, height: 420)
    }

    private func detailText(for item: LibraryLooseMedia) -> String {
        let size = ByteCountFormatter.string(fromByteCount: item.byteSize, countStyle: .file)
        guard let date = item.modifiedAt else { return size }
        return "\(size) · \(date.formatted(date: .abbreviated, time: .shortened))"
    }
}
