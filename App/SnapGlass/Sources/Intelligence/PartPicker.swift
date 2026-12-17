import AppKit
import Combine
import CoreGraphics
import SwiftUI

/// 手边卡里「主体 / 贴边 / 局部」的显式放大态。
///
/// `LiftWorkspace` 直接把冻结副本交给它，拿到用户选定的派生图：
/// ```swift
/// PartPicker(image: frozen) { output in
///     workspace.acceptPart(output)
/// }
/// ```
/// 只吃一张已经裁好的副本：不读屏幕、不联网、不写库。macOS 13 上「主体」明确不可用，
/// 贴边和手工裁取保持完整；输出是一张新的 `CGImage`，透明 PNG 由调用方编码。
/// 取消按钮只在宿主传入 `onCancel` 时出现。
@MainActor
struct PartPicker: View {
    @StateObject private var model: PartPickerModel
    private let onOutput: (CGImage) -> Void
    private let onCancel: (() -> Void)?
    @State private var draftRect: CGRect?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        image: CGImage,
        onOutput: @escaping (CGImage) -> Void,
        onCancel: (() -> Void)? = nil,
        initialMode: PartPickerModel.Mode = .original
    ) {
        _model = StateObject(
            wrappedValue: PartPickerModel(image: image, initialMode: initialMode)
        )
        self.onOutput = onOutput
        self.onCancel = onCancel
    }

    var body: some View {
        VStack(spacing: DS.Space.s8) {
            header
            modePicker
            previewArea
            if model.notice != nil {
                noticeText
            } else {
                hint
            }
            footer
        }
        .padding(DS.Space.s12)
        .frame(minWidth: 420, idealWidth: 560, minHeight: 320, idealHeight: 420)
        .onAppear { model.start() }
    }

    // MARK: - 顶部

    private var header: some View {
        HStack(spacing: DS.Space.s8) {
            Text("Lift")
                .font(DS.Typography.title)
            Spacer(minLength: 0)
            if model.isAnalyzing {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel(Text("Finding edges"))
            }
            if let onCancel {
                Button("Cancel", action: onCancel)
                    .buttonStyle(.borderless)
                    .controlSize(.small)
            }
        }
    }

    private var modePicker: some View {
        Picker("Content", selection: modeBinding) {
            Text("Original").tag(PartPickerModel.Mode.original)
            Text("Snap").tag(PartPickerModel.Mode.edge)
            Text("Subject").tag(PartPickerModel.Mode.subject)
            Text("Parts").tag(PartPickerModel.Mode.blocks)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityLabel(Text("What to take"))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: model.mode)
    }

    private var modeBinding: Binding<PartPickerModel.Mode> {
        Binding(
            get: { model.mode },
            set: { model.setMode($0) }
        )
    }

    // MARK: - 预览

    private var previewArea: some View {
        GeometryReader { proxy in
            let layout = PartImageLayout(imageSize: imageSize, viewSize: proxy.size)
            ZStack {
                RoundedRectangle(cornerRadius: DS.Corner.c10, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
                previewImage
                overlay(layout: layout)
                if let draftRect {
                    Rectangle()
                        .fill(Color.accentColor.opacity(0.16))
                        .overlay(
                            Rectangle().strokeBorder(
                                Color.accentColor,
                                style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])
                            )
                        )
                        .frame(
                            width: max(1, draftRect.width * layout.imageFrame.width),
                            height: max(1, draftRect.height * layout.imageFrame.height)
                        )
                        .position(
                            x: layout.imageFrame.minX + draftRect.midX * layout.imageFrame.width,
                            y: layout.imageFrame.minY + draftRect.midY * layout.imageFrame.height
                        )
                        .allowsHitTesting(false)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: DS.Corner.c10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: DS.Corner.c10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
            )
            .contentShape(Rectangle())
            .gesture(dragGesture(layout: layout))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Preview"))
            .accessibilityHint(Text(accessibilityHintKey))
        }
    }

    @ViewBuilder
    private var previewImage: some View {
        if let preview = model.preview {
            Image(decorative: preview, scale: 1)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
        } else if model.isAnalyzing || model.subjectState == .preparing {
            ProgressView()
                .controlSize(.small)
        } else {
            Text("Nothing to preview")
                .font(DS.Typography.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func overlay(layout: PartImageLayout) -> some View {
        switch model.mode {
        case .edge:
            ForEach(model.visibleCandidates) { candidate in
                candidateOutline(candidate, layout: layout)
            }
        case .subject:
            ForEach(subjectOutlines) { outline in
                Rectangle()
                    .strokeBorder(
                        outline.isSelected ? Color.accentColor : Color.secondary.opacity(0.7),
                        style: StrokeStyle(
                            lineWidth: outline.isSelected ? 2 : 1, dash: outline.isSelected ? [] : [3, 3])
                    )
                    .background(
                        Rectangle().fill(
                            outline.isSelected ? Color.accentColor.opacity(0.12) : Color.clear
                        )
                    )
                    .frame(
                        width: max(1, outline.rect.width * layout.imageFrame.width),
                        height: max(1, outline.rect.height * layout.imageFrame.height)
                    )
                    .position(
                        x: layout.imageFrame.minX + outline.rect.midX * layout.imageFrame.width,
                        y: layout.imageFrame.minY + outline.rect.midY * layout.imageFrame.height
                    )
                    .allowsHitTesting(false)
            }
        case .blocks:
            if !model.showsResultPreview {
                ForEach(model.blocks) { block in
                    blockOverlay(block, layout: layout)
                }
            }
        case .original:
            EmptyView()
        }
        ForEach(Array(model.redactions.enumerated()), id: \.offset) { _, rect in
            redactionOverlay(rect, layout: layout)
        }
    }

    private func candidateOutline(_ candidate: PartCandidate, layout: PartImageLayout) -> some View {
        let isSelected = model.selectedCandidateID == candidate.id
        let isSuggestion = model.report.highlightedID == candidate.id
        let frame = layout.viewRect(for: candidate.rect)
        return Rectangle()
            .strokeBorder(
                isSelected ? Color.accentColor : Color.secondary.opacity(isSuggestion ? 0.9 : 0.55),
                style: StrokeStyle(
                    lineWidth: isSelected ? 2 : 1,
                    dash: isSelected ? [] : [5, 3]
                )
            )
            .background(
                Rectangle().fill(isSelected ? Color.accentColor.opacity(0.12) : Color.clear)
            )
            .frame(width: max(1, frame.width), height: max(1, frame.height))
            .position(x: frame.midX, y: frame.midY)
            .allowsHitTesting(false)
    }

    private func blockOverlay(_ block: PartBlock, layout: PartImageLayout) -> some View {
        let frame = layout.viewRect(for: block.rect)
        return ZStack(alignment: .topLeading) {
            Rectangle()
                .strokeBorder(
                    Color.accentColor,
                    style: StrokeStyle(lineWidth: 1.5, dash: [4, 2])
                )
                .background(Rectangle().fill(Color.accentColor.opacity(0.10)))
            Text(verbatim: "\(block.index)")
                .font(DS.Typography.captionStrong)
                .foregroundStyle(Color.white)
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(Capsule().fill(Color.accentColor))
                .padding(2)
        }
        .frame(width: max(1, frame.width), height: max(1, frame.height))
        .position(x: frame.midX, y: frame.midY)
        .allowsHitTesting(false)
    }

    private func redactionOverlay(_ rect: CGRect, layout: PartImageLayout) -> some View {
        let frame = layout.viewRect(for: rect)
        return ZStack {
            Rectangle().fill(Color.red.opacity(0.18))
            Rectangle().strokeBorder(
                Color.red.opacity(0.85),
                style: StrokeStyle(lineWidth: 1, dash: [3, 3])
            )
            Image(systemName: "eye.slash.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.red.opacity(0.9))
        }
        .frame(width: max(1, frame.width), height: max(1, frame.height))
        .position(x: frame.midX, y: frame.midY)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: - 底部

    private var hint: some View {
        Text(verbatim: hintText)
            .font(DS.Typography.caption)
            .foregroundStyle(.secondary)
            .lineLimit(2)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var noticeText: some View {
        if let notice = model.notice {
            Text(verbatim: noticeText(for: notice))
                .font(DS.Typography.caption)
                .foregroundStyle(noticeIsWarning(notice) ? Color.orange : Color.secondary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var footer: some View {
        PartPickerFooter(model: model, onDone: finish)
    }

    // MARK: - 几何与手势

    private var imageSize: CGSize {
        CGSize(width: model.image.width, height: model.image.height)
    }

    private var subjectOutlines: [SubjectOutline] {
        guard let subject = model.subject else { return [] }
        return subject.instances.enumerated().compactMap { index, instance in
            guard index < subject.bounds.count else { return nil }
            return SubjectOutline(
                id: instance,
                rect: subject.bounds[index],
                isSelected: model.selectedInstances.contains(instance)
            )
        }
    }

    private func dragGesture(layout: PartImageLayout) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                guard drawsRect else { return }
                draftRect = normalizedRect(from: value.startLocation, to: value.location)
            }
            .onEnded { value in
                let end = layout.normalizedPoint(for: value.location)
                let rect = normalizedRect(from: value.startLocation, to: value.location)
                let moved =
                    value.translation.width * value.translation.width
                    + value.translation.height * value.translation.height
                draftRect = nil
                if moved < 9 {
                    model.handleTap(at: end)
                    return
                }
                if model.isRedacting, model.mode != .blocks {
                    model.addRedaction(rect)
                } else if model.mode == .blocks {
                    model.addBlock(rect)
                }
            }
    }

    private var drawsRect: Bool {
        model.mode == .blocks || (model.isRedacting && model.mode != .subject)
    }

    private func normalizedRect(from start: CGPoint, to end: CGPoint) -> CGRect {
        let clamp: (CGFloat) -> CGFloat = { min(1, max(0, $0)) }
        return CGRect(
            x: clamp(min(start.x, end.x)),
            y: clamp(min(start.y, end.y)),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )
    }

    // MARK: - 动作

    private func finish() {
        Task {
            guard let output = await model.finish() else { return }
            onOutput(output)
        }
    }

    // MARK: - 文案

    private var hintText: String {
        if model.isRedacting {
            return AppLocalization.string(
                "Drag over the private area. It is cleared before the part is taken."
            )
        }
        switch model.mode {
        case .original:
            return AppLocalization.string("This is the frozen copy. Close without taking it and nothing is kept.")
        case .edge:
            if model.report.isEmpty, !model.isAnalyzing {
                return AppLocalization.string("No edges to snap · use the whole crop")
            }
            return AppLocalization.string("Dashed boxes are suggestions. Click one to use it.")
        case .subject:
            switch model.subjectState {
            case .preparing:
                return AppLocalization.string("Separating the subject on this Mac…")
            case .ready:
                return AppLocalization.string(
                    "Click an object to add or remove it. Clicking empty space changes nothing.")
            case .unavailable(let error):
                return error.localizedHint
            case .idle:
                return AppLocalization.string("Separation has not started yet.")
            }
        case .blocks:
            return AppLocalization.string(
                "Drag to add up to six parts · click a part to remove it. The gaps stay transparent."
            )
        }
    }

    private var accessibilityHintKey: String {
        switch model.mode {
        case .original: return "Shows the frozen copy on the chosen background."
        case .edge: return "Suggestions are dashed. Choosing one keeps only that area."
        case .subject: return "Objects are numbered. Choosing one keeps only that object."
        case .blocks: return "Drag to add parts; each part keeps its own pixels."
        }
    }

    private func noticeText(for notice: PartPickerModel.Notice) -> String {
        switch notice {
        case .privacyAvoided(let count):
            return AppLocalization.string(
                "%d suggestions skipped because they crossed a masked area.",
                count
            )
        case .subjectUnavailable(let error):
            return error.localizedHint
        case .subjectEmpty:
            return AppLocalization.string("No subject found · crop manually")
        case .selectSubjectFirst:
            return AppLocalization.string("Choose at least one object first")
        case .blockTooSmall:
            return AppLocalization.string("That area is too small · drag a larger one")
        case .blockLimit:
            return AppLocalization.string("Up to six parts per take")
        case .outputFailed:
            return AppLocalization.string("Couldn't prepare that part · try the original")
        }
    }

    private func noticeIsWarning(_ notice: PartPickerModel.Notice) -> Bool {
        switch notice {
        case .privacyAvoided, .subjectEmpty:
            return false
        default:
            return true
        }
    }
}

/// 主体描边用的小结构：编号即 Vision 的实例号。
private struct SubjectOutline: Identifiable {
    let id: Int
    let rect: CGRect
    let isSelected: Bool
}

private extension PartSubjectError {
    /// 界面一行说明；四语共用同一键。
    var localizedHint: String {
        switch self {
        case .unsupported:
            return AppLocalization.string("Subject separation isn't available on this Mac · crop manually")
        case .imageTooLarge:
            return AppLocalization.string("This image is too large · crop a smaller area first")
        case .noSubject:
            return AppLocalization.string("No subject found · crop manually")
        case .masksUnavailable:
            return AppLocalization.string("Couldn't separate these objects · use the original")
        case .requestFailed:
            return AppLocalization.string("Subject separation failed · use the original")
        }
    }
}

extension PartCandidateKind {
    /// 候选行上的一行说明；四语共用同一键。
    var localizedTitle: String {
        switch self {
        case .whole: return AppLocalization.string("Whole card")
        case .block: return AppLocalization.string("Block")
        case .textBlock: return AppLocalization.string("Text block")
        case .imageArea: return AppLocalization.string("Image area")
        }
    }
}
