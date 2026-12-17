import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// 冻结副本的像素工具。
///
/// 只处理已经裁好、已经过遮罩的单张 `CGImage`：不读屏幕、不写磁盘、不碰截图架
/// 的编码缓存，也不保留原始屏幕帧。`PartBitmap` 的坐标一律是「左上角原点、
/// y 向下」，与 SwiftUI 叠加层一致；CoreGraphics 位图缓冲本身自下而上，读入时翻转。
enum PartPixels {
    /// 等比缩放系数；`maxDimension` 是最大边长，不向上放大。
    static func scaleFactor(for size: CGSize, maxDimension: Int) -> CGFloat {
        let longest = max(size.width, size.height)
        guard longest > 0, maxDimension > 0 else { return 1 }
        return min(1, CGFloat(maxDimension) / longest)
    }

    /// 缩到最长边不超过 `maxDimension` 的 sRGB 副本；已经够小就返回原图。
    static func downscaled(_ image: CGImage, maxDimension: Int) -> CGImage? {
        let size = CGSize(width: image.width, height: image.height)
        let scale = scaleFactor(for: size, maxDimension: maxDimension)
        let width = max(1, Int((size.width * scale).rounded()))
        let height = max(1, Int((size.height * scale).rounded()))
        guard width != image.width || height != image.height else { return image }
        return makeImage(width: width, height: height) { context in
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    /// 灰度位图，用于层级和贴边候选的几何分析。
    static func grayBitmap(_ image: CGImage, maxDimension: Int) -> PartBitmap? {
        let size = CGSize(width: image.width, height: image.height)
        let scale = scaleFactor(for: size, maxDimension: maxDimension)
        let width = max(1, Int((size.width * scale).rounded()))
        let height = max(1, Int((size.height * scale).rounded()))
        var raw = [UInt8](repeating: 0, count: width * height)
        let space = CGColorSpace(name: CGColorSpace.linearGray) ?? CGColorSpaceCreateDeviceGray()
        let drawn: Bool = raw.withUnsafeMutableBytes { buffer -> Bool in
            guard
                let context = CGContext(
                    data: buffer.baseAddress,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width,
                    space: space,
                    bitmapInfo: CGImageAlphaInfo.none.rawValue
                )
            else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        return PartBitmap(width: width, height: height, topDownPixels: flippedRows(raw, width: width, height: height))
    }

    /// 新建透明 sRGB 画布并绘制。
    static func makeImage(width: Int, height: Int, draw: (CGContext) -> Void) -> CGImage? {
        guard width > 0, height > 0,
            let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else { return nil }
        context.interpolationQuality = .high
        draw(context)
        return context.makeImage()
    }

    /// 由 8 位灰度值（首行即图像顶部）生成灰度 `CGImage`，用作裁剪蒙版。
    static func grayImage(width: Int, height: Int, values: [UInt8]) -> CGImage? {
        guard width > 0, height > 0, values.count >= width * height else { return nil }
        let data = Data(values.prefix(width * height))
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 8,
            bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }

    /// 由自下而上的灰度缓冲生成图像。
    ///
    /// `CGContext` 的位图内存自下而上；需要把渲染结果再当成图像用（例如蒙版）时，
    /// 必须先翻转成自上而下，否则蒙版会相对原图上下颠倒。
    static func grayImage(width: Int, height: Int, bottomUpValues: [UInt8]) -> CGImage? {
        grayImage(
            width: width,
            height: height,
            values: flippedRows(bottomUpValues, width: width, height: height)
        )
    }

    /// 透明 PNG。交付时才编码，编码结果只交给用户明确选择的出口。
    static func pngData(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard
            let destination = CGImageDestinationCreateWithData(
                data,
                UTType.png.identifier as CFString,
                1,
                nil
            )
        else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    /// 读取分割蒙版像素。Vision 的蒙版首行对应图像顶部（自上而下）。
    static func maskBuffer(_ buffer: CVPixelBuffer) -> PartMaskBuffer? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        guard width > 0, height > 0 else { return nil }
        var values = [UInt8](repeating: 0, count: width * height)
        switch CVPixelBufferGetPixelFormatType(buffer) {
        case kCVPixelFormatType_OneComponent32Float:
            for rowIndex in 0..<height {
                let source = base.advanced(by: rowIndex * rowBytes)
                    .assumingMemoryBound(to: Float.self)
                for columnIndex in 0..<width {
                    let scaled = (source[columnIndex] * 255).rounded()
                    values[rowIndex * width + columnIndex] = UInt8(clamping: Int(scaled))
                }
            }
        case kCVPixelFormatType_OneComponent8:
            for rowIndex in 0..<height {
                let source = base.advanced(by: rowIndex * rowBytes)
                    .assumingMemoryBound(to: UInt8.self)
                for columnIndex in 0..<width {
                    values[rowIndex * width + columnIndex] = source[columnIndex]
                }
            }
        default:
            return nil
        }
        return PartMaskBuffer(width: width, height: height, values: values)
    }

    /// CoreGraphics 位图缓冲自下而上；统一翻转成自上而下，避免两套坐标混用。
    private static func flippedRows(_ pixels: [UInt8], width: Int, height: Int) -> [UInt8] {
        guard width > 0, height > 0, pixels.count >= width * height else { return pixels }
        var flipped = [UInt8](repeating: 0, count: width * height)
        for rowIndex in 0..<height {
            let source = (height - 1 - rowIndex) * width
            let target = rowIndex * width
            flipped.replaceSubrange(target..<(target + width), with: pixels[source..<(source + width)])
        }
        return flipped
    }
}

/// 8 位灰度位图，首行即图像顶部。
struct PartBitmap: Sendable, Equatable {
    let width: Int
    let height: Int
    let pixels: [UInt8]

    init(width: Int, height: Int, topDownPixels: [UInt8]) {
        self.width = width
        self.height = height
        self.pixels = topDownPixels
    }

    /// 越界读取返回 0，调用方不必自己夹边界。
    func value(column: Int, row: Int) -> Int {
        guard column >= 0, column < width, row >= 0, row < height else { return 0 }
        return Int(pixels[row * width + column])
    }

    /// 归一化矩形到像素矩形（不夹边界，由调用方决定）。
    func pixelRect(for normalized: CGRect) -> CGRect {
        CGRect(
            x: normalized.minX * CGFloat(width),
            y: normalized.minY * CGFloat(height),
            width: normalized.width * CGFloat(width),
            height: normalized.height * CGFloat(height)
        )
    }

    /// 像素矩形到归一化矩形。
    func normalizedRect(for pixel: CGRect) -> CGRect {
        guard width > 0, height > 0 else { return .zero }
        return CGRect(
            x: pixel.minX / CGFloat(width),
            y: pixel.minY / CGFloat(height),
            width: pixel.width / CGFloat(width),
            height: pixel.height / CGFloat(height)
        )
    }
}

/// 分割蒙版：0 表示背景，255 表示完全属于该对象。
struct PartMaskBuffer: Sendable, Equatable {
    let width: Int
    let height: Int
    let values: [UInt8]

    /// 归一化坐标（左上角原点）处的覆盖度。
    func coverage(at normalized: CGPoint) -> UInt8 {
        guard width > 0, height > 0 else { return 0 }
        let column = Int((normalized.x * CGFloat(width)).rounded(.down))
        let row = Int((normalized.y * CGFloat(height)).rounded(.down))
        guard column >= 0, column < width, row >= 0, row < height else { return 0 }
        return values[row * width + column]
    }

    /// 覆盖度超过一半的像素占全部像素的比例，用来判断对象是否薄得没有意义。
    var solidRatio: Double {
        guard !values.isEmpty else { return 0 }
        let solid = values.reduce(into: 0) { count, value in
            if value > 127 { count += 1 }
        }
        return Double(solid) / Double(values.count)
    }
}
