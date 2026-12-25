// swiftlint:disable identifier_name large_tuple
import CoreGraphics
import Foundation
import Testing

@testable import OCRCore

struct RuledGridDetectorTests {
    private typealias RGB = (r: UInt8, g: UInt8, b: UInt8)

    private let black: RGB = (0, 0, 0)
    private let white: RGB = (255, 255, 255)
    private let green: RGB = (30, 170, 60)

    private func makeImage(
        width: Int,
        height: Int,
        background: RGB? = nil,
        paint: (inout [RGB]) -> Void
    ) -> CGImage {
        var pixels = [RGB](repeating: background ?? white, count: width * height)
        paint(&pixels)
        let rgba = pixels.flatMap { [$0.r, $0.g, $0.b, UInt8(255)] }
        let data = Data(rgba) as CFData
        guard let provider = CGDataProvider(data: data),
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

    private func fill(
        _ pixels: inout [RGB],
        width: Int,
        x: Int,
        y: Int,
        color: RGB
    ) {
        pixels[y * width + x] = color
    }

    private func horizontal(
        _ pixels: inout [RGB],
        width: Int,
        y: Int,
        xRange: ClosedRange<Int>,
        color: RGB
    ) {
        for x in xRange {
            fill(&pixels, width: width, x: x, y: y, color: color)
        }
    }

    private func vertical(
        _ pixels: inout [RGB],
        width: Int,
        x: Int,
        yRange: ClosedRange<Int>,
        color: RGB
    ) {
        for y in yRange {
            fill(&pixels, width: width, x: x, y: y, color: color)
        }
    }

    /// 5x3 table with A1:A4 merged, an empty right cell highlighted with a
    /// green selection outline, and the bottom row running to the cropped edge.
    private func makeRuledTable() -> CGImage {
        makeImage(width: 300, height: 180) { pixels in
            horizontal(&pixels, width: 300, y: 0, xRange: 10...290, color: black)
            horizontal(&pixels, width: 300, y: 40, xRange: 70...290, color: black)
            horizontal(&pixels, width: 300, y: 75, xRange: 70...290, color: black)
            horizontal(&pixels, width: 300, y: 125, xRange: 70...140, color: black)
            horizontal(&pixels, width: 300, y: 125, xRange: 141...290, color: green)
            horizontal(&pixels, width: 300, y: 150, xRange: 10...140, color: black)
            horizontal(&pixels, width: 300, y: 150, xRange: 141...290, color: green)
            vertical(&pixels, width: 300, x: 10, yRange: 0...179, color: black)
            vertical(&pixels, width: 300, x: 70, yRange: 0...179, color: black)
            vertical(&pixels, width: 300, x: 140, yRange: 0...124, color: black)
            vertical(&pixels, width: 300, x: 140, yRange: 125...150, color: green)
            vertical(&pixels, width: 300, x: 141, yRange: 125...150, color: green)
            vertical(&pixels, width: 300, x: 140, yRange: 151...179, color: black)
            vertical(&pixels, width: 300, x: 290, yRange: 0...124, color: black)
            vertical(&pixels, width: 300, x: 290, yRange: 125...150, color: green)
            vertical(&pixels, width: 300, x: 290, yRange: 151...179, color: black)
        }
    }

    @Test func detectsGridMergedCellGreenHighlightAndCroppedBottom() throws {
        let geometry = try #require(RuledGridDetector.detect(in: makeRuledTable()))

        #expect(geometry.rowCount == 5)
        #expect(geometry.columnCount == 3)
        #expect(geometry.cells.count == 12)

        let merged = try #require(
            geometry.cells.first {
                $0.row == 0 && $0.column == 0
            }
        )
        #expect(merged.rowSpan == 4)
        #expect(merged.colSpan == 1)

        let greenCell = try #require(
            geometry.cells.first {
                $0.row == 3 && $0.column == 2 && $0.colSpan == 1 && $0.rowSpan == 1
            }
        )
        #expect(!greenCell.covers(row: 3, column: 1))
        #expect(geometry.cells.contains { $0.row == 4 && $0.column == 0 && $0.rowSpan == 1 })
        #expect(geometry.warnings.contains(.truncatedBottom))

        let xs = geometry.columnEdges.map { $0 * 300 }
        let ys = geometry.rowEdges.map { $0 * 180 }
        #expect(zip(xs, [10.0, 70.0, 140.0, 290.0]).allSatisfy { abs($0 - $1) <= 1.5 })
        #expect(zip(ys, [0.0, 40.0, 75.0, 125.0, 150.0, 180.0]).allSatisfy { abs($0 - $1) <= 1.5 })
    }

    @Test func returnsNilForBlankImageWithoutRulingLines() {
        let blank = makeImage(width: 300, height: 180) { _ in }
        #expect(RuledGridDetector.detect(in: blank) == nil)
    }

    @Test func detectsColoredAndLightGrayTextAsInk() throws {
        let blue: RGB = (40, 110, 230)
        let orange: RGB = (235, 120, 30)
        let lightGray: RGB = (195, 195, 195)
        let image = makeImage(width: 300, height: 180) { pixels in
            horizontal(&pixels, width: 300, y: 0, xRange: 10...290, color: black)
            horizontal(&pixels, width: 300, y: 40, xRange: 70...290, color: black)
            horizontal(&pixels, width: 300, y: 75, xRange: 70...290, color: black)
            horizontal(&pixels, width: 300, y: 125, xRange: 70...290, color: black)
            horizontal(&pixels, width: 300, y: 150, xRange: 70...290, color: black)
            horizontal(&pixels, width: 300, y: 179, xRange: 10...290, color: black)
            vertical(&pixels, width: 300, x: 10, yRange: 0...179, color: black)
            vertical(&pixels, width: 300, x: 70, yRange: 0...179, color: black)
            vertical(&pixels, width: 300, x: 140, yRange: 0...179, color: black)
            vertical(&pixels, width: 300, x: 290, yRange: 0...179, color: black)
            // Blue link text in cell (row 0, col 1).
            for y in 12..<20 {
                for x in 80..<95 { fill(&pixels, width: 300, x: x, y: y, color: blue) }
            }
            // Light gray note text in cell (row 1, col 1).
            for y in 50..<58 {
                for x in 80..<100 { fill(&pixels, width: 300, x: x, y: y, color: lightGray) }
            }
            // Orange value in cell (row 1, col 2).
            for y in 50..<58 {
                for x in 160..<180 { fill(&pixels, width: 300, x: x, y: y, color: orange) }
            }
        }
        let geometry = try #require(RuledGridDetector.detect(in: image))
        let blueCell = try #require(geometry.cells.first { $0.row == 0 && $0.column == 1 })
        let grayCell = try #require(geometry.cells.first { $0.row == 1 && $0.column == 1 })
        let orangeCell = try #require(geometry.cells.first { $0.row == 1 && $0.column == 2 })
        #expect(blueCell.hasInk)
        #expect(grayCell.hasInk)
        #expect(orangeCell.hasInk)
    }

    @Test func detectsRuledGridOnDarkBackground() throws {
        let background: RGB = (18, 24, 38)
        let line: RGB = (74, 96, 124)
        let image = makeImage(width: 220, height: 140, background: background) { pixels in
            horizontal(&pixels, width: 220, y: 10, xRange: 10...210, color: line)
            horizontal(&pixels, width: 220, y: 70, xRange: 10...210, color: line)
            horizontal(&pixels, width: 220, y: 130, xRange: 10...210, color: line)
            vertical(&pixels, width: 220, x: 10, yRange: 10...130, color: line)
            vertical(&pixels, width: 220, x: 110, yRange: 10...130, color: line)
            vertical(&pixels, width: 220, x: 210, yRange: 10...130, color: line)
        }
        let geometry = try #require(RuledGridDetector.detect(in: image))
        #expect(geometry.columnCount == 2)
        #expect(geometry.rowCount == 2)
        #expect(geometry.cells.count == 4)
    }

    @Test func blankDarkImageDoesNotFormGrid() {
        let image = makeImage(width: 220, height: 140, background: (18, 24, 38)) { _ in }
        #expect(RuledGridDetector.detect(in: image) == nil)
    }

    @Test func detectsLightGrayGridAndBlueSelectionStroke() throws {
        let gray: RGB = (205, 205, 210)
        let blue: RGB = (40, 110, 230)
        let image = makeImage(width: 220, height: 140) { pixels in
            horizontal(&pixels, width: 220, y: 10, xRange: 10...210, color: gray)
            horizontal(&pixels, width: 220, y: 70, xRange: 10...110, color: gray)
            horizontal(&pixels, width: 220, y: 70, xRange: 111...210, color: blue)
            horizontal(&pixels, width: 220, y: 130, xRange: 10...210, color: gray)
            vertical(&pixels, width: 220, x: 10, yRange: 10...130, color: gray)
            vertical(&pixels, width: 220, x: 110, yRange: 10...130, color: gray)
            vertical(&pixels, width: 220, x: 210, yRange: 10...130, color: blue)
        }
        let geometry = try #require(RuledGridDetector.detect(in: image))
        #expect(geometry.columnCount == 2)
        #expect(geometry.rowCount == 2)
        #expect(geometry.cells.count == 4)
    }
}
// swiftlint:enable identifier_name large_tuple
