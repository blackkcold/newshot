// swiftlint:disable file_length
// swiftlint:disable cyclomatic_complexity function_body_length
// swiftlint:disable function_parameter_count identifier_name large_tuple type_body_length for_where
import CoreGraphics
import Foundation

enum GridLineOrientation: String, Sendable, Hashable {
    case horizontal
    case vertical
}

enum GridLineType: String, Sendable, Hashable, CaseIterable {
    case solid
    case dashed
    case dotted
    case double
    case unknown
}

struct GridLineSegment: Sendable, Equatable {
    let start: Int
    let end: Int

    var length: Int { max(0, end - start + 1) }
}

/// One logical grid boundary recovered from pixels. Double strokes are paired
/// into one logical boundary when the sandwich between them has no content.
struct GridLine: Sendable, Equatable {
    let orientation: GridLineOrientation
    let position: Double
    let thickness: Int
    let start: Int
    let end: Int
    let maxSegmentLength: Int
    let coverage: Double
    let lineType: GridLineType
    let isPairedDouble: Bool
    let segments: [GridLineSegment]

    var extent: Int { max(0, end - start + 1) }
}

struct GridOpenEdges: Sendable, Equatable {
    let top: Bool
    let bottom: Bool
    let left: Bool
    let right: Bool
}

struct InferredGridBoundaries: Sendable, Equatable {
    let horizontalPositions: [Double]
    let verticalPositions: [Double]
    let openEdges: GridOpenEdges
    let croppedBottom: Bool
}

/// Structural line evidence extracted from `TablePixelEvidence`.
struct GridLineEvidence: Sendable, Equatable {
    let width: Int
    let height: Int
    let horizontalLines: [GridLine]
    let verticalLines: [GridLine]
    let dominantHorizontalType: GridLineType?
    let dominantVerticalType: GridLineType?
    let hasHeaderLine: Bool
    let isHorizontalOnly: Bool
    let gapTolerance: Int
    let thinThreshold: Double
    let doublePairGap: Int

    var isEmpty: Bool { horizontalLines.isEmpty && verticalLines.isEmpty }

    /// Extracts and classifies horizontal/vertical lines. Returns `nil` when
    /// the optional cancellation check asks to stop.
    static func extract(
        from evidence: TablePixelEvidence,
        cancellationCheck: (() -> Bool)? = nil
    ) -> GridLineEvidence? {
        if cancellationCheck?() == true { return nil }
        let raster = evidence.raster
        let width = raster.width
        let height = raster.height
        let border = raster.border
        let ink = raster.ink
        let content = raster.content
        let maxDimension = max(width, height)
        let gapTolerance = max(4, min(6, Int((0.006 * Double(maxDimension)).rounded())))
        let minRunHorizontal = max(16, Int((0.06 * Double(width)).rounded()))
        let minRunVertical = max(16, Int((0.06 * Double(height)).rounded()))
        let thinThreshold = Double(max(4, Int((0.012 * Double(maxDimension)).rounded())))
        let aspectMaximum = 0.12
        let doublePairGap = max(
            2, min(8, max(Int((0.012 * Double(maxDimension)).rounded()), 4))
        )
        if cancellationCheck?() == true { return nil }

        let verticalRuns = runLengths(mask: border, width: width, height: height, horizontal: false)
        let horizontalRuns = runLengths(mask: border, width: width, height: height, horizontal: true)
        if cancellationCheck?() == true { return nil }

        let horizontalSegments = scanSegments(
            width: width,
            height: height,
            border: border,
            runLengths: verticalRuns,
            horizontal: true,
            minimumRun: minRunHorizontal,
            gapTolerance: gapTolerance,
            thinThreshold: thinThreshold,
            cancellationCheck: cancellationCheck
        )
        let verticalSegments = scanSegments(
            width: width,
            height: height,
            border: border,
            runLengths: horizontalRuns,
            horizontal: false,
            minimumRun: minRunVertical,
            gapTolerance: gapTolerance,
            thinThreshold: thinThreshold,
            cancellationCheck: cancellationCheck
        )
        if cancellationCheck?() == true { return nil }

        var horizontalBands = buildBands(
            segments: horizontalSegments,
            horizontal: true,
            gapTolerance: gapTolerance
        )
        var verticalBands = buildBands(
            segments: verticalSegments,
            horizontal: false,
            gapTolerance: gapTolerance
        )
        horizontalBands = horizontalBands.filter { band in
            band.extent >= 0.15 * Double(width)
                && Double(band.thickness) <= max(2.0, aspectMaximum * Double(band.maxSegmentLength))
        }
        verticalBands = verticalBands.filter { band in
            band.extent >= 0.25 * Double(height)
                && Double(band.thickness) <= max(2.0, aspectMaximum * Double(band.maxSegmentLength))
        }

        // Text rows/columns can look like short thin segments. A real rule is
        // vertically/horizontally isolated, while a text stroke has ink on both
        // perpendicular sides at nearby offsets.
        for _ in 0..<2 {
            let verticalRanges = verticalBands.map {
                (center: $0.center, thickness: $0.thickness)
            }
            horizontalBands = horizontalBands.filter { band in
                if Double(band.extent) >= 0.5 * Double(width) { return true }
                return isIsolated(
                    band: band, horizontal: true, otherBands: verticalRanges, border: border, width: width,
                    height: height)
            }
            let horizontalRanges = horizontalBands.map {
                (center: $0.center, thickness: $0.thickness)
            }
            verticalBands = verticalBands.filter { band in
                if Double(band.extent) >= 0.5 * Double(height) { return true }
                return isIsolated(
                    band: band, horizontal: false, otherBands: horizontalRanges, border: border, width: width,
                    height: height)
            }
            if cancellationCheck?() == true { return nil }
        }

        // Partial short segments (for example decorative dashed ink inside one
        // column) must terminate on a real grid boundary or the table extent,
        // not float in the middle of a cell.
        if !horizontalBands.isEmpty, !verticalBands.isEmpty {
            let verticalCenters = verticalBands.map(\.center)
            let horizontalStart = Double(
                horizontalBands.flatMap(\.segments).map(\.start).min() ?? 0)
            let horizontalEnd = Double(
                horizontalBands.flatMap(\.segments).map(\.end).max() ?? width - 1)
            let alignmentTolerance = max(3.0, min(8.0, 0.015 * Double(width)))
            func endpointAligned(_ value: Int, centers: [Double], low: Double, high: Double) -> Bool {
                let point = Double(value)
                if abs(point - low) <= alignmentTolerance
                    || abs(point - high) <= alignmentTolerance
                    || point <= alignmentTolerance
                    || point >= Double(width) - 1 - alignmentTolerance
                {
                    return true
                }
                return centers.contains { abs(point - $0) <= alignmentTolerance }
            }
            horizontalBands = horizontalBands.filter { band in
                let needsBothEndpoints = Double(band.extent) < 0.8 * Double(width)
                return band.segments.allSatisfy { segment in
                    let startAligned = endpointAligned(
                        segment.start,
                        centers: verticalCenters,
                        low: horizontalStart,
                        high: horizontalEnd
                    )
                    let endAligned = endpointAligned(
                        segment.end,
                        centers: verticalCenters,
                        low: horizontalStart,
                        high: horizontalEnd
                    )
                    return needsBothEndpoints
                        ? (startAligned && endAligned) : (startAligned || endAligned)
                }
            }
            if !horizontalBands.isEmpty {
                let horizontalCenters = horizontalBands.map(\.center)
                let verticalStart = Double(
                    verticalBands.flatMap(\.segments).map(\.start).min() ?? 0)
                let verticalEnd = Double(
                    verticalBands.flatMap(\.segments).map(\.end).max() ?? height - 1)
                func verticalEndpointAligned(
                    _ value: Int,
                    centers: [Double],
                    low: Double,
                    high: Double
                ) -> Bool {
                    let point = Double(value)
                    if abs(point - low) <= alignmentTolerance
                        || abs(point - high) <= alignmentTolerance
                        || point <= alignmentTolerance
                        || point >= Double(height) - 1 - alignmentTolerance
                    {
                        return true
                    }
                    return centers.contains { abs(point - $0) <= alignmentTolerance }
                }
                verticalBands = verticalBands.filter { band in
                    let needsBothEndpoints = Double(band.extent) < 0.8 * Double(height)
                    return band.segments.allSatisfy { segment in
                        let startAligned = verticalEndpointAligned(
                            segment.start,
                            centers: horizontalCenters,
                            low: verticalStart,
                            high: verticalEnd
                        )
                        let endAligned = verticalEndpointAligned(
                            segment.end,
                            centers: horizontalCenters,
                            low: verticalStart,
                            high: verticalEnd
                        )
                        return needsBothEndpoints
                            ? (startAligned && endAligned) : (startAligned || endAligned)
                    }
                }
            }
            if cancellationCheck?() == true { return nil }
        }

        horizontalBands = pairDoubleBands(
            horizontalBands,
            horizontal: true,
            otherBands: verticalBands,
            content: content,
            width: width,
            height: height,
            doublePairGap: doublePairGap
        )
        verticalBands = pairDoubleBands(
            verticalBands,
            horizontal: false,
            otherBands: horizontalBands,
            content: content,
            width: width,
            height: height,
            doublePairGap: doublePairGap
        )
        horizontalBands = rejectThicknessOutliers(horizontalBands)
        verticalBands = rejectThicknessOutliers(verticalBands)
        if cancellationCheck?() == true { return nil }

        let rawHorizontalLines = horizontalBands.map { band in
            makeLine(
                band: band,
                horizontal: true,
                border: border,
                width: width,
                height: height,
                gapTolerance: gapTolerance
            )
        }
        let rawVerticalLines = verticalBands.map { band in
            makeLine(
                band: band,
                horizontal: false,
                border: border,
                width: width,
                height: height,
                gapTolerance: gapTolerance
            )
        }
        let dominantHorizontal = dominantType(in: rawHorizontalLines)
        let dominantVertical = dominantType(in: rawVerticalLines)
        let horizontalLines = filterByDominantType(
            rawHorizontalLines,
            dominant: dominantHorizontal
        ).sorted { $0.position < $1.position }
        let verticalLines = filterByDominantType(
            rawVerticalLines,
            dominant: dominantVertical
        ).sorted { $0.position < $1.position }
        let horizontalOnly = verticalLines.isEmpty && horizontalLines.count >= 2
        let headerCandidate = headerLineCandidate(
            horizontalLines: horizontalLines,
            verticalLines: verticalLines,
            ink: ink,
            width: width,
            height: height
        )
        return GridLineEvidence(
            width: width,
            height: height,
            horizontalLines: horizontalLines,
            verticalLines: verticalLines,
            dominantHorizontalType: dominantHorizontal,
            dominantVerticalType: dominantVertical,
            hasHeaderLine: headerCandidate,
            isHorizontalOnly: horizontalOnly,
            gapTolerance: gapTolerance,
            thinThreshold: thinThreshold,
            doublePairGap: doublePairGap
        )
    }

    func inferredGridBoundaries() -> InferredGridBoundaries {
        var xs = verticalLines.map(\.position).sorted()
        var ys = horizontalLines.map(\.position).sorted()
        var open = GridOpenEdges(top: false, bottom: false, left: false, right: false)
        var croppedBottom = false
        guard !horizontalLines.isEmpty, !verticalLines.isEmpty else {
            return InferredGridBoundaries(
                horizontalPositions: ys,
                verticalPositions: xs,
                openEdges: open,
                croppedBottom: false
            )
        }
        let hStart = Double(horizontalLines.map(\.start).min() ?? 0)
        let hEnd = Double(horizontalLines.map(\.end).max() ?? 0)
        let vStart = Double(verticalLines.map(\.start).min() ?? 0)
        let vEnd = Double(verticalLines.map(\.end).max() ?? 0)
        let toleranceX = max(6.0, (0.02 * Double(width)).rounded())
        let toleranceY = max(6.0, (0.02 * Double(height)).rounded())
        if let first = xs.first,
            first > hStart + toleranceX,
            first - hStart > 0.08 * Double(width)
        {
            xs.insert(hStart, at: 0)
            open = GridOpenEdges(top: open.top, bottom: open.bottom, left: true, right: open.right)
        }
        if let last = xs.last,
            hEnd > last + toleranceX,
            hEnd - last > 0.08 * Double(width)
        {
            xs.append(hEnd)
            open = GridOpenEdges(top: open.top, bottom: open.bottom, left: open.left, right: true)
        }
        if let first = ys.first,
            first > vStart + toleranceY,
            first - vStart > 0.08 * Double(height)
        {
            ys.insert(vStart, at: 0)
            open = GridOpenEdges(top: true, bottom: open.bottom, left: open.left, right: open.right)
        }
        if let last = ys.last,
            vEnd > last + toleranceY,
            vEnd - last > 0.08 * Double(height)
        {
            ys.append(Double(height))
            croppedBottom = true
            open = GridOpenEdges(top: open.top, bottom: true, left: open.left, right: open.right)
        }
        return InferredGridBoundaries(
            horizontalPositions: ys.sorted(),
            verticalPositions: xs.sorted(),
            openEdges: open,
            croppedBottom: croppedBottom
        )
    }

    // MARK: - Extraction helpers

    private struct RawSegment {
        let position: Int
        let start: Int
        let end: Int
        let length: Int
        let coverage: Double
        let thinness75: Double
    }

    private struct Band {
        var pos0: Int
        var pos1: Int
        var center: Double
        var thickness: Int
        var segments: [GridLineSegment]
        var extent: Double
        var maxSegmentLength: Int
        var coverage: Double
        var isPairedDouble: Bool
    }

    private static func runLengths(
        mask: [UInt8],
        width: Int,
        height: Int,
        horizontal: Bool
    ) -> [UInt8] {
        var result = [UInt8](repeating: 0, count: width * height)
        if horizontal {
            for row in 0..<height {
                let base = row * width
                var column = 0
                while column < width {
                    guard mask[base + column] != 0 else {
                        column += 1
                        continue
                    }
                    let start = column
                    while column < width, mask[base + column] != 0 { column += 1 }
                    let length = UInt8(min(255, column - start))
                    for index in start..<column { result[base + index] = length }
                }
            }
        } else {
            for column in 0..<width {
                var row = 0
                while row < height {
                    guard mask[row * width + column] != 0 else {
                        row += 1
                        continue
                    }
                    let start = row
                    while row < height, mask[row * width + column] != 0 { row += 1 }
                    let length = UInt8(min(255, row - start))
                    for index in start..<row { result[index * width + column] = length }
                }
            }
        }
        return result
    }

    private static func scanSegments(
        width: Int,
        height: Int,
        border: [UInt8],
        runLengths: [UInt8],
        horizontal: Bool,
        minimumRun: Int,
        gapTolerance: Int,
        thinThreshold: Double,
        cancellationCheck: (() -> Bool)?
    ) -> [RawSegment] {
        var pending: [RawSegment] = []
        let majorCount = horizontal ? height : width
        let minorCount = horizontal ? width : height
        for major in 0..<majorCount {
            if major % 64 == 0, cancellationCheck?() == true { return [] }
            var runStart = -1
            var runLast = -1
            var borderCount = 0
            var thinValues: [Double] = []
            func finish() {
                guard runStart >= 0 else { return }
                let length = runLast - runStart + 1
                if length >= minimumRun {
                    let coverage = Double(borderCount) / Double(max(1, length))
                    let thinness = percentile75(thinValues)
                    pending.append(
                        RawSegment(
                            position: major,
                            start: runStart,
                            end: runLast,
                            length: length,
                            coverage: coverage,
                            thinness75: thinness
                        )
                    )
                }
            }
            for minor in 0..<minorCount {
                let offset = horizontal ? major * width + minor : minor * width + major
                if border[offset] != 0 {
                    if runStart < 0 {
                        runStart = minor
                        runLast = minor
                        borderCount = 1
                        thinValues = [Double(runLengths[offset])]
                    } else if minor - runLast - 1 <= gapTolerance {
                        runLast = minor
                        borderCount += 1
                        thinValues.append(Double(runLengths[offset]))
                    } else {
                        finish()
                        runStart = minor
                        runLast = minor
                        borderCount = 1
                        thinValues = [Double(runLengths[offset])]
                    }
                }
            }
            finish()
        }
        guard let maxSpan = pending.map(\.length).max(), maxSpan > 0 else { return [] }
        let axisDimension = Double(minorCount)
        return pending.filter { segment in
            let thin = segment.thinness75 <= thinThreshold
            let full =
                Double(segment.length) >= 0.75 * Double(maxSpan)
                && Double(segment.length) >= 0.50 * axisDimension
                && segment.coverage >= 0.65
            return thin || full
        }
    }

    private static func percentile75(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let index = min(sorted.count - 1, Int(Double(sorted.count - 1) * 0.75))
        return sorted[index]
    }

    private static func buildBands(
        segments: [RawSegment],
        horizontal: Bool,
        gapTolerance: Int
    ) -> [Band] {
        guard !segments.isEmpty else { return [] }
        let sorted = segments.sorted { left, right in
            if left.position != right.position { return left.position < right.position }
            return left.start < right.start
        }
        var grouped: [[RawSegment]] = []
        for segment in sorted {
            if let last = grouped.last?.last,
                segment.position - last.position <= 1
            {
                grouped[grouped.count - 1].append(segment)
            } else {
                grouped.append([segment])
            }
        }
        let mergeGap = max(gapTolerance, 2)
        return grouped.map { group in
            let pos0 = group.first?.position ?? 0
            let pos1 = group.last?.position ?? pos0
            var merged: [(start: Int, end: Int, weighted: Double)] = []
            let sortedSegments = group.sorted { left, right in
                if left.start != right.start { return left.start < right.start }
                return left.end < right.end
            }
            for segment in sortedSegments {
                if let last = merged.last, segment.start <= last.end + mergeGap {
                    var updated = last
                    updated.end = max(updated.end, segment.end)
                    updated.weighted += segment.coverage * Double(segment.length)
                    merged[merged.count - 1] = updated
                } else {
                    merged.append(
                        (
                            start: segment.start,
                            end: segment.end,
                            weighted: segment.coverage * Double(segment.length)
                        )
                    )
                }
            }
            let segmentsOut = merged.map {
                GridLineSegment(start: $0.start, end: $0.end)
            }
            let start = segmentsOut.map(\.start).min() ?? 0
            let end = segmentsOut.map(\.end).max() ?? 0
            let extent = Double(end - start + 1)
            let maxSegment = segmentsOut.map(\.length).max() ?? 0
            let weighted = merged.reduce(0.0) { partial, entry in
                let length = Double(entry.end - entry.start + 1)
                let coverage = min(1.0, entry.weighted / max(1.0, length))
                return partial + length * coverage
            }
            let coverage = weighted / max(1.0, extent)
            return Band(
                pos0: pos0,
                pos1: pos1,
                center: Double(pos0 + pos1) / 2.0,
                thickness: pos1 - pos0 + 1,
                segments: segmentsOut,
                extent: extent,
                maxSegmentLength: maxSegment,
                coverage: coverage,
                isPairedDouble: false
            )
        }
    }

    private static func rejectThicknessOutliers(_ bands: [Band]) -> [Band] {
        guard bands.count >= 3 else { return bands }
        let thicknesses = bands.map { Double($0.thickness) }.sorted()
        let median = thicknesses[thicknesses.count / 2]
        let cap = max(max(median * 2.0, median + 3.0), 8.0)
        return bands.filter { Double($0.thickness) <= cap }
    }

    private static func isIsolated(
        band: Band,
        horizontal: Bool,
        otherBands: [(center: Double, thickness: Int)],
        border: [UInt8],
        width: Int,
        height: Int
    ) -> Bool {
        if horizontal {
            var excluded = [Bool](repeating: false, count: width)
            for other in otherBands {
                let low = max(0, Int(other.center) - other.thickness / 2 - 3)
                let high = min(width - 1, Int(other.center) + other.thickness / 2 + 3)
                if low <= high {
                    for column in low...high { excluded[column] = true }
                }
            }
            let rowsAbove = [band.pos0 - 1, band.pos0 - 2].filter { $0 >= 0 && $0 < height }
            let rowsBelow = [band.pos1 + 1, band.pos1 + 2].filter { $0 >= 0 && $0 < height }
            guard !rowsAbove.isEmpty || !rowsBelow.isEmpty else { return true }
            var total = 0
            var aboveHit = 0
            var belowHit = 0
            for segment in band.segments {
                for column in max(0, segment.start)...min(width - 1, segment.end) where !excluded[column] {
                    total += 1
                    if rowsAbove.contains(where: { border[$0 * width + column] != 0 }) { aboveHit += 1 }
                    if rowsBelow.contains(where: { border[$0 * width + column] != 0 }) { belowHit += 1 }
                }
            }
            guard total > 0 else { return true }
            return
                !(Double(aboveHit) / Double(total) > 0.15
                && Double(belowHit) / Double(total) > 0.15)
        }
        var excluded = [Bool](repeating: false, count: height)
        for other in otherBands {
            let low = max(0, Int(other.center) - other.thickness / 2 - 3)
            let high = min(height - 1, Int(other.center) + other.thickness / 2 + 3)
            if low <= high {
                for row in low...high { excluded[row] = true }
            }
        }
        let colsLeft = [band.pos0 - 1, band.pos0 - 2].filter { $0 >= 0 && $0 < width }
        let colsRight = [band.pos1 + 1, band.pos1 + 2].filter { $0 >= 0 && $0 < width }
        guard !colsLeft.isEmpty || !colsRight.isEmpty else { return true }
        var total = 0
        var leftHit = 0
        var rightHit = 0
        for segment in band.segments {
            for row in max(0, segment.start)...min(height - 1, segment.end) where !excluded[row] {
                total += 1
                if colsLeft.contains(where: { border[row * width + $0] != 0 }) { leftHit += 1 }
                if colsRight.contains(where: { border[row * width + $0] != 0 }) { rightHit += 1 }
            }
        }
        guard total > 0 else { return true }
        return
            !(Double(leftHit) / Double(total) > 0.15
            && Double(rightHit) / Double(total) > 0.15)
    }

    private static func pairDoubleBands(
        _ input: [Band],
        horizontal: Bool,
        otherBands: [Band],
        content: [UInt8],
        width: Int,
        height: Int,
        doublePairGap: Int
    ) -> [Band] {
        let bands = input.sorted { $0.center < $1.center }
        var output: [Band] = []
        var used = Set<Int>()
        for index in bands.indices {
            if used.contains(index) { continue }
            let first = bands[index]
            if index + 1 < bands.count {
                let second = bands[index + 1]
                let gapBlank =
                    horizontal
                    ? second.pos0 - first.pos1 - 1
                    : second.pos0 - first.pos1 - 1
                let overlapStart = max(
                    first.segments.map(\.start).min() ?? 0,
                    second.segments.map(\.start).min() ?? 0)
                let overlapEnd = min(
                    first.segments.map(\.end).max() ?? 0,
                    second.segments.map(\.end).max() ?? 0)
                let maxGap = max(
                    doublePairGap,
                    min(8, max(2 * max(first.thickness, second.thickness) + 1, 2))
                )
                let thicknessCompatible =
                    max(first.thickness, second.thickness)
                    <= max(2 * min(first.thickness, second.thickness), min(first.thickness, second.thickness) + 3)
                if thicknessCompatible, gapBlank >= 0, gapBlank <= maxGap, overlapEnd > overlapStart,
                    pairIsContentFree(
                        first: first,
                        second: second,
                        horizontal: horizontal,
                        otherBands: otherBands,
                        content: content,
                        width: width,
                        height: height,
                        overlapStart: overlapStart,
                        overlapEnd: overlapEnd
                    )
                {
                    var merged = first
                    merged.pos1 = second.pos1
                    merged.center = (first.center + second.center) / 2.0
                    merged.thickness = second.pos1 - first.pos0 + 1
                    let allSegments = first.segments + second.segments
                    merged.segments = mergeSegmentList(allSegments)
                    merged.extent = Double(
                        (merged.segments.map(\.end).max() ?? 0)
                            - (merged.segments.map(\.start).min() ?? 0) + 1
                    )
                    merged.maxSegmentLength = merged.segments.map(\.length).max() ?? 0
                    merged.isPairedDouble = true
                    output.append(merged)
                    used.insert(index)
                    used.insert(index + 1)
                    continue
                }
            }
            var copy = first
            copy.isPairedDouble = false
            output.append(copy)
            used.insert(index)
        }
        return output
    }

    private static func mergeSegmentList(_ segments: [GridLineSegment]) -> [GridLineSegment] {
        let sorted = segments.sorted { left, right in
            if left.start != right.start { return left.start < right.start }
            return left.end < right.end
        }
        var merged: [GridLineSegment] = []
        for segment in sorted {
            if let last = merged.last, segment.start <= last.end + 2 {
                if segment.end > last.end {
                    merged[merged.count - 1] = GridLineSegment(start: last.start, end: segment.end)
                }
            } else {
                merged.append(segment)
            }
        }
        return merged
    }

    private static func pairIsContentFree(
        first: Band,
        second: Band,
        horizontal: Bool,
        otherBands: [Band],
        content: [UInt8],
        width: Int,
        height: Int,
        overlapStart: Int,
        overlapEnd: Int
    ) -> Bool {
        if horizontal {
            let y0 = first.pos1 + 1
            let y1 = second.pos0
            guard y1 > y0 else { return true }
            let low = max(0, overlapStart)
            let high = min(width - 1, overlapEnd)
            guard high >= low else { return true }
            var excluded = [Bool](repeating: false, count: width)
            for other in otherBands {
                let exLow = max(0, Int(other.center) - other.thickness / 2 - 3)
                let exHigh = min(width - 1, Int(other.center) + other.thickness / 2 + 3)
                if exLow <= exHigh {
                    for column in exLow...exHigh { excluded[column] = true }
                }
            }
            var count = 0
            var area = 0
            for row in max(0, y0)..<min(height, y1) {
                let base = row * width
                for column in low...high where !excluded[column] {
                    area += 1
                    if content[base + column] != 0 { count += 1 }
                }
            }
            guard area > 0 else { return true }
            if count == 0 { return true }
            let density = Double(count) / Double(area)
            return density >= 0.55 || density <= 0.06
        }
        let x0 = first.pos1 + 1
        let x1 = second.pos0
        guard x1 > x0 else { return true }
        let low = max(0, overlapStart)
        let high = min(height - 1, overlapEnd)
        guard high >= low else { return true }
        var excluded = [Bool](repeating: false, count: height)
        for other in otherBands {
            let exLow = max(0, Int(other.center) - other.thickness / 2 - 3)
            let exHigh = min(height - 1, Int(other.center) + other.thickness / 2 + 3)
            if exLow <= exHigh {
                for row in exLow...exHigh { excluded[row] = true }
            }
        }
        var count = 0
        var area = 0
        for column in max(0, x0)..<min(width, x1) {
            for row in low...high where !excluded[row] {
                area += 1
                if content[row * width + column] != 0 { count += 1 }
            }
        }
        guard area > 0 else { return true }
        if count == 0 { return true }
        let density = Double(count) / Double(area)
        return density >= 0.55 || density <= 0.06
    }

    private static func makeLine(
        band: Band,
        horizontal: Bool,
        border: [UInt8],
        width: Int,
        height: Int,
        gapTolerance: Int
    ) -> GridLine {
        let start = band.segments.map(\.start).min() ?? 0
        let end = band.segments.map(\.end).max() ?? 0
        var lineType: GridLineType = .unknown
        var coverage = 0.0
        if band.isPairedDouble {
            lineType = .double
            let span = max(1, end - start + 1)
            var pixels = 0
            if horizontal {
                for row in max(0, band.pos0)...min(height - 1, band.pos1) {
                    let base = row * width
                    for column in start...end where border[base + column] != 0 { pixels += 1 }
                }
            } else {
                for column in max(0, band.pos0)...min(width - 1, band.pos1) {
                    for row in start...end where border[row * width + column] != 0 { pixels += 1 }
                }
            }
            coverage = Double(pixels) / Double(span * max(1, band.thickness))
        } else {
            // Classify using the longest contiguous segment so a merged-cell
            // gap elsewhere on the boundary does not look like a dash gap.
            let segment =
                band.segments.max { $0.length < $1.length }
                ?? GridLineSegment(start: start, end: end)
            let length = max(1, segment.length)
            var present = [Bool](repeating: false, count: length)
            if horizontal {
                for row in max(0, band.pos0)...min(height - 1, band.pos1) {
                    let base = row * width
                    for column in segment.start...segment.end where border[base + column] != 0 {
                        present[column - segment.start] = true
                    }
                }
            } else {
                for column in max(0, band.pos0)...min(width - 1, band.pos1) {
                    for row in segment.start...segment.end where border[row * width + column] != 0 {
                        present[row - segment.start] = true
                    }
                }
            }
            let onCount = present.reduce(0) { $0 + ($1 ? 1 : 0) }
            coverage = Double(onCount) / Double(length)
            let runs = booleanRuns(present)
            if coverage >= 0.85 || runs.gapRuns.isEmpty {
                lineType = .solid
            } else {
                let medianOn = median(runs.onRuns)
                let medianGap = median(runs.gapRuns)
                let maxGapAllowance = Double(max(2, gapTolerance))
                if medianOn <= max(2.0, 0.75 * medianGap), medianGap <= maxGapAllowance {
                    lineType = .dotted
                } else if coverage >= 0.12, runs.onRuns.count >= 2,
                    medianGap <= Double(max(4, gapTolerance * 2))
                {
                    lineType = .dashed
                } else {
                    lineType = .unknown
                }
            }
        }
        return GridLine(
            orientation: horizontal ? .horizontal : .vertical,
            position: band.center,
            thickness: band.thickness,
            start: start,
            end: end,
            maxSegmentLength: band.maxSegmentLength,
            coverage: coverage,
            lineType: lineType,
            isPairedDouble: band.isPairedDouble,
            segments: band.segments
        )
    }

    private static func booleanRuns(_ values: [Bool]) -> (onRuns: [Int], gapRuns: [Int]) {
        guard let first = values.firstIndex(of: true),
            let last = values.lastIndex(of: true)
        else { return ([], []) }
        var onRuns: [Int] = []
        var gapRuns: [Int] = []
        if first == last { return ([last - first + 1], []) }
        var currentValue = values[first]
        var currentStart = first
        for index in (first + 1)...last {
            if values[index] != currentValue {
                let length = index - currentStart
                if currentValue { onRuns.append(length) } else { gapRuns.append(length) }
                currentValue = values[index]
                currentStart = index
            }
        }
        let tail = last - currentStart + 1
        if currentValue { onRuns.append(tail) } else { gapRuns.append(tail) }
        return (onRuns, gapRuns)
    }

    private static func median(_ values: [Int]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        if sorted.count.isMultiple(of: 2) {
            return Double(sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2.0
        }
        return Double(sorted[sorted.count / 2])
    }

    private static func filterByDominantType(
        _ lines: [GridLine],
        dominant: GridLineType?
    ) -> [GridLine] {
        guard let dominant, dominant == .double else { return lines }
        return lines.filter { line in
            switch line.lineType {
            case .solid, .double, .unknown:
                return true
            case .dotted, .dashed:
                return false
            }
        }
    }

    private static func dominantType(in lines: [GridLine]) -> GridLineType? {
        guard !lines.isEmpty else { return nil }
        var counts: [GridLineType: Int] = [:]
        for line in lines { counts[line.lineType, default: 0] += 1 }
        if counts[.double, default: 0] >= 2 { return .double }
        return counts.sorted { left, right in
            if left.value != right.value { return left.value > right.value }
            return left.key.rawValue < right.key.rawValue
        }.first?.key
    }

    private static func headerLineCandidate(
        horizontalLines: [GridLine],
        verticalLines: [GridLine],
        ink: [UInt8],
        width: Int,
        height: Int
    ) -> Bool {
        guard horizontalLines.count == 1, verticalLines.count < 2 else { return false }
        let line = horizontalLines[0]
        guard line.position > 0.03 * Double(height), line.position < 0.90 * Double(height)
        else { return false }
        let pos0 = max(0, Int(line.position - Double(line.thickness) / 2.0) - 2)
        let pos1 = min(height, Int(line.position + Double(line.thickness) / 2.0) + 3)
        var above = 0
        for row in 0..<pos0 {
            let base = row * width
            for column in 0..<width where ink[base + column] != 0 {
                above += 1
                if above > 12 { break }
            }
            if above > 12 { break }
        }
        var below = 0
        for row in pos1..<height {
            let base = row * width
            for column in 0..<width where ink[base + column] != 0 {
                below += 1
                if below > 12 { break }
            }
            if below > 12 { break }
        }
        return above > 12 && below > 12
    }
}
// swiftlint:enable cyclomatic_complexity function_body_length
// swiftlint:enable function_parameter_count identifier_name large_tuple type_body_length for_where
