import CaptureCore
import CoreGraphics
import CoreImage
import SharedKit

/// Samples the colour of the wallpaper just above the Menu Bar surface.
///
/// The wallpaper snapshot is captured with an eight-point margin, so its top rows are the
/// wallpaper the menu bar itself is drawn over. Using that colour for the seam bridge keeps the
/// join in the same material family without ever sampling the menu bar window or an application
/// window.
@MainActor
public enum SurfaceSeamTint {
    private static var cache: [String: SurfaceColor] = [:]
    private static var order: [String] = []
    private static let cacheLimit = 4

    /// The average colour of the top `points` of the snapshot, opaque for the bridge.
    ///
    /// The bridge sits on the visible top edge of the surface; a translucent tint would let the
    /// wallpaper below show through and recreate the lighter seam the bridge exists to remove.
    /// The fade below the bridge is produced by the gradient, not by the bridge's alpha.
    public static func topStrip(
        from snapshot: ShelfWallpaperSnapshot,
        points: CGFloat = 2
    ) -> SurfaceColor? {
        let cacheKey =
            "\(String(describing: snapshot.key))|\(points)|"
            + "\(snapshot.capturedAt.timeIntervalSinceReferenceDate)"
        if let cached = cache[cacheKey] { return cached }

        let scale = max(1, snapshot.scale)
        let height = max(1, Int((points * scale).rounded()))
        let width = snapshot.image.width
        guard width > 0, height <= snapshot.image.height else { return nil }

        // Sample the centre of the bar, not the full width: the menu bar's left application
        // menus and right status items can add text/icon colours, and the preview's rounded
        // corners can add the page background. The centre band is the material itself.
        let sampleWidth = max(1, width / 2)
        let source = CGRect(
            x: (width - sampleWidth) / 2,
            y: snapshot.image.height - height,
            width: sampleWidth,
            height: height
        )
        let image = CIImage(cgImage: snapshot.image).cropped(to: source)
        guard let filter = CIFilter(name: "CIAreaAverage") else { return nil }
        filter.setValue(image, forKey: kCIInputImageKey)
        filter.setValue(CIVector(cgRect: image.extent), forKey: kCIInputExtentKey)
        guard let output = filter.outputImage else { return nil }

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        var pixel = [UInt8](repeating: 0, count: 4)
        pixel.withUnsafeMutableBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            SurfaceCIContexts.shared.render(
                output,
                toBitmap: base,
                rowBytes: 4,
                bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                format: .RGBA8,
                colorSpace: colorSpace
            )
        }
        guard pixel[3] > 0 else { return nil }
        let color = SurfaceColor(
            red: CGFloat(pixel[0]) / 255,
            green: CGFloat(pixel[1]) / 255,
            blue: CGFloat(pixel[2]) / 255,
            alpha: 1
        )
        if order.count >= cacheLimit, let oldest = order.first {
            order.removeFirst()
            cache.removeValue(forKey: oldest)
        }
        cache[cacheKey] = color
        order.append(cacheKey)
        return color
    }
}
