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
        case .ready:
            VStack(alignment: .leading, spacing: DS.Space.s8) {
                if model.needsManualColumns {
                    manualColumnsHint
                }
                if !model.doubts.isEmpty {
                    doubtStrip
                }
                ScrollView([.horizontal, .vertical], showsIndicators: true) {
                    tableGrid
                }
            }
        }
    }

    private var tableGrid: some View {
        Grid(
            alignment: .leading,
            horizontalSpacing: DS.Space.s12,
            verticalSpacing: DS.Space.s4
        ) {
            GridRow {
                Text("#")
                    .font(DS.Typography.captionStrong)
                    .foregroundStyle(.secondary)
                ForEach(model.template?.columns ?? []) { column in
                    columnHeader(column)
                }
            }
            ForEach(model.rows) { row in
                GridRow {
                    Text(verbatim: "\(row.memberIndex + 1)")
                        .font(DS.Typography.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    ForEach(Array(row.cells.enumerated()), id: \.element.id) { index, cell in
                        ReviewCellButton(model: model, cell: cell, column: model.column(at: index))
                    }
                }
            }
        }
        .padding(.vertical, DS.Space.s4)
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
            .frame(minWidth: 56, maxWidth: 160, alignment: .leading)
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(Text("Column type and unit · this group only"))
        .accessibilityLabel(Text(verbatim: column.name))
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
            Spacer(minLength: 0)
        }
    }

    /// 对照面板：服务可用时才从这里进入；不传文本、不自动发图。

    private func failureText(_ failure: TableReviewFailure) -> String {
        failure.localizedText()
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
                    .lineLimit(1)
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
