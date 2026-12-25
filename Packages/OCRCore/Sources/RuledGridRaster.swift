import CoreGraphics
import Foundation

/// Pixel raster used by ruled-grid detection. Kept outside
/// `RuledGridDetector` so the detector type stays focused and within lint
/// size limits.
struct RuledGridRaster {
    let width: Int
    let height: Int
    let border: [UInt8]
    let ink: [UInt8]

    private static let maxRasterDimension = 2400

    private struct Background {
        let red: Double
        let green: Double
        let blue: Double
    }

    private struct Classification {
        let border: [UInt8]
        let ink: [UInt8]
    }

    static func make(_ image: CGImage) -> RuledGridRaster? {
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
        let view = PixelView(
            bytes: pointer.assumingMemoryBound(to: UInt8.self),
            width: width,
            height: height,
            bytesPerRow: bytesPerRow
        )
        let classified = view.classify(background: view.estimateBackground())
        return RuledGridRaster(
            width: width,
            height: height,
            border: classified.border,
            ink: classified.ink
        )
    }

    private struct PixelView {
        let bytes: UnsafePointer<UInt8>
        let width: Int
        let height: Int
        let bytesPerRow: Int

        /// Estimate the dominant (background) colour instead of assuming a
        /// white canvas. Absolute luminance thresholds would mark every pixel
        /// of a dark theme as either border or ink and miss the actual grid.
        func estimateBackground() -> Background {
            var counts = [Int](repeating: 0, count: 4096)
            var redSum = [Int](repeating: 0, count: 4096)
            var greenSum = [Int](repeating: 0, count: 4096)
            var blueSum = [Int](repeating: 0, count: 4096)
            for row in 0..<height {
                for column in 0..<width {
                    let offset = row * bytesPerRow + column * 4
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
            return Background(
                red: Double(redSum[backgroundBucket]) / backgroundCount,
                green: Double(greenSum[backgroundBucket]) / backgroundCount,
                blue: Double(blueSum[backgroundBucket]) / backgroundCount
            )
        }

        func classify(background: Background) -> Classification {
            var border = [UInt8](repeating: 0, count: width * height)
            var ink = [UInt8](repeating: 0, count: width * height)
            for row in 0..<height {
                for column in 0..<width {
                    let offset = row * bytesPerRow + column * 4
                    let red = Int(bytes[offset])
                    let green = Int(bytes[offset + 1])
                    let blue = Int(bytes[offset + 2])
                    let delta =
                        abs(Double(red) - background.red)
                        + abs(Double(green) - background.green)
                        + abs(Double(blue) - background.blue)
                    // Relative contrast preserves light-theme behaviour while
                    // supporting dark themes and colour-tinted grid strokes.
                    let borderCandidate = delta >= 48.0
                    let inkCandidate = delta >= 20.0
                    let borderFlat = borderCandidate && isFlatFill(column: column, row: row, radius: 4)
                    let inkFlat = inkCandidate && isFlatFill(column: column, row: row, radius: 2)
                    border[row * width + column] = borderCandidate && !borderFlat ? 1 : 0
                    ink[row * width + column] = inkCandidate && !inkFlat ? 1 : 0
                }
            }
            return Classification(border: border, ink: ink)
        }

        /// Tinted header/alternating row fills differ from the canvas
        /// background but are large flat rectangles, not ruling lines or text
        /// ink. Their interior is uniform in both axes; a thin rule or glyph
        /// stroke has a different pixel nearby in at least one axis.
        func isFlatFill(column: Int, row: Int, radius: Int) -> Bool {
            let offset = row * bytesPerRow + column * 4
            let red = Int(bytes[offset])
            let green = Int(bytes[offset + 1])
            let blue = Int(bytes[offset + 2])
            func sameColor(_ otherOffset: Int, tolerance: Int) -> Bool {
                abs(red - Int(bytes[otherOffset]))
                    + abs(green - Int(bytes[otherOffset + 1]))
                    + abs(blue - Int(bytes[otherOffset + 2])) <= tolerance
            }
            let xLow = max(0, column - radius)
            let xHigh = min(width - 1, column + radius)
            let yLow = max(0, row - radius)
            let yHigh = min(height - 1, row + radius)
            return sameColor(yLow * bytesPerRow + column * 4, tolerance: 24)
                && sameColor(yHigh * bytesPerRow + column * 4, tolerance: 24)
                && sameColor(row * bytesPerRow + xLow * 4, tolerance: 24)
                && sameColor(row * bytesPerRow + xHigh * 4, tolerance: 24)
        }
    }
}
