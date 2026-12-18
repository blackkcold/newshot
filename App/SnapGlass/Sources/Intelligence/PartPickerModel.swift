import CoreGraphics
import Foundation

/// `PartPicker` 的状态机。
///
/// 只有一条来源：构造时交进来的冻结副本。遮挡、候选、分割、拼块都从它派生，
/// 任何编辑都只影响派生物。异步分析各有代次，迟到的结果不能覆盖新状态。
@MainActor
final class PartPickerModel: ObservableObject {
    /// 四种内容：原图、贴边、主体、局部。
    enum Mode: String, CaseIterable, Identifiable {
        case original
        case edge
        case subject
        case blocks

        var id: String { rawValue }
    }

    /// 主体分割的阶段。`unavailable` 带原因，界面据此给诚实退路。
    enum SubjectState: Equatable {
        case idle
        case preparing
        case ready
        case unavailable(PartSubjectError)
    }

    /// 一行提示，界面负责取文案。
    enum Notice: Equatable {
        case privacyAvoided(Int)
        case subjectUnavailable(PartSubjectError)
        case subjectEmpty
        case selectSubjectFirst
        case blockTooSmall
        case blockLimit
        case outputFailed
    }

    /// 用户交进来的冻结副本，永不修改。
    let image: CGImage
    /// 抹掉遮挡后的工作副本；无遮挡时等于 `image`。
    @Published private(set) var baseImage: CGImage
    @Published private(set) var mode: Mode = .original
    @Published private(set) var report: PartCandidateReport = .empty
    @Published private(set) var isAnalyzing = false
    @Published private(set) var subjectState: SubjectState = .idle
    @Published private(set) var subject: PartSubjectSummary?
    @Published private(set) var selectedInstances: Set<Int> = []
    @Published private(set) var selectedCandidateID: UUID?
    @Published private(set) var levelFilter = 0
    @Published private(set) var blocks: [PartBlock] = []
    @Published private(set) var redactions: [CGRect] = []
    @Published private(set) var background: PartBackground = .checker
    @Published private(set) var layout: PartBlockLayout = .preserve
    @Published private(set) var preview: CGImage?
    @Published private(set) var isPreparingOutput = false
    @Published private(set) var isRedacting = false
    /// 局部模式下是否临时看拼接结果。挑选时看原图，检查结果时才换成拼图。
    @Published private(set) var showsResultPreview = false
    @Published private(set) var notice: Notice?

    private var segmenter: (any PartSubjectSegmenting)?
    private var analysisTask: Task<Void, Never>?
    private var subjectTask: Task<Void, Never>?
    private var previewTask: Task<Void, Never>?
    private var previewGeneration = 0
    private var hasStarted = false
    /// 首次分析后把层级落到最外一层建议上；之后尊重用户自己的上下级选择。
    private var didChooseInitialLevel = false
    /// 拼块上限：一次最多六块，和组内成员上限分开，够用且不把卡变复杂。
    private let blockLimit = 6
    private let redact: (CGImage, [CGRect]) -> CGImage?
    private var redactionFailed = false
    private var redactionRevision = 0

    init(
        image: CGImage, initialMode: Mode = .original,
        redact: @escaping (CGImage, [CGRect]) -> CGImage? = PartPreview.redacted
    ) {
        self.image = image
        self.baseImage = image
        self.mode = initialMode
        self.redact = redact
    }

    // MARK: - 派生状态

    var selectedCandidate: PartCandidate? {
        guard let selectedCandidateID else { return nil }
        return report.candidates.first { $0.id == selectedCandidateID }
    }

    /// 当前层级可交互的候选；层级内没有就退回非整卡的候选，避免选择区突然空掉。
    var visibleCandidates: [PartCandidate] {
        let filtered = report.candidates.filter { $0.level == levelFilter }
        if !filtered.isEmpty { return filtered }
        let fallback = report.candidates.filter { $0.kind != .whole }
        return fallback.isEmpty ? report.candidates : fallback
    }

    var canGoUpLevel: Bool { levelFilter > 0 }

    var canGoDownLevel: Bool {
        selectedCandidate != nil || (report.levels.max() ?? 0) > levelFilter
    }

    // MARK: - 生命周期

    /// 第一次出现时启动分析。重复调用无副作用。
    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        analyze()
        if mode == .subject { prepareSubjectIfNeeded() }
        refreshPreview()
    }

    // MARK: - 模式

    func setMode(_ newMode: Mode) {
        guard newMode != mode else { return }
        mode = newMode
        isRedacting = false
        showsResultPreview = false
        notice = nil
        if newMode == .subject {
            prepareSubjectIfNeeded()
        }
        refreshPreview()
    }

    func setBackground(_ newBackground: PartBackground) {
        guard newBackground != background else { return }
        background = newBackground
        refreshPreview()
    }

    func setLayout(_ newLayout: PartBlockLayout) {
        guard newLayout != layout else { return }
        layout = newLayout
        refreshPreview()
    }

    func toggleResultPreview() {
        showsResultPreview.toggle()
        refreshPreview()
    }

    func toggleRedacting() {
        isRedacting.toggle()
        if isRedacting { notice = nil }
    }

    // MARK: - 贴边

    /// 分析冻结副本。与遮挡区相交的候选会被丢掉，因此遮挡一改就重跑。
    func analyze() {
        guard !redactionFailed else { return }
        analysisTask?.cancel()
        isAnalyzing = true
        let source = baseImage
        let masks = redactions
        analysisTask = Task { [weak self] in
            let report = await Task.detached(priority: .userInitiated) {
                PartCandidateDetector.report(in: source, redactions: masks)
            }.value
            guard let self, !Task.isCancelled else { return }
            self.apply(report)
        }
    }

    private func apply(_ report: PartCandidateReport) {
        isAnalyzing = false
        self.report = report
        if let selectedCandidateID, !report.candidates.contains(where: { $0.id == selectedCandidateID }) {
            self.selectedCandidateID = nil
        }
        if levelFilter > 0, report.levels.max() ?? 0 < levelFilter {
            levelFilter = 0
        }
        if !didChooseInitialLevel,
            let level = report.candidates.first(where: { $0.kind != .whole })?.level
        {
            levelFilter = level
            didChooseInitialLevel = true
        }
        if report.privacyRejected > 0 {
            notice = .privacyAvoided(report.privacyRejected)
        }
    }

    func toggleCandidate(id: UUID) {
        selectedCandidateID = selectedCandidateID == id ? nil : id
    }

    func clearCandidateSelection() {
        selectedCandidateID = nil
    }

    func goUpLevel() {
        selectedCandidateID = nil
        levelFilter = max(0, levelFilter - 1)
    }

    func goDownLevel() {
        if let selected = selectedCandidate {
            let hasChildren = report.candidates.contains { candidate in
                candidate.level > selected.level
                    && selected.rect.contains(candidate.rect, inset: 0.01)
            }
            if hasChildren {
                selectedCandidateID = nil
                levelFilter = min(3, selected.level + 1)
                return
            }
        }
        let deepest = report.levels.max() ?? levelFilter
        levelFilter = min(max(0, deepest), levelFilter + 1)
    }

    /// 点画面：贴边模式下选中最内层候选，再点一次取消。
    func handleTap(at point: CGPoint) {
        switch mode {
        case .edge:
            selectCandidate(containing: point)
        case .subject:
            toggleInstance(containing: point)
        case .blocks:
            removeBlock(containing: point)
        case .original:
            break
        }
    }

    private func selectCandidate(containing point: CGPoint) {
        let hits = visibleCandidates.filter { $0.rect.contains(point) }
        let best = hits.min { left, right in
            left.rect.width * left.rect.height < right.rect.width * right.rect.height
        }
        guard let best else {
            selectedCandidateID = nil
            return
        }
        selectedCandidateID = selectedCandidateID == best.id ? nil : best.id
    }

    // MARK: - 主体

    /// 进入主体模式才请求分割；macOS 13 上直接说明不可用。
    func prepareSubjectIfNeeded() {
        guard !redactionFailed else { return }
        if subject != nil, subjectState == .ready { return }
        if case .preparing = subjectState { return }
        guard PartSegmentation.isSupported else {
            subjectState = .unavailable(.unsupported)
            notice = .subjectUnavailable(.unsupported)
            return
        }
        guard let segmenter = PartSegmentation.makeSegmenter(for: baseImage) else {
            subjectState = .unavailable(.imageTooLarge)
            notice = .subjectUnavailable(.imageTooLarge)
            return
        }
        self.segmenter = segmenter
        subjectState = .preparing
        subjectTask?.cancel()
        subjectTask = Task { [weak self] in
            do {
                let summary = try await segmenter.prepare()
                guard let self, !Task.isCancelled else { return }
                self.subject = summary
                self.selectedInstances = Set(summary.instances)
                self.subjectState = summary.isEmpty ? .unavailable(.noSubject) : .ready
                if summary.isEmpty { self.notice = .subjectEmpty }
                self.refreshPreview()
            } catch {
                guard let self, !Task.isCancelled else { return }
                let failure = error as? PartSubjectError ?? .requestFailed
                self.subjectState = .unavailable(failure)
                self.notice = .subjectUnavailable(failure)
                self.refreshPreview()
            }
        }
    }

    private func toggleInstance(containing point: CGPoint) {
        guard let subject else { return }
        var hit: (instance: Int, coverage: UInt8)?
        for (index, instance) in subject.instances.enumerated() {
            guard index < subject.grids.count else { continue }
            let coverage = subject.grids[index].coverage(at: point)
            guard coverage > 127 else { continue }
            if let current = hit {
                if coverage > current.coverage { hit = (instance, coverage) }
            } else {
                hit = (instance, coverage)
            }
        }
        // 点空白不选：没有命中任何对象就保持原状。
        guard let hit else { return }
        if selectedInstances.contains(hit.instance) {
            selectedInstances.remove(hit.instance)
        } else {
            selectedInstances.insert(hit.instance)
        }
        notice = nil
        refreshPreview()
    }

    func selectAllInstances() {
        guard let subject else { return }
        selectedInstances = Set(subject.instances)
        refreshPreview()
    }

    func clearInstanceSelection() {
        selectedInstances.removeAll()
        refreshPreview()
    }

    // MARK: - 局部

    func addBlock(_ rect: CGRect) {
        guard rect.width >= 0.02, rect.height >= 0.02 else {
            notice = .blockTooSmall
            return
        }
        guard blocks.count < blockLimit else {
            notice = .blockLimit
            return
        }
        blocks.append(PartBlock(rect: rect, index: blocks.count + 1))
        notice = nil
        refreshPreview()
    }

    /// 点已有的块把它移除；点在空白处不动。
    func removeBlock(containing point: CGPoint) {
        guard let index = blocks.lastIndex(where: { $0.rect.contains(point) }) else { return }
        removeBlock(id: blocks[index].id)
    }

    func removeBlock(id: UUID) {
        blocks.removeAll { $0.id == id }
        renumberBlocks()
        refreshPreview()
    }

    func clearBlocks() {
        blocks.removeAll()
        refreshPreview()
    }

    private func renumberBlocks() {
        blocks = blocks.enumerated().map { index, block in
            PartBlock(id: block.id, rect: block.rect, index: index + 1)
        }
    }

    // MARK: - 遮挡

    /// 记一块遮挡区，并重算工作副本。遮挡只抹副本，原图不受影响。
    func addRedaction(_ rect: CGRect) {
        guard rect.width >= 0.02, rect.height >= 0.02 else {
            notice = .blockTooSmall
            return
        }
        redactions.append(rect)
        rebuildBaseImage()
    }

    func removeRedaction(at index: Int) {
        guard redactions.indices.contains(index) else { return }
        redactions.remove(at: index)
        rebuildBaseImage()
    }

    func clearRedactions() {
        guard !redactions.isEmpty else { return }
        redactions.removeAll()
        rebuildBaseImage()
    }

    private func rebuildBaseImage() {
        redactionRevision += 1
        analysisTask?.cancel()
        subjectTask?.cancel()
        previewTask?.cancel()
        preview = nil
        report = .empty
        isAnalyzing = false
        subject = nil
        segmenter = nil
        selectedInstances = []
        subjectState = .idle
        // A failed mask must not turn the previous pixels into an exportable result.
        guard let rebuilt = redactions.isEmpty ? image : redact(image, redactions) else {
            redactionFailed = true
            notice = .outputFailed
            return
        }
        redactionFailed = false
        notice = nil
        baseImage = rebuilt
        if mode == .subject { prepareSubjectIfNeeded() }
        analyze()
        refreshPreview()
    }

    // MARK: - 预览

    func refreshPreview() {
        guard !redactionFailed else {
            notice = .outputFailed
            return
        }
        previewTask?.cancel()
        previewGeneration += 1
        let generation = previewGeneration
        previewTask = Task { [weak self] in
            guard let self else { return }
            let rendered = await self.renderPreview()
            guard !Task.isCancelled, generation == self.previewGeneration else { return }
            self.preview = rendered
        }
    }

    private func renderPreview() async -> CGImage? {
        switch mode {
        case .original, .edge:
            let image = baseImage
            let background = background
            return await Task.detached(priority: .userInitiated) {
                PartPreview.render(image, background: background)
            }.value
        case .blocks:
            guard showsResultPreview, !blocks.isEmpty else {
                let image = baseImage
                let background = background
                return await Task.detached(priority: .userInitiated) {
                    PartPreview.render(image, background: background)
                }.value
            }
            let image = baseImage
            let blocks = blocks
            let layout = layout
            let background = background
            return await Task.detached(priority: .userInitiated) { () -> CGImage? in
                guard
                    let composed = PartPreview.compose(
                        blocks: blocks,
                        from: image,
                        layout: layout,
                        scale: 1
                    )
                else { return nil }
                return PartPreview.render(composed, background: background)
            }.value
        case .subject:
            // 没有可用分割或还没选对象时仍显示原图：用户要能看见、能退回去，
            // 但交付路径不会把带背景的图伪装成主体。
            guard let segmenter, !selectedInstances.isEmpty else {
                let image = baseImage
                let background = background
                return await Task.detached(priority: .userInitiated) {
                    PartPreview.render(image, background: background)
                }.value
            }
            let selection = selectedInstances
            let composed: CGImage?
            do {
                composed = try await segmenter.preview(
                    selection: selection,
                    maxDimension: PartPreview.previewMaxDimension
                )
            } catch {
                return nil
            }
            guard let composed else { return nil }
            let background = background
            return await Task.detached(priority: .userInitiated) {
                PartPreview.render(composed, background: background)
            }.value
        }
    }

    // MARK: - 交付

    /// 用户按下「完成」时才算成片；失败返回 `nil` 并给出提示，原图仍然可用。
    func finish() async -> CGImage? {
        guard !redactionFailed else {
            notice = .outputFailed
            return nil
        }
        isPreparingOutput = true
        defer { isPreparingOutput = false }
        switch mode {
        case .original:
            return baseImage
        case .edge:
            return finishEdge()
        case .blocks:
            return finishBlocks()
        case .subject:
            let revision = redactionRevision
            let result = await finishSubject()
            return revision == redactionRevision ? result : nil
        }
    }

    private func finishEdge() -> CGImage? {
        guard let candidate = selectedCandidate else { return baseImage }
        guard let cropped = PartPreview.crop(baseImage, rect: candidate.rect) else {
            notice = .outputFailed
            return nil
        }
        return cropped
    }

    private func finishBlocks() -> CGImage? {
        guard !blocks.isEmpty else { return baseImage }
        if blocks.count == 1 {
            guard let cropped = PartPreview.crop(baseImage, rect: blocks[0].rect) else {
                notice = .outputFailed
                return nil
            }
            return cropped
        }
        guard
            let composed = PartPreview.compose(
                blocks: blocks,
                from: baseImage,
                layout: layout,
                scale: 1
            )
        else {
            notice = .outputFailed
            return nil
        }
        return composed
    }

    private func finishSubject() async -> CGImage? {
        guard let segmenter, !selectedInstances.isEmpty else {
            notice = .selectSubjectFirst
            return nil
        }
        do {
            guard let composed = try await segmenter.compose(selection: selectedInstances) else {
                notice = .outputFailed
                return nil
            }
            return composed
        } catch {
            notice = .subjectUnavailable(error as? PartSubjectError ?? .masksUnavailable)
            return nil
        }
    }
}
