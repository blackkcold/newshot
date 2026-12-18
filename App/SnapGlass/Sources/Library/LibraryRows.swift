import AppKit
import CaptureCore
import LibraryCore
import SwiftUI

// MARK: - List

struct LibraryListView: View {
    @ObservedObject var viewModel: LibraryViewModel
    let captureViewModel: CaptureViewModel
    let gridFocus: FocusState<Bool>.Binding

    var body: some View {
        ScrollViewReader { proxy in
            list(proxy: proxy)
        }
    }

    private func list(proxy: ScrollViewProxy) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(viewModel.daySections) { section in
                    Text(dayTitle(section.date))
                        .font(DS.Typography.captionStrong)
                        .foregroundStyle(.secondary)
                        .padding(.top, DS.Space.s10)
                        .padding(.bottom, DS.Space.s4)

                    ForEach(section.items) { item in
                        LibraryListRow(
                            viewModel: viewModel,
                            item: item,
                            captureViewModel: captureViewModel
                        )
                        if let group = item.recordingGroup,
                            viewModel.expandedGroupIDs.contains(item.id)
                        {
                            ForEach(group.segments) { segment in
                                LibrarySegmentRow(segment: segment)
                            }
                        }
                        Divider()
                            .opacity(0.5)
                            .padding(.leading, 62)
                    }
                }

                if viewModel.canLoadMoreScreenshots {
                    HStack {
                        Spacer()
                        Button {
                            Task { await viewModel.loadMoreScreenshots() }
                        } label: {
                            if viewModel.isLoadingMoreScreenshots {
                                ProgressView().controlSize(.small)
                            } else {
                                Text("Load More")
                            }
                        }
                        Spacer()
                    }
                    .padding(.vertical, DS.Space.s12)
                }
            }
            .padding(.horizontal, DS.Space.s12)
            .padding(.bottom, 84)
        }
        .focusable()
        .focused(gridFocus)
        .onMoveCommand { direction in
            moveSelection(direction, proxy: proxy)
        }
        .onAppear {
            scrollToSelection(proxy)
        }
    }

    private func moveSelection(_ direction: MoveCommandDirection, proxy: ScrollViewProxy) {
        guard
            let target = libraryMoveTargetID(
                in: viewModel.visibleItemIDs,
                from: viewModel.selectedItemID,
                direction: direction,
                columns: 1
            )
        else { return }
        viewModel.selectItem(target)
        proxy.scrollTo(target, anchor: .center)
    }

    private func scrollToSelection(_ proxy: ScrollViewProxy) {
        guard let id = viewModel.selectedItemID else { return }
        proxy.scrollTo(id, anchor: .center)
    }
}

private struct LibraryListRow: View {
    @ObservedObject var viewModel: LibraryViewModel
    let item: LibraryCore.LibraryItem
    let captureViewModel: CaptureViewModel

    var body: some View {
        let selected = viewModel.selectedItemID == item.id
        let checked = viewModel.selection.contains(item.id)
        HStack(spacing: DS.Space.s10) {
            if viewModel.isSelecting {
                Button {
                    viewModel.toggleSelection(item.id)
                } label: {
                    Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(checked ? DS.Semantic.orbitAccent : .secondary)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
            }

            LibraryThumbnailView(item: item, viewModel: viewModel)
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(itemTitle(item))
                        .font(DS.Typography.bodyStrong)
                        .lineLimit(1)
                    // The badge names the actual origin: a live suggestion is
                    // not the same thing as a name the user kept or typed.
                    switch libraryTitleSource(item) {
                    case .suggested:
                        Image(systemName: "sparkles")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .help("Suggested on this Mac")
                            .accessibilityLabel(Text("Suggested on this Mac"))
                    case .user:
                        Image(systemName: "pencil")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .help("You named this")
                            .accessibilityLabel(Text("You named this"))
                    case .none:
                        EmptyView()
                    }
                    if let group = item.recordingGroup, group.isGrouped {
                        Text(AppLocalization.string("%@ segments", String(group.segmentCount)))
                            .font(DS.Typography.caption)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.secondary.opacity(0.12), in: Capsule())
                            .foregroundStyle(.secondary)
                    }
                }
                Text(rowSubtitle(item))
                    .font(DS.Typography.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            if let group = item.recordingGroup, group.isGrouped {
                Button {
                    viewModel.toggleExpanded(group)
                } label: {
                    Image(
                        systemName: viewModel.expandedGroupIDs.contains(item.id)
                            ? "chevron.down" : "chevron.right"
                    )
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
            }

            if let duration = item.duration {
                Text(libraryDuration(duration))
                    .font(DS.Typography.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            Button {
                Task { await viewModel.toggleFavourite(item) }
            } label: {
                Image(systemName: item.isFavourite ? "star.fill" : "star")
                    .foregroundStyle(item.isFavourite ? Color.orange : Color.secondary)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help(item.isFavourite ? "Remove favourite" : "Add favourite")
        }
        .padding(.horizontal, 7)
        .frame(minHeight: 54)
        .background(
            selected ? DS.Semantic.orbitAccent.opacity(0.10) : Color.clear,
            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            viewModel.handleClick(item)
        }
        .onTapGesture(count: 2) {
            openItem()
        }
        .onDrag {
            LibraryDragProvider.provider(for: item, viewModel: viewModel)
        }
        .contextMenu {
            contextMenu
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityLabel(Text(libraryAccessibilityLabel(item)))
        .accessibilityAction(named: Text("Open"), openItem)
        .accessibilityAction(named: Text("Show Details")) {
            viewModel.presentDetails(for: item)
        }
        .accessibilityAction(named: Text("Toggle favourite")) {
            Task { await viewModel.toggleFavourite(item) }
        }
    }

    @ViewBuilder
    private var contextMenu: some View {
        Button {
            Task { await viewModel.toggleFavourite(item) }
        } label: {
            Label(
                item.isFavourite ? "Remove favourite" : "Add favourite",
                systemImage: item.isFavourite ? "star.slash" : "star"
            )
        }
        Button {
            openItem()
        } label: {
            Label(item.mediaKind == .screenshot ? "Open in Editor" : "Open", systemImage: "arrow.up.forward.app")
        }
        Button {
            viewModel.presentDetails(for: item)
        } label: {
            Label("Show Details", systemImage: "info.circle")
        }
        if libraryOverlayTitle(item) != nil || !allowsAutomaticTitle {
            Divider()
            if libraryTitleSource(item) == .suggested {
                Button {
                    viewModel.presentTitleEvidence(for: item)
                } label: {
                    Label("Why this name", systemImage: "text.quote")
                }
            }
            if libraryOverlayTitle(item) != nil {
                Button {
                    Task { await viewModel.restoreDefaultTitle(for: item) }
                } label: {
                    Label("Reset name to date", systemImage: "arrow.uturn.backward")
                }
            }
            // The two halves of automatic naming are a pair: whatever one turns
            // off, the other offers back, so a row is never stuck.
            if allowsAutomaticTitle {
                Button {
                    viewModel.stopAutomaticTitle(for: item)
                } label: {
                    Label("Don't suggest a name", systemImage: "hand.raised")
                }
            } else {
                Button {
                    viewModel.resumeAutomaticTitle(for: item)
                } label: {
                    Label("Resume automatic naming", systemImage: "arrow.clockwise")
                }
            }
        }
        Button {
            viewModel.revealInFinder(item)
        } label: {
            Label("Show in Finder", systemImage: "folder")
        }
        Divider()
        Button {
            viewModel.selection = [item.id]
            viewModel.isSelecting = true
            viewModel.isShowingExportSheet = true
        } label: {
            Label("Export…", systemImage: "square.and.arrow.up")
        }
        if let group = item.recordingGroup, group.isGrouped, group.state == .complete {
            Button {
                viewModel.selectedItemID = item.id
                viewModel.isShowingMergeSheet = true
            } label: {
                Label("Merge & Export…", systemImage: "square.stack.3d.up")
            }
        }
        Divider()
        Button(role: .destructive) {
            viewModel.selection = [item.id]
            viewModel.isSelecting = true
            viewModel.requestDeleteSelection()
        } label: {
            Label("Delete…", systemImage: "trash")
        }
    }

    /// Whether automatic naming may still run for this row.
    private var allowsAutomaticTitle: Bool {
        LibraryDerivedBridge.allowsAutomaticTitle(item)
    }

    private func openItem() {
        switch item {
        case .screenshot(let entry):
            Task {
                await viewModel.openScreenshot(entry, using: captureViewModel)
            }
        case .recording(let group):
            viewModel.openRecording(group)
        }
    }
}

private struct LibrarySegmentRow: View {
    let segment: LibraryRecordingSegment

    var body: some View {
        HStack(spacing: DS.Space.s8) {
            Text("\(segment.displayIndex)")
                .font(DS.Typography.caption)
                .foregroundStyle(Color.accentColor)
                .frame(width: 18, height: 18)
                .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
            Text(AppLocalization.string("Segment %@", String(segment.displayIndex)))
                .font(DS.Typography.caption)
                .foregroundStyle(.secondary)
            Text(libraryDuration(segment.duration))
                .font(DS.Typography.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            if segment.state == .missing {
                Text("Missing")
                    .font(DS.Typography.caption)
                    .foregroundStyle(.red)
            }
            Spacer()
            if let url = segment.videoURL ?? segment.audioURL {
                Button {
                    NSWorkspace.shared.open(url)
                } label: {
                    Image(systemName: "play.fill")
                        .font(.system(size: 9))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help("Play segment")
            }
        }
        .padding(.leading, 61)
        .padding(.trailing, 9)
        .frame(minHeight: 28)
    }
}
