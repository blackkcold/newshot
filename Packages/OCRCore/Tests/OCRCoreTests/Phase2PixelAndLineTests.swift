// swiftlint:disable function_parameter_count identifier_name large_tuple
import CoreGraphics
import Foundation
import Testing

@testable import OCRCore

typealias Phase2RGB = (r: UInt8, g: UInt8, b: UInt8)

enum Phase2TestImages {
    static let white: Phase2RGB = (255, 255, 255)
    static let black: Phase2RGB = (0, 0, 0)
    static let lineInk: Phase2RGB = (45, 55, 65)

    static func makeImage(
        width: Int,
        height: Int,
        background: Phase2RGB = white,
        paint: (inout [Phase2RGB]) -> Void = { _ in }
    ) -> CGImage {
        var pixels = [Phase2RGB](repeating: background, count: width * height)
        paint(&pixels)
        var rgba = [UInt8](repeating: 255, count: width * height * 4)
        for index in 0..<pixels.count {
            let pixel = pixels[index]
            let offset = index * 4
            rgba[offset] = pixel.r
            rgba[offset + 1] = pixel.g
            rgba[offset + 2] = pixel.b
        }
        guard
            let provider = CGDataProvider(data: Data(rgba) as CFData),
            let image = CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
            )
        else { fatalError("cannot create test image") }
        return image
    }

    static func fill(
        _ pixels: inout [Phase2RGB],
        width: Int,
        x: Int,
        y: Int,
        color: Phase2RGB
    ) {
        pixels[y * width + x] = color
    }

    static func fillRect(
        _ pixels: inout [Phase2RGB],
        width: Int,
        x: Int,
        y: Int,
        rectWidth: Int,
        rectHeight: Int,
        color: Phase2RGB
    ) {
        let x0 = max(0, x)
        let y0 = max(0, y)
        let x1 = x0 + rectWidth
        let y1 = y0 + rectHeight
        for row in y0..<y1 {
            for column in x0..<x1 {
                pixels[row * width + column] = color
            }
        }
    }

    static func horizontal(
        _ pixels: inout [Phase2RGB],
        width: Int,
        y: Int,
        xRange: ClosedRange<Int>,
        color: Phase2RGB = lineInk,
        thickness: Int = 1
    ) {
        for dy in 0..<thickness {
            for x in xRange where y + dy < pixels.count / max(1, width) {
                pixels[(y + dy) * width + x] = color
            }
        }
    }

    static func vertical(
        _ pixels: inout [Phase2RGB],
        width: Int,
        x: Int,
        yRange: ClosedRange<Int>,
        color: Phase2RGB = lineInk,
        thickness: Int = 1
    ) {
        for dx in 0..<thickness {
            for y in yRange {
                pixels[y * width + x + dx] = color
            }
        }
    }

    static func horizontalPattern(
        _ pixels: inout [Phase2RGB],
        width: Int,
        y: Int,
        xRange: ClosedRange<Int>,
        pattern: GridLineType,
        color: Phase2RGB = lineInk
    ) {
        switch pattern {
        case .solid, .double, .unknown:
            horizontal(&pixels, width: width, y: y, xRange: xRange, color: color)
        case .dashed:
            for start in stride(from: xRange.lowerBound, through: xRange.upperBound, by: 10) {
                for dx in 0..<6 where start + dx <= xRange.upperBound {
                    fill(&pixels, width: width, x: start + dx, y: y, color: color)
                }
            }
        case .dotted:
            for x in stride(from: xRange.lowerBound, through: xRange.upperBound, by: 4) {
                fill(&pixels, width: width, x: x, y: y, color: color)
            }
        }
    }

    static func verticalPattern(
        _ pixels: inout [Phase2RGB],
        width: Int,
        x: Int,
        yRange: ClosedRange<Int>,
        pattern: GridLineType,
        color: Phase2RGB = lineInk
    ) {
        switch pattern {
        case .solid, .double, .unknown:
            vertical(&pixels, width: width, x: x, yRange: yRange, color: color)
        case .dashed:
            for start in stride(from: yRange.lowerBound, through: yRange.upperBound, by: 10) {
                for dy in 0..<6 where start + dy <= yRange.upperBound {
                    fill(&pixels, width: width, x: x, y: start + dy, color: color)
                }
            }
        case .dotted:
            for y in stride(from: yRange.lowerBound, through: yRange.upperBound, by: 4) {
                fill(&pixels, width: width, x: x, y: y, color: color)
            }
        }
    }

    static func gridImage(
        width: Int,
        height: Int,
        rows: Int,
        columns: Int,
        margin: Int = 20,
        style: GridLineType = .solid,
        lineThickness: Int = 1,
        doubleOffset: Int = 3,
        theme: String = "light",
        includeTop: Bool = true,
        includeBottom: Bool = true,
        includeLeft: Bool = true,
        includeRight: Bool = true,
        background: Phase2RGB? = nil,
        lineColor: Phase2RGB? = nil
    ) -> CGImage {
        let isDark = theme == "dark"
        let bg: Phase2RGB = background ?? (isDark ? (18, 24, 38) : white)
        let ink: Phase2RGB = lineColor ?? (isDark ? (110, 140, 175) : lineInk)
        let xs = (0...columns).map {
            margin + Int((Double(width - 2 * margin) * Double($0) / Double(columns)).rounded())
        }
        let ys = (0...rows).map {
            margin + Int((Double(height - 2 * margin) * Double($0) / Double(rows)).rounded())
        }
        let xStart = xs[0]
        let xEnd = xs[columns] - (style == .double ? doubleOffset : 0)
        let yStart = ys[0]
        let yEnd = ys[rows] - (style == .double ? doubleOffset : 0)
        return makeImage(width: width, height: height, background: bg) { pixels in
            for (index, y) in ys.enumerated() {
                if index == 0, !includeTop { continue }
                if index == rows, !includeBottom { continue }
                let range = xs[0]...(xs[columns] - (style == .double ? doubleOffset : 0))
                horizontalPattern(
                    &pixels, width: width, y: y, xRange: range,
                    pattern: style, color: ink
                )
                if style == .double {
                    horizontalPattern(
                        &pixels, width: width, y: y + doubleOffset, xRange: range,
                        pattern: style, color: ink
                    )
                }
            }
            for (index, x) in xs.enumerated() {
                if index == 0, !includeLeft { continue }
                if index == columns, !includeRight { continue }
                let range = ys[0]...(ys[rows] - (style == .double ? doubleOffset : 0))
                verticalPattern(
                    &pixels, width: width, x: x, yRange: range,
                    pattern: style, color: ink
                )
                if style == .double {
                    verticalPattern(
                        &pixels, width: width, x: x + doubleOffset, yRange: range,
                        pattern: style, color: ink
                    )
                }
            }
            _ = (xStart, xEnd, yStart, yEnd)
        }
    }

    static func tableOCRLine(
        _ text: String,
        x: Double,
        y: Double,
        width: Double = 0.1,
        height: Double = 0.04,
        confidence: Int = 90
    ) -> TableStructureLine {
        TableStructureLine(
            text: text,
            rect: CGRect(x: x, y: y, width: width, height: height),
            confidence: confidence
        )
    }

    static func borderlessTableLines(
        rows: Int = 4,
        columns: Int = 4,
        includeLastColumn: Bool = true
    ) -> [TableStructureLine] {
        let xEdges = (0...columns).map { 0.06 + 0.88 * Double($0) / Double(columns) }
        let yEdges = (0...rows).map { 0.08 + 0.84 * Double($0) / Double(rows) }
        var lines: [TableStructureLine] = []
        for row in 0..<rows {
            for column in 0..<columns {
                if column == columns - 1, !includeLastColumn, row > 0 { continue }
                let cellWidth = xEdges[column + 1] - xEdges[column]
                let cellHeight = yEdges[row + 1] - yEdges[row]
                let textWidth = min(cellWidth * 0.3, 0.045)
                let alignment: Double
                switch (row + column) % 3 {
                case 0: alignment = 0.1
                case 1: alignment = 0.5
                default: alignment = 0.9
                }
                let x = xEdges[column] + cellWidth * alignment - textWidth * alignment
                let y = yEdges[row] + cellHeight * 0.35
                lines.append(
                    tableOCRLine(
                        "r\(row)c\(column)",
                        x: x,
                        y: y,
                        width: textWidth,
                        height: cellHeight * 0.3
                    )
                )
            }
        }
        return lines
    }

    static func foregroundBlocksImage(
        width: Int = 400,
        height: Int = 300,
        rows: Int = 4,
        columns: Int = 4
    ) -> CGImage {
        let xs = (0..<columns).map { 30 + ($0 * (width - 60)) / max(1, columns) }
        let ys = (0..<rows).map { 25 + ($0 * (height - 50)) / max(1, rows) }
        return makeImage(width: width, height: height) { pixels in
            for y in ys {
                for x in xs {
                    fillRect(
                        &pixels, width: width, x: x, y: y,
                        rectWidth: 14, rectHeight: 6, color: black
                    )
                }
            }
        }
    }

}

struct Phase2PixelEvidenceTests {
    @Test func pixelEvidenceMapsCoordinatesAndDownsamplesAt2400() throws {
        let width = 2600
        let height = 1300
        let image = Phase2TestImages.makeImage(width: width, height: height) { pixels in
            for x in stride(from: 650, to: 910, by: 4) {
                Phase2TestImages.fillRect(
                    &pixels, width: width, x: x, y: 325,
                    rectWidth: 2, rectHeight: 130, color: Phase2TestImages.black
                )
            }
        }
        let evidence = try #require(TablePixelEvidence.make(image))
        #expect(evidence.width == 2400)
        #expect(evidence.height == 1200)
        #expect(abs(evidence.rasterScaleX - 2400.0 / 2600.0) < 0.0001)
        #expect(abs(evidence.rasterScaleY - 1200.0 / 1300.0) < 0.0001)
        let normalized = CGRect(x: 0.25, y: 0.25, width: 0.1, height: 0.1)
        let rasterRect = evidence.rasterRect(forNormalizedRect: normalized)
        #expect(abs(rasterRect.minX - 600) < 1)
        #expect(abs(rasterRect.minY - 300) < 1)
        #expect(abs(rasterRect.width - 240) < 1)
        #expect(abs(rasterRect.height - 120) < 1)
        let sourceRect = evidence.sourceRect(forNormalizedRect: normalized)
        #expect(abs(sourceRect.minX - 650) < 1)
        #expect(abs(sourceRect.minY - 325) < 1)
        #expect(abs(sourceRect.width - 260) < 1)
        #expect(abs(sourceRect.height - 130) < 1)
        #expect(evidence.hasInk(inNormalizedRect: normalized, minimumPixels: 20))
        #expect(evidence.inkCount(inNormalizedRect: normalized) > 1000)
        #expect(evidence.localStats(inNormalizedRect: normalized).hasInk)
        let inverse = evidence.normalizedRect(
            forRasterRect: CGRect(x: 600, y: 300, width: 240, height: 120)
        )
        #expect(abs(inverse.minX - 0.25) < 0.001)
        #expect(abs(inverse.minY - 0.25) < 0.001)
    }

    @Test func inkStatsRemovesOuterBorderAndFlatFills() throws {
        let framed = Phase2TestImages.makeImage(width: 400, height: 300) { pixels in
            for row in 0..<300 {
                for column in 0..<400
                where row < 4 || row >= 296 || column < 4 || column >= 396 {
                    pixels[row * 400 + column] = Phase2TestImages.black
                }
            }
        }
        let framedEvidence = try #require(TablePixelEvidence.make(framed))
        #expect(framedEvidence.stats.foregroundRatio > 0.02)
        #expect(framedEvidence.stats.borderRemovedForegroundRatio < 0.0005)
        #expect(framedEvidence.stats.localContrastMean > 0)
        #expect(framedEvidence.deBorderedInkMap().reduce(0) { $0 + Int($1) } == 0)
        let blank = Phase2TestImages.makeImage(width: 400, height: 300)
        let blankEvidence = try #require(TablePixelEvidence.make(blank))
        #expect(blankEvidence.stats.isEmpty)
        #expect(blankEvidence.stats.localContrastMean < 0.001)
        #expect(blankEvidence.inkCount(inNormalizedRect: CGRect(x: 0, y: 0, width: 1, height: 1)) == 0)

        let tint: Phase2RGB = (220, 232, 248)
        let filled = Phase2TestImages.makeImage(width: 400, height: 300) { pixels in
            Phase2TestImages.fillRect(
                &pixels, width: 400, x: 40, y: 40,
                rectWidth: 320, rectHeight: 220, color: tint
            )
            Phase2TestImages.fillRect(
                &pixels, width: 400, x: 70, y: 70,
                rectWidth: 40, rectHeight: 8, color: Phase2TestImages.black
            )
        }
        let filledEvidence = try #require(TablePixelEvidence.make(filled))
        #expect(filledEvidence.stats.flatFillRatio > 0.3)
        #expect(filledEvidence.stats.rawForegroundRatio > filledEvidence.stats.foregroundRatio)
        let fillOnly = CGRect(x: 0.62, y: 0.52, width: 0.2, height: 0.2)
        #expect(filledEvidence.inkCount(inNormalizedRect: fillOnly) == 0)
        let textCell = CGRect(x: 70.0 / 400.0, y: 70.0 / 300.0, width: 40.0 / 400.0, height: 8.0 / 300.0)
        #expect(filledEvidence.hasInk(inNormalizedRect: textCell, minimumPixels: 10))
    }
}

struct Phase2GridLineEvidenceTests {
    @Test func classifiesSolidDashedDottedAndDoubleGridsWithoutFakeRows() throws {
        let cases: [(GridLineType, GridLineType)] = [
            (.solid, .solid), (.dashed, .dashed), (.dotted, .dotted), (.double, .double),
        ]
        for (input, expected) in cases {
            let image = Phase2TestImages.gridImage(
                width: 420, height: 300, rows: 4, columns: 4, style: input
            )
            let evidence = try #require(TablePixelEvidence.make(image))
            let lines = try #require(GridLineEvidence.extract(from: evidence))
            #expect(lines.horizontalLines.count == 5)
            #expect(lines.verticalLines.count == 5)
            #expect(lines.horizontalLines.allSatisfy { $0.lineType == expected })
            #expect(lines.verticalLines.allSatisfy { $0.lineType == expected })
            if input == .double {
                #expect(lines.horizontalLines.allSatisfy { $0.isPairedDouble })
                #expect(lines.verticalLines.allSatisfy { $0.isPairedDouble })
            }
            let geometry = try #require(RuledGridDetector.detect(in: evidence))
            #expect(geometry.rowCount == 4)
            #expect(geometry.columnCount == 4)
            #expect(geometry.cells.count == 16)
        }
    }

    @Test func doubleLinesPairOnlyWhenSandwichHasNoContent() throws {
        func doubleLineImage(withContent: Bool) -> CGImage {
            Phase2TestImages.makeImage(width: 400, height: 160) { pixels in
                Phase2TestImages.horizontal(
                    &pixels, width: 400, y: 70, xRange: 20...200, color: Phase2TestImages.lineInk
                )
                Phase2TestImages.horizontal(
                    &pixels, width: 400, y: 73, xRange: 20...200, color: Phase2TestImages.lineInk
                )
                if withContent {
                    Phase2TestImages.fillRect(
                        &pixels, width: 400, x: 60, y: 71,
                        rectWidth: 22, rectHeight: 2, color: Phase2TestImages.black
                    )
                }
            }
        }
        let clean = try #require(TablePixelEvidence.make(doubleLineImage(withContent: false)))
        let cleanLines = try #require(GridLineEvidence.extract(from: clean))
        #expect(cleanLines.horizontalLines.count == 1)
        #expect(cleanLines.horizontalLines.first?.lineType == .double)
        #expect(cleanLines.horizontalLines.first?.isPairedDouble == true)

        let occupied = try #require(TablePixelEvidence.make(doubleLineImage(withContent: true)))
        let occupiedLines = try #require(GridLineEvidence.extract(from: occupied))
        #expect(occupiedLines.horizontalLines.count == 2)
        #expect(occupiedLines.horizontalLines.allSatisfy { !$0.isPairedDouble })
    }

    @Test func detectsHeaderLineAndHorizontalOnlyEvidence() throws {
        let headerImage = Phase2TestImages.makeImage(width: 400, height: 300) { pixels in
            Phase2TestImages.horizontal(
                &pixels, width: 400, y: 110, xRange: 20...380, color: Phase2TestImages.lineInk
            )
            Phase2TestImages.fillRect(
                &pixels, width: 400, x: 40, y: 55, rectWidth: 30, rectHeight: 6,
                color: Phase2TestImages.black
            )
            Phase2TestImages.fillRect(
                &pixels, width: 400, x: 40, y: 170, rectWidth: 30, rectHeight: 6,
                color: Phase2TestImages.black
            )
        }
        let headerEvidence = try #require(TablePixelEvidence.make(headerImage))
        let headerLines = try #require(GridLineEvidence.extract(from: headerEvidence))
        #expect(headerLines.horizontalLines.count == 1)
        #expect(headerLines.verticalLines.isEmpty)
        #expect(headerLines.hasHeaderLine)
        #expect(!headerLines.isHorizontalOnly)

        let horizontalImage = Phase2TestImages.makeImage(width: 400, height: 300) { pixels in
            for y in [50, 120, 190, 260] {
                Phase2TestImages.horizontal(
                    &pixels, width: 400, y: y, xRange: 20...380, color: Phase2TestImages.lineInk
                )
            }
            Phase2TestImages.fillRect(
                &pixels, width: 400, x: 60, y: 80, rectWidth: 50, rectHeight: 8,
                color: Phase2TestImages.black
            )
        }
        let horizontalEvidence = try #require(TablePixelEvidence.make(horizontalImage))
        let horizontalLines = try #require(GridLineEvidence.extract(from: horizontalEvidence))
        #expect(horizontalLines.horizontalLines.count == 4)
        #expect(horizontalLines.verticalLines.isEmpty)
        #expect(horizontalLines.isHorizontalOnly)
        #expect(!horizontalLines.hasHeaderLine)
    }

    @Test func thresholdsAndDoublePairingAdaptToImageScale() throws {
        let small = try #require(
            TablePixelEvidence.make(
                Phase2TestImages.gridImage(width: 300, height: 220, rows: 2, columns: 2, style: .solid)
            )
        )
        let largeImage = Phase2TestImages.gridImage(
            width: 1200, height: 800, rows: 4, columns: 4, style: .double, doubleOffset: 8
        )
        let large = try #require(TablePixelEvidence.make(largeImage))
        let smallLines = try #require(GridLineEvidence.extract(from: small))
        let largeLines = try #require(GridLineEvidence.extract(from: large))
        #expect(largeLines.gapTolerance > smallLines.gapTolerance)
        #expect(largeLines.doublePairGap >= smallLines.doublePairGap)
        #expect(largeLines.horizontalLines.count == 5)
        #expect(largeLines.verticalLines.count == 5)
        #expect(largeLines.horizontalLines.allSatisfy { $0.isPairedDouble })
        let geometry = try #require(RuledGridDetector.detect(in: large))
        #expect(geometry.rowCount == 4)
        #expect(geometry.columnCount == 4)
    }

    @Test func infersOpenLeftTopRightEdgesWithoutLosingColumnsOrRows() throws {
        let image = Phase2TestImages.gridImage(
            width: 420, height: 300, rows: 4, columns: 4,
            style: .solid, includeTop: false, includeRight: false
        )
        let evidence = try #require(TablePixelEvidence.make(image))
        let lines = try #require(GridLineEvidence.extract(from: evidence))
        let boundaries = lines.inferredGridBoundaries()
        #expect(boundaries.openEdges.top)
        #expect(boundaries.openEdges.right)
        #expect(boundaries.horizontalPositions.count == 5)
        #expect(boundaries.verticalPositions.count == 5)
        let geometry = try #require(RuledGridDetector.detect(in: evidence))
        #expect(geometry.rowCount == 4)
        #expect(geometry.columnCount == 4)
    }

    @Test func cancellationCheckFailsClosed() throws {
        let evidence = try #require(
            TablePixelEvidence.make(
                Phase2TestImages.gridImage(width: 300, height: 220, rows: 2, columns: 2)
            )
        )
        #expect(GridLineEvidence.extract(from: evidence, cancellationCheck: { true }) == nil)
    }
    @Test func detectsLowContrastBlurredDarkDoubleGridWithoutCanvasArtifacts() throws {
        // Dark low-resolution screenshot: canvas frame, faint double ruling
        // strokes and subtle pixel variation across the cell fill.
        let width = 560
        let height = 400
        let rows = 5
        let columns = 5
        let margin = 24
        let canvas: Phase2RGB = (13, 20, 32)
        let lineColor: Phase2RGB = (42, 56, 80)
        let xs = (0...columns).map {
            margin + Int((Double(width - 2 * margin) * Double($0) / Double(columns)).rounded())
        }
        let ys = (0...rows).map {
            margin + Int((Double(height - 2 * margin) * Double($0) / Double(rows)).rounded())
        }
        let image = Phase2TestImages.makeImage(width: width, height: height) { pixels in
            for row in 0..<height {
                for column in 0..<width {
                    let n = (row + column) % 2
                    let base: Phase2RGB = (UInt8(24 + n), UInt8(36 + n), UInt8(56 + n))
                    pixels[row * width + column] = base
                }
            }
            for row in 0..<height {
                for column in 0..<width
                where row < 8 || row >= height - 8
                    || column < 8 || column >= width - 8
                {
                    pixels[row * width + column] = canvas
                }
            }
            for y in ys {
                for offset in [0, 4] {
                    Phase2TestImages.horizontal(
                        &pixels, width: width, y: y + offset,
                        xRange: xs[0]...(xs[columns] + 4), color: lineColor
                    )
                }
            }
            for x in xs {
                for offset in [0, 4] {
                    Phase2TestImages.vertical(
                        &pixels, width: width, x: x + offset,
                        yRange: ys[0]...(ys[rows] + 4), color: lineColor
                    )
                }
            }
        }
        let evidence = try #require(TablePixelEvidence.make(image))
        let lines = try #require(GridLineEvidence.extract(from: evidence))
        #expect(lines.horizontalLines.count == 6)
        #expect(lines.verticalLines.count == 6)
        #expect(lines.horizontalLines.allSatisfy { $0.lineType == .double })
        #expect(lines.verticalLines.allSatisfy { $0.lineType == .double })
        let geometry = RuledGridDetector.detect(in: evidence)
        #expect(geometry != nil)
        if let geometry {
            #expect(geometry.rowCount == rows)
            #expect(geometry.columnCount == columns)
        }
    }

    @Test func mergesBottomRowWhenInternalVerticalLinesAreMissing() throws {
        let width = 520
        let height = 340
        let rows = 4
        let columns = 4
        let margin = 24
        let background: Phase2RGB = (24, 36, 56)
        let lineColor: Phase2RGB = (90, 115, 150)
        let textColor: Phase2RGB = (230, 238, 248)
        let xs = (0...columns).map {
            margin + Int((Double(width - 2 * margin) * Double($0) / Double(columns)).rounded())
        }
        let ys = (0...rows).map {
            margin + Int((Double(height - 2 * margin) * Double($0) / Double(rows)).rounded())
        }
        let lastRowTop = ys[rows - 1]
        let image = Phase2TestImages.makeImage(
            width: width, height: height, background: background
        ) { pixels in
            for y in ys {
                for stroke in 0..<2 {
                    Phase2TestImages.horizontal(
                        &pixels, width: width, y: y + stroke * 3,
                        xRange: xs[0]...(xs[columns] - 3), color: lineColor
                    )
                }
            }
            for (index, x) in xs.enumerated() {
                let isOuter = index == 0 || index == columns
                let yEnd = isOuter ? ys[rows] - 3 : lastRowTop - 3
                for stroke in 0..<2 {
                    Phase2TestImages.vertical(
                        &pixels, width: width, x: x + stroke * 3,
                        yRange: ys[0]...yEnd, color: lineColor
                    )
                }
            }
            // Realistic text ink crossing the missing internal boundaries in
            // the merged bottom row must not recreate those boundaries.
            for boundaryIndex in 1..<columns {
                let x = xs[boundaryIndex]
                Phase2TestImages.fillRect(
                    &pixels, width: width, x: x - 18,
                    y: lastRowTop + 18, rectWidth: 36, rectHeight: 5,
                    color: textColor
                )
            }
        }
        let evidence = try #require(TablePixelEvidence.make(image))
        let lines = try #require(GridLineEvidence.extract(from: evidence))
        #expect(lines.horizontalLines.count == 5)
        #expect(lines.verticalLines.count == 5)
        let geometry = try #require(RuledGridDetector.detect(in: evidence))
        #expect(geometry.rowCount == rows)
        #expect(geometry.columnCount == columns)
        let merged = try #require(geometry.cells.first { $0.row == rows - 1 && $0.column == 0 })
        #expect(merged.rowSpan == 1)
        #expect(merged.colSpan == columns)
    }

}

struct Phase2RowColumnClustererTests {
    @Test func clustersWeightedLinePositionsWithAdaptiveTolerance() throws {
        let evidence = try #require(
            TablePixelEvidence.make(Phase2TestImages.makeImage(width: 800, height: 600))
        )
        let clusters = RowColumnClusterer.clusterLinePositions(
            [(0.10, 1.0), (0.104, 3.0), (0.50, 1.0), (0.90, 2.0)],
            tolerance: 0.01
        )
        #expect(clusters.count == 3)
        #expect(abs(clusters[0].center - 0.103) < 0.0005)
        #expect(clusters[0].weight == 4.0)
        #expect(clusters[1].center == 0.50)
        let normalized = RowColumnClusterer.clusterLinePositions(
            normalized: [0.10, 0.103, 0.5, 0.9], evidence: evidence
        )
        #expect(normalized.count == 3)
        #expect(normalized.allSatisfy { $0.source == .line })
    }

    @Test func projectsInkAndDetectsWhitespaceAndInkBands() throws {
        let image = Phase2TestImages.makeImage(width: 300, height: 240) { pixels in
            for y in 40..<60 {
                for x in 30..<270 where x % 3 == 0 {
                    pixels[y * 300 + x] = Phase2TestImages.black
                }
            }
            for y in 150..<170 {
                for x in 30..<270 where x % 3 == 0 {
                    pixels[y * 300 + x] = Phase2TestImages.black
                }
            }
        }
        let evidence = try #require(TablePixelEvidence.make(image))
        let projection = RowColumnClusterer.inkProjection(evidence: evidence, axis: .vertical)
        #expect(projection.count == 240)
        #expect(projection[50] > 0.2)
        #expect(projection[100] == 0)
        let inkBands = RowColumnClusterer.inkBands(evidence: evidence, axis: .vertical)
        #expect(inkBands.count == 2)
        let whitespace = RowColumnClusterer.whitespaceBands(evidence: evidence, axis: .vertical)
        #expect(whitespace.contains { $0.contains(0.42) })
        #expect(whitespace.contains { $0.contains(0.1) })
    }

    @Test func alignsOCRLinesIntoConsistentColumns() {
        let lines = Phase2TestImages.borderlessTableLines(rows: 4, columns: 4)
        let alignment = RowColumnClusterer.alignOCRLines(lines)
        #expect(alignment.rowCount == 4)
        #expect(alignment.columnCount == 4)
        #expect(alignment.repeatedColumnCount == 4)
        #expect(alignment.alignedRowCount == 4)
        #expect(alignment.maxColumnsInRow == 4)
        #expect(alignment.fillRatio == 1.0)
        #expect(!alignment.proseLike)
        #expect(!alignment.twoColumnProseLike)
        #expect(!alignment.sparseLayout)
        #expect(alignment.columnBoundaries.count == 5)
        #expect(alignment.rowBoundaries.count == 5)
    }

    @Test func combinesLinePositionsWithOCRFallbackAndWhitespace() throws {
        let lines = Phase2TestImages.borderlessTableLines(rows: 3, columns: 3)
        let image = Phase2TestImages.foregroundBlocksImage(rows: 3, columns: 3)
        let evidence = try #require(TablePixelEvidence.make(image))
        let fromLines = RowColumnClusterer.rowColumnBoundaries(
            linePositions: [0.1, 0.5, 0.9],
            evidence: evidence,
            ocrLines: lines,
            axis: .horizontal
        )
        #expect(fromLines.count == 3)
        #expect(fromLines.allSatisfy { $0.source == .line })
        let fromOCR = RowColumnClusterer.rowColumnBoundaries(
            linePositions: [],
            evidence: evidence,
            ocrLines: lines,
            axis: .horizontal
        )
        #expect(fromOCR.count == 2)
        #expect(fromOCR.allSatisfy { $0.source == .ocr })
        let fromWhitespace = RowColumnClusterer.rowColumnBoundaries(
            linePositions: [],
            evidence: evidence,
            ocrLines: [],
            axis: .vertical
        )
        #expect(!fromWhitespace.isEmpty)
        #expect(fromWhitespace.allSatisfy { $0.source == .whitespace })
    }
}
// swiftlint:enable function_parameter_count identifier_name large_tuple
