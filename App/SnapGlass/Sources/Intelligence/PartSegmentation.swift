import CoreGraphics
import CoreVideo
import Foundation
import Vision

/// 主体分割能力。
///
/// macOS 14 起用系统前景实例蒙版；更早的系统直接返回不可用，绝不用带背景的图
/// 冒充主体。`makeSegmenter` 在超过 16 Mpx 时也返回 `nil`，让调用方改用手动裁取，
/// 而不是悄悄降清晰度再冒充原件。
enum PartSegmentation {
    /// 单项解码上限：超过它不分割，也不降采样后冒充原件。
    static let maxPixels = 16_000_000

    static var isSupported: Bool {
        if #available(macOS 14.0, *) { return true }
        return false
    }

    /// 为这张冻结副本建立分割器；`nil` 表示本机或本图不支持。
    static func makeSegmenter(for image: CGImage) -> (any PartSubjectSegmenting)? {
        guard image.width * image.height <= maxPixels else { return nil }
        if #available(macOS 14.0, *) {
            return PartSubjectSegmenter(image: image)
        }
        return nil
    }
}

/// 主体分割失败的原因。文案由界面按键取，模型层不带本地化字符串。
enum PartSubjectError: Error, Equatable, Sendable {
    /// 本机没有可用的前景分割。
    case unsupported
    /// 图像超过 16 Mpx。
    case imageTooLarge
    /// 没有找到主体。
    case noSubject
    /// 蒙版生成失败（选中集合为空或实例已失效）。
    case masksUnavailable
    /// Vision 请求本身失败。
    case requestFailed

    /// 界面用的一行说明；四语共用同一键。
    var titleKey: String {
        switch self {
        case .unsupported: return "Subject separation isn't available on this Mac"
        case .imageTooLarge: return "This image is too large · crop a smaller area"
        case .noSubject: return "No subject found · crop manually"
        case .masksUnavailable: return "Couldn't separate these objects"
        case .requestFailed: return "Subject separation failed"
        }
    }
}

/// 主体分割的一次性结果：对象编号、各自的范围和可点选的覆盖网格。
///
/// `instances` 是 Vision 的实例编号，界面只用它们做选择和并集；`bounds` 与 `grids`
/// 与 `instances` 同序，坐标都是归一化的左上角原点。
struct PartSubjectSummary: Sendable, Equatable {
    let instances: [Int]
    let bounds: [CGRect]
    let grids: [PartMaskBuffer]
    let solidRatios: [Double]

    var isEmpty: Bool { instances.isEmpty }

    /// 所有对象合起来是否太薄，薄到不值得提供主体输出。
    var isMostlyEmpty: Bool {
        solidRatios.reduce(0, +) < 0.01
    }
}

/// 主体分割的异步接口。
///
/// 所有 Vision 请求都在实现方的隔离域里跑；调用方只拿到不可变的蒙版和图像，
/// 不把 `VNImageRequestHandler`、观察对象或视图带过并发边界。
protocol PartSubjectSegmenting: Sendable {
    /// 生成一次分割，返回对象摘要。
    func prepare() async throws -> PartSubjectSummary
    /// 预览合成：只含选中对象的透明图，缩到 `maxDimension` 以内。
    func preview(selection: Set<Int>, maxDimension: Int) async throws -> CGImage?
    /// 交付合成：原始分辨率、只保留选中对象，其余像素完全透明。
    func compose(selection: Set<Int>) async throws -> CGImage?
}

/// 基于 Vision 前景实例蒙版的实现，仅 macOS 14 及以上存在。
@available(macOS 14.0, *)
actor PartSubjectSegmenter: PartSubjectSegmenting {
    private let image: CGImage
    private var observation: VNInstanceMaskObservation?
    /// 每个实例的低分辨率蒙版，供预览与点选；不保留整张底图的额外副本。
    private var lowResolutionMasks: [Int: CGImage] = [:]
    private var maskBuffers: [Int: PartMaskBuffer] = [:]

    init(image: CGImage) {
        self.image = image
    }

    func prepare() async throws -> PartSubjectSummary {
        guard image.width * image.height <= PartSegmentation.maxPixels else {
            throw PartSubjectError.imageTooLarge
        }
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            throw PartSubjectError.requestFailed
        }
        guard let observation = request.results?.first else {
            throw PartSubjectError.noSubject
        }
        self.observation = observation
        let instances = Array(observation.allInstances).prefix(12)
        guard !instances.isEmpty else { throw PartSubjectError.noSubject }

        var kept: [Int] = []
        var bounds: [CGRect] = []
        var grids: [PartMaskBuffer] = []
        var solids: [Double] = []
        for instance in instances {
            let buffer: CVPixelBuffer
            do {
                buffer = try observation.generateMask(forInstances: IndexSet(integer: instance))
            } catch {
                continue
            }
            guard let mask = PartPixels.maskBuffer(buffer), mask.width > 1, mask.height > 1 else {
                continue
            }
            let solid = mask.solidRatio
            guard solid > 0.001 else { continue }
            kept.append(instance)
            maskBuffers[instance] = mask
            lowResolutionMasks[instance] = PartPixels.grayImage(
                width: mask.width,
                height: mask.height,
                values: mask.values
            )
            bounds.append(mask.normalizedBounds)
            grids.append(mask.downsampled(maxDimension: 96))
            solids.append(solid)
        }
        guard !kept.isEmpty else { throw PartSubjectError.noSubject }
        return PartSubjectSummary(
            instances: kept,
            bounds: bounds,
            grids: grids,
            solidRatios: solids
        )
    }

    func preview(selection: Set<Int>, maxDimension: Int) async throws -> CGImage? {
        guard !selection.isEmpty else { return nil }
        guard let scaled = PartPixels.downscaled(image, maxDimension: maxDimension) else { return nil }
        let width = scaled.width
        let height = scaled.height
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        let usable = selection.filter { lowResolutionMasks[$0] != nil }
        guard !usable.isEmpty else { return nil }
        // 蒙版必须是灰度图：先在灰度上下文里把选中对象合起来，再翻成图像。
        var maskValues = [UInt8](repeating: 0, count: width * height)
        let drawn: Bool = maskValues.withUnsafeMutableBytes { buffer -> Bool in
            guard
                let context = CGContext(
                    data: buffer.baseAddress,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width,
                    space: CGColorSpaceCreateDeviceGray(),
                    bitmapInfo: CGImageAlphaInfo.none.rawValue
                )
            else { return false }
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fill(bounds)
            context.setBlendMode(.lighten)
            for instance in usable.sorted() {
                guard let mask = lowResolutionMasks[instance] else { continue }
                context.draw(mask, in: bounds)
            }
            return true
        }
        guard drawn,
            let union = PartPixels.grayImage(
                width: width,
                height: height,
                bottomUpValues: maskValues
            )
        else { return nil }
        return PartPixels.makeImage(width: width, height: height) { context in
            context.clip(to: bounds, mask: union)
            context.draw(scaled, in: bounds)
        }
    }

    func compose(selection: Set<Int>) async throws -> CGImage? {
        guard let observation, !selection.isEmpty else { throw PartSubjectError.masksUnavailable }
        let usable = selection.filter { maskBuffers[$0] != nil }
        guard !usable.isEmpty else { throw PartSubjectError.masksUnavailable }
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        let buffer: CVPixelBuffer
        do {
            buffer = try observation.generateScaledMaskForImage(
                forInstances: IndexSet(usable),
                from: handler
            )
        } catch {
            throw PartSubjectError.masksUnavailable
        }
        guard let mask = PartPixels.maskBuffer(buffer),
            let maskImage = PartPixels.grayImage(
                width: mask.width,
                height: mask.height,
                values: mask.values
            )
        else { throw PartSubjectError.masksUnavailable }

        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        guard
            let composed = PartPixels.makeImage(
                width: image.width,
                height: image.height,
                draw: { context in
                    // 蒙版裁剪保留发丝和半透明边缘：alpha 跟随蒙版灰度，不强行加硬边。
                    context.clip(to: bounds, mask: maskImage)
                    context.draw(image, in: bounds)
                }
            )
        else { throw PartSubjectError.masksUnavailable }
        return composed
    }
}

extension PartMaskBuffer {
    /// 覆盖度超过一半的像素的外接矩形，归一化到左上角原点。
    var normalizedBounds: CGRect {
        guard width > 0, height > 0 else { return .zero }
        var minX = width
        var minY = height
        var maxX = -1
        var maxY = -1
        for rowIndex in 0..<height {
            for columnIndex in 0..<width where values[rowIndex * width + columnIndex] > 127 {
                minX = min(minX, columnIndex)
                maxX = max(maxX, columnIndex)
                minY = min(minY, rowIndex)
                maxY = max(maxY, rowIndex)
            }
        }
        guard maxX >= minX, maxY >= minY else { return .zero }
        return CGRect(
            x: CGFloat(minX) / CGFloat(width),
            y: CGFloat(minY) / CGFloat(height),
            width: CGFloat(maxX - minX + 1) / CGFloat(width),
            height: CGFloat(maxY - minY + 1) / CGFloat(height)
        )
    }

    /// 缩小成点选网格；取每个格子内覆盖度的最大值，避免细长对象被抹掉。
    func downsampled(maxDimension: Int) -> PartMaskBuffer {
        let scale = PartPixels.scaleFactor(
            for: CGSize(width: width, height: height),
            maxDimension: maxDimension
        )
        let targetWidth = max(1, Int((CGFloat(width) * scale).rounded()))
        let targetHeight = max(1, Int((CGFloat(height) * scale).rounded()))
        guard targetWidth != width || targetHeight != height else { return self }
        var result = [UInt8](repeating: 0, count: targetWidth * targetHeight)
        for rowIndex in 0..<targetHeight {
            let sourceRow = min(height - 1, rowIndex * height / targetHeight)
            for columnIndex in 0..<targetWidth {
                let sourceColumn = min(width - 1, columnIndex * width / targetWidth)
                var peak: UInt8 = 0
                let endRow = min(height, max(sourceRow + 1, (rowIndex + 1) * height / targetHeight))
                let endColumn = min(
                    width,
                    max(sourceColumn + 1, (columnIndex + 1) * width / targetWidth)
                )
                for sampleRow in sourceRow..<endRow {
                    for sampleColumn in sourceColumn..<endColumn {
                        peak = max(peak, values[sampleRow * width + sampleColumn])
                    }
                }
                result[rowIndex * targetWidth + columnIndex] = peak
            }
        }
        return PartMaskBuffer(width: targetWidth, height: targetHeight, values: result)
    }
}
