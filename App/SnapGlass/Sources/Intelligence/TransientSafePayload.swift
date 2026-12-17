import CaptureCore
import CoreGraphics
import Foundation

// MARK: - 严格裁切

/// 临时取图唯一的成像入口。
///
/// 普通发布路径可以用 `presentation`、美化、明文导出缓存；临时路径不行。
/// 这里只做三件事：按几何严格裁切、把像素复制进独立缓冲、按自由圈遮罩。
/// 输出不带原图元数据（色彩配置会被重建成 sRGB 设备空间，EXIF/路径/窗口标题
/// 都不会随 `CGImage` 过来），也不与源图共享底层像素。
enum SafePayloadBuilder {
    /// 从冻结的整屏帧里裁出选区。
    ///
    /// - Parameters:
    ///   - image: 采样得到的整屏冻结帧。
    ///   - quartzRect: 选区的 Quartz 全局矩形。
    ///   - displayFrame: 该显示器的 Quartz 全局边界。
    ///   - normalizedPath: 自由圈顶点（相对选区归一化）；普通矩形传 `nil`。
    /// - Returns: 只属于本次确认的独立像素副本。
    /// - Throws: ``TransientCaptureError``。
    static func payload(
        fromFrozenFrame image: CGImage,
        quartzRect: CGRect,
        displayFrame: CGRect,
        normalizedPath: [CGPoint]?
    ) throws -> CGImage {
        guard quartzRect.width > 0.5, quartzRect.height > 0.5 else {
            throw TransientCaptureError.selectionTooSmall
        }
        guard displayFrame.width > 0, displayFrame.height > 0,
            displayFrame.insetBy(dx: -1, dy: -1).contains(quartzRect)
        else {
            throw TransientCaptureError.selectionOutsideDisplay
        }

        let scaleX = CGFloat(image.width) / displayFrame.width
        let scaleY = CGFloat(image.height) / displayFrame.height
        guard scaleX > 0, scaleY > 0 else { throw TransientCaptureError.payloadUnavailable }

        let localX = (quartzRect.minX - displayFrame.minX) * scaleX
        let localY = (quartzRect.minY - displayFrame.minY) * scaleY
        let pixelRect = CGRect(
            x: (localX).rounded(.down),
            y: (localY).rounded(.down),
            width: (quartzRect.width * scaleX).rounded(.up),
            height: (quartzRect.height * scaleY).rounded(.up)
        )
        .intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        .integral

        guard pixelRect.width >= 1, pixelRect.height >= 1 else {
            throw TransientCaptureError.selectionTooSmall
        }
        guard let cropped = image.cropping(to: pixelRect) else {
            throw TransientCaptureError.payloadUnavailable
        }
        return try payload(fromRegionImage: cropped, normalizedPath: normalizedPath)
    }

    /// 把一次区域采样得到的成片变成独立副本。
    ///
    /// 采样器已经按选区取过图，这里不再二次裁切，只保证缓冲区独立并按需遮罩。
    static func payload(
        fromRegionImage image: CGImage,
        normalizedPath: [CGPoint]?
    ) throws -> CGImage {
        guard image.width > 0, image.height > 0 else {
            throw TransientCaptureError.selectionTooSmall
        }
        let copy = try independentCopy(of: image)
        guard let normalizedPath else { return copy }
        do {
            return try SelectionMaskProcessor.apply(to: copy, normalizedPath: normalizedPath)
        } catch {
            throw TransientCaptureError.payloadUnavailable
        }
    }

    /// 把图像重画进一块新的 RGBA 缓冲，切断与源图的任何共享存储。
    private static func independentCopy(of image: CGImage) throws -> CGImage {
        guard
            let context = CGContext(
                data: nil,
                width: image.width,
                height: image.height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else {
            throw TransientCaptureError.payloadUnavailable
        }
        context.interpolationQuality = .none
        context.draw(
            image,
            in: CGRect(x: 0, y: 0, width: image.width, height: image.height)
        )
        guard let copy = context.makeImage() else {
            throw TransientCaptureError.payloadUnavailable
        }
        return copy
    }
}
