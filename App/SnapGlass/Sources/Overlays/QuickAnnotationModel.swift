import AnnotationCore
import CoreGraphics
import Foundation

/// Lightweight capture-time annotation tools. They share the same
/// `AnnotationNode` schema as the full screenshot editor.
enum QuickAnnotationTool: String, CaseIterable {
    case select
    case arrow
    case rect
    case ellipse
    case pen
    case highlight
    case text

    var titleKey: String {
        switch self {
        case .select: "Select"
        case .arrow: "Arrow"
        case .rect: "Rectangle"
        case .ellipse: "Ellipse"
        case .pen: "Pen"
        case .highlight: "Highlight"
        case .text: "Text"
        }
    }

    var symbolName: String {
        switch self {
        case .select: "cursorarrow"
        case .arrow: "arrow.up.right"
        case .rect: "rectangle"
        case .ellipse: "circle"
        case .pen: "pencil.tip"
        case .highlight: "highlighter"
        case .text: "textformat"
        }
    }
}

/// Pure state for the quick annotation tools: tools, color/width cycling and
/// a bounded undo/redo history. No AppKit or view state lives here so the CLI
/// can verify the same implementation the capture overlay uses.
struct QuickAnnotationState: Equatable {
    var tool: QuickAnnotationTool = .select
    var nodes: [AnnotationNode] = []
    var undoStack: [[AnnotationNode]] = []
    var redoStack: [[AnnotationNode]] = []
    var draft: AnnotationNode?
    var dragStart: CGPoint?
    var dragPoints: [CGPoint] = []
    var colorIndex = 0
    var widthIndex = 1

    private static let palette: [CGColor] = [
        CGColor(red: 0.94, green: 0.20, blue: 0.22, alpha: 1),
        CGColor(red: 1.00, green: 0.54, blue: 0.20, alpha: 1),
        CGColor(red: 1.00, green: 0.82, blue: 0.20, alpha: 1),
        CGColor(red: 0.22, green: 0.80, blue: 0.45, alpha: 1),
        CGColor(red: 0.19, green: 0.48, blue: 0.96, alpha: 1),
        CGColor(gray: 0.96, alpha: 1),
    ]
    private static let widths: [CGFloat] = [2, 4, 6]
    static let undoLimit = 100

    var color: CGColor { Self.palette[colorIndex % Self.palette.count] }
    var lineWidth: CGFloat { Self.widths[widthIndex % Self.widths.count] }
    var widthTitle: String { ["S", "M", "L"][widthIndex % 3] }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    mutating func cycleColor() {
        colorIndex = (colorIndex + 1) % Self.palette.count
    }

    mutating func cycleWidth() {
        widthIndex = (widthIndex + 1) % Self.widths.count
    }

    mutating func commit(_ node: AnnotationNode) {
        undoStack.append(nodes)
        if undoStack.count > Self.undoLimit { undoStack.removeFirst(undoStack.count - Self.undoLimit) }
        nodes.append(node)
        redoStack.removeAll()
    }

    mutating func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(nodes)
        nodes = previous
    }

    mutating func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(nodes)
        nodes = next
    }

    mutating func clearDraft() {
        draft = nil
        dragStart = nil
        dragPoints = []
    }
}

/// Pure geometry shared by the overlay and the headless CLI verification.
enum QuickAnnotationGeometry {
    static func normalizedPoint(_ point: CGPoint, in selection: CGRect) -> CGPoint {
        guard selection.width > 0, selection.height > 0 else { return .zero }
        return CGPoint(
            x: min(max((point.x - selection.minX) / selection.width, 0), 1),
            y: min(max((point.y - selection.minY) / selection.height, 0), 1)
        )
    }

    static func normalizedRect(from start: CGPoint, to end: CGPoint) -> CGRect {
        CGRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )
    }

    static func ellipsePoints(in rect: CGRect) -> [CGPoint] {
        // Ellipses map onto closed pen paths so the existing AnnotationCore
        // schema, full editor and undo stack remain compatible.
        guard rect.width > 0.001, rect.height > 0.001 else { return [] }
        let count = 40
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radiusX = rect.width / 2
        let radiusY = rect.height / 2
        return (0...count).map { step in
            let angle = CGFloat(step) / CGFloat(count) * 2 * .pi
            return CGPoint(
                x: center.x + cos(angle) * radiusX,
                y: center.y + sin(angle) * radiusY
            )
        }
    }

    static func makeNode(
        tool: QuickAnnotationTool,
        color: CGColor,
        lineWidth: CGFloat,
        start: CGPoint,
        current: CGPoint,
        dragPoints: [CGPoint] = []
    ) -> AnnotationNode? {
        let rect = normalizedRect(from: start, to: current)
        switch tool {
        case .select, .text:
            return nil
        case .arrow:
            return AnnotationNode(
                tool: .arrow,
                color: color,
                lineWidth: lineWidth,
                opacity: 1,
                arrowStyle: .filled,
                points: [start, current]
            )
        case .rect:
            return AnnotationNode(
                tool: .rect,
                color: color,
                lineWidth: lineWidth,
                opacity: 1,
                cornerRadius: 0,
                points: [start, current]
            )
        case .ellipse:
            return AnnotationNode(
                tool: .pen,
                color: color,
                lineWidth: lineWidth,
                opacity: 1,
                points: ellipsePoints(in: rect)
            )
        case .pen:
            var points = dragPoints
            if points.last != current { points.append(current) }
            if points.count < 2 { points = [start, current] }
            return AnnotationNode(
                tool: .pen,
                color: color,
                lineWidth: lineWidth,
                opacity: 1,
                points: points
            )
        case .highlight:
            return AnnotationNode(
                tool: .highlight,
                color: color,
                lineWidth: lineWidth,
                opacity: 0.35,
                normalizedRect: rect
            )
        }
    }

    static func hasMeaningfulGeometry(_ node: AnnotationNode) -> Bool {
        switch node.tool {
        case .text:
            return !(node.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .pen:
            return node.points.count >= 2
        case .rect, .arrow, .highlight:
            guard node.points.count >= 2 else { return !node.normalizedRect.isEmpty }
            let firstPoint = node.points[0], secondPoint = node.points[1]
            return abs(firstPoint.x - secondPoint.x) > 0.002
                || abs(firstPoint.y - secondPoint.y) > 0.002
        default:
            return true
        }
    }

    static func scaled(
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
}
