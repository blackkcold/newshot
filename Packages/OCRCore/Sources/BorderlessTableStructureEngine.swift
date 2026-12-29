import CoreGraphics
import Foundation

/// Borderless table fallback based on OCR line alignment and pixel ink.
///
/// It preserves the simple Price/Model/Note behavior for images without ruling
/// lines while emitting the same logical-cell structure as the other engines.
public struct BorderlessTableStructureEngine: TableStructureEngine {
    /// Engine descriptor.
    public let descriptor = TableStructureEngineDescriptor.borderlessFallback
    /// Always available on macOS 13+.
    public var isAvailable: Bool { true }

    private let recognizer: any TableOCRRecognizing

    /// Creates a borderless engine with the local Vision text recognizer.
    public init() {
        self.recognizer = VisionTableOCRRecognizer()
    }

    init(recognizer: any TableOCRRecognizing) {
        self.recognizer = recognizer
    }

    /// Recognizes a borderless table from aligned OCR text lines.
    public func recognizeTable(
        in image: CGImage,
        options: TableRecognitionOptions
    ) async throws -> TableStructure {
        try Task.checkCancellation()
        let evidence = TablePixelEvidence.make(image)
        let upscaled = TableImageTools.upscaledForTableOCR(image)
        let lines = try await recognizer.recognize(upscaled, options: options)
        return try Self.assemble(
            lines: lines,
            evidence: evidence,
            preserveLineBreaks: options.preserveLayout
        )
    }

    /// Internal session overload reusing the shared OCR line cache.
    func recognizeTable(
        in image: CGImage,
        options: TableRecognitionOptions,
        session: TableRecognitionSession
    ) async throws -> TableStructure {
        try Task.checkCancellation()
        let upscaled = TableImageTools.upscaledForTableOCR(image)
        let lines = try await session.recognizeLines(
            upscaled,
            scope: .tableUpscaled,
            options: options,
            recognizer: recognizer
        )
        let evidence = session.pixelEvidence(for: image)
        session.recordTrace("borderless.infer")
        return try Self.assemble(
            lines: lines,
            evidence: evidence,
            preserveLineBreaks: options.preserveLayout
        )
    }

    static func assemble(
        lines: [TableStructureLine],
        evidence: TablePixelEvidence? = nil,
        lineEvidence: GridLineEvidence? = nil,
        preserveLineBreaks: Bool = false
    ) throws -> TableStructure {
        try BorderlessGridInference.makeStructure(
            lines: lines,
            evidence: evidence,
            lineEvidence: lineEvidence,
            preserveLineBreaks: preserveLineBreaks,
            engine: .borderlessFallback
        )
    }
}
