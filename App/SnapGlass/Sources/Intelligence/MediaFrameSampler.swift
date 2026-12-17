import AVFoundation
import CoreGraphics
import Foundation
import OCRCore

/// Recognizes screen text from sampled video frames, in memory only.
///
/// The sampler never reads the app's thumbnail cache and never writes a frame to
/// disk: frames are decoded from the leased file, reduced for recognition,
/// deduplicated by their own pixels, and released. Only the recognized words and
/// their real frame times leave this type.
public struct MediaFrameSampler: Sendable {
    /// One recognized frame.
    public struct Frame: Sendable, Hashable {
        /// Real frame time reported by the image generator, in file seconds.
        public let seconds: Double
        /// Text recognized in that frame, normalized for storage.
        public let text: String

        /// Creates a recognized frame.
        ///
        /// - Parameters:
        ///   - seconds: Real frame time in file seconds.
        ///   - text: Recognized text.
        public init(seconds: Double, text: String) {
            self.seconds = seconds
            self.text = text
        }
    }

    /// Failures of one frame pass.
    public enum SamplerError: Error, Equatable, Sendable {
        /// A requested time was not a usable file position.
        case invalidTime
        /// The video track could not be read.
        case videoUnavailable
    }

    /// Widest frame handed to recognition, as required by the naming budget.
    public static let maximumFrameWidth: Double = 960

    /// Creates the sampler.
    public init() {}

    /// Samples the given file times and recognizes their text.
    ///
    /// Frames that look the same as an earlier frame are skipped before OCR runs,
    /// so a static page does not spend twelve recognition passes on one picture.
    /// Cancellation is checked between frames.
    ///
    /// - Parameters:
    ///   - url: Leased video file.
    ///   - times: File times to sample, in ascending order.
    ///   - languages: Recognition languages, most specific first.
    ///   - maximumWidth: Widest accepted frame in pixels.
    /// - Returns: Recognized frames in file-time order.
    /// - Throws: ``SamplerError``, `OCRError` from a failed recognition, or
    ///   `CancellationError`.
    public func sample(
        url: URL,
        times: [Double],
        languages: [String],
        maximumWidth: Double = MediaFrameSampler.maximumFrameWidth
    ) async throws -> [Frame] {
        guard !times.isEmpty else { return [] }
        for time in times where !time.isFinite || time < 0 {
            throw SamplerError.invalidTime
        }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maximumWidth, height: maximumWidth)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let options = OCROptions(languages: languages, preserveLayout: false)
        let pipeline = OCRPipeline(options: options)

        var signatures: [UInt64] = []
        var frames: [Frame] = []
        for time in times.sorted() {
            try Task.checkCancellation()
            let sample: (image: CGImage, actualTime: CMTime)
            do {
                sample = try await generator.image(
                    at: CMTime(seconds: time, preferredTimescale: 600)
                )
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw SamplerError.videoUnavailable
            }
            let seconds = CMTimeGetSeconds(sample.actualTime)
            guard seconds.isFinite, seconds >= 0 else { continue }
            if let signature = Self.signature(of: sample.image) {
                if signatures.contains(where: { Self.hammingDistance($0, signature) <= 4 }) {
                    continue
                }
                signatures.append(signature)
            }
            let text: String
            do {
                text = try await pipeline.recognize(sample.image, options: options).text
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // A blank or unreadable frame is not evidence; the next frame may
                // still carry the words the user remembers.
                continue
            }
            let normalized = MediaTextNormalizer.normalize(text)
            guard !normalized.isEmpty else { continue }
            frames.append(Frame(seconds: seconds, text: normalized))
        }
        return frames
    }

    // MARK: Frame identity

    /// Builds an 8×8 average-luminance hash used only to skip near-identical frames.
    ///
    /// - Parameter image: Decoded frame.
    /// - Returns: A 64-bit fingerprint, or `nil` when the frame cannot be drawn.
    static func signature(of image: CGImage) -> UInt64? {
        let width = 8
        let height = 8
        var pixels = [UInt8](repeating: 0, count: width * height)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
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
            context.interpolationQuality = .low
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        let total = pixels.reduce(0) { $0 + Int($1) }
        let mean = total / pixels.count
        var bits: UInt64 = 0
        for (index, value) in pixels.enumerated() where Int(value) > mean {
            bits |= UInt64(1) << UInt64(index)
        }
        return bits
    }

    /// Counts differing bits between two signatures.
    ///
    /// - Parameters:
    ///   - lhs: First signature.
    ///   - rhs: Second signature.
    /// - Returns: Number of differing bits.
    static func hammingDistance(_ lhs: UInt64, _ rhs: UInt64) -> Int {
        (lhs ^ rhs).nonzeroBitCount
    }
}
