// swiftlint:disable identifier_name large_tuple
import CoreGraphics
import Foundation

/// Summary of foreground ink in the rasterized image.
///
/// `borderRemovedForegroundRatio` excludes an outer margin band so a dark
/// capture frame or window chrome is not mistaken for table content.
struct InkStats: Sendable, Equatable {
    let foregroundRatio: Double
    let strongForegroundRatio: Double
    let rawForegroundRatio: Double
    let flatFillRatio: Double
    let borderRemovedForegroundRatio: Double
    let outerMarginFraction: Double
    let localContrastMean: Double
    let localContrastP95: Double
    let localContrastHighRatio: Double
    let backgroundLuminance: Double
    let isDarkBackground: Bool

    var hasForeground: Bool {
        foregroundRatio >= 0.0002 || rawForegroundRatio >= 0.0005
    }

    var isEmpty: Bool { !hasForeground }
}

/// Local ink statistics for a normalized rectangle.
struct LocalInkStats: Sendable, Equatable {
    let pixelCount: Int
    let inkPixels: Int
    let borderPixels: Int
    let inkRatio: Double
    let hasInk: Bool
}

/// Foreground ink map shared by structure detection and later text tasks.
///
/// Coordinates use the same normalized top-left convention as
/// `TableStructureCell.rect`. When the source image exceeds the raster budget
/// the raster is scaled down; the mapping helpers keep source, raster and
/// normalized coordinates aligned.
struct ForegroundInkMap: Sendable {
    let width: Int
    let height: Int
    let sourceWidth: Int
    let sourceHeight: Int
    let scaleX: Double
    let scaleY: Double
    let ink: [UInt8]
    let border: [UInt8]
    let stats: InkStats

    func rasterPoint(forNormalized point: CGPoint) -> CGPoint {
        CGPoint(x: point.x * CGFloat(width), y: point.y * CGFloat(height))
    }

    func normalizedPoint(forRaster point: CGPoint) -> CGPoint {
        CGPoint(x: point.x / CGFloat(max(1, width)), y: point.y / CGFloat(max(1, height)))
    }

    func rasterRect(forNormalized rect: CGRect) -> CGRect {
        CGRect(
            x: rect.minX * CGFloat(width),
            y: rect.minY * CGFloat(height),
            width: rect.width * CGFloat(width),
            height: rect.height * CGFloat(height)
        )
    }

    func normalizedRect(forRaster rect: CGRect) -> CGRect {
        CGRect(
            x: rect.minX / CGFloat(max(1, width)),
            y: rect.minY / CGFloat(max(1, height)),
            width: rect.width / CGFloat(max(1, width)),
            height: rect.height / CGFloat(max(1, height))
        )
    }

    func sourceRect(forRaster rect: CGRect) -> CGRect {
        let sx = scaleX > 0 ? 1.0 / scaleX : 1.0
        let sy = scaleY > 0 ? 1.0 / scaleY : 1.0
        return CGRect(
            x: rect.minX * sx,
            y: rect.minY * sy,
            width: rect.width * sx,
            height: rect.height * sy
        )
    }

    func sourceRect(forNormalized rect: CGRect) -> CGRect {
        CGRect(
            x: rect.minX * CGFloat(sourceWidth),
            y: rect.minY * CGFloat(sourceHeight),
            width: rect.width * CGFloat(sourceWidth),
            height: rect.height * CGFloat(sourceHeight)
        )
    }

    func sourcePoint(forNormalized point: CGPoint) -> CGPoint {
        CGPoint(x: point.x * CGFloat(sourceWidth), y: point.y * CGFloat(sourceHeight))
    }

    private func pixelBounds(
        forNormalized rect: CGRect,
        insetFraction: Double = 0
    ) -> (x0: Int, y0: Int, x1: Int, y1: Int) {
        let rasterRect = rasterRect(forNormalized: rect)
        let insetX = rasterRect.width * CGFloat(insetFraction)
        let insetY = rasterRect.height * CGFloat(insetFraction)
        let minX = rasterRect.minX + insetX
        let maxX = rasterRect.maxX - insetX
        let minY = rasterRect.minY + insetY
        let maxY = rasterRect.maxY - insetY
        let x0 = max(0, min(width, Int(minX.rounded())))
        let x1 = max(x0, min(width, Int(maxX.rounded())))
        let y0 = max(0, min(height, Int(minY.rounded())))
        let y1 = max(y0, min(height, Int(maxY.rounded())))
        return (x0, y0, x1, y1)
    }

    func inkCount(inNormalized rect: CGRect, insetFraction: Double = 0) -> Int {
        let bounds = pixelBounds(forNormalized: rect, insetFraction: insetFraction)
        guard bounds.x1 > bounds.x0, bounds.y1 > bounds.y0 else { return 0 }
        var count = 0
        for row in bounds.y0..<bounds.y1 {
            let base = row * width
            for column in bounds.x0..<bounds.x1 where ink[base + column] != 0 {
                count += 1
            }
        }
        return count
    }

    func inkRatio(inNormalized rect: CGRect, insetFraction: Double = 0) -> Double {
        let bounds = pixelBounds(forNormalized: rect, insetFraction: insetFraction)
        let area = (bounds.x1 - bounds.x0) * (bounds.y1 - bounds.y0)
        guard area > 0 else { return 0 }
        return Double(inkCount(inNormalized: rect, insetFraction: insetFraction)) / Double(area)
    }

    func hasInk(inNormalized rect: CGRect, minimumPixels: Int = 1) -> Bool {
        inkCount(inNormalized: rect) >= max(1, minimumPixels)
    }

    func localStats(inNormalized rect: CGRect) -> LocalInkStats {
        let bounds = pixelBounds(forNormalized: rect)
        let area = max(0, (bounds.x1 - bounds.x0) * (bounds.y1 - bounds.y0))
        guard area > 0 else {
            return LocalInkStats(
                pixelCount: 0, inkPixels: 0, borderPixels: 0, inkRatio: 0, hasInk: false)
        }
        var inkPixels = 0
        var borderPixels = 0
        for row in bounds.y0..<bounds.y1 {
            let base = row * width
            for column in bounds.x0..<bounds.x1 {
                if ink[base + column] != 0 { inkPixels += 1 }
                if border[base + column] != 0 { borderPixels += 1 }
            }
        }
        return LocalInkStats(
            pixelCount: area,
            inkPixels: inkPixels,
            borderPixels: borderPixels,
            inkRatio: Double(inkPixels) / Double(area),
            hasInk: inkPixels > 0
        )
    }
}

/// One-time pixel evidence built from a screenshot.
struct TablePixelEvidence: Sendable {
    let raster: RuledGridRaster
    let inkMap: ForegroundInkMap
    let stats: InkStats
    let sourceWidth: Int
    let sourceHeight: Int
    let rasterScaleX: Double
    let rasterScaleY: Double

    var width: Int { raster.width }
    var height: Int { raster.height }

    static let defaultOuterMarginFraction = 0.04

    static func make(_ image: CGImage) -> TablePixelEvidence? {
        guard let raster = RuledGridRaster.make(image) else { return nil }
        return make(
            raster: raster,
            sourceWidth: image.width,
            sourceHeight: image.height
        )
    }

    static func make(
        raster: RuledGridRaster,
        sourceWidth: Int,
        sourceHeight: Int
    ) -> TablePixelEvidence {
        let width = raster.width
        let height = raster.height
        let total = max(1, width * height)
        var inkCount = 0
        var borderCount = 0
        for index in 0..<total {
            if raster.ink[index] != 0 { inkCount += 1 }
            if raster.border[index] != 0 { borderCount += 1 }
        }
        let margin = defaultOuterMarginFraction
        let marginX = Int((Double(width) * margin).rounded())
        let marginY = Int((Double(height) * margin).rounded())
        let x0 = min(width, max(0, marginX))
        let x1 = max(x0, width - marginX)
        let y0 = min(height, max(0, marginY))
        let y1 = max(y0, height - marginY)
        var interiorInk = 0
        if x1 > x0, y1 > y0 {
            for row in y0..<y1 {
                let base = row * width
                for column in x0..<x1 where raster.ink[base + column] != 0 {
                    interiorInk += 1
                }
            }
        }
        let interiorArea = max(1, (x1 - x0) * (y1 - y0))
        let stats = InkStats(
            foregroundRatio: Double(inkCount) / Double(total),
            strongForegroundRatio: Double(borderCount) / Double(total),
            rawForegroundRatio: raster.rawForegroundRatio,
            flatFillRatio: raster.flatFillRatio,
            borderRemovedForegroundRatio: Double(interiorInk) / Double(interiorArea),
            outerMarginFraction: margin,
            localContrastMean: raster.localContrastMean,
            localContrastP95: raster.localContrastP95,
            localContrastHighRatio: raster.localContrastHighRatio,
            backgroundLuminance: raster.backgroundLuminance,
            isDarkBackground: raster.backgroundLuminance < 0.5
        )
        let scaleX = Double(width) / Double(max(1, sourceWidth))
        let scaleY = Double(height) / Double(max(1, sourceHeight))
        let inkMap = ForegroundInkMap(
            width: width,
            height: height,
            sourceWidth: max(1, sourceWidth),
            sourceHeight: max(1, sourceHeight),
            scaleX: scaleX,
            scaleY: scaleY,
            ink: raster.ink,
            border: raster.border,
            stats: stats
        )
        return TablePixelEvidence(
            raster: raster,
            inkMap: inkMap,
            stats: stats,
            sourceWidth: max(1, sourceWidth),
            sourceHeight: max(1, sourceHeight),
            rasterScaleX: scaleX,
            rasterScaleY: scaleY
        )
    }

    func rasterPoint(forNormalized point: CGPoint) -> CGPoint {
        inkMap.rasterPoint(forNormalized: point)
    }

    func normalizedRect(forRasterRect rect: CGRect) -> CGRect {
        inkMap.normalizedRect(forRaster: rect)
    }

    func rasterRect(forNormalizedRect rect: CGRect) -> CGRect {
        inkMap.rasterRect(forNormalized: rect)
    }

    func sourceRect(forNormalizedRect rect: CGRect) -> CGRect {
        inkMap.sourceRect(forNormalized: rect)
    }

    func inkCount(inNormalizedRect rect: CGRect, insetFraction: Double = 0) -> Int {
        inkMap.inkCount(inNormalized: rect, insetFraction: insetFraction)
    }

    func inkRatio(inNormalizedRect rect: CGRect, insetFraction: Double = 0) -> Double {
        inkMap.inkRatio(inNormalized: rect, insetFraction: insetFraction)
    }

    func hasInk(inNormalizedRect rect: CGRect, minimumPixels: Int = 1) -> Bool {
        inkMap.hasInk(inNormalized: rect, minimumPixels: minimumPixels)
    }

    func localStats(inNormalizedRect rect: CGRect) -> LocalInkStats {
        inkMap.localStats(inNormalized: rect)
    }

    /// Foreground ratio after excluding an arbitrary outer margin band;
    /// exposed for callers that need a different frame width than the default.
    func deBorderedForegroundRatio(marginFraction: Double) -> Double {
        let width = self.width
        let height = self.height
        let marginX = Int((Double(width) * marginFraction).rounded())
        let marginY = Int((Double(height) * marginFraction).rounded())
        let x0 = min(width, max(0, marginX))
        let x1 = max(x0, width - marginX)
        let y0 = min(height, max(0, marginY))
        let y1 = max(y0, height - marginY)
        guard x1 > x0, y1 > y0 else { return 0 }
        var ink = 0
        for row in y0..<y1 {
            let base = row * width
            for column in x0..<x1 where raster.ink[base + column] != 0 {
                ink += 1
            }
        }
        return Double(ink) / Double((x1 - x0) * (y1 - y0))
    }

    /// Returns a copy of the ink map with the outer margin band zeroed out.
    func deBorderedInkMap(marginFraction: Double = TablePixelEvidence.defaultOuterMarginFraction)
        -> [UInt8]
    {
        var result = raster.ink
        let width = self.width
        let height = self.height
        let marginX = Int((Double(width) * marginFraction).rounded())
        let marginY = Int((Double(height) * marginFraction).rounded())
        if marginY > 0 {
            for row in 0..<min(height, marginY) {
                for column in 0..<width { result[row * width + column] = 0 }
            }
            for row in max(0, height - marginY)..<height {
                for column in 0..<width { result[row * width + column] = 0 }
            }
        }
        if marginX > 0 {
            for row in 0..<height {
                let base = row * width
                for column in 0..<min(width, marginX) { result[base + column] = 0 }
                for column in max(0, width - marginX)..<width { result[base + column] = 0 }
            }
        }
        return result
    }
}
// swiftlint:enable identifier_name large_tuple
