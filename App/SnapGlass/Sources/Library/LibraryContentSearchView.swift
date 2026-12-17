import AppKit
import LibraryCore
import SwiftUI

/// "Search inside this library" surface.
///
/// It reuses the window's existing section, date and type filters — the scope
/// line says so — and adds nothing to the ordinary title search. Results are
/// grouped by source, one primary action each, and every empty state names what
/// was and was not searched instead of implying the thing never happened.
struct LibraryContentSearchView: View {
    @ObservedObject var viewModel: LibraryViewModel
    var openSearchSettings: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isListFocused: Bool
    @State private var expandedSourceIDs: Set<String> = []

    private var derived: LibraryDerivedSearch { viewModel.derived }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            scopeBar
            Divider().opacity(0.45)
            results
        }
        .background { shortcuts }
        .animation(
            reduceMotion ? nil : .easeInOut(duration: DS.Motion.fast),
            value: derived.hits.map(\.id)
        )
        .animation(
            reduceMotion ? nil : .easeInOut(duration: DS.Motion.base),
            value: derived.phase
        )
    }

    // MARK: - Scope

    private var scopeBar: some View {
        VStack(alignment: .leading, spacing: DS.Space.s4) {
            HStack(spacing: DS.Space.s6) {
                Image(systemName: "lock.shield")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text("Search runs on this Mac. Nothing is sent anywhere.")
                    .font(DS.Typography.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: DS.Space.s6)
                Button("Index status") {
                    viewModel.isShowingIndexSheet = true
                }
                .controlSize(.small)
            }

            HStack(spacing: DS.Space.s6) {
                Text(viewModel.contentScopeSummary)
                    .font(DS.Typography.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let exclusion = derived.status.exclusionText {
                    Text("·")
                        .font(DS.Typography.caption)
                        .foregroundStyle(.tertiary)
                    Text(exclusion)
                        .font(DS.Typography.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }

            if !FlowPreferences.shared.searchableText {
                // Be explicit about what this query can still reach, instead of
                // letting a thin result look like an empty library.
                Text("Saving searchable text is off, so only names and tags are searched.")
                    .font(DS.Typography.caption)
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
            }
        }
        .padding(.horizontal, DS.Space.s12)
        .padding(.vertical, DS.Space.s6)
    }

    // MARK: - Results

    @ViewBuilder
    private var results: some View {
        switch derived.phase {
        case .off:
            LibraryEmptyState(
                icon: "eye.slash",
                title: "Content search is off",
                message: """
                    Turn on “Search inside this library” in Settings › Intelligence to look inside your own \
                    screenshots and recordings.
                    """,
                primaryTitle: openSearchSettings == nil ? nil : "Open Settings",
                primaryAction: openSearchSettings,
                secondaryTitle: "Search titles instead",
                secondaryAction: { viewModel.switchToTitleSearch() }
            )
        case .idle:
            LibraryEmptyState(
                icon: "text.magnifyingglass",
                title: "Search inside this library",
                message: """
                    Type a word you remember — a phrase, a number, who was talking. Results point back to the \
                    exact line or moment.
                    """,
                primaryTitle: nil,
                primaryAction: nil,
                secondaryTitle: nil,
                secondaryAction: nil
            )
        case .searching:
            VStack(spacing: DS.Space.s8) {
                ProgressView().controlSize(.small)
                Text("Looking through what this Mac already holds…")
                    .font(DS.Typography.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .noResults:
            LibraryEmptyState(
                icon: "magnifyingglass",
                title: "No match in what you can search",
                message: """
                    Nothing in \(viewModel.contentScopeSummary) matched. Widen the date or type filters, \
                    or search titles instead.
                    """,
                primaryTitle: "Search titles instead",
                primaryAction: { viewModel.switchToTitleSearch() },
                secondaryTitle: nil,
                secondaryAction: nil
            )
        case .results:
            hitList
        }
    }

    private var hitList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(hitGroups, id: \.id) { group in
                        hitRow(group.hits[0], item: group.item)
                            .id(group.hits[0].id)
                        if group.hits.count > 1 {
                            moreHits(group)
                        }
                        Divider()
                            .opacity(0.4)
                            .padding(.leading, 46)
                    }
                }
                .padding(.horizontal, DS.Space.s12)
                .padding(.bottom, 84)
            }
            .focusable()
            .focused($isListFocused)
            .onMoveCommand { direction in
                moveSelection(direction, proxy: proxy)
            }
        }
    }

    private func hitRow(_ hit: DerivedHit, item: LibraryCore.LibraryItem) -> some View {
        let selected = viewModel.selectedHitID == hit.id
        return HStack(alignment: .top, spacing: DS.Space.s10) {
            LibraryThumbnailView(item: item, viewModel: viewModel)
                .frame(width: 36, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: DS.Corner.c6, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: DS.Space.s6) {
                    Text(typeLabel(item.mediaKind))
                        .font(DS.Typography.caption)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(typeColor(item.mediaKind), in: Capsule())
                    Text(itemTitle(item))
                        .font(DS.Typography.bodyStrong)
                        .lineLimit(1)
                    if let location = locationLabel(hit) {
                        Text(location)
                            .font(DS.Typography.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                Text("\u{201C}\(hit.excerpt)\u{201D}")
                    .font(DS.Typography.caption)
                    .lineLimit(2)
                    .foregroundStyle(.primary)
                Text(rowSubtitle(item))
                    .font(DS.Typography.caption)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }

            Spacer(minLength: DS.Space.s6)

            Button(primaryTitle(for: hit)) {
                open(hit, autoplay: hit.passage != nil)
            }
            .controlSize(.small)
        }
        .padding(.horizontal, DS.Space.s7)
        .padding(.vertical, DS.Space.s8)
        .frame(minHeight: 58, alignment: .top)
        .background(
            selected ? DS.Semantic.orbitAccent.opacity(0.10) : Color.clear,
            in: RoundedRectangle(cornerRadius: DS.Corner.c6, style: .continuous)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            // The query field keeps the keyboard until the user picks a result;
            // from then on arrows, Return, Space and Escape belong to the list.
            isListFocused = true
            viewModel.selectedHitID = hit.id
            open(hit, autoplay: false)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(accessibilityLabel(hit, item: item)))
        .accessibilityAction(named: Text(primaryTitle(for: hit))) {
            open(hit, autoplay: hit.passage != nil)
        }
    }

    private func moreHits(_ group: LibraryHitGroup) -> some View {
        let expanded = expandedSourceIDs.contains(group.id)
        return VStack(alignment: .leading, spacing: DS.Space.s4) {
            Button {
                if expanded {
                    expandedSourceIDs.remove(group.id)
                } else {
                    expandedSourceIDs.insert(group.id)
                }
            } label: {
                Label(
                    expanded
                        ? AppLocalization.string("Hide other matches")
                        : AppLocalization.string(
                            "%@ more matches in this item",
                            String(group.hits.count - 1)
                        ),
                    systemImage: expanded ? "chevron.up" : "chevron.down"
                )
                .font(DS.Typography.caption)
            }
            .buttonStyle(.plain)
            .foregroundStyle(DS.Semantic.orbitAccent)
            .padding(.leading, 46)

            if expanded {
                ForEach(group.hits.dropFirst()) { hit in
                    hitRow(hit, item: group.item)
                }
            }
        }
    }

    // MARK: - Grouping

    private var hitGroups: [LibraryHitGroup] {
        var order: [String] = []
        var grouped: [String: [DerivedHit]] = [:]
        for hit in derived.hits {
            if grouped[hit.item.id] == nil {
                order.append(hit.item.id)
            }
            grouped[hit.item.id, default: []].append(hit)
        }
        return order.compactMap { id in
            guard let hits = grouped[id], let item = hits.first?.item else { return nil }
            return LibraryHitGroup(id: id, item: item, hits: hits)
        }
    }

    // MARK: - Actions

    private func open(_ hit: DerivedHit, autoplay: Bool) {
        Task { await viewModel.openContentHit(hit, autoplay: autoplay) }
    }

    private func primaryTitle(for hit: DerivedHit) -> LocalizedStringKey {
        if hit.item.mediaKind == .screenshot {
            return "Show the line"
        }
        return hit.passage == nil ? "Open item" : "Listen from here"
    }

    private func locationLabel(_ hit: DerivedHit) -> String? {
        guard let group = hit.item.recordingGroup, let passage = hit.passage else {
            return hit.item.mediaKind == .screenshot
                ? hit.item.date.formatted(date: .abbreviated, time: .omitted)
                : nil
        }
        return libraryPassageLocation(passage, in: group)
    }

    private func accessibilityLabel(
        _ hit: DerivedHit,
        item: LibraryCore.LibraryItem
    ) -> String {
        let location = locationLabel(hit).map { ", \($0)" } ?? ""
        return AppLocalization.string(
            "%@%@. %@",
            itemTitle(item),
            location,
            hit.excerpt
        )
    }

    // MARK: - Keyboard

    private func moveSelection(_ direction: MoveCommandDirection, proxy: ScrollViewProxy) {
        let ids = derived.hits.map(\.id)
        guard !ids.isEmpty else { return }
        let target: String?
        if let current = viewModel.selectedHitID, let index = ids.firstIndex(of: current) {
            switch direction {
            case .up:
                target = ids[max(0, index - 1)]
            case .down:
                target = ids[min(ids.count - 1, index + 1)]
            default:
                target = nil
            }
        } else {
            target = direction == .down ? ids.first : ids.last
        }
        guard let target else { return }
        viewModel.selectedHitID = target
        // Only the cursor moves: the filters and the query stay exactly as they
        // were, so the list the user is reading does not reshuffle.
        proxy.scrollTo(target, anchor: .center)
    }

    /// Return opens the match, Space previews it (sound only for a recording the
    /// user asked to hear), Escape stops a preview before it clears the query.
    private var shortcuts: some View {
        Group {
            Button("Open match") {
                guard let hit = selectedHit else { return }
                open(hit, autoplay: false)
            }
            .keyboardShortcut(.return, modifiers: [])
            .disabled(!isListFocused || selectedHit == nil)

            Button("Preview match") {
                guard let hit = selectedHit else { return }
                open(hit, autoplay: hit.passage != nil)
            }
            .keyboardShortcut(" ", modifiers: [])
            .disabled(!isListFocused || selectedHit == nil)

            // Escape closes the preview first; only then does it clear the query.
            Button("Close preview") {
                if viewModel.evidence.phase == .idle {
                    viewModel.searchText = ""
                } else {
                    viewModel.evidence.stop()
                }
            }
            .keyboardShortcut(.escape, modifiers: [])
            .disabled(!isListFocused)
        }
        .hidden()
    }

    private var selectedHit: DerivedHit? {
        guard let id = viewModel.selectedHitID else { return nil }
        return derived.hits.first { $0.id == id }
    }
}
/// One source item and every match inside it, in result order.
struct LibraryHitGroup: Identifiable {
    let id: String
    let item: LibraryCore.LibraryItem
    let hits: [DerivedHit]
}
