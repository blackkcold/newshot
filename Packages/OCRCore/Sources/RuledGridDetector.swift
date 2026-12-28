// swiftlint:disable function_body_length function_parameter_count identifier_name
import CoreGraphics
import Foundation

/// One logical cell recovered from ruling lines.
struct RuledGridCell: Sendable, Equatable {
    let row: Int
    let column: Int
    let rowSpan: Int
    let colSpan: Int
    let rect: CGRect
    let hasInk: Bool

    func covers(row gridRow: Int, column gridColumn: Int) -> Bool {
        gridRow >= row && gridRow < row + rowSpan
            && gridColumn >= column && gridColumn < column + colSpan
    }
}

/// Pixel-grid geometry recovered before any OCR is assigned.
struct RuledGridGeometry: Sendable, Equatable {
    let width: Int
    let height: Int
    let columnEdges: [Double]
    let rowEdges: [Double]
    let cells: [RuledGridCell]
    let warnings: [TableStructureWarning]

    var rowCount: Int { rowEdges.count - 1 }
    var columnCount: Int { columnEdges.count - 1 }
}

/// Detects ruled table grids from image pixels: solid/dashed/dotted/double
/// rules, header/horizontal-only lines, merged cells, open edges and cropped
/// bottom edges.
enum RuledGridDetector {
    private static let edgeSupportThreshold = 0.55

    /// Detects a ruled grid; returns `nil` when no credible 2x2 grid exists.
    static func detect(in image: CGImage) -> RuledGridGeometry? {
        guard let evidence = TablePixelEvidence.make(image) else { return nil }
        return detect(in: evidence)
    }

    static func detect(in evidence: TablePixelEvidence) -> RuledGridGeometry? {
        guard let lineEvidence = GridLineEvidence.extract(from: evidence) else { return nil }
        let boundaries = lineEvidence.inferredGridBoundaries()
        let xs = boundaries.verticalPositions
        let ys = boundaries.horizontalPositions
        guard xs.count >= 3, ys.count >= 2 else { return nil }
        let columnCount = xs.count - 1
        let rowCount = ys.count - 1
        guard columnCount >= 2, rowCount >= 2, rowCount <= 200, columnCount <= 64 else {
            return nil
        }
        let raster = evidence.raster
        // Cell-edge support keeps the legacy conservative tolerances so
        // merged cells and low-contrast dark tables do not split at text ink
        // near a missing internal boundary.
        let supportRadius = 3
        let inset = 4
        let bridgeGap = 4

        var warnings: [TableStructureWarning] = []
        if boundaries.croppedBottom {
            warnings.append(.truncatedBottom)
        }
        let merged = mergedSlots(
            raster: raster,
            xs: xs,
            ys: ys,
            rowCount: rowCount,
            columnCount: columnCount,
            supportRadius: supportRadius,
            inset: inset,
            bridgeGap: bridgeGap
        )
        if merged.hadNonRectangularComponent {
            warnings.append(.lowConfidence)
        }
        let slots = merged.components
        let columnEdges = xs.map { $0 / Double(raster.width) }
        let rowEdges = ys.map { $0 / Double(raster.height) }
        let cells = slots.map { component in
            let rows = component.map(\.row)
            let columns = component.map(\.column)
            let r0 = rows.min() ?? 0
            let r1 = rows.max() ?? 0
            let c0 = columns.min() ?? 0
            let c1 = columns.max() ?? 0
            let rect = CGRect(
                x: columnEdges[c0],
                y: rowEdges[r0],
                width: columnEdges[c1 + 1] - columnEdges[c0],
                height: rowEdges[r1 + 1] - rowEdges[r0]
            )
            return RuledGridCell(
                row: r0,
                column: c0,
                rowSpan: r1 - r0 + 1,
                colSpan: c1 - c0 + 1,
                rect: rect,
                hasInk: component.contains {
                    hasInk(
                        slot: $0,
                        raster: raster,
                        xs: xs,
                        ys: ys,
                        inset: inset
                    )
                }
            )
        }
        return RuledGridGeometry(
            width: raster.width,
            height: raster.height,
            columnEdges: columnEdges,
            rowEdges: rowEdges,
            cells: cells,
            warnings: warnings
        )
    }

    // MARK: - Edge support and merged cells

    // swiftlint:disable:next cyclomatic_complexity
    private static func mergedSlots(
        raster: RuledGridRaster,
        xs: [Double],
        ys: [Double],
        rowCount: Int,
        columnCount: Int,
        supportRadius: Int,
        inset: Int,
        bridgeGap: Int
    ) -> (components: [[(row: Int, column: Int)]], hadNonRectangularComponent: Bool) {
        let total = rowCount * columnCount
        var parent = Array(0..<total)
        func find(_ value: Int) -> Int {
            var current = value
            while parent[current] != current {
                parent[current] = parent[parent[current]]
                current = parent[current]
            }
            return current
        }
        func union(_ lhs: Int, _ rhs: Int) {
            let a = find(lhs)
            let b = find(rhs)
            if a != b { parent[b] = a }
        }
        for row in 0..<rowCount {
            for column in 1..<columnCount {
                let support = verticalSupport(
                    raster: raster,
                    x: xs[column],
                    y0: ys[row],
                    y1: ys[row + 1],
                    radius: supportRadius,
                    inset: inset,
                    bridgeGap: bridgeGap
                )
                if support < edgeSupportThreshold {
                    union(row * columnCount + column - 1, row * columnCount + column)
                }
            }
        }
        for row in 1..<rowCount {
            for column in 0..<columnCount {
                let support = horizontalSupport(
                    raster: raster,
                    y: ys[row],
                    x0: xs[column],
                    x1: xs[column + 1],
                    radius: supportRadius,
                    inset: inset,
                    bridgeGap: bridgeGap
                )
                if support < edgeSupportThreshold {
                    union((row - 1) * columnCount + column, row * columnCount + column)
                }
            }
        }
        var components: [Int: [(row: Int, column: Int)]] = [:]
        for row in 0..<rowCount {
            for column in 0..<columnCount {
                let root = find(row * columnCount + column)
                components[root, default: []].append((row, column))
            }
        }
        let sorted = components.values.sorted { lhs, rhs in
            let lr = lhs.map(\.row).min() ?? 0
            let rr = rhs.map(\.row).min() ?? 0
            if lr != rr { return lr < rr }
            let lc = lhs.map(\.column).min() ?? 0
            let rc = rhs.map(\.column).min() ?? 0
            return lc < rc
        }
        var componentsResult: [[(row: Int, column: Int)]] = []
        var hadNonRectangular = false
        for component in sorted {
            let rows = component.map(\.row)
            let columns = component.map(\.column)
            let height = (rows.max() ?? 0) - (rows.min() ?? 0) + 1
            let width = (columns.max() ?? 0) - (columns.min() ?? 0) + 1
            if component.count == width * height {
                componentsResult.append(component)
            } else {
                // Never drop the whole table because one union component is
                // non-rectangular (weak edge/L-shaped merge): split it back to
                // safe single slots instead.
                hadNonRectangular = true
                let ordered = component.sorted { left, right in
                    if left.row != right.row { return left.row < right.row }
                    return left.column < right.column
                }
                for slot in ordered { componentsResult.append([slot]) }
            }
        }
        return (componentsResult, hadNonRectangular)
    }

    private static func verticalSupport(
        raster: RuledGridRaster,
        x: Double,
        y0: Double,
        y1: Double,
        radius: Int,
        inset: Int,
        bridgeGap: Int
    ) -> Double {
        let centerX = Int(x.rounded())
        let start = max(0, Int(y0.rounded()) + inset)
        let end = min(raster.height, Int(y1.rounded()) - inset)
        guard end > start else { return 0 }
        let low = max(0, centerX - radius)
        let high = min(raster.width - 1, centerX + radius)
        let presence = (start..<end).map { y in
            (low...high).contains { raster.border[y * raster.width + $0] != 0 }
        }
        return edgeSupport(presence, bridgeGap: bridgeGap)
    }

    private static func horizontalSupport(
        raster: RuledGridRaster,
        y: Double,
        x0: Double,
        x1: Double,
        radius: Int,
        inset: Int,
        bridgeGap: Int
    ) -> Double {
        let centerY = Int(y.rounded())
        let start = max(0, Int(x0.rounded()) + inset)
        let end = min(raster.width, Int(x1.rounded()) - inset)
        guard end > start else { return 0 }
        let low = max(0, centerY - radius)
        let high = min(raster.height - 1, centerY + radius)
        let presence = (start..<end).map { x in
            (low...high).contains { raster.border[$0 * raster.width + x] != 0 }
        }
        return edgeSupport(presence, bridgeGap: bridgeGap)
    }

    /// Measures how much of a cell edge is backed by pixels. Solid rules keep
    /// the raw coverage; dashed/dotted rules may cover only a fraction of the
    /// samples but bridge the whole span with small periodic gaps. Text rows
    /// do not reach the edge band and do not satisfy the extra bridged-span
    /// test unless they actually trace the boundary.
    private static func edgeSupport(_ presence: [Bool], bridgeGap: Int) -> Double {
        guard !presence.isEmpty else { return 0 }
        let supported = presence.reduce(0) { $0 + ($1 ? 1 : 0) }
        let coverage = Double(supported) / Double(presence.count)
        if coverage >= edgeSupportThreshold { return coverage }
        guard coverage >= 0.12 else { return coverage }
        var start = -1
        var last = -1
        var best = 0
        for (index, present) in presence.enumerated() where present {
            if start < 0 {
                start = index
                last = index
            } else if index - last - 1 <= bridgeGap {
                last = index
            } else {
                best = max(best, last - start + 1)
                start = index
                last = index
            }
        }
        if start >= 0 { best = max(best, last - start + 1) }
        let bridged = Double(best) / Double(presence.count)
        return bridged >= edgeSupportThreshold ? bridged : coverage
    }

    private static func hasInk(
        slot: (row: Int, column: Int),
        raster: RuledGridRaster,
        xs: [Double],
        ys: [Double],
        inset: Int
    ) -> Bool {
        let x0 = max(0, Int(xs[slot.column].rounded()) + inset)
        let x1 = min(raster.width, Int(xs[slot.column + 1].rounded()) - inset)
        let y0 = max(0, Int(ys[slot.row].rounded()) + inset)
        let y1 = min(raster.height, Int(ys[slot.row + 1].rounded()) - inset)
        guard x1 > x0, y1 > y0 else { return false }
        var count = 0
        for y in y0..<y1 {
            for x in x0..<x1 where raster.ink[y * raster.width + x] != 0 {
                count += 1
                if count >= 20 { return true }
            }
        }
        return false
    }
}
// swiftlint:enable function_body_length function_parameter_count identifier_name
