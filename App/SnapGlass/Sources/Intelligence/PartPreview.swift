import CoreGraphics
import Foundation

/// 预览底色。明暗底用来检查白边，棋盘底用来说明「这里透明」。
enum PartBackground: String, CaseIterable, Sendable, Identifiable {
    case checker
    case white
    case dark

    var id: String { rawValue }

    /// 本地化键；四语共用同一键。
    var titleKey: String {
        switch self {
        case .checker: return "Checker"
        case .white: return "White"
        case .dark: return "Dark"
        }
    }
}

/// 多块拼接方式。两种输出都必须明说，不能让用户以为拼图是原图。
enum PartBlockLayout: String, Sendable, Equatable {
    /// 保留相对位置，夹缝透明。
    case preserve
    /// 紧凑拼接：按阅读顺序重排，块与块之间留出固定间隙。
    case compact

    /// 本地化键；四语共用同一键。
    var titleKey: String {
        switch self {
        case .preserve: return "Keep positions"
        case .compact: return "Compact"
        }
    }
}

/// 用户手画的一块。`rect` 是源图上的归一化矩形（左上角原点），`index` 只用于编号。
struct PartBlock: Identifiable, Sendable, Equatable {
    let id: UUID
    var rect: CGRect
    var index: Int

    init(id: UUID = UUID(), rect: CGRect, index: Int) {
        self.id = id
        self.rect = rect
        self.index = index
    }
}

/// 预览与交付的合成。
///
/// 所有输出都是新画布：先铺底色或留透明，再按块绘制。夹缝从不绘制，因此缝隙像素
/// 的 alpha 恒为 0；派生物里也不会夹带整张底图。遮挡区用 `CGContext.clear` 抹掉，
/// 抹掉的是副本上的像素，原图不受影响。
enum PartPreview {
    /// 屏幕预览的最大边长。交付始终用原始裁片，不用预览图。
    static let previewMaxDimension = 1024
    /// 块之间的最小可辨间隙（逻辑 pt），拼图时换算成像素。
    static let blockGap: CGFloat = 8

    /// 在指定底色上渲染透明图，用于白底 / 暗底 / 棋盘底检查。
    static func render(
        _ image: CGImage,
        background: PartBackground,
        maxDimension: Int = previewMaxDimension
    ) -> CGImage? {
        guard let scaled = PartPixels.downscaled(image, maxDimension: maxDimension) else {
            return nil
        }
        let width = scaled.width
        let height = scaled.height
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        return PartPixels.makeImage(width: width, height: height) { context in
            switch background {
            case .checker:
                drawCheckerboard(in: context, bounds: bounds)
            case .white:
                context.setFillColor(CGColor(gray: 1, alpha: 1))
                context.fill(bounds)
            case .dark:
                context.setFillColor(CGColor(gray: 0.11, alpha: 1))
                context.fill(bounds)
            }
            context.draw(scaled, in: bounds)
        }
    }

    /// 抹掉遮挡区：输出为透明洞，不保留任何残留像素。
    static func redacted(_ image: CGImage, redactions: [CGRect]) -> CGImage? {
        guard !redactions.isEmpty else { return image }
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        return PartPixels.makeImage(width: image.width, height: image.height) { context in
            context.draw(image, in: bounds)
            for redaction in redactions {
                // The picker uses a top-left origin. Round both edges outward so even
                // a partially covered pixel is cleared in the bottom-up bitmap.
                let rect = CGRect(
                    x: redaction.minX * bounds.width, y: redaction.minY * bounds.height,
                    width: redaction.width * bounds.width, height: redaction.height * bounds.height
                ).intersection(bounds)
                guard !rect.isEmpty else { continue }
                let covered = rect.integral
                context.clear(
                    CGRect(
                        x: covered.minX, y: bounds.height - covered.maxY,
                        width: covered.width, height: covered.height))
            }
        }
    }

    /// 按块合成。`preserve` 保留相对位置，`compact` 重新排成单列。
    ///
    /// `scale` 用于把 8 pt 间隙换算成像素（截图有倍率）；交付时传 1 即可。
    static func compose(
        blocks: [PartBlock],
        from image: CGImage,
        layout: PartBlockLayout,
        gap: CGFloat = blockGap,
        scale: CGFloat = 1
    ) -> CGImage? {
        let sourceBounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let pieces =
            blocks
            .sorted { left, right in
                if abs(left.rect.minY - right.rect.minY) > 0.02 {
                    return left.rect.minY < right.rect.minY
                }
                return left.rect.minX < right.rect.minX
            }
            .compactMap { block -> PartPiece? in
                let rect = pixelRect(for: block.rect, in: sourceBounds)
                guard rect.width >= 2, rect.height >= 2 else { return nil }
                guard let cropped = image.cropping(to: rect) else { return nil }
                return PartPiece(rect: rect, image: cropped)
            }
        guard !pieces.isEmpty else { return nil }
        let gapPixels = max(0, (gap * scale).rounded())

        switch layout {
        case .preserve:
            let union = pieces.dropFirst().reduce(pieces[0].rect) { $0.union($1.rect) }
            let width = Int(union.width.rounded(.up))
            let height = Int(union.height.rounded(.up))
            guard width > 0, height > 0 else { return nil }
            return PartPixels.makeImage(width: width, height: height) { context in
                for piece in pieces {
                    let originX = piece.rect.minX - union.minX
                    // CGContext 自下而上：把左上角原点的偏移换算成底部原点的坐标。
                    let originY =
                        CGFloat(height) - (piece.rect.minY - union.minY)
                        - piece.rect.height
                    context.draw(
                        piece.image,
                        in: CGRect(
                            x: originX,
                            y: originY,
                            width: piece.rect.width,
                            height: piece.rect.height
                        ))
                }
            }
        case .compact:
            let width = pieces.reduce(0.0) { max($0, $1.rect.width) }
            let totalHeight =
                pieces.reduce(0.0) { $0 + $1.rect.height }
                + gapPixels * CGFloat(max(0, pieces.count - 1))
            guard width > 0, totalHeight > 0 else { return nil }
            let canvasWidth = Int(width.rounded(.up))
            let canvasHeight = Int(totalHeight.rounded(.up))
            var offset = 0.0
            return PartPixels.makeImage(width: canvasWidth, height: canvasHeight) { context in
                for piece in pieces {
                    let originY = CGFloat(canvasHeight) - offset - piece.rect.height
                    context.draw(
                        piece.image,
                        in: CGRect(
                            x: 0,
                            y: originY,
                            width: piece.rect.width,
                            height: piece.rect.height
                        ))
                    offset += piece.rect.height + gapPixels
                }
            }
        }
    }

    /// 单块裁取；矩形先夹到图内，避免负原点或越界产生空图。
    static func crop(_ image: CGImage, rect: CGRect) -> CGImage? {
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let pixel = pixelRect(for: rect, in: bounds)
        guard pixel.width >= 2, pixel.height >= 2 else { return nil }
        return image.cropping(to: pixel)
    }

    private static func pixelRect(for normalized: CGRect, in bounds: CGRect) -> CGRect {
        let raw = CGRect(
            x: normalized.minX * bounds.width,
            y: normalized.minY * bounds.height,
            width: normalized.width * bounds.width,
            height: normalized.height * bounds.height
        )
        let clipped = raw.intersection(bounds)
        guard !clipped.isNull, clipped.width >= 1, clipped.height >= 1 else { return .zero }
        let integral = CGRect(
            x: clipped.minX.rounded(.down),
            y: clipped.minY.rounded(.down),
            width: clipped.width.rounded(.up),
            height: clipped.height.rounded(.up)
        )
        // 向上取整可能多出 1 px；再交一次边界，避免 cropping(to:) 越界返回 nil。
        let safe = integral.intersection(bounds)
        return safe.isNull ? .zero : safe
    }

    private static func drawCheckerboard(in context: CGContext, bounds: CGRect) {
        let square: CGFloat = 10
        context.setFillColor(CGColor(gray: 0.92, alpha: 1))
        context.fill(bounds)
        context.setFillColor(CGColor(gray: 0.78, alpha: 1))
        var rowIndex = 0
        var originY = bounds.minY
        while originY < bounds.maxY {
            var columnIndex = 0
            var originX = bounds.minX
            while originX < bounds.maxX {
                if (rowIndex + columnIndex) % 2 == 1 {
                    context.fill(
                        CGRect(
                            x: originX,
                            y: originY,
                            width: min(square, bounds.maxX - originX),
                            height: min(square, bounds.maxY - originY)
                        ))
                }
                columnIndex += 1
                originX += square
            }
            rowIndex += 1
            originY += square
        }
    }

    private struct PartPiece {
        let rect: CGRect
        let image: CGImage
    }
}

/// 图片在视图里的等比填充映射。
///
/// 预览和回查共用这一套换算：归一化（左上角原点）↔ 视图坐标。所有交互都先用它
/// 把指针位置换成归一化坐标，再交给模型，视图层不自己算第二套比例。
struct PartImageLayout: Equatable {
    let imageSize: CGSize
    let viewSize: CGSize

    init(imageSize: CGSize, viewSize: CGSize) {
        self.imageSize = imageSize
        self.viewSize = viewSize
    }

    var scale: CGFloat {
        guard imageSize.width > 0, imageSize.height > 0 else { return 0 }
        return min(viewSize.width / imageSize.width, viewSize.height / imageSize.height)
    }

    var drawnSize: CGSize {
        CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
    }

    var origin: CGPoint {
        let size = drawnSize
        return CGPoint(x: (viewSize.width - size.width) / 2, y: (viewSize.height - size.height) / 2)
    }

    var imageFrame: CGRect {
        CGRect(origin: origin, size: drawnSize)
    }

    /// 归一化矩形 → 视图矩形。
    func viewRect(for normalized: CGRect) -> CGRect {
        let frame = imageFrame
        return CGRect(
            x: frame.minX + normalized.minX * frame.width,
            y: frame.minY + normalized.minY * frame.height,
            width: normalized.width * frame.width,
            height: normalized.height * frame.height
        )
    }

    /// 视图点 → 归一化点；超出画面时夹在 0…1，调用方再判断是否真的落在图内。
    func normalizedPoint(for point: CGPoint) -> CGPoint {
        let frame = imageFrame
        guard frame.width > 0, frame.height > 0 else { return .zero }
        return CGPoint(
            x: min(1, max(0, (point.x - frame.minX) / frame.width)),
            y: min(1, max(0, (point.y - frame.minY) / frame.height))
        )
    }

    /// 指针是否落在图内（留 1 pt 容差，避免边缘手感发涩）。
    func contains(_ point: CGPoint) -> Bool {
        imageFrame.insetBy(dx: -1, dy: -1).contains(point)
    }
}
