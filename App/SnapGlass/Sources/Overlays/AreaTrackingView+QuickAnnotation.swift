import AnnotationCore
import AppKit
import CaptureCore
import SharedKit

// MARK: - Instant annotations inside the unified capture dock

extension AreaTrackingView {
    /// Wires the markup tray inside `CaptureActionBarView`. There is no
    /// separate left rail; the dock owns both actions and annotation tools.
    func configureQuickAnnotationBar() {
        actionBar.onToggleMarkup = { [weak self] in self?.toggleQuickMarkup() }
        actionBar.onSelectQuickTool = { [weak self] tool in self?.setQuickAnnotationTool(tool) }
        actionBar.onUndoQuickAnnotation = { [weak self] in self?.undoQuickAnnotation() }
        actionBar.onRedoQuickAnnotation = { [weak self] in self?.redoQuickAnnotation() }
        actionBar.onCycleQuickColor = { [weak self] in self?.cycleQuickAnnotationColor() }
        actionBar.onCycleQuickWidth = { [weak self] in self?.cycleQuickAnnotationWidth() }
        actionBar.onMoreQuickEdit = { [weak self] in
            self?.commitQuickTextIfNeeded()
            self?.completeSelection(action: .edit)
        }
        refreshQuickAnnotationBar()
    }

    func refreshQuickAnnotationBar() {
        actionBar.updateQuickAnnotation(
            state: quickAnnotation,
            expanded: isQuickMarkupExpanded && actionBar.isHidden == false
        )
        guard phase == .selected, !actionBar.isHidden else { return }
        positionActionBar(keepingSide: false)
    }

    func toggleQuickMarkup() {
        guard phase == .selected else { return }
        commitQuickTextIfNeeded()
        isQuickMarkupExpanded.toggle()
        if !isQuickMarkupExpanded {
            quickAnnotation.tool = .select
            quickAnnotation.clearDraft()
            needsDisplay = true
        } else if quickAnnotation.tool == .select {
            quickAnnotation.tool = .arrow
        }
        refreshQuickAnnotationBar()
        needsDisplay = true
    }

    func setQuickAnnotationTool(_ tool: QuickAnnotationTool) {
        commitQuickTextIfNeeded()
        if tool != .select { isQuickMarkupExpanded = true }
        quickAnnotation.tool = tool
        quickAnnotation.clearDraft()
        refreshQuickAnnotationBar()
        needsDisplay = true
    }

    func cycleQuickAnnotationColor() {
        quickAnnotation.cycleColor()
        refreshQuickAnnotationBar()
    }

    func cycleQuickAnnotationWidth() {
        quickAnnotation.cycleWidth()
        refreshQuickAnnotationBar()
    }

    func undoQuickAnnotation() {
        quickAnnotation.undo()
        refreshQuickAnnotationBar()
        needsDisplay = true
    }

    func redoQuickAnnotation() {
        quickAnnotation.redo()
        refreshQuickAnnotationBar()
        needsDisplay = true
    }

    func cancelQuickAnnotationEditing() -> Bool {
        if quickTextField != nil {
            cancelQuickTextEntry()
            return true
        }
        if quickAnnotation.draft != nil || quickAnnotation.dragStart != nil {
            quickAnnotation.clearDraft()
            needsDisplay = true
            return true
        }
        if quickAnnotation.tool != .select {
            quickAnnotation.tool = .select
            quickAnnotation.clearDraft()
            refreshQuickAnnotationBar()
            needsDisplay = true
            return true
        }
        if isQuickMarkupExpanded {
            isQuickMarkupExpanded = false
            refreshQuickAnnotationBar()
            return true
        }
        return false
    }

    func beginQuickAnnotationIfNeeded(at point: CGPoint) -> Bool {
        guard purpose == .capture,
            phase == .selected,
            !selectionRect.isEmpty,
            selectionRect.contains(point),
            quickAnnotation.tool != .select
        else { return false }

        let normalized = quickNormalizedPoint(point)
        if quickAnnotation.tool == .text {
            beginQuickTextEntry(at: point)
            return true
        }
        quickAnnotation.dragStart = normalized
        quickAnnotation.dragPoints = [normalized]
        quickAnnotation.draft = nil
        needsDisplay = true
        return true
    }

    func dragQuickAnnotation(to point: CGPoint) {
        guard let start = quickAnnotation.dragStart, quickAnnotation.tool != .select else { return }
        let current = quickNormalizedPoint(point)
        if quickAnnotation.tool == .pen, quickAnnotation.dragPoints.last != current {
            quickAnnotation.dragPoints.append(current)
        }
        quickAnnotation.draft = makeQuickDraftNode(
            from: start,
            to: current,
            point: point
        )
        needsDisplay = true
    }

    func finishQuickAnnotation(at point: CGPoint) {
        guard quickAnnotation.dragStart != nil else { return }
        let current = quickNormalizedPoint(point)
        if let draft = quickAnnotation.draft
            ?? makeQuickDraftNode(
                from: quickAnnotation.dragStart ?? current,
                to: current,
                point: point
            )
        {
            if QuickAnnotationGeometry.hasMeaningfulGeometry(draft) {
                quickAnnotation.commit(draft)
            }
        }
        quickAnnotation.clearDraft()
        refreshQuickAnnotationBar()
        needsDisplay = true
    }

    private func quickNormalizedPoint(_ point: CGPoint) -> CGPoint {
        QuickAnnotationGeometry.normalizedPoint(point, in: selectionRect)
    }

    private func makeQuickDraftNode(from start: CGPoint, to current: CGPoint, point: CGPoint) -> AnnotationNode? {
        QuickAnnotationGeometry.makeNode(
            tool: quickAnnotation.tool,
            color: quickAnnotation.color,
            lineWidth: quickAnnotation.lineWidth,
            start: start,
            current: current,
            dragPoints: quickAnnotation.dragPoints
        )
    }

    // MARK: - Full editor handoff / compositing helpers

    static func scaledQuickAnnotations(
        _ nodes: [AnnotationNode],
        from sourceSize: CGSize,
        to imageSize: CGSize
    ) -> [AnnotationNode] {
        QuickAnnotationGeometry.scaled(nodes, from: sourceSize, to: imageSize)
    }

    func drawQuickAnnotations(in context: CGContext) {
        guard purpose == .capture, phase == .selected, !selectionRect.isEmpty else { return }
        var nodes = quickAnnotation.nodes
        if let draft = quickAnnotation.draft { nodes.append(draft) }
        guard !nodes.isEmpty else { return }

        context.saveGState()
        if style == .freeform, freeformPoints.count >= 2 {
            let path = CGMutablePath()
            path.move(to: freeformPoints[0])
            for point in freeformPoints.dropFirst() { path.addLine(to: point) }
            path.closeSubpath()
            context.addPath(path)
            context.clip()
        } else {
            context.clip(to: selectionRect)
        }
        context.translateBy(x: selectionRect.minX, y: selectionRect.minY)
        Renderer().renderOverlay(
            nodes: nodes,
            in: context,
            canvasSize: selectionRect.size,
            originalImageSize: selectionRect.size
        )
        context.restoreGState()
    }

    // MARK: - Inline text entry

    func beginQuickTextEntry(at point: CGPoint) {
        cancelQuickTextEntry()
        let field = QuickTextInputField(placeholder: AppLocalization.string("Add text"))
        field.onCommit = { [weak self] text in
            guard let self else { return }
            self.commitQuickText(text, at: point)
        }
        field.onCancel = { [weak self] in self?.cancelQuickTextEntry() }
        exactQuickTextPoint = point
        let origin = CGPoint(
            x: min(max(point.x, bounds.minX + 8), bounds.maxX - 168),
            y: min(max(point.y - 13, bounds.minY + 8), bounds.maxY - 34)
        )
        field.frame = CGRect(origin: origin, size: CGSize(width: 160, height: 26))
        addSubview(field)
        quickTextField = field
        window?.makeFirstResponder(field)
    }

    func commitQuickText(_ text: String, at point: CGPoint) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        removeQuickTextEntry()
        guard !trimmed.isEmpty else { return }
        let node = AnnotationNode(
            tool: .text,
            color: quickAnnotation.color,
            lineWidth: quickAnnotation.lineWidth,
            opacity: 1,
            points: [quickNormalizedPoint(point)],
            text: trimmed,
            fontName: "Helvetica",
            fontSize: 14,
            textAlignment: .leading,
            normalizedRect: .zero
        )
        quickAnnotation.commit(node)
        refreshQuickAnnotationBar()
        needsDisplay = true
    }

    func commitQuickTextIfNeeded() {
        guard let field = quickTextField else { return }
        let point = exactQuickTextPoint ?? field.frame.origin
        commitQuickText(field.stringValue, at: point)
    }

    func cancelQuickTextEntry() {
        removeQuickTextEntry()
        window?.makeFirstResponder(self)
    }

    private func removeQuickTextEntry() {
        quickTextField?.removeFromSuperview()
        quickTextField = nil
        exactQuickTextPoint = nil
    }
}
