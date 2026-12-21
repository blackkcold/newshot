import AppKit
import SwiftUI

/// 回查：右栏换成来源原图并描出原行，返回后仍是同一格。
///
/// 更正只覆盖这一格，原文保留在模型里；换算只换选定的一格。
/// 输入框的状态留在本视图，模型变化时按当前格重新同步。
struct ReviewBoardInspector: View {
    @ObservedObject var model: ReviewBoardModel
    @State private var correction = ""

    var body: some View {
        if let inspection = model.inspection {
            VStack(alignment: .leading, spacing: DS.Space.s8) {
                HStack(spacing: DS.Space.s8) {
                    Button {
                        model.dismissInspection()
                    } label: {
                        Label("Back", systemImage: "chevron.left")
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                    .accessibilityLabel(Text("Back to the same cell"))
                    Spacer(minLength: DS.Space.s8)
                    Text(verbatim: inspectionTitle(inspection))
                        .font(DS.Typography.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let image = model.image(at: inspection.memberIndex) {
                    sourcePreview(image, rects: inspection.rects.isEmpty ? [inspection.rect] : inspection.rects)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                if let cell = model.inspectedCell {
                    correctionPanel(cell)
                }
            }
            .onAppear { correction = model.inspectedCell?.effectiveText ?? "" }
            .onChange(of: model.inspection) { _ in
                correction = model.inspectedCell?.effectiveText ?? ""
            }
        }
    }

    private func sourcePreview(_ image: CGImage, rects: [CGRect]) -> some View {
        GeometryReader { proxy in
            let layout = PartImageLayout(
                imageSize: CGSize(width: image.width, height: image.height),
                viewSize: proxy.size
            )
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: DS.Corner.c8, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                ForEach(Array(rects.enumerated()), id: \.offset) { _, rect in
                    highlight(layout: layout, rect: rect)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: DS.Corner.c8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: DS.Corner.c8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
            )
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Source image"))
    }

    private func highlight(layout: PartImageLayout, rect: CGRect) -> some View {
        let target = layout.viewRect(for: rect)
        return Rectangle()
            .fill(DS.Semantic.orbitAccent.opacity(0.18))
            .overlay(Rectangle().strokeBorder(DS.Semantic.orbitAccent, lineWidth: 1.5))
            .frame(width: max(1, target.width), height: max(1, target.height))
            .position(x: target.midX, y: target.midY)
            .allowsHitTesting(false)
    }

    private func correctionPanel(_ cell: TableCellEvidence) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.s6) {
            Text(verbatim: originalLine(cell))
                .font(DS.Typography.caption)
                .foregroundStyle(.secondary)
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: DS.Space.s6) {
                TextField(
                    "Corrected value",
                    text: $correction,
                    prompt: Text(cell.isMissing ? "Enter this cell's value" : "Corrected value"),
                    axis: .vertical
                )
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
                .lineLimit(2...5)
                .disabled(model.isLocked)
                .onSubmit { applyCorrection(cell) }
                Button("Apply") { applyCorrection(cell) }
                    .controlSize(.small)
                    .disabled(
                        model.isLocked
                            || !TextCorrection.differs(correction, from: cell.effectiveText)
                    )
                if model.canConvertInspected {
                    Button("Convert") { model.convertUnit(cellID: cell.id) }
                        .controlSize(.small)
                        .disabled(model.isLocked)
                        .help(Text("Use the column unit for this cell only"))
                }
                if model.canUndo {
                    Button("Undo") { model.undoLastCorrection() }
                        .controlSize(.small)
                        .disabled(model.isLocked)
                }
            }
            if model.isLocked {
                Text("Table automation is locked. This cell is read-only.")
                    .font(DS.Typography.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func inspectionTitle(_ inspection: TableReviewInspection) -> String {
        AppLocalization.string("Source %d · original row", inspection.memberIndex + 1)
    }

    private func originalLine(_ cell: TableCellEvidence) -> String {
        if cell.isExplicitlyEmpty {
            return AppLocalization.string("Empty cell")
        }
        let original = cell.original.isEmpty ? "—" : cell.original
        return AppLocalization.string("Original: %@", original)
    }

    private func applyCorrection(_ cell: TableCellEvidence) {
        guard !model.isLocked else { return }
        model.correct(cellID: cell.id, text: correction)
    }
}
