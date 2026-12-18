import AppKit
import PlusAPI
import SwiftUI

/// 核对板：左为来源缩略图，右为列和值；疑点先于结果。
///
/// `LiftWorkspace` 把临时组交进来，用户在板上回查原行、改一格或确认换算，再决定
/// 交付什么：一次只出一种派生，文本 TSV 不附图片。
/// 窄于 480 pt 时改为单项纵览（上一项 / 下一项），数据表局部横滚。
/// 结束时先说明清除后果，可以取消。只有用户点按钮才写剪贴板或另存。
@MainActor
struct ReviewBoard: View {
    @StateObject private var model: ReviewBoardModel
    /// Optional cloud comparison contribution installed by a closed extension.
    @ObservedObject private var plusCompare = PlusCompareRegistry.shared
    private let onClose: () -> Void
    @State private var showingEndConfirmation = false
    @State private var showingColumnManager = false
    @State private var showingComparison = false
    @State private var compactIndex = 0

    init(images: [CGImage], onClose: @escaping () -> Void, onEnd: (() -> Void)? = nil) {
        _model = StateObject(
            wrappedValue: ReviewBoardModel(images: images, onClose: onClose, onEnd: onEnd)
        )
        self.onClose = onClose
    }

    /// Hosts an existing table draft (capture card → full table editor) without
    /// rescanning or losing edits.
    init(model: ReviewBoardModel, onClose: @escaping () -> Void) {
        _model = StateObject(wrappedValue: model)
        self.onClose = onClose
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let notice = model.notice {
                noticeBar(notice)
            }
        }
        .frame(minWidth: 420, idealWidth: 560, minHeight: 300, idealHeight: 360)
        .task { model.start() }
        .sheet(isPresented: $showingColumnManager) {
            ReviewColumnManager(model: model, isPresented: $showingColumnManager)
                .frame(minWidth: 420, idealWidth: 480, minHeight: 320, idealHeight: 380)
        }
        .sheet(isPresented: $showingComparison) {
            comparisonSheet
        }
        .alert(Text("End this group?"), isPresented: $showingEndConfirmation) {
            Button("Cancel", role: .cancel) {}
            Button("End and clear", role: .destructive) {
                model.endGroup()
            }
        } message: {
            Text(
                "Ending clears these temporary images. Copies you already copied or dragged out are not affected."
            )
        }
    }

    // MARK: - 顶栏

    private var header: some View {
        HStack(spacing: DS.Space.s8) {
            Text("Check")
                .font(DS.Typography.title)
            Text(verbatim: summaryLine)
                .font(DS.Typography.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: DS.Space.s8)
            Toggle("Only checked", isOn: $model.isStrict)
                .toggleStyle(.checkbox)
                .controlSize(.small)
                .help(Text("Leave anything unconfirmed empty instead of exporting a guess"))
            Menu {
                Toggle("Include source", isOn: $model.includeSource)
                Button("Export file…") { model.saveFile() }
                    .disabled(model.rows.isEmpty)
                Button("Copy as text") { model.copyToPasteboard() }
                    .disabled(model.rows.isEmpty)
                Divider()
                Button("Manage columns…") { showingColumnManager = true }
                    .disabled(model.template == nil)
                if plusCompare.entry?.isAvailable() == true {
                    Button("Compare evidence…") { showingComparison = true }
                        .disabled(model.rows.isEmpty)
                }
                if model.canEndGroup {
                    Divider()
                    Button("End group…", role: .destructive) { showingEndConfirmation = true }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel(Text("More"))

            Button {
                model.copyToPasteboard()
            } label: {
                Label("Copy table", systemImage: "doc.on.doc")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .tint(DS.Semantic.orbitAccent)
            .disabled(model.status != .ready)
            .onDrag { dragProvider() }

            Button {
                onClose()
            } label: {
                Image(systemName: "chevron.down")
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
            .help(Text("Collapse back to the group strip"))
            .accessibilityLabel(Text("Collapse"))
        }
        .padding(.horizontal, DS.Space.s12)
        .padding(.vertical, DS.Space.s8)
    }

    // MARK: - 主体

    private var content: some View {
        GeometryReader { proxy in
            if proxy.size.width < 480 {
                compactContent
            } else {
                regularContent
            }
        }
    }

    private var regularContent: some View {
        HStack(alignment: .top, spacing: DS.Space.s12) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: DS.Space.s6) {
                    ForEach(model.members) { member in
                        Button {
                            model.inspect(memberIndex: member.id)
                        } label: {
                            memberTile(member)
                        }
                        .buttonStyle(.plain)
                        .help(Text(verbatim: memberWarningsText(member)))
                        .accessibilityLabel(Text(verbatim: "Source \(member.id + 1)"))
                    }
                }
            }
            .frame(width: 112)

            Divider()

            Group {
                if model.inspection != nil {
                    ReviewBoardInspector(model: model)
                } else {
                    ReviewBoardTable(model: model, onManageColumns: { showingColumnManager = true })
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(DS.Space.s12)
    }

    private var compactContent: some View {
        VStack(alignment: .leading, spacing: DS.Space.s8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DS.Space.s6) {
                    ForEach(model.members) { member in
                        Button {
                            model.inspect(memberIndex: member.id)
                        } label: {
                            memberTile(member)
                                .frame(width: 64)
                        }
                        .buttonStyle(.plain)
                        .help(Text(verbatim: memberWarningsText(member)))
                        .accessibilityLabel(Text(verbatim: "Source \(member.id + 1)"))
                    }
                }
            }
            .frame(height: 52)
            Divider()
            if model.inspection != nil {
                ReviewBoardInspector(model: model)
            } else {
                ReviewBoardCompactRows(model: model, compactIndex: $compactIndex)
            }
        }
        .padding(DS.Space.s12)
    }

    /// 来源告警的一行说明：表头缺失、错位和低置信度都直接说清楚。
    private func memberWarningsText(_ member: TableReviewMember) -> String {
        var parts: [String] = []
        if !member.headerFound {
            parts.append(AppLocalization.string("Header not found · matched by position"))
        }
        if case .headerMismatch(let names) = member.fit, !names.isEmpty {
            parts.append(
                AppLocalization.string("Header differs: %@", names.joined(separator: ", "))
            )
        }
        for warning in member.warnings {
            switch warning {
            case .headerMissing, .headerMismatch:
                break
            case .unmatchedCells(let count):
                parts.append(AppLocalization.string("%d cells didn't match a column", count))
            case .lowConfidenceCells(let count):
                parts.append(AppLocalization.string("%d cells read with low confidence", count))
            }
        }
        if parts.isEmpty {
            return AppLocalization.string("Source %d", member.id + 1)
        }
        return parts.joined(separator: " · ")
    }

    private func memberTile(_ member: TableReviewMember) -> some View {
        let image = model.thumbnail(at: member.id)
        let hasWarning = !member.warnings.isEmpty || !member.headerFound
        let selected = model.inspection?.memberIndex == member.id
        return ReviewBoardMemberTile(
            image: image,
            number: member.id + 1,
            hasWarning: hasWarning,
            isSelected: selected
        )
    }

    private var comparisonSheet: some View {
        VStack(spacing: 0) {
            HStack(spacing: DS.Space.s8) {
                Text("Compare evidence")
                    .font(DS.Typography.title)
                Spacer(minLength: DS.Space.s8)
                Button("Close") { showingComparison = false }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, DS.Space.s16)
            .padding(.vertical, DS.Space.s10)
            Divider()
            ScrollView {
                if let entry = plusCompare.entry {
                    entry.makeSheet(model.images, model.verifiedSummary())
                        .padding(DS.Space.s16)
                } else {
                    Text("Cloud comparison is not available in this build.")
                        .font(DS.Typography.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            Divider()
            Text(
                verbatim: AppLocalization.string(
                    "Cloud comparison only runs when you choose evidence and confirm the quote."
                )
            )
            .font(DS.Typography.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, DS.Space.s16)
            .padding(.vertical, DS.Space.s8)
        }
        .frame(minWidth: 480, idealWidth: 540, minHeight: 420, idealHeight: 520)
    }

    // MARK: - 提示与拖出

    private func dragProvider() -> NSItemProvider {
        model.dragProvider() ?? NSItemProvider(object: "" as NSString)
    }

    private func noticeBar(_ notice: TableReviewNotice) -> some View {
        HStack(spacing: DS.Space.s8) {
            Text(verbatim: noticeText(notice))
                .font(DS.Typography.caption)
                .foregroundStyle(noticeIsWarning(notice) ? Color.orange : Color.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            if model.canUndoColumnRemoval {
                Button("Undo") { model.undoColumnRemoval() }
                    .controlSize(.small)
                    .accessibilityLabel(Text("Undo the column deletion"))
            }
        }
        .padding(.horizontal, DS.Space.s12)
        .padding(.vertical, DS.Space.s6)
        .background(Color.primary.opacity(0.04))
    }

    // MARK: - 文案

    private var summaryLine: String {
        switch model.status {
        case .scanning(let done, let total):
            return AppLocalization.string("Reading %d of %d…", done, total)
        case .failed(let failure):
            return failure.localizedText()
        case .ready:
            return AppLocalization.string(
                "%d images · %d rows · %d to check",
                model.images.count,
                model.rows.count,
                model.doubts.count
            )
        }
    }

    // 文案映射不是分支逻辑：一条提示一行，拆开反而更难对齐。
    // swiftlint:disable:next cyclomatic_complexity
    private func noticeText(_ notice: TableReviewNotice) -> String {
        switch notice {
        case .copied(let rows, let empty):
            return AppLocalization.string("Copied %d rows · %d cells left empty", rows, empty)
        case .saved:
            return AppLocalization.string("Saved the table as a file")
        case .saveFailed:
            return AppLocalization.string("Couldn't save the file")
        case .nothingToExport:
            return AppLocalization.string("Nothing to copy yet")
        case .corrected:
            return AppLocalization.string("Corrected one cell · Undo is available")
        case .undone:
            return AppLocalization.string("Undid the last change")
        case .converted:
            return AppLocalization.string("Converted one cell · the original stays in the source")
        case .cannotConvert:
            return AppLocalization.string("This unit can't be converted automatically")
        case .columnUpdated:
            return AppLocalization.string("Updated this column · values were checked again")
        case .columnAdded:
            return AppLocalization.string("Added a column · fill its cells by hand")
        case .columnRemoved:
            return AppLocalization.string("Removed a column · its cells can be restored")
        case .columnRestored:
            return AppLocalization.string("Restored the column and its cells")
        case .lastColumn:
            return AppLocalization.string("Keep at least one column")
        }
    }

    private func noticeIsWarning(_ notice: TableReviewNotice) -> Bool {
        switch notice {
        case .saveFailed, .nothingToExport, .cannotConvert:
            return true
        default:
            return false
        }
    }

}

/// 左栏来源缩略图：编号、告警点、选中描边。
private struct ReviewBoardMemberTile: View {
    let image: CGImage?
    let number: Int
    let hasWarning: Bool
    let isSelected: Bool

    var body: some View {
        VStack(spacing: 2) {
            ZStack(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: DS.Corner.c6, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
                if let image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .interpolation(.medium)
                        .scaledToFit()
                        .padding(2)
                }
                if hasWarning {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(Color.orange)
                        .padding(2)
                }
            }
            .frame(height: 44)
            .overlay(
                RoundedRectangle(cornerRadius: DS.Corner.c6, style: .continuous)
                    .strokeBorder(
                        isSelected ? DS.Semantic.orbitAccent : Color.primary.opacity(0.12),
                        lineWidth: isSelected ? 1.5 : 0.5
                    )
            )
            Text(verbatim: "\(number)")
                .font(DS.Typography.captionStrong)
                .monospacedDigit()
                .foregroundStyle(isSelected ? DS.Semantic.orbitAccent : Color.secondary)
        }
        .contentShape(Rectangle())
    }
}
