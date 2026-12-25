// swiftlint:disable identifier_name for_where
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

/// Detects ruled table grids from image pixels: dark neutral lines, colored
/// selection outlines aligned to the grid, missing internal edges (merged
/// cells), and cropped open bottom edges.
enum RuledGridDetector {
    static let maxRasterDimension = 2400
    private static let horizontalRunRatio = 0.08
    private static let verticalRunRatio = 0.16
    private static let edgeSupportThreshold = 0.55

    private struct Raster {
        let width: Int
        let height: Int
        let border: [UInt8]
        let ink: [UInt8]
    }

    /// Detects a ruled grid; returns `nil` when no credible 2x2 grid exists.
    static func detect(in image: CGImage) -> RuledGridGeometry? {
        guard let raster = makeRaster(image) else { return nil }
        let xs = cluster(lines(in: raster, horizontal: false))
        let ys = cluster(lines(in: raster, horizontal: true))
        guard xs.count >= 3, ys.count >= 2 else { return nil }
        let columnCount = xs.count - 1
        let rowCount = ys.count - 1
        guard columnCount >= 2, rowCount >= 1 else { return nil }

        var rowBoundaries = ys
        var warnings: [TableStructureWarning] = []
        if shouldCloseOpenBottom(raster: raster, xs: xs, ys: rowBoundaries) {
            rowBoundaries.append(raster.height)
            warnings.append(.truncatedBottom)
        }
        let finalRowCount = rowBoundaries.count - 1
        guard finalRowCount >= 2, finalRowCount <= 200, columnCount <= 64 else { return nil }

        let merged = mergedSlots(
            raster: raster,
            xs: xs,
            ys: rowBoundaries,
            rowCount: finalRowCount,
            columnCount: columnCount
        )
        if merged.hadNonRectangularComponent {
            warnings.append(.lowConfidence)
        }
        let slots = merged.components

        let columnEdges = xs.map { Double($0) / Double(raster.width) }
        let rowEdges = rowBoundaries.map { Double($0) / Double(raster.height) }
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
                hasInk: component.contains { hasInk(slot: $0, raster: raster, xs: xs, ys: rowBoundaries) }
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

    // MARK: - Raster

    private static func makeRaster(_ image: CGImage) -> Raster? {
        let sourceWidth = max(1, image.width)
        let sourceHeight = max(1, image.height)
        let longest = max(sourceWidth, sourceHeight)
        let scale =
            longest > maxRasterDimension
            ? CGFloat(maxRasterDimension) / CGFloat(longest)
            : 1
        let width = max(2, Int((CGFloat(sourceWidth) * scale).rounded()))
        let height = max(2, Int((CGFloat(sourceHeight) * scale).rounded()))
        let bytesPerRow = width * 4
        guard
            let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let pointer = context.data else { return nil }
        let bytes = pointer.assumingMemoryBound(to: UInt8.self)
        var border = [UInt8](repeating: 0, count: width * height)
        var ink = [UInt8](repeating: 0, count: width * height)

        // Estimate the dominant (background) colour instead of assuming a white
        // canvas. Absolute luminance thresholds would mark every pixel of a dark
        // theme as either border or ink and miss the actual grid.
        var counts = [Int](repeating: 0, count: 4096)
        var redSum = [Int](repeating: 0, count: 4096)
        var greenSum = [Int](repeating: 0, count: 4096)
        var blueSum = [Int](repeating: 0, count: 4096)
        for y in 0..<height {
            for x in 0..<width {
                let offset = y * bytesPerRow + x * 4
                let red = Int(bytes[offset])
                let green = Int(bytes[offset + 1])
                let blue = Int(bytes[offset + 2])
                let bucket = ((red >> 4) << 8) | ((green >> 4) << 4) | (blue >> 4)
                counts[bucket] += 1
                redSum[bucket] += red
                greenSum[bucket] += green
                blueSum[bucket] += blue
            }
        }
        var backgroundBucket = 0
        for bucket in 1..<4096 where counts[bucket] > counts[backgroundBucket] {
            backgroundBucket = bucket
        }
        let backgroundCount = max(1, Double(counts[backgroundBucket]))
        let backgroundRed = Double(redSum[backgroundBucket]) / backgroundCount
        let backgroundGreen = Double(greenSum[backgroundBucket]) / backgroundCount
        let backgroundBlue = Double(blueSum[backgroundBucket]) / backgroundCount

        for y in 0..<height {
            for x in 0..<width {
                let offset = y * bytesPerRow + x * 4
                let red = Int(bytes[offset])
                let green = Int(bytes[offset + 1])
                let blue = Int(bytes[offset + 2])
                let delta =
                    abs(Double(red) - backgroundRed)
                    + abs(Double(green) - backgroundGreen)
                    + abs(Double(blue) - backgroundBlue)
                // Relative contrast preserves light-theme behaviour while
                // supporting dark themes and colour-tinted grid strokes.
                border[y * width + x] = delta >= 48.0 ? 1 : 0
                ink[y * width + x] = delta >= 20.0 ? 1 : 0
            }
        }
        return Raster(width: width, height: height, border: border, ink: ink)
    }

    // MARK: - Candidate lines

    private static func lines(in raster: Raster, horizontal: Bool) -> [(position: Int, weight: Int)] {
        if horizontal {
            let minimum = max(40, Int(Double(raster.width) * horizontalRunRatio))
            var result: [(Int, Int)] = []
            for y in 0..<raster.height {
                let run = longestRun(
                    in: raster.border,
                    width: raster.width,
                    height: raster.height,
                    index: y,
                    horizontal: true
                )
                if run >= minimum { result.append((y, run)) }
            }
            return result
        }
        let minimum = max(40, Int(Double(raster.height) * verticalRunRatio))
        var result: [(Int, Int)] = []
        for x in 0..<raster.width {
            let run = longestRun(
                in: raster.border,
                width: raster.width,
                height: raster.height,
                index: x,
                horizontal: false
            )
            if run >= minimum { result.append((x, run)) }
        }
        return result
    }

    private static func longestRun(
        in mask: [UInt8],
        width: Int,
        height: Int,
        index: Int,
        horizontal: Bool
    ) -> Int {
        let count = horizontal ? width : height
        var best = 0
        var start = -1
        var last = -1
        for position in 0..<count {
            let offset = horizontal ? index * width + position : position * width + index
            guard mask[offset] != 0 else { continue }
            if start < 0 {
                start = position
                last = position
            } else if position - last <= 2 {
                last = position
            } else {
                best = max(best, last - start + 1)
                start = position
                last = position
            }
        }
        if start >= 0 { best = max(best, last - start + 1) }
        return best
    }

    private static func cluster(_ candidates: [(position: Int, weight: Int)]) -> [Int] {
        guard !candidates.isEmpty else { return [] }
        var groups: [[(position: Int, weight: Int)]] = []
        for candidate in candidates {
            if var last = groups.last, let previous = last.last,
                candidate.position - previous.position <= 4
            {
                last.append(candidate)
                groups[groups.count - 1] = last
            } else {
                groups.append([candidate])
            }
        }
        let centers: [Int] = groups.compactMap { group in
            let weight = group.reduce(0.0) { $0 + Double($1.weight) }
            guard weight > 0 else { return nil }
            let weighted = group.reduce(0.0) { $0 + Double($1.position) * Double($1.weight) }
            return Int((weighted / weight).rounded())
        }
        var deduped: [Int] = []
        for center in centers where deduped.last.map({ center - $0 > 4 }) ?? true {
            deduped.append(center)
        }
        return deduped
    }

    // MARK: - Open edges

    private static func shouldCloseOpenBottom(raster: Raster, xs: [Int], ys: [Int]) -> Bool {
        guard let lastY = ys.last, let lastX = xs.last, let firstX = xs.first else { return false }
        guard raster.height - 1 - lastY > max(8, Int(Double(raster.height) * 0.02)) else {
            return false
        }
        let bandStart = max(0, raster.height - 20)
        var inkCount = 0
        for y in bandStart..<raster.height {
            for x in 0..<raster.width where raster.ink[y * raster.width + x] != 0 {
                inkCount += 1
            }
        }
        guard inkCount < Int(Double(raster.width * raster.height) * 0.003) else { return false }
        let low = max(0, firstX - 3)
        let high = min(raster.width - 1, lastX + 3)
        let bottomStart = max(0, raster.height - 10)
        for x in low...high {
            var count = 0
            for y in bottomStart..<raster.height where raster.border[y * raster.width + x] != 0 {
                count += 1
            }
            if count >= 2 { return true }
        }
        return false
    }

    // MARK: - Edge support and merged cells

    // swiftlint:disable:next cyclomatic_complexity
    private static func mergedSlots(
        raster: Raster,
        xs: [Int],
        ys: [Int],
        rowCount: Int,
        columnCount: Int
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
                    y1: ys[row + 1]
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
                    x1: xs[column + 1]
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

    private static func verticalSupport(raster: Raster, x: Int, y0: Int, y1: Int) -> Double {
        let inset = 4
        let start = max(0, y0 + inset)
        let end = min(raster.height, y1 - inset)
        guard end > start else { return 0 }
        let low = max(0, x - 3)
        let high = min(raster.width - 1, x + 3)
        var supported = 0
        for y in start..<end {
            if (low...high).contains(where: { raster.border[y * raster.width + $0] != 0 }) {
                supported += 1
            }
        }
        return Double(supported) / Double(end - start)
    }

    private static func horizontalSupport(raster: Raster, y: Int, x0: Int, x1: Int) -> Double {
        let inset = 4
        let start = max(0, x0 + inset)
        let end = min(raster.width, x1 - inset)
        guard end > start else { return 0 }
        let low = max(0, y - 3)
        let high = min(raster.height - 1, y + 3)
        var supported = 0
        for x in start..<end {
            if (low...high).contains(where: { raster.border[$0 * raster.width + x] != 0 }) {
                supported += 1
            }
        }
        return Double(supported) / Double(end - start)
    }

    private static func hasInk(
        slot: (row: Int, column: Int),
        raster: Raster,
        xs: [Int],
        ys: [Int]
    ) -> Bool {
        let inset = 4
        let x0 = max(0, xs[slot.column] + inset)
        let x1 = min(raster.width, xs[slot.column + 1] - inset)
        let y0 = max(0, ys[slot.row] + inset)
        let y1 = min(raster.height, ys[slot.row + 1] - inset)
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
// swiftlint:enable identifier_name for_where
