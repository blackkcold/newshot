import CoreGraphics
import Foundation

/// Options passed to local table structure engines.
public struct TableRecognitionOptions: Sendable, Equatable {
    /// OCR language priority for engines that assign local OCR text.
    public var languages: [String]
    /// Keep OCR line geometry stable instead of aggressive language correction.
    public var preserveLayout: Bool

    /// Creates table recognition options.
    public init(
        languages: [String] = ["zh-Hans", "en"],
        preserveLayout: Bool = true
    ) {
        self.languages = languages
        self.preserveLayout = preserveLayout
    }
}

/// Typed failures from local table structure engines; the automatic chain
/// catches these and tries the next local fallback.
public enum TableStructureEngineError: Error, Equatable, Sendable {
    /// No table or grid was found in the image.
    case noTableFound
    /// The engine produced a structure that failed span/grid validation.
    case invalidStructure(String)
    /// Local OCR failed for the image.
    case ocrFailed(String)
    /// The requested engine is not available on this Mac/build.
    case unavailable(TableStructureEngineID)
    /// A requested offline model pack is not installed or failed validation.
    case offlineModelUnavailable(String)
}

/// A local, on-device table structure recognizer.
public protocol TableStructureEngine: Sendable {
    /// Descriptor of this concrete engine.
    var descriptor: TableStructureEngineDescriptor { get }
    /// Whether this engine can run in the current process and OS version.
    var isAvailable: Bool { get }
    /// Recognizes a logical table structure from a screenshot image.
    func recognizeTable(
        in image: CGImage,
        options: TableRecognitionOptions
    ) async throws -> TableStructure
}

/// Internal OCR boundary so structure/assignment logic can be unit tested
/// without launching Vision requests in CI.
protocol TableOCRRecognizing: Sendable {
    func recognize(
        _ image: CGImage,
        options: TableRecognitionOptions
    ) async throws -> [TableStructureLine]
}

/// Local Apple Vision text-line recognizer used by the rule-based engines.
struct VisionTableOCRRecognizer: TableOCRRecognizing {
    func recognize(
        _ image: CGImage,
        options: TableRecognitionOptions
    ) async throws -> [TableStructureLine] {
        let pipeline = OCRPipeline(
            options: OCROptions(
                languages: options.languages,
                preserveLayout: options.preserveLayout
            )
        )
        let result = try await pipeline.recognize(image)
        return result.observations.compactMap { line in
            let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            let box = line.boundingBox
            let rect = CGRect(
                x: box.minX,
                y: 1 - box.maxY,
                width: box.width,
                height: box.height
            )
            guard rect.width > 0, rect.height > 0 else { return nil }
            return TableStructureLine(
                text: text,
                rect: rect,
                confidence: Int((line.confidence * 100).rounded())
            )
        }
    }
}

/// CoreGraphics helpers shared by local table engines.
enum TableImageTools {
    /// Scales an image up for small text while keeping the longest side within
    /// the existing OCR tiling budget. Images that are already large are left
    /// to `OCRPipeline`'s tiling path instead of being upscaled further.
    static func upscaledForTableOCR(
        _ image: CGImage,
        maxScale: CGFloat = 2,
        maxDimension: Int = 4096
    ) -> CGImage {
        let longest = max(image.width, image.height)
        let factor = min(maxScale, CGFloat(maxDimension) / CGFloat(max(1, longest)))
        guard factor > 1.01 else { return image }
        let width = max(1, Int((CGFloat(image.width) * factor).rounded()))
        let height = max(1, Int((CGFloat(image.height) * factor).rounded()))
        guard
            let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else { return image }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? image
    }

    /// Crops a top-left pixel rectangle inset from cell borders and upscales it
    /// for per-cell OCR fallback.
    static func croppedCellImage(
        from image: CGImage,
        cellRect: CGRect,
        inset: CGFloat = 2
    ) -> CGImage? {
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        let startX = max(0, Int((cellRect.minX * width).rounded()) + Int(inset))
        let startY = max(0, Int((cellRect.minY * height).rounded()) + Int(inset))
        let endX = min(image.width, Int((cellRect.maxX * width).rounded()) - Int(inset))
        let endY = min(image.height, Int((cellRect.maxY * height).rounded()) - Int(inset))
        guard endX - startX >= 2, endY - startY >= 2 else { return nil }
        let rect = CGRect(x: startX, y: startY, width: endX - startX, height: endY - startY)
        guard let crop = image.cropping(to: rect) else { return nil }
        return upscaledForTableOCR(crop)
    }
}
