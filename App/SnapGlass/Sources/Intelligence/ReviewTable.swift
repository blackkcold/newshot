import AppKit
import SwiftUI

/// 核对板的表格区：扫描态、失败态和「疑点先于结果」的数据表。
///
/// 只读模型状态；点格子交给模型回查，加列入口交给宿主打开列管理。
/// 表头也是列设置入口：类型和单位只影响本组的判读，不改来源。
struct ReviewBoardTable: View {
    @ObservedObject var model: ReviewBoardModel
    /// 打开列管理；手工补列的唯一入口在这里和「更多」菜单里。
    let onManageColumns: () -> Void

    var body: some View {
        switch model.status {
        case .locked:
            VStack(alignment: .leading, spacing: DS.Space.s6) {
                Label("Locked", systemImage: "lock.fill")
                    .font(DS.Typography.body)
                    .foregroundStyle(.secondary)
                Text(verbatim: lockedMessage)
                    .font(DS.Typography.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .padding(DS.Space.s20)
        case .readOnlyLocked, .ready:
            VStack(alignment: .leading, spacing: DS.Space.s8) {
                if model.needsManualColumns {
                    manualColumnsHint
                }
                if !model.doubts.isEmpty {
                    doubtStrip
                }
                if let snapshot = TableEditorProjection.snapshot(model: model) {
                    ScrollView([.horizontal, .vertical], showsIndicators: true) {
                        ReviewTableGridView(
                            model: model,
                            snapshot: snapshot,
                            onManageColumns: onManageColumns
                        )
                    }
                }
            }
        case .scanning:
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let failure):
            VStack(alignment: .leading, spacing: DS.Space.s6) {
                Text(verbatim: failureText(failure))
                    .font(DS.Typography.body)
                    .foregroundStyle(.secondary)
                Text(verbatim: AppLocalization.string("Original images stay available in the group."))
                    .font(DS.Typography.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var lockedMessage: String {
        if let providerMessage = model.capabilityStatus.providerMessage, !providerMessage.isEmpty {
            return providerMessage
        }
        return AppLocalization.string(
            TableAutomationCopy.lockedMessageKey(for: model.capabilityStatus)
        )
    }

    private var doubtStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DS.Space.s6) {
                ForEach(model.doubts) { doubt in
                    Button {
                        model.inspect(cellID: doubt.id)
                    } label: {
                        HStack(spacing: DS.Space.s4) {
                            Image(systemName: "exclamationmark.circle.fill")
                                .font(.system(size: 10))
                            Text(verbatim: "\(doubt.memberIndex + 1) · \(doubt.columnName)")
                                .font(DS.Typography.captionStrong)
                        }
                        .padding(.horizontal, DS.Space.s8)
                        .padding(.vertical, DS.Space.s4)
                        .background(Capsule().fill(Color.orange.opacity(0.14)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        Text(verbatim: "\(doubt.columnName), source \(doubt.memberIndex + 1)")
                    )
                }
            }
            .padding(.vertical, 1)
        }
    }

    private var manualColumnsHint: some View {
        HStack(spacing: DS.Space.s6) {
            Image(systemName: "rectangle.split.3x1")
                .font(.system(size: 11))
            Text(
                verbatim: AppLocalization.string(
                    "Only one column here · add columns and type the cells by hand."
                )
            )
            .font(DS.Typography.caption)
            .foregroundStyle(.secondary)
            .lineLimit(2)
            Button("Manage columns…", action: onManageColumns)
                .controlSize(.small)
                .disabled(model.isLocked)
            Spacer(minLength: 0)
        }
    }

    private func failureText(_ failure: TableReviewFailure) -> String {
        failure.localizedText()
    }
}

/// Span-aware review grid. Each merged cell is one anchor frame; covered slots
/// are not rendered, and multi-line cells grow their row height within a cap.
private struct ReviewTableGridView: View {
    @ObservedObject var model: ReviewBoardModel
    let snapshot: TableEditorSnapshot
    let onManageColumns: () -> Void

    var body: some View {
        let frame = TableGridLayoutEngine.frame(for: snapshot)
        let headerHeight = TableGridLayout.headerHeight
        ZStack(alignment: .topLeading) {
            Color.primary.opacity(0.055)
                .frame(width: frame.totalWidth, height: headerHeight)
            Rectangle()
                .fill(Color.primary.opacity(0.12))
                .frame(width: frame.totalWidth, height: 1)
                .offset(y: headerHeight)
            Text(verbatim: "#")
                .font(DS.Typography.captionStrong)
                .foregroundStyle(.secondary)
                .padding(.leading, DS.Space.s4)
                .frame(
                    width: frame.sourceColumnWidth,
                    height: headerHeight,
                    alignment: .leading
                )
                .overlay(alignment: .trailing) { divider }
            ForEach(Array(snapshot.columns.enumerated()), id: \.element.id) { index, _ in
                if let column = model.column(at: index) {
                    columnHeader(column)
                        .padding(.horizontal, DS.Space.s4)
                        .frame(
                            width: frame.columnWidths[index],
                            height: headerHeight,
                            alignment: .leading
                        )
                        .overlay(alignment: .trailing) { divider }
                        .offset(x: frame.columnOffsets[index])
                }
            }
            ForEach(snapshot.rows.indices, id: \.self) { rowIndex in
                if !rowIndex.isMultiple(of: 2) {
                    Color.primary.opacity(0.025)
                        .frame(width: frame.totalWidth, height: frame.rowHeights[rowIndex])
                        .offset(y: headerHeight + 1 + frame.rowOffsets[rowIndex])
                }
            }
            ForEach(snapshot.rows.indices, id: \.self) { rowIndex in
                Text(verbatim: "\(snapshot.rows[rowIndex].sourceNumber)")
                    .font(DS.Typography.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.leading, DS.Space.s4)
                    .padding(.top, DS.Space.s4)
                    .frame(
                        width: frame.sourceColumnWidth,
                        height: frame.rowHeights[rowIndex],
                        alignment: .topLeading
                    )
                    .overlay(alignment: .trailing) { divider }
                    .offset(y: headerHeight + 1 + frame.rowOffsets[rowIndex])
            }
            ForEach(frame.cells) { cellFrame in
                if let cell = snapshot.cell(atRow: cellFrame.row, column: cellFrame.column) {
                    ReviewGridCellButton(
                        model: model,
                        cell: cell,
                        column: model.column(at: cellFrame.column),
                        width: cellFrame.width,
                        height: cellFrame.height
                    )
                    .offset(x: cellFrame.x, y: headerHeight + 1 + cellFrame.y)
                }
            }
        }
        .frame(
            width: frame.totalWidth,
            height: headerHeight + 1 + frame.dataHeight,
            alignment: .topLeading
        )
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.10))
            .frame(width: 1)
            .frame(maxHeight: .infinity)
    }

    /// 表头也是列的设置入口：类型和单位只影响本组的判读，不改来源。
    private func columnHeader(_ column: TableColumn) -> some View {
        Menu {
            Button("Text") { model.setColumnKind(column.id, kind: .text) }
            Button("Number") { model.setColumnKind(column.id, kind: .number(unit: nil)) }
            Button("Number · hour") { model.setColumnKind(column.id, kind: .number(unit: "h")) }
            Button("Number · minute") { model.setColumnKind(column.id, kind: .number(unit: "min")) }
            Button("Number · second") { model.setColumnKind(column.id, kind: .number(unit: "s")) }
        } label: {
            HStack(spacing: DS.Space.s4) {
                Text(verbatim: column.name)
                    .font(DS.Typography.captionStrong)
                    .lineLimit(1)
                if let unit = column.kind.unitSymbol {
                    Text(verbatim: "· \(unit)")
                        .font(DS.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .disabled(model.isLocked)
        .help(Text("Column type and unit · this group only"))
        .accessibilityLabel(Text(verbatim: column.name))
    }
}

/// One logical table cell in the read-only review grid. Merged cells render
/// once at their anchor frame; multi-line text wraps up to a small line cap.
private struct ReviewGridCellButton: View {
    @ObservedObject var model: ReviewBoardModel
    let cell: TableEditorCell
    let column: TableColumn?
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        let selected = model.selectedCellID == cell.id
        Button {
            model.inspect(cellID: cell.id)
        } label: {
            ZStack(alignment: .topLeading) {
                if selected {
                    DS.Semantic.orbitAccent.opacity(0.16)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: cell.displayText)
                        .font(DS.Typography.body)
                        .monospacedDigit()
                        .lineLimit(TableGridLayout.maximumVisibleLines)
                        .truncationMode(.middle)
                        .multilineTextAlignment(.leading)
                        .foregroundStyle(textColor)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if cell.issue?.isBlocking == true {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(Color.orange)
                    } else if cell.isMissing {
                        Image(systemName: "minus")
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, DS.Space.s4)
                .padding(.vertical, DS.Space.s4)
            }
            .frame(width: width, height: height, alignment: .topLeading)
            .clipped()
            .overlay {
                Rectangle()
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(Text(verbatim: cell.editText))
        .accessibilityLabel(Text(verbatim: "\(column?.name ?? "") \(cell.displayText)"))
    }

    private var textColor: Color {
        if cell.isMissing || cell.issue?.isBlocking == true { return .orange }
        return cell.isVerified ? Color.primary : Color.orange
    }
}

/// 一个格子：文本、状态图标、选中底色；点开只做回查，不直接改值。
struct ReviewCellButton: View {
    @ObservedObject var model: ReviewBoardModel
    let cell: TableCellEvidence
    let column: TableColumn?

    var body: some View {
        let isSelected = model.selectedCellID == cell.id
        return Button {
            model.inspect(cellID: cell.id)
        } label: {
            HStack(spacing: DS.Space.s4) {
                Text(verbatim: cell.displayText)
                    .font(DS.Typography.body)
                    .monospacedDigit()
                    .lineLimit(2)
                    .foregroundStyle(cell.isVerified ? Color.primary : Color.orange)
                if cell.issue?.isBlocking == true {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(Color.orange)
                } else if cell.isMissing {
                    Image(systemName: "minus")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(minWidth: 56, maxWidth: 160, alignment: .leading)
            .padding(.vertical, 2)
            .padding(.horizontal, DS.Space.s4)
            .background(
                RoundedRectangle(cornerRadius: DS.Corner.c4, style: .continuous)
                    .fill(isSelected ? DS.Semantic.orbitAccent.opacity(0.16) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "\(column?.name ?? "") \(cell.displayText)"))
    }
}
