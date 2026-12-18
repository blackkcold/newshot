import AppKit
import CaptureCore
import HistoryCore
import LibraryCore
import SwiftUI

// MARK: - Root

struct LibraryView: View {
    @EnvironmentObject private var captureViewModel: CaptureViewModel
    @EnvironmentObject private var router: PreferencesRouter
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.openWindow) private var openWindow
    @StateObject private var viewModel = LibraryViewModel()
    @StateObject private var rootWatcher = LibraryRootWatcher()
    @ObservedObject private var deepLink = LibraryDeepLink.shared
    /// SwiftUI may reuse the History window (and this view model) when the user
    /// closes and reopens it. Remembering the close is what makes the Settings
    /// default apply again without resetting a view switch during the same
    /// window session.
    @State private var windowClosedSinceLastAppear = false

    var body: some View {
        GeometryReader { proxy in
            let isWide = proxy.size.width >= 1_000
            HStack(alignment: .top, spacing: DS.Space.s10) {
                LibrarySidebar(viewModel: viewModel)

                VStack(spacing: 0) {
                    LibraryHeader(
                        viewModel: viewModel,
                        isWide: isWide,
                        openInspector: {
                            viewModel.toggleDetails()
                        }
                    )
                    Divider().opacity(0.55)
                    if captureViewModel.recordingStatus != .idle {
                        LibraryLiveRecordingBanner(captureViewModel: captureViewModel)
                    }
                    if viewModel.showsLibraryHealthHint, !viewModel.isLoading {
                        LibraryHealthHintBanner {
                            router.present(section: .history)
                            if router.openWindow == nil {
                                AppWindowPresenter.present(id: "preferences") {
                                    openWindow(id: "preferences")
                                }
                            }
                        }
                    }
                    if !viewModel.offlineRoots.isEmpty {
                        HStack(spacing: DS.Space.s8) {
                            Image(systemName: "exclamationmark.triangle")
                                .foregroundStyle(.orange)
                            Text(
                                AppLocalization.string(
                                    "%@ recording folder(s) offline",
                                    String(viewModel.offlineRoots.count)
                                )
                            )
                            .font(DS.Typography.caption)
                            Spacer()
                            Button("Retry") {
                                Task { await viewModel.refresh() }
                            }
                            .frame(minHeight: 24)
                        }
                        .padding(.horizontal, DS.Space.s12)
                        .padding(.vertical, DS.Space.s6)
                        .background(
                            Color.orange.opacity(0.08),
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                        )
                        .padding(.horizontal, DS.Space.s12)
                        .padding(.bottom, DS.Space.s6)
                        .help(viewModel.offlineRoots.joined(separator: "\n"))
                    }
                    LibraryContent(
                        viewModel: viewModel,
                        captureViewModel: captureViewModel,
                        isInspectorSheetPresented: detailsSheetIsPresented(isWide: isWide),
                        openSearchSettings: {
                            // The switch that turns this surface on lives on the
                            // Intelligence page, in its "Content Search" card —
                            // not on the Library page. The title is the card's
                            // English base string, which is also its jump anchor.
                            router.jump(to: .intelligence, cardTitle: "Library Search")
                            if let openPreferences = router.openWindow {
                                openPreferences("preferences")
                            } else {
                                AppWindowPresenter.present(id: "preferences") {
                                    openWindow(id: "preferences")
                                }
                            }
                        }
                    )
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if isWide, viewModel.isInspectorPresented, let item = viewModel.selectedItem {
                    LibraryInspector(
                        viewModel: viewModel,
                        item: item,
                        captureViewModel: captureViewModel
                    )
                    .frame(width: 300)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .padding(DS.Space.s12)
            .frame(minWidth: 720, minHeight: 520)
            .tint(DS.Semantic.orbitAccent)
            .background {
                if reduceTransparency {
                    Color(nsColor: .windowBackgroundColor)
                } else {
                    Rectangle().fill(.ultraThinMaterial)
                }
            }
            .animation(.easeInOut(duration: DS.Motion.base), value: viewModel.isInspectorPresented)
            .onChange(of: isWide) { _ in
                // Crossing the width threshold changes the details surface. Close
                // it instead of letting a side panel turn into an unexpected
                // sheet (or the reverse) while the user is resizing.
                if viewModel.isInspectorPresented {
                    viewModel.isInspectorPresented = false
                }
            }
            .sheet(isPresented: detailsSheetBinding(isWide: isWide)) {
                if let item = viewModel.selectedItem {
                    LibraryInspector(
                        viewModel: viewModel,
                        item: item,
                        captureViewModel: captureViewModel
                    )
                    .frame(minWidth: 420, minHeight: 520)
                }
            }
            .sheet(isPresented: $viewModel.isShowingDeleteSheet) {
                LibraryDeleteSheet(viewModel: viewModel)
            }
            .sheet(isPresented: $viewModel.isShowingExportSheet) {
                LibraryExportSheet(viewModel: viewModel)
            }
            .sheet(isPresented: $viewModel.isShowingMergeSheet) {
                LibraryMergeSheet(viewModel: viewModel)
            }
            .sheet(isPresented: $viewModel.isShowingRecoverableSheet) {
                LibraryRecoverableSheet(viewModel: viewModel)
            }
            .sheet(isPresented: $viewModel.isShowingStorageSheet) {
                LibraryStorageSheet(viewModel: viewModel)
            }
            .sheet(isPresented: $viewModel.isShowingIndexSheet) {
                LibraryIndexStatusSheet(viewModel: viewModel)
            }
        }
        .task { await viewModel.load() }
        .onAppear {
            // A fresh view model already read the default in `init`; this path
            // covers a reused History window that was closed and reopened.
            if windowClosedSinceLastAppear {
                viewModel.applyStoredDefaultViewMode()
                // Also repeated from `onDisappear`: if the window teardown ever
                // skipped that callback, a reused window still opens on
                // browsing rather than resurrecting the last details sheet.
                viewModel.isInspectorPresented = false
            }
            windowClosedSinceLastAppear = false
            rootWatcher.start(
                roots: RecordingExportRoots.current().map(\.root)
            )
            if let request = deepLink.consume() {
                viewModel.handleDeepLink(request)
            }
        }
        .onDisappear {
            windowClosedSinceLastAppear = true
            // Do not keep a details surface alive across a window close. If the
            // view model survives, the next open starts with browsing only.
            viewModel.isInspectorPresented = false
            rootWatcher.stop()
        }
        .onChange(of: viewModel.filter) { _ in
            // A filter can hide the item whose details are open. Close the
            // surface rather than leaving it pointing at something the list no
            // longer shows; the selection itself is kept.
            viewModel.closeDetailsIfSelectionIsHidden()
            viewModel.restartContentSearch()
        }
        .onChange(of: viewModel.section) { _ in
            // The content scope follows the left column, so a section change has
            // to answer with the new scope instead of the old results.
            viewModel.restartContentSearch()
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .flowPreferencesChanged)
        ) { _ in
            viewModel.preferencesChanged()
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .derivedLibraryTitlesDidChange)
        ) { _ in
            // A background pass finished a name. Redraw the visible name in
            // place: no row moves, no cursor or scroll position changes.
            viewModel.derived.noteTitleChange()
            viewModel.refreshIndexStatus()
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .recordingLibraryDidChange)
        ) { _ in
            Task { await viewModel.refresh() }
        }
        .onChange(of: deepLink.request) { request in
            guard let request else { return }
            _ = deepLink.consume()
            viewModel.handleDeepLink(request)
        }
        .onReceive(NotificationCenter.default.publisher(for: HistoryActor.imagesDidChange)) { _ in
            Task { await viewModel.refreshScreenshots() }
        }
        .toast(message: $viewModel.toastMessage, edge: .bottom)
    }

    /// A narrow window presents details as a sheet, and only while there is an
    /// item to show. Wide windows use the side panel instead.
    private func detailsSheetIsPresented(isWide: Bool) -> Bool {
        !isWide && viewModel.isInspectorPresented && viewModel.selectedItem != nil
    }

    /// Dismissing the sheet (Escape, swipe or the inspector's close button) also
    /// clears the model state, so the next selection does not reopen details on
    /// its own.
    private func detailsSheetBinding(isWide: Bool) -> Binding<Bool> {
        Binding(
            get: { detailsSheetIsPresented(isWide: isWide) },
            set: { isPresented in
                if !isPresented {
                    viewModel.isInspectorPresented = false
                }
            }
        )
    }
}

// MARK: - Health hint

/// Compact pointer to the read-only diagnostics when a whole media source is
/// empty. It stays a hint: it never scans on its own and never changes data.
private struct LibraryHealthHintBanner: View {
    let openSettings: () -> Void

    var body: some View {
        HStack(spacing: DS.Space.s8) {
            Image(systemName: "questionmark.circle")
                .foregroundStyle(.secondary)
            Text("Missing old items? Check Settings → Library → More Library Settings → Library health.")
                .font(DS.Typography.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: DS.Space.s8)
            Button("Open Settings", action: openSettings)
                .controlSize(.small)
                .frame(minHeight: 24)
        }
        .padding(.horizontal, DS.Space.s12)
        .padding(.vertical, DS.Space.s6)
        .background(
            Color.secondary.opacity(0.08),
            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
        )
        .padding(.horizontal, DS.Space.s12)
        .padding(.bottom, DS.Space.s6)
    }
}
