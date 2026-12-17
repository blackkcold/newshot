import CoreGraphics
import SwiftUI

/// 选择器底部：候选、底色、模式工具、遮挡和完成。
///
/// 只读模型状态、只调模型方法；出图仍由 `PartPicker` 的完成动作负责，
/// 这里不碰像素，也不决定交付格式。
struct PartPickerFooter: View {
    @ObservedObject var model: PartPickerModel
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: DS.Space.s8) {
            if !model.visibleCandidates.isEmpty, model.mode == .edge {
                PartPickerCandidateChips(model: model)
            }
            HStack(spacing: DS.Space.s8) {
                backgroundPicker
                Spacer(minLength: 0)
                modeTools
            }
            HStack(spacing: DS.Space.s8) {
                maskButton
                Spacer(minLength: 0)
                Button("Done", action: onDone)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                    .tint(DS.Semantic.orbitAccent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.isPreparingOutput)
            }
        }
    }

    private var backgroundPicker: some View {
        Picker(
            "Background",
            selection: Binding(
                get: { model.background },
                set: { model.setBackground($0) }
            )
        ) {
            Text("Checker").tag(PartBackground.checker)
            Text("White").tag(PartBackground.white)
            Text("Dark").tag(PartBackground.dark)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.small)
        .fixedSize()
        .help(Text("Switch light and dark to check for a white fringe"))
    }

    @ViewBuilder
    private var maskButton: some View {
        Button {
            model.toggleRedacting()
        } label: {
            Label("Mask", systemImage: "eye.slash")
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .tint(model.isRedacting ? Color.red : nil)
        .disabled(model.mode == .subject || model.mode == .blocks)
        .help(Text("Hide a private area before taking the part"))
        if !model.redactions.isEmpty {
            Button {
                model.clearRedactions()
            } label: {
                Label("Clear mask", systemImage: "arrow.uturn.backward")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    @ViewBuilder
    private var modeTools: some View {
        switch model.mode {
        case .edge:
            HStack(spacing: DS.Space.s4) {
                Button {
                    model.goUpLevel()
                } label: {
                    Image(systemName: "chevron.up.square")
                }
                .disabled(!model.canGoUpLevel)
                .help(Text("Previous level"))
                Button {
                    model.goDownLevel()
                } label: {
                    Image(systemName: "chevron.down.square")
                }
                .disabled(!model.canGoDownLevel)
                .help(Text("Next level"))
                Button("Whole") { model.clearCandidateSelection() }
                    .disabled(model.selectedCandidateID == nil)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        case .blocks:
            HStack(spacing: DS.Space.s4) {
                Picker(
                    "Layout",
                    selection: Binding(
                        get: { model.layout },
                        set: { model.setLayout($0) }
                    )
                ) {
                    Text("Keep positions").tag(PartBlockLayout.preserve)
                    Text("Compact").tag(PartBlockLayout.compact)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
                .fixedSize()
                Button(model.showsResultPreview ? "Parts" : "Result") {
                    model.toggleResultPreview()
                }
                .disabled(model.blocks.isEmpty)
                .help(Text("Show what the joined result looks like"))
                Button("Clear") { model.clearBlocks() }
                    .disabled(model.blocks.isEmpty)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        case .subject:
            HStack(spacing: DS.Space.s4) {
                Button("All objects") { model.selectAllInstances() }
                    .disabled(model.subject == nil)
                Button("None") { model.clearInstanceSelection() }
                    .disabled(model.selectedInstances.isEmpty)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        case .original:
            EmptyView()
        }
    }
}

/// 贴边候选：一行可横向滚动的按钮，键盘和 VoiceOver 都能到达。
private struct PartPickerCandidateChips: View {
    @ObservedObject var model: PartPickerModel

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DS.Space.s6) {
                ForEach(model.visibleCandidates) { candidate in
                    chip(for: candidate)
                }
            }
            .padding(.vertical, 1)
        }
        .frame(maxHeight: 30)
    }

    private func chip(for candidate: PartCandidate) -> some View {
        let isSelected = model.selectedCandidateID == candidate.id
        let percent = Int((candidate.score * 100).rounded())
        return Button {
            model.toggleCandidate(id: candidate.id)
        } label: {
            HStack(spacing: DS.Space.s4) {
                Image(systemName: candidate.kind.symbolName)
                    .font(.system(size: 10, weight: .semibold))
                Text(verbatim: candidate.kind.localizedTitle)
                Text(verbatim: "\(percent)%")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .font(DS.Typography.captionStrong)
            .padding(.horizontal, DS.Space.s8)
            .padding(.vertical, DS.Space.s4)
            .background(
                Capsule().fill(
                    isSelected
                        ? DS.Semantic.orbitAccent.opacity(0.22)
                        : Color.primary.opacity(0.06)
                )
            )
            .overlay(
                Capsule().strokeBorder(
                    isSelected ? DS.Semantic.orbitAccent : Color.primary.opacity(0.12)
                )
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            Text(verbatim: "\(candidate.kind.localizedTitle), \(percent)%")
        )
    }
}
