import CoreGraphics
import Foundation

/// 贴边候选：冻结副本内的矩形，只描述几何，不声称读到了真实控件。
///
/// `rect` 是归一化坐标（左上角原点），与 SwiftUI 叠加层一致；`level` 是嵌套层级，
/// 0 为整卡。候选来自画面里的长边、间断边与相交矩形，`kind` 只是按尺寸给的
/// 提示（文字块 / 图片区 / 整卡），不是识别结果。
struct PartCandidate: Identifiable, Sendable, Equatable {
    let id: UUID
    let rect: CGRect
    let level: Int
    let score: Double
    let edgeCoverage: Double
    let cornerSupport: Double
    let contrast: Double
    let kind: PartCandidateKind
}

/// 候选的尺寸提示，只影响文案，不影响是否可选。
enum PartCandidateKind: Sendable, Equatable {
    case whole
    case block
    case textBlock
    case imageArea

    /// 候选行里的小图标。
    var symbolName: String {
        switch self {
        case .whole: return "rectangle.dashed"
        case .block: return "square.on.square"
        case .textBlock: return "text.alignleft"
        case .imageArea: return "photo"
        }
    }
}

/// 一次贴边分析的结果，包含「是否值得主动高亮」的判断，供界面决定用虚线还是实线。
struct PartCandidateReport: Sendable, Equatable {
    let candidates: [PartCandidate]
    let highlightedID: UUID?
    let privacyRejected: Int
    let usedEdgeEvidence: Bool

    static let empty = PartCandidateReport(
        candidates: [],
        highlightedID: nil,
        privacyRejected: 0,
        usedEdgeEvidence: false
    )

    var isEmpty: Bool { candidates.isEmpty }

    /// 按层级分组，给「上一级 / 下一级」用。
    var levels: [Int] {
        Array(Set(candidates.map(\.level))).sorted()
    }

    func candidates(atLevel level: Int) -> [PartCandidate] {
        candidates.filter { $0.level == level }
    }
}

/// 在冻结副本里找可回退的矩形候选。
///
/// 先在最长边 960 px 的灰度副本上算行列梯度剖面，取长边；再用「边覆盖 + 四角支撑 +
/// 内外对比」打分（0.45 / 0.30 / 0.25，各项归一到 0…1）。同层交并比 ≥ 0.9 去重。
/// 只有同层首名 ≥ 0.82 且与次名差 ≥ 0.15 才主动高亮；分差不足就保留手动。
/// 与遮挡区有任何相交的候选直接丢弃——宁可不建议，也不建议一块藏着私密内容的框。
enum PartCandidateDetector {
    /// 分析用的最大边长。固定帧先降采样，检测的是几何而不是像素细节。
    static let analysisMaxDimension = 960
    /// 主动高亮阈值与领先分差（计划中的 0.82 / 0.15）。
    static let highlightScoreGate = 0.82
    static let highlightMarginGate = 0.15
    /// 单侧边覆盖与四角支撑的下限；低于它就不该出现在列表里。
    static let edgeFloor = 0.55
    static let cornerFloor = 0.5
    /// 最多给几个候选，避免把一张卡变成一片虚线。
    static let candidateLimit = 6
    private static let dedupeIoU = 0.9
    private static let gradientFloor = 36

    /// 分析冻结副本；`redactions` 为用户划出的遮挡区（归一化坐标）。
    static func report(in image: CGImage, redactions: [CGRect] = []) -> PartCandidateReport {
        guard let bitmap = PartPixels.grayBitmap(image, maxDimension: analysisMaxDimension),
            bitmap.width >= 24, bitmap.height >= 24
        else { return .empty }

        let profiles = gradientProfiles(of: bitmap)
        let vertical = linePeaks(in: profiles.columns, minimum: 0.18, limit: 12)
        let horizontal = linePeaks(in: profiles.rows, minimum: 0.18, limit: 12)
        guard !vertical.isEmpty, !horizontal.isEmpty else { return .empty }

        let verticalLines = ([0] + vertical + [bitmap.width - 1]).sorted()
        let horizontalLines = ([0] + horizontal + [bitmap.height - 1]).sorted()
        let blocked = redactionRects(redactions, in: bitmap)
        let collected = collectCandidates(
            in: bitmap,
            verticalLines: verticalLines,
            horizontalLines: horizontalLines,
            blocked: blocked
        )
        let kept = dedupe(collected.candidates)
        guard !kept.isEmpty else {
            return PartCandidateReport(
                candidates: [],
                highlightedID: nil,
                privacyRejected: collected.rejected,
                usedEdgeEvidence: true
            )
        }

        let candidates = assemble(kept, bitmap: bitmap)
        return PartCandidateReport(
            candidates: candidates,
            highlightedID: highlightedCandidate(in: candidates)?.id,
            privacyRejected: collected.rejected,
            usedEdgeEvidence: true
        )
    }

    /// 遮挡区换算成像素矩形；太薄的忽略，避免把 0 宽区域当成禁区。
    private static func redactionRects(_ redactions: [CGRect], in bitmap: PartBitmap) -> [PartPixelRect] {
        redactions.compactMap { redaction in
            let rect = bitmap.pixelRect(for: redaction)
            guard rect.width >= 1, rect.height >= 1 else { return nil }
            return PartPixelRect(rect)
        }
    }

    /// 在长边窗口的笛卡尔积里打分；与遮挡区相交的直接丢弃并计数。
    private static func collectCandidates(
        in bitmap: PartBitmap,
        verticalLines: [Int],
        horizontalLines: [Int],
        blocked: [PartPixelRect]
    ) -> (candidates: [ScoredCandidate], rejected: Int) {
        let horizontalWindows = windows(
            verticalLines,
            minimum: max(12, Int(Double(bitmap.width) * 0.06))
        )
        let verticalWindows = windows(
            horizontalLines,
            minimum: max(12, Int(Double(bitmap.height) * 0.06))
        )
        var candidates: [ScoredCandidate] = []
        var rejected = 0
        for horizontalWindow in horizontalWindows {
            for verticalWindow in verticalWindows {
                let rect = PartPixelRect(
                    minX: horizontalWindow.start,
                    minY: verticalWindow.start,
                    maxX: horizontalWindow.end,
                    maxY: verticalWindow.end
                )
                if blocked.contains(where: { $0.intersects(rect) }) {
                    rejected += 1
                    continue
                }
                guard let score = score(rect, in: bitmap),
                    score.edge >= edgeFloor,
                    score.corner >= cornerFloor
                else { continue }
                candidates.append(ScoredCandidate(rect: rect, score: score))
            }
        }
        return (candidates, rejected)
    }

    /// 同一条线上的相邻窗口；最多跨三条线，避免生成过大或重复的框。
    private static func windows(_ lines: [Int], minimum: Int) -> [(start: Int, end: Int)] {
        var result: [(start: Int, end: Int)] = []
        guard lines.count > 1 else { return result }
        for index in 0..<(lines.count - 1) {
            let last = min(index + 3, lines.count - 1)
            guard last > index else { continue }
            for endIndex in (index + 1)...last {
                let start = lines[index]
                let end = lines[endIndex]
                guard end - start >= minimum else { continue }
                result.append((start, end))
            }
        }
        return result
    }

    /// 同层交并比 ≥ 0.9 去重，最多留 24 个再交给层级和截断。
    private static func dedupe(_ candidates: [ScoredCandidate]) -> [ScoredCandidate] {
        var kept: [ScoredCandidate] = []
        for candidate in candidates.sorted(by: { $0.score.total > $1.score.total }) {
            let duplicate = kept.contains { $0.rect.iou(candidate.rect) >= dedupeIoU }
            guard !duplicate else { continue }
            kept.append(candidate)
            if kept.count >= 24 { break }
        }
        return kept
    }

    /// 换成归一化候选并算层级，再按「层级浅、分数高」排序截断。
    private static func assemble(_ scored: [ScoredCandidate], bitmap: PartBitmap) -> [PartCandidate] {
        var candidates = scored.map { item -> PartCandidate in
            let rect = bitmap.normalizedRect(
                for: CGRect(
                    x: item.rect.minX,
                    y: item.rect.minY,
                    width: item.rect.width,
                    height: item.rect.height
                ))
            return PartCandidate(
                id: UUID(),
                rect: rect,
                level: 0,
                score: item.score.total,
                edgeCoverage: item.score.edge,
                cornerSupport: item.score.corner,
                contrast: item.score.contrast,
                kind: kind(for: rect)
            )
        }
        // 层级 = 被多少个更大的候选以 2% 内缩包含，最多 3 级。
        // 只在冻结预览里换层级；卡外没有上一级。
        for index in candidates.indices {
            let rect = candidates[index].rect
            let depth = candidates.reduce(into: 0) { count, other in
                guard other.id != candidates[index].id else { return }
                guard other.rect.width * other.rect.height > rect.width * rect.height * 1.05 else {
                    return
                }
                if other.rect.contains(rect, inset: 0.02) { count += 1 }
            }
            candidates[index] = PartCandidate(
                id: candidates[index].id,
                rect: rect,
                level: min(depth, 3),
                score: candidates[index].score,
                edgeCoverage: candidates[index].edgeCoverage,
                cornerSupport: candidates[index].cornerSupport,
                contrast: candidates[index].contrast,
                kind: candidates[index].kind
            )
        }
        candidates.sort { left, right in
            if left.level != right.level { return left.level < right.level }
            return left.score > right.score
        }
        return Array(candidates.prefix(candidateLimit))
    }

    /// 主动高亮只在一个候选明显领先时成立；分差不足就全部交给用户。
    static func highlightedCandidate(in candidates: [PartCandidate]) -> PartCandidate? {
        // 整卡不值得高亮：它等于原图，高亮它只会让建议显得像已选。
        let sorted = candidates.filter { $0.kind != .whole }.sorted { $0.score > $1.score }
        guard let best = sorted.first else { return nil }
        guard best.score >= highlightScoreGate else { return nil }
        let runnerUp = sorted.dropFirst().first { candidate in
            iou(candidate.rect, best.rect) < 0.5
        }
        if let runnerUp, best.score - runnerUp.score < highlightMarginGate { return nil }
        return best
    }

    // MARK: - 剖面与峰

    private static func gradientProfiles(of bitmap: PartBitmap) -> (rows: [Double], columns: [Double]) {
        var rows = [Double](repeating: 0, count: bitmap.height)
        var columns = [Double](repeating: 0, count: bitmap.width)
        guard bitmap.width > 2, bitmap.height > 2 else { return (rows, columns) }
        let step = max(1, bitmap.width / 240)
        for rowIndex in 1..<(bitmap.height - 1) {
            var sum = 0.0
            var count = 0
            var column = step
            while column < bitmap.width - 1 {
                let delta = abs(
                    bitmap.value(column: column + 1, row: rowIndex)
                        - bitmap.value(column: column - 1, row: rowIndex)
                )
                sum += min(1, Double(delta) / 64)
                count += 1
                column += step
            }
            rows[rowIndex] = count > 0 ? sum / Double(count) : 0
        }
        for columnIndex in 1..<(bitmap.width - 1) {
            var sum = 0.0
            var count = 0
            var row = step
            while row < bitmap.height - 1 {
                let delta = abs(
                    bitmap.value(column: columnIndex, row: row + 1)
                        - bitmap.value(column: columnIndex, row: row - 1)
                )
                sum += min(1, Double(delta) / 64)
                count += 1
                row += step
            }
            columns[columnIndex] = count > 0 ? sum / Double(count) : 0
        }
        return (rows, columns)
    }

    private static func linePeaks(in profile: [Double], minimum: Double, limit: Int) -> [Int] {
        guard profile.count > 6 else { return [] }
        var found: [(index: Int, value: Double)] = []
        for index in 2..<(profile.count - 2) {
            let value = profile[index]
            guard value >= minimum else { continue }
            let window = profile[(index - 2)...(index + 2)]
            guard let localMax = window.max(), value >= localMax else { continue }
            found.append((index, value))
        }
        found.sort { $0.value > $1.value }
        var kept: [Int] = []
        for peak in found {
            if kept.contains(where: { abs($0 - peak.index) <= 3 }) { continue }
            kept.append(peak.index)
            if kept.count >= limit { break }
        }
        return kept.sorted()
    }

    // MARK: - 打分

    private static func score(_ rect: PartPixelRect, in bitmap: PartBitmap) -> PartScore? {
        guard rect.width >= 8, rect.height >= 8 else { return nil }
        let top = horizontalCoverage(
            row: rect.minY,
            startColumn: rect.minX,
            endColumn: rect.maxX,
            bitmap: bitmap
        )
        let bottom = horizontalCoverage(
            row: rect.maxY,
            startColumn: rect.minX,
            endColumn: rect.maxX,
            bitmap: bitmap
        )
        let left = verticalCoverage(
            column: rect.minX,
            startRow: rect.minY,
            endRow: rect.maxY,
            bitmap: bitmap
        )
        let right = verticalCoverage(
            column: rect.maxX,
            startRow: rect.minY,
            endRow: rect.maxY,
            bitmap: bitmap
        )
        let edge = (top + bottom + left + right) / 4
        let corner = cornerSupport(rect, bitmap: bitmap)
        let contrast = bandContrast(rect, bitmap: bitmap)
        let total = 0.45 * edge + 0.30 * corner + 0.25 * contrast
        return PartScore(total: total, edge: edge, corner: corner, contrast: contrast)
    }

    /// 一条横边上「真的有边」的比例；边框外的读取返回 0，因此图本身的边界也算一条边。
    private static func horizontalCoverage(
        row: Int,
        startColumn: Int,
        endColumn: Int,
        bitmap: PartBitmap
    ) -> Double {
        let width = endColumn - startColumn
        guard width > 0 else { return 0 }
        let step = max(1, width / 48)
        var hit = 0
        var total = 0
        var column = startColumn
        while column <= endColumn {
            let delta = abs(
                bitmap.value(column: column, row: row + 1)
                    - bitmap.value(column: column, row: row - 1)
            )
            if delta >= gradientFloor { hit += 1 }
            total += 1
            column += step
        }
        return total > 0 ? Double(hit) / Double(total) : 0
    }

    /// 一条竖边的同款比例。
    private static func verticalCoverage(
        column: Int,
        startRow: Int,
        endRow: Int,
        bitmap: PartBitmap
    ) -> Double {
        let height = endRow - startRow
        guard height > 0 else { return 0 }
        let step = max(1, height / 48)
        var hit = 0
        var total = 0
        var row = startRow
        while row <= endRow {
            let delta = abs(
                bitmap.value(column: column + 1, row: row)
                    - bitmap.value(column: column - 1, row: row)
            )
            if delta >= gradientFloor { hit += 1 }
            total += 1
            row += step
        }
        return total > 0 ? Double(hit) / Double(total) : 0
    }

    private static func cornerSupport(_ rect: PartPixelRect, bitmap: PartBitmap) -> Double {
        let corners = [
            (rect.minX, rect.minY), (rect.maxX, rect.minY),
            (rect.minX, rect.maxY), (rect.maxX, rect.maxY),
        ]
        var supported = 0
        for corner in corners {
            var horizontal = 0
            var vertical = 0
            for rowOffset in -3...3 {
                for columnOffset in -3...3 {
                    let column = corner.0 + columnOffset
                    let row = corner.1 + rowOffset
                    horizontal = max(
                        horizontal,
                        abs(
                            bitmap.value(column: column, row: row + 1)
                                - bitmap.value(column: column, row: row - 1)
                        )
                    )
                    vertical = max(
                        vertical,
                        abs(
                            bitmap.value(column: column + 1, row: row)
                                - bitmap.value(column: column - 1, row: row)
                        )
                    )
                }
            }
            if horizontal >= gradientFloor && vertical >= gradientFloor { supported += 1 }
        }
        return Double(supported) / 4
    }

    private static func bandContrast(_ rect: PartPixelRect, bitmap: PartBitmap) -> Double {
        let inner = meanLuminance(rect.inset(by: 5), bitmap: bitmap)
        let outer = meanLuminance(rect.expanded(by: 5), bitmap: bitmap)
        guard let inner, let outer else { return 0 }
        return min(1, abs(inner - outer) / 96)
    }

    private static func meanLuminance(_ rect: PartPixelRect, bitmap: PartBitmap) -> Double? {
        guard rect.width > 0, rect.height > 0 else { return nil }
        let columnStep = max(1, rect.width / 12)
        let rowStep = max(1, rect.height / 12)
        var sum = 0.0
        var count = 0
        var row = rect.minY
        while row < rect.maxY {
            var column = rect.minX
            while column < rect.maxX {
                sum += Double(bitmap.value(column: column, row: row))
                count += 1
                column += columnStep
            }
            row += rowStep
        }
        return count > 0 ? sum / Double(count) : nil
    }

    private static func kind(for rect: CGRect) -> PartCandidateKind {
        let area = Double(rect.width * rect.height)
        if area >= 0.9 { return .whole }
        if rect.height <= 0.16, rect.width >= 0.5 { return .textBlock }
        if area >= 0.3 { return .imageArea }
        return .block
    }

    private static func iou(_ left: CGRect, _ right: CGRect) -> Double {
        let intersection = left.intersection(right)
        guard !intersection.isNull, intersection.width > 0, intersection.height > 0 else { return 0 }
        let intersectionArea = intersection.width * intersection.height
        let union = left.width * left.height + right.width * right.height - intersectionArea
        guard union > 0 else { return 0 }
        return Double(intersectionArea / union)
    }
}

/// 打分后的像素候选；字段名直接对应三项权重，便于回读分数。
private struct ScoredCandidate {
    let rect: PartPixelRect
    let score: PartScore
}

/// 三项归一到 0…1 的得分和总权重。
private struct PartScore {
    let total: Double
    let edge: Double
    let corner: Double
    let contrast: Double
}

/// 像素矩形：整数边界，半开区间。
private struct PartPixelRect {
    let minX: Int
    let minY: Int
    let maxX: Int
    let maxY: Int

    init(minX: Int, minY: Int, maxX: Int, maxY: Int) {
        self.minX = min(minX, maxX)
        self.minY = min(minY, maxY)
        self.maxX = max(minX, maxX)
        self.maxY = max(minY, maxY)
    }

    init(_ rect: CGRect) {
        self.init(
            minX: Int(rect.minX.rounded(.down)),
            minY: Int(rect.minY.rounded(.down)),
            maxX: Int(rect.maxX.rounded(.up)),
            maxY: Int(rect.maxY.rounded(.up))
        )
    }

    var width: Int { maxX - minX }
    var height: Int { maxY - minY }
    var area: Int { max(0, width) * max(0, height) }

    func iou(_ other: PartPixelRect) -> Double {
        let overlapX = max(0, min(maxX, other.maxX) - max(minX, other.minX))
        let overlapY = max(0, min(maxY, other.maxY) - max(minY, other.minY))
        let intersection = Double(overlapX * overlapY)
        let union = Double(area + other.area) - intersection
        guard union > 0 else { return 0 }
        return intersection / union
    }

    func intersects(_ other: PartPixelRect) -> Bool {
        minX < other.maxX && other.minX < maxX && minY < other.maxY && other.minY < maxY
    }

    func expanded(by amount: Int) -> PartPixelRect {
        PartPixelRect(
            minX: minX - amount,
            minY: minY - amount,
            maxX: maxX + amount,
            maxY: maxY + amount
        )
    }

    func inset(by amount: Int) -> PartPixelRect {
        PartPixelRect(
            minX: minX + amount,
            minY: minY + amount,
            maxX: maxX - amount,
            maxY: maxY - amount
        )
    }
}

extension CGRect {
    /// 按比例内缩后的包含判断，避免把同一层相邻块误判成父子。
    func contains(_ other: CGRect, inset ratio: CGFloat) -> Bool {
        guard ratio > 0 else { return contains(other) }
        let inset = self.insetBy(dx: width * ratio, dy: height * ratio)
        return inset.contains(other)
    }
}
