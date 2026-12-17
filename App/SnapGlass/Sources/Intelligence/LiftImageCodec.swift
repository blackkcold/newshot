import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

/// Encoding, thumbnails and digests for temporary lift content.
///
/// Every published artifact is produced from the already-cropped image; nothing here reads a
/// window, a file, or the screenshot shelf's plaintext export store.
enum LiftImageCodec {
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

    /// Downsampled copy for the group strip and the card preview.
    static func thumbnail(_ image: CGImage, maxPixel: CGFloat = 240) -> CGImage? {
        let scale = min(1, maxPixel / CGFloat(max(1, max(image.width, image.height))))
        let width = max(1, Int(CGFloat(image.width) * scale))
        let height = max(1, Int(CGFloat(image.height) * scale))
        guard
            let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    static func digest(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func digest(of text: String) -> String {
        digest(of: Data(text.utf8))
    }

    /// Encodes the visible image once and records the digest that a drag ticket is bound to.
    static func imagePayload(_ image: CGImage, kind: LiftContentKind) -> LiftPayload? {
        guard let pngData = pngData(image), !pngData.isEmpty else { return nil }
        return LiftPayload(
            kind: kind,
            content: .image(
                pngData: pngData,
                image: image,
                pixelSize: CGSize(width: image.width, height: image.height)
            ),
            digest: digest(of: pngData)
        )
    }

    /// Local text recognition for the "复制文字" path. No network and no shared state.
    static func textPayload(_ image: CGImage) -> LiftPayload? {
        guard let text = recognizedText(in: image) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return LiftPayload(kind: .text, content: .text(trimmed), digest: digest(of: trimmed))
    }

    static func recognizedText(in image: CGImage) -> String? {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return nil
        }
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        guard !lines.isEmpty else { return nil }
        return lines.joined(separator: "\n")
    }
}

/// One immutable snapshot of everything the drag hand-off needs.
///
/// The ticket exists so a press that began before the content changed cannot publish a mix of the
/// old digest and the new image.
struct LiftDragTicket: Equatable {
    let cardID: UUID
    let version: UInt64
    let gestureID: UUID
    let kind: LiftContentKind
    let payloadDigest: String
}

/// How one native drag finished. `.copy` is an accepted hand-off, not proof of insertion.
enum LiftDragOutcome: Equatable {
    case copied
    case cancelled
    /// The target refused the data; the source card stays and the user may copy or save instead.
    case notAccepted
    case failed
}
