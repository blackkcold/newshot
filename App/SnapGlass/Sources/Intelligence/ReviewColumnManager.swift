import AppKit
import SwiftUI

/// 列管理：加列、改名、改类型或单位、删列。
///
/// 每次改动只落在列定义或那一列的格子上；已填的值和更正不会被静默清掉，
/// 删列可以原位撤销。它不改来源，也不触发任何上传。
struct ReviewColumnManager: View {
    @ObservedObject var model: ReviewBoardModel
    @Binding var isPresented: Bool

    /// 常驻的类型与单位选项；当前列的单位不在这里时会额外补一项。
    private static let presetKinds: [TableColumnKind] = [
        .text,
        .number(unit: nil),
        .number(unit: "h"),
        .number(unit: "min"),
        .number(unit: "s"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s8) {
            HStack(spacing: DS.Space.s8) {
                Text("Columns")
                    .font(DS.Typography.title)
                Spacer(minLength: DS.Space.s8)
                Button("Done") {
                    if !model.isLocked {
                        model.normalizeEmptyColumnNames()
                    }
                    isPresented = false
                }
                .keyboardShortcut(.defaultAction)
            }
            if model.isLocked {
                Label(
                    "Table automation is locked. Column changes are unavailable.",
                    systemImage: "lock.fill"
                )
                .font(DS.Typography.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            Text(
                verbatim: AppLocalization.string(
                    "Renaming or changing a unit keeps every corrected cell. Deleting a column can be undone."
                )
            )
            .font(DS.Typography.caption)
            .foregroundStyle(.secondary)
            Divider()
            if let template = model.template {
                ScrollView {
                    VStack(spacing: DS.Space.s6) {
                        ForEach(Array(template.columns.enumerated()), id: \.element.id) { index, column in
                            columnRow(index: index, column: column)
                        }
                    }
                    .padding(.vertical, DS.Space.s2)
                }
            } else {
                Text(verbatim: AppLocalization.string("No columns yet"))
                    .font(DS.Typography.body)
                    .foregroundStyle(.secondary)
            }
            Divider()
            HStack(spacing: DS.Space.s8) {
                Button {
                    model.addColumn()
                } label: {
                    Label("Add column", systemImage: "plus")
                }
                .controlSize(.small)
                .disabled(model.isLocked)
                Spacer(minLength: DS.Space.s8)
                if model.canUndoColumnRemoval {
                    Button("Undo delete") { model.undoColumnRemoval() }
                        .controlSize(.small)
                        .disabled(model.isLocked)
                }
            }
        }
        .padding(DS.Space.s12)
    }

    private func columnRow(index: Int, column: TableColumn) -> some View {
        HStack(spacing: DS.Space.s6) {
            TextField(
                "Name",
                text: Binding(
                    get: { column.name },
                    set: { model.renameColumn(column.id, name: $0) }
                )
            )
            .textFieldStyle(.roundedBorder)
            .frame(minWidth: 120)
            .disabled(model.isLocked)
            Picker("Type", selection: kindBinding(column)) {
                ForEach(Self.presetKinds, id: \.self) { kind in
                    Text(verbatim: kindLabel(kind)).tag(kind)
                }
                if !Self.presetKinds.contains(column.kind) {
                    Text(verbatim: kindLabel(column.kind)).tag(column.kind)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
            .disabled(model.isLocked)
            Text(
                verbatim: "\(Int((column.band.start * 100).rounded()))–\(Int((column.band.end * 100).rounded()))%"
            )
            .font(DS.Typography.caption)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            let merged = isMergedColumn(index)
            Button(role: .destructive) {
                model.removeColumn(column.id)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .disabled(model.isLocked || (model.template?.columns.count ?? 0) <= 1 || merged)
            .help(
                merged
                    ? Text("This column is part of a merged cell · remove the merge first")
                    : Text("Delete this column · it can be undone")
            )
            .accessibilityLabel(Text(verbatim: "Delete column \(index + 1)"))
        }
    }

    private func isMergedColumn(_ index: Int) -> Bool {
        model.rows.contains { row in
            row.cells.enumerated().contains { cellIndex, cell in
                !cell.isCoveredByMerge && cell.colSpan > 1
                    && cellIndex <= index && index < cellIndex + cell.colSpan
            }
        }
    }

    private func kindBinding(_ column: TableColumn) -> Binding<TableColumnKind> {
        Binding(
            get: { column.kind },
            set: { model.setColumnKind(column.id, kind: $0) }
        )
    }

    private func kindLabel(_ kind: TableColumnKind) -> String {
        switch kind {
        case .text:
            return AppLocalization.string("Text")
        case .number(let unit):
            guard let unit, !unit.isEmpty else { return AppLocalization.string("Number") }
            return AppLocalization.string("Number · %@", unit)
        }
    }
}
