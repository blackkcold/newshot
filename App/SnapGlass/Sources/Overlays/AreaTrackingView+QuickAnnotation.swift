import AnnotationCore
import AppKit
import CaptureCore
import SharedKit

// MARK: - Instant annotations on the area-selection overlay

extension AreaTrackingView {
    func configureQuickAnnotationBar() {
        annotationBar.isHidden = true
        annotationBar.onSelectTool = { [weak self] tool in self?.setQuickAnnotationTool(tool) }
        annotationBar.onUndo = { [weak self] in self?.undoQuickAnnotation() }
        annotationBar.onRedo = { [weak self] in self?.redoQuickAnnotation() }
        annotationBar.onCycleColor = { [weak self] in self?.cycleQuickAnnotationColor() }
        annotationBar.onCycleWidth = { [weak self] in self?.cycleQuickAnnotationWidth() }
        annotationBar.onMoreEdit = { [weak self] in
            self?.commitQuickTextIfNeeded()
            self?.completeSelection(action: .edit)
        }
        addSubview(annotationBar)
        refreshQuickAnnotationBar()
    }

    func refreshQuickAnnotationBar() {
        let state = quickAnnotation
        annotationBar.update(
            tool: state.tool,
            color: state.color,
            widthTitle: state.widthTitle,
            canUndo: state.canUndo,
            canRedo: state.canRedo
        )
        annotationBar.frame = CGRect(
            origin: annotationBar.frame.origin,
            size: CGSize(width: annotationBar.fittingWidth, height: annotationBar.fittingHeight)
        )
    }

    func positionQuickAnnotationBar() {
        guard !annotationBar.isHidden, !selectionRect.isEmpty else { return }
        let size = CGSize(width: annotationBar.fittingWidth, height: annotationBar.fittingHeight)
        let gap: CGFloat = 12
        let inset: CGFloat = 8
        var x = selectionRect.minX - gap - size.width
        if x < bounds.minX + inset {
            let right = selectionRect.maxX + gap
            if right + size.width <= bounds.maxX - inset {
                x = right
            } else {
                x = bounds.minX + inset
            }
        }
        var y = selectionRect.midY - size.height / 2
        let minY = bounds.minY + inset
        let maxY = max(minY, bounds.minY + bounds.height - size.height - inset)
        y = min(max(y, minY), maxY)
        annotationBar.frame = CGRect(origin: CGPoint(x: x, y: y), size: size)
        annotationBar.isHidden = false
    }

    func setQuickAnnotationTool(_ tool: QuickAnnotationTool) {
        commitQuickTextIfNeeded()
        quickAnnotation.tool = tool
        quickAnnotation.draft = nil
        quickAnnotation.dragStart = nil
        quickAnnotation.dragPoints = []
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
            quickAnnotation.draft = nil
            quickAnnotation.dragStart = nil
            quickAnnotation.dragPoints = []
            needsDisplay = true
            return true
        }
        if quickAnnotation.tool != .select {
            setQuickAnnotationTool(.select)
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
        quickAnnotation.draft = makeQuickDraftNode(from: start, to: current, point: point)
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
            if quickNodeHasMeaningfulGeometry(draft) {
                quickAnnotation.commit(draft)
            }
        }
        quickAnnotation.draft = nil
        quickAnnotation.dragStart = nil
        quickAnnotation.dragPoints = []
        refreshQuickAnnotationBar()
        needsDisplay = true
    }

    private func quickNormalizedPoint(_ point: CGPoint) -> CGPoint {
        guard selectionRect.width > 0, selectionRect.height > 0 else { return .zero }
        return CGPoint(
            x: min(max((point.x - selectionRect.minX) / selectionRect.width, 0), 1),
            y: min(max((point.y - selectionRect.minY) / selectionRect.height, 0), 1)
        )
    }

    private func makeQuickDraftNode(from start: CGPoint, to current: CGPoint, point: CGPoint) -> AnnotationNode? {
        let rect = normalizedRect(from: start, to: current)
        switch quickAnnotation.tool {
        case .select, .text:
            return nil
        case .arrow:
            return AnnotationNode(
                tool: .arrow,
                color: quickAnnotation.color,
                lineWidth: quickAnnotation.lineWidth,
                opacity: 1,
                arrowStyle: .filled,
                points: [start, current]
            )
        case .rect:
            return AnnotationNode(
                tool: .rect,
                color: quickAnnotation.color,
                lineWidth: quickAnnotation.lineWidth,
                opacity: 1,
                cornerRadius: 0,
                points: [start, current]
            )
        case .ellipse:
            return AnnotationNode(
                tool: .pen,
                color: quickAnnotation.color,
                lineWidth: quickAnnotation.lineWidth,
                opacity: 1,
                points: ellipsePoints(in: rect)
            )
        case .pen:
            if quickAnnotation.dragPoints.last != current {
                quickAnnotation.dragPoints.append(current)
            }
            let points = quickAnnotation.dragPoints.count > 1 ? quickAnnotation.dragPoints : [start, current]
            return AnnotationNode(
                tool: .pen,
                color: quickAnnotation.color,
                lineWidth: quickAnnotation.lineWidth,
                opacity: 1,
                points: points
            )
        case .highlight:
            return AnnotationNode(
                tool: .highlight,
                color: quickAnnotation.color,
                lineWidth: quickAnnotation.lineWidth,
                opacity: 0.35,
                normalizedRect: rect
            )
        }
    }

    private func normalizedRect(from start: CGPoint, to end: CGPoint) -> CGRect {
        CGRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )
    }

    private func ellipsePoints(in rect: CGRect) -> [CGPoint] {
        // Ellipses are encoded as closed pen paths so the existing AnnotationCore
        // pipeline, full editor and undo stack all remain compatible without a
        // new node schema.
        guard rect.width > 0.001, rect.height > 0.001 else { return [] }
        let count = 40
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let rx = rect.width / 2
        let ry = rect.height / 2
        return (0...count).map { step in
            let angle = CGFloat(step) / CGFloat(count) * 2 * .pi
            return CGPoint(
                x: center.x + cos(angle) * rx,
                y: center.y + sin(angle) * ry
            )
        }
    }

    private func quickNodeHasMeaningfulGeometry(_ node: AnnotationNode) -> Bool {
        switch node.tool {
        case .text:
            return !(node.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .pen:
            return node.points.count >= 2
        case .rect, .arrow, .highlight:
            guard node.points.count >= 2 else { return !node.normalizedRect.isEmpty }
            let a = node.points[0], b = node.points[1]
            return abs(a.x - b.x) > 0.002 || abs(a.y - b.y) > 0.002
        default:
            return true
        }
    }

    // MARK: - Full editor handoff / compositing helpers

    static func scaledQuickAnnotations(
        _ nodes: [AnnotationNode],
        from sourceSize: CGSize,
        to imageSize: CGSize
    ) -> [AnnotationNode] {
        guard sourceSize.width > 0, sourceSize.height > 0, imageSize.width > 0 else { return nodes }
        let scaleX = imageSize.width / sourceSize.width
        let scaleY = imageSize.height / sourceSize.height
        let scale = (scaleX + scaleY) / 2
        return nodes.map { node in
            var copy = node
            copy.lineWidth = max(node.lineWidth * scale, 0.5)
            copy.cornerRadius = node.cornerRadius * scale
            copy.fontSize = max(node.fontSize * scale, 1)
            return copy
        }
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
