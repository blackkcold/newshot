import AppKit
import SwiftUI

/// 窄于 480 pt 时的单项纵览：上一项 / 下一项，一次只看一行。
struct ReviewBoardCompactRows: View {
    @ObservedObject var model: ReviewBoardModel
    @Binding var compactIndex: Int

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
            .frame(maxWidth: .infinity, alignment: .leading)
        case .scanning:
            ProgressView()
                .controlSize(.small)
        case .failed(let failure):
            Text(verbatim: failureText(failure))
                .font(DS.Typography.body)
                .foregroundStyle(.secondary)
        case .ready, .readOnlyLocked:
            let index = min(max(0, compactIndex), max(0, model.rows.count - 1))
            if model.rows.isEmpty {
                Text(verbatim: AppLocalization.string("No rows found in these images"))
                    .font(DS.Typography.body)
                    .foregroundStyle(.secondary)
            } else {
                let row = model.rows[index]
                VStack(alignment: .leading, spacing: DS.Space.s6) {
                    HStack(spacing: DS.Space.s8) {
                        Button {
                            compactIndex = max(0, index - 1)
                        } label: {
                            Image(systemName: "chevron.left")
                        }
                        .disabled(index == 0)
                        Text(verbatim: "\(index + 1) / \(model.rows.count)")
                            .font(DS.Typography.captionStrong)
                            .monospacedDigit()
                        Button {
                            compactIndex = min(model.rows.count - 1, index + 1)
                        } label: {
                            Image(systemName: "chevron.right")
                        }
                        .disabled(index == model.rows.count - 1)
                        Spacer(minLength: DS.Space.s8)
                        Text(verbatim: AppLocalization.string("Source %d", row.memberIndex + 1))
                            .font(DS.Typography.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                    ForEach(Array(row.cells.enumerated()), id: \.element.id) { cellIndex, cell in
                        if !cell.isCoveredByMerge {
                            HStack(spacing: DS.Space.s8) {
                                Text(verbatim: model.column(at: cellIndex)?.name ?? "")
                                    .font(DS.Typography.caption)
                                    .foregroundStyle(.secondary)
                                    .frame(width: 88, alignment: .leading)
                                ReviewCellButton(model: model, cell: cell, column: model.column(at: cellIndex))
                                Spacer(minLength: 0)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func failureText(_ failure: TableReviewFailure) -> String {
        failure.localizedText()
    }

    private var lockedMessage: String {
        if let providerMessage = model.capabilityStatus.providerMessage, !providerMessage.isEmpty {
            return providerMessage
        }
        return AppLocalization.string(
            TableAutomationCopy.lockedMessageKey(for: model.capabilityStatus)
        )
    }
}
