import LibraryCore
import SwiftUI

// MARK: - Grid

struct LibraryGridView: View {
    @ObservedObject var viewModel: LibraryViewModel
    let captureViewModel: CaptureViewModel
    let gridFocus: FocusState<Bool>.Binding

    /// Column count of the adaptive grid at the current window width. Arrow-key
    /// up/down moves a whole row, so the count has to match what LazyVGrid drew.
    @State private var columnCount = 1

    private let columns = [
        GridItem(.adaptive(minimum: 170, maximum: 240), spacing: DS.Space.s12, alignment: .top)
    ]

    var body: some View {
        ScrollViewReader { proxy in
            grid(proxy: proxy)
        }
    }

    private func grid(proxy: ScrollViewProxy) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(viewModel.daySections) { section in
                    Text(dayTitle(section.date))
                        .font(DS.Typography.captionStrong)
                        .foregroundStyle(.secondary)
                        .padding(.top, DS.Space.s10)
                        .padding(.bottom, DS.Space.s6)

                    LazyVGrid(columns: columns, alignment: .leading, spacing: DS.Space.s14) {
                        ForEach(section.items) { item in
                            LibraryGridCard(
                                viewModel: viewModel,
                                item: item,
                                captureViewModel: captureViewModel
                            )
                        }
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
            .background(gridWidthReader)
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

    /// Measures the space the adaptive grid actually has and derives the same
    /// column count LazyVGrid chooses.
    ///
    /// The reader is attached before the page padding, so its width is already
    /// the grid's content width; subtracting the padding again would undercount
    /// a column exactly at the breakpoint.
    private var gridWidthReader: some View {
        GeometryReader { geometry in
            Color.clear
                .onAppear {
                    updateColumnCount(for: geometry.size.width)
                }
                .onChange(of: geometry.size.width) { width in
                    updateColumnCount(for: width)
                }
        }
        .allowsHitTesting(false)
    }

    private func updateColumnCount(for availableWidth: CGFloat) {
        let spacing = DS.Space.s12
        let minimumWidth: CGFloat = 170
        let width = max(0, availableWidth)
        let count = max(1, Int((width + spacing) / (minimumWidth + spacing)))
        if count != columnCount {
            columnCount = count
        }
    }

    private func moveSelection(_ direction: MoveCommandDirection, proxy: ScrollViewProxy) {
        guard
            let target = libraryMoveTargetID(
                in: viewModel.visibleItemIDs,
                from: viewModel.selectedItemID,
                direction: direction,
                columns: columnCount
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

private struct LibraryGridCard: View {
    @ObservedObject var viewModel: LibraryViewModel
    let item: LibraryCore.LibraryItem
    let captureViewModel: CaptureViewModel

    var body: some View {
        let selected = viewModel.selectedItemID == item.id
        VStack(alignment: .leading, spacing: 0) {
            // The cover's size comes from the grid column, never from the image.
            //
            // `Color.clear` has no intrinsic size, so the container takes the
            // column width and a fixed 108pt height. The thumbnail is an overlay:
            // its own aspect ratio cannot widen the card. Screenshots are fitted
            // whole; recording covers fill and are cropped by `.clipped()` at the
            // column edge instead of pushing into the next column.
            //
            // Badges are overlays on the cover, not ZStack children.
            //
            // As ZStack children they needed `maxHeight: .infinity` to sit at the
            // bottom edge, which made the card's *ideal* height unbounded. A
            // LazyVGrid sizes each row from its items, so that ambiguity let a row
            // collapse to the cover and clip the caption block — the cramped,
            // overlapping grid users saw. Anchoring to the cover keeps the card
            // height exactly 108 + text.
            Color.clear
                .frame(height: 108)
                .frame(maxWidth: .infinity)
                .overlay { cover }
                .clipped()
                .overlay(alignment: .topLeading) { badgeRow }
                .overlay(alignment: .bottomTrailing) { durationBadge }
                .overlay(alignment: .bottomLeading) { selectionToggle }

            VStack(alignment: .leading, spacing: 2) {
                Text(itemTitle(item))
                    .font(DS.Typography.bodyStrong)
                    .lineLimit(1)
                Text(cardSubtitle(item))
                    .font(DS.Typography.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
        }
        .background(
            Color(nsColor: .controlBackgroundColor),
            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(
                    selected ? DS.Semantic.orbitAccent : Color.primary.opacity(0.08),
                    lineWidth: selected ? 2 : 0.5
                )
        }
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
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

    /// Media-type badge, group count, and the favourite toggle across the top edge.
    private var badgeRow: some View {
        HStack(spacing: 4) {
            Text(typeLabel(item.mediaKind))
                .font(DS.Typography.caption)
                .foregroundStyle(.white)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(typeColor(item.mediaKind), in: Capsule())
            if let group = item.recordingGroup, group.isGrouped {
                Text("\(group.segmentCount) segments")
                    .font(DS.Typography.caption)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(.black.opacity(0.48), in: Capsule())
            }
            Spacer(minLength: 0)
            Button {
                Task { await viewModel.toggleFavourite(item) }
            } label: {
                Image(systemName: item.isFavourite ? "star.fill" : "star")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(item.isFavourite ? Color.orange : Color.white)
                    .frame(width: 22, height: 22)
                    .background(.black.opacity(0.32), in: Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(6)
    }

    /// Duration pill in the bottom-trailing corner, when the item has one.
    @ViewBuilder
    private var durationBadge: some View {
        if let duration = item.duration {
            Text(libraryDuration(duration))
                .font(DS.Typography.caption)
                .monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(.black.opacity(0.48), in: Capsule())
                .padding(6)
        }
    }

    /// Selection checkbox in the bottom-leading corner, only while selecting.
    @ViewBuilder
    private var selectionToggle: some View {
        if viewModel.isSelecting {
            let checked = viewModel.selection.contains(item.id)
            Button {
                viewModel.toggleSelection(item.id)
            } label: {
                Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(checked ? Color.accentColor : .white)
                    .background(.black.opacity(0.28), in: Circle())
            }
            .buttonStyle(.plain)
            .padding(6)
        }
    }

    @ViewBuilder
    private var cover: some View {
        if item.mediaKind == .audio, let group = item.recordingGroup {
            AudioArtwork(group: group)
        } else {
            LibraryThumbnailView(item: item, viewModel: viewModel)
        }
    }

    private func openItem() {
        switch item {
        case .screenshot(let entry):
            Task { await viewModel.openScreenshot(entry, using: captureViewModel) }
        case .recording(let group):
            viewModel.openRecording(group)
        }
    }
}
