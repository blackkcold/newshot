// swiftlint:disable cyclomatic_complexity function_body_length
import CoreGraphics
import Foundation

/// Pixel raster used by ruled-grid detection. Kept outside
/// `RuledGridDetector` so the detector type stays focused and within lint
/// size limits.
struct RuledGridRaster: Sendable {
    let width: Int
    let height: Int
    let border: [UInt8]
    let ink: [UInt8]
    let content: [UInt8]
    let sourceWidth: Int
    let sourceHeight: Int
    let backgroundLuminance: Double
    let localContrastMean: Double
    let localContrastP95: Double
    let localContrastHighRatio: Double
    let rawForegroundRatio: Double
    let flatFillRatio: Double

    private static let maxRasterDimension = 2400

    private struct Background {
        let red: Double
        let green: Double
        let blue: Double

        var luminance: Double {
            (0.299 * red + 0.587 * green + 0.114 * blue) / 255.0
        }
    }

    private struct ContrastSummary {
        let mean: Double
        let p95: Double
        let highRatio: Double
    }

    private struct Classification {
        let border: [UInt8]
        let ink: [UInt8]
        let content: [UInt8]
        let rawForegroundRatio: Double
        let flatFillRatio: Double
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
        let background = view.estimateBackground()
        let classified = view.classify(background: background)
        let contrast = view.contrastSummary()
        return RuledGridRaster(
            width: width,
            height: height,
            border: classified.border,
            ink: classified.ink,
            content: classified.content,
            sourceWidth: sourceWidth,
            sourceHeight: sourceHeight,
            backgroundLuminance: background.luminance,
            localContrastMean: contrast.mean,
            localContrastP95: contrast.p95,
            localContrastHighRatio: contrast.highRatio,
            rawForegroundRatio: classified.rawForegroundRatio,
            flatFillRatio: classified.flatFillRatio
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

        private func colorDistance(_ red: Int, _ green: Int, _ blue: Int, to other: Int) -> Int {
            abs(red - Int(bytes[other]))
                + abs(green - Int(bytes[other + 1]))
                + abs(blue - Int(bytes[other + 2]))
        }

        /// Marks pixels that belong to a large uniform region (tinted header
        /// or alternating row fills). Unlike a fixed-radius probe, this uses
        /// both axis-aligned same-colour run lengths so a thick ruling line
        /// (long in one axis, thin in the other) is never mistaken for fill
        /// while fill pixels next to lines/text are still removed.
        private func flatFillMask(background: Background, tolerance: Int) -> [UInt8] {
            let maxDimension = max(width, height)
            let threshold = max(9, Int((0.015 * Double(maxDimension)).rounded()))
            var horizontalRun = [UInt16](repeating: 0, count: width * height)
            var softTransitions = 0
            var totalTransitions = 0
            for row in 0..<height {
                let rowBase = row * width
                let byteBase = row * bytesPerRow
                var start = 0
                if width > 1 {
                    for column in 1..<width {
                        let offset = byteBase + column * 4
                        let previous = offset - 4
                        let red = Int(bytes[offset])
                        let green = Int(bytes[offset + 1])
                        let blue = Int(bytes[offset + 2])
                        let delta =
                            abs(red - Int(bytes[previous]))
                            + abs(green - Int(bytes[previous + 1]))
                            + abs(blue - Int(bytes[previous + 2]))
                        totalTransitions += 1
                        if delta > 0, delta <= 20 { softTransitions += 1 }
                        if delta > tolerance {
                            let length = UInt16(column - start)
                            for index in start..<column {
                                horizontalRun[rowBase + index] = length
                            }
                            start = column
                        }
                    }
                }
                let tail = UInt16(width - start)
                for index in start..<width {
                    horizontalRun[rowBase + index] = tail
                }
            }
            var flat = [UInt8](repeating: 0, count: width * height)
            for column in 0..<width {
                var start = 0
                func markRun(_ from: Int, _ endRow: Int) {
                    guard endRow - from > threshold else { return }
                    for row in from..<endRow where Int(horizontalRun[row * width + column]) > threshold {
                        flat[row * width + column] = 1
                    }
                }
                if height > 1 {
                    for row in 1..<height {
                        let offset = row * bytesPerRow + column * 4
                        let previous = offset - bytesPerRow
                        let red = Int(bytes[offset])
                        let green = Int(bytes[offset + 1])
                        let blue = Int(bytes[offset + 2])
                        let delta =
                            abs(red - Int(bytes[previous]))
                            + abs(green - Int(bytes[previous + 1]))
                            + abs(blue - Int(bytes[previous + 2]))
                        totalTransitions += 1
                        if delta > 0, delta <= 20 { softTransitions += 1 }
                        if delta > tolerance {
                            markRun(start, row)
                            start = row
                        }
                    }
                }
                markRun(start, height)
            }
            let backgroundLuma =
                0.299 * background.red + 0.587 * background.green + 0.114 * background.blue
            let darkTheme = backgroundLuma < 127.5
            let shadowRun = max(4, threshold / 3)
            let softFractionValue =
                totalTransitions > 0 ? Double(softTransitions) / Double(totalTransitions) : 0
            let blurredInput = softFractionValue > 0.08
            let darkFillThreshold: Double = blurredInput ? 50.0 : 64.0
            let edgeMarginX = max(4, Int((0.02 * Double(width)).rounded()))
            let edgeMarginY = max(4, Int((0.02 * Double(height)).rounded()))
            for row in 0..<height {
                let rowBase = row * width
                let byteBase = row * bytesPerRow
                for column in 0..<width where flat[rowBase + column] == 0 {
                    let index = rowBase + column
                    let run = Int(horizontalRun[index])
                    let offset = byteBase + column * 4
                    let red = Int(bytes[offset])
                    let green = Int(bytes[offset + 1])
                    let blue = Int(bytes[offset + 2])
                    let distance =
                        abs(Double(red) - background.red)
                        + abs(Double(green) - background.green)
                        + abs(Double(blue) - background.blue)
                    if darkTheme {
                        let pixelLuma =
                            0.299 * Double(red) + 0.587 * Double(green)
                            + 0.114 * Double(blue)
                        let nearEdge =
                            column < edgeMarginX || column >= width - edgeMarginX
                            || row < edgeMarginY || row >= height - edgeMarginY
                        if pixelLuma < backgroundLuma - 4.0, run > shadowRun || nearEdge {
                            flat[index] = 1
                        } else if run > threshold, distance < darkFillThreshold {
                            // Tinted fill strips brighter than the background
                            // are cell-width runs; low-resolution ruling
                            // strokes span the full table width and stay.
                            flat[index] = 1
                        }
                    } else if run > threshold, distance < 64.0 {
                        flat[index] = 1
                    }
                }
            }
            return flat
        }

        func classify(background: Background) -> Classification {
            let flat = flatFillMask(background: background, tolerance: 20)
            var border = [UInt8](repeating: 0, count: width * height)
            var ink = [UInt8](repeating: 0, count: width * height)
            var content = [UInt8](repeating: 0, count: width * height)
            var rawForeground = 0
            var flatFill = 0
            for row in 0..<height {
                let rowBase = row * width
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
                    let isFlat = flat[rowBase + column] != 0
                    if inkCandidate { rawForeground += 1 }
                    if inkCandidate && isFlat { flatFill += 1 }
                    border[rowBase + column] = borderCandidate && !isFlat ? 1 : 0
                    ink[rowBase + column] = inkCandidate && !isFlat ? 1 : 0
                    content[rowBase + column] = delta >= 96.0 && !isFlat ? 1 : 0
                }
            }
            let total = max(1, width * height)
            return Classification(
                border: border,
                ink: ink,
                content: content,
                rawForegroundRatio: Double(rawForeground) / Double(total),
                flatFillRatio: Double(flatFill) / Double(total)
            )
        }

        func contrastSummary() -> ContrastSummary {
            var histogram = [Int](repeating: 0, count: 256)
            var total = 0
            var sum = 0
            for row in 0..<height {
                let nextRow = min(height - 1, row + 1)
                for column in 0..<width {
                    let offset = row * bytesPerRow + column * 4
                    let luminance =
                        (299 * Int(bytes[offset])
                            + 587 * Int(bytes[offset + 1])
                            + 114 * Int(bytes[offset + 2])) / 1000
                    let rightColumn = min(width - 1, column + 1)
                    let rightOffset = row * bytesPerRow + rightColumn * 4
                    let rightLuminance =
                        (299 * Int(bytes[rightOffset])
                            + 587 * Int(bytes[rightOffset + 1])
                            + 114 * Int(bytes[rightOffset + 2])) / 1000
                    let downOffset = nextRow * bytesPerRow + column * 4
                    let downLuminance =
                        (299 * Int(bytes[downOffset])
                            + 587 * Int(bytes[downOffset + 1])
                            + 114 * Int(bytes[downOffset + 2])) / 1000
                    let gradient = min(
                        255, abs(luminance - rightLuminance) + abs(luminance - downLuminance))
                    histogram[gradient] += 1
                    sum += gradient
                    total += 1
                }
            }
            let denominator = max(1, total)
            let mean = Double(sum) / Double(denominator) / 255.0
            let target = Int((Double(denominator) * 0.95).rounded(.up))
            var cumulative = 0
            var p95Bucket = 0
            for bucket in 0..<256 {
                cumulative += histogram[bucket]
                if cumulative >= target {
                    p95Bucket = bucket
                    break
                }
            }
            var high = 0
            for bucket in 16..<256 { high += histogram[bucket] }
            return ContrastSummary(
                mean: mean,
                p95: Double(p95Bucket) / 255.0,
                highRatio: Double(high) / Double(denominator)
            )
        }
    }
}
// swiftlint:enable cyclomatic_complexity function_body_length
