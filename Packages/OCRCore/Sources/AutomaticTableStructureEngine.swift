import CoreGraphics
import Foundation

/// Configuration for the shared preflight/session automatic path. Internal so
/// tests can inject a fake OCR recognizer or preflight policy.
struct AutomaticPreflightConfiguration: Sendable {
    let recognizer: any TableOCRRecognizing
    let evaluate: @Sendable (TablePixelEvidence, [TableStructureLine]) -> TablePreflightResult

    init(
        recognizer: any TableOCRRecognizing = VisionTableOCRRecognizer(),
        evaluate:
            @escaping @Sendable (TablePixelEvidence, [TableStructureLine]) ->
            TablePreflightResult = { evidence, lines in
                TablePreflight.evaluate(evidence: evidence, lines: lines)
            }
    ) {
        self.recognizer = recognizer
        self.evaluate = evaluate
    }
}

/// Automatic local engine chain: preflight selects candidate order, strong
/// ruled grids use the deterministic pixel grid directly, line-only/weak
/// layouts try Apple's document API first when available, and borderless text
/// layouts pass prose/two-column/list/UI rejection before fallback.
/// Any cancellation is propagated; other failures move to the next engine and
/// leave a typed warning on the final result.
public struct AutomaticTableStructureEngine: TableStructureEngine {
    /// Descriptor of the automatic local engine chain.
    public let descriptor: TableStructureEngineDescriptor
    /// The automatic chain is always available.
    public var isAvailable: Bool { true }

    private let primary: (any TableStructureEngine)?
    private let ruled: any TableStructureEngine
    private let borderless: any TableStructureEngine
    private let gridPrecheck: @Sendable (CGImage) -> Bool
    private let preflight: AutomaticPreflightConfiguration?

    /// Creates the default automatic local engine chain: wired tables use the
    /// deterministic pixel grid (keeping exact list/line breaks and merged
    /// cells), otherwise the macOS document API is tried first, then borderless
    /// text layout. No network or cloud service is involved.
    public init() {
        let document: (any TableStructureEngine)?
        if #available(macOS 26.0, *) {
            document = DocumentTableStructureEngine()
        } else {
            document = nil
        }
        self.init(
            primary: document,
            ruled: RuledGridTableStructureEngine(),
            borderless: BorderlessTableStructureEngine(),
            descriptor: .automatic
        )
    }

    init(
        primary: (any TableStructureEngine)?,
        ruled: any TableStructureEngine,
        borderless: any TableStructureEngine,
        descriptor: TableStructureEngineDescriptor = .automatic,
        gridPrecheck: @escaping @Sendable (CGImage) -> Bool = {
            RuledGridDetector.detect(in: $0) != nil
        },
        preflight: AutomaticPreflightConfiguration? = nil
    ) {
        self.primary = primary
        self.ruled = ruled
        self.borderless = borderless
        self.descriptor = descriptor
        self.gridPrecheck = gridPrecheck
        if let preflight {
            self.preflight = preflight
        } else if descriptor == .automatic,
            ruled is RuledGridTableStructureEngine,
            borderless is BorderlessTableStructureEngine,
            Self.isRealDocumentEngine(primary)
        {
            self.preflight = AutomaticPreflightConfiguration()
        } else {
            self.preflight = nil
        }
    }

    private static func isRealDocumentEngine(_ engine: (any TableStructureEngine)?) -> Bool {
        guard let engine else { return true }
        return engine is DocumentTableStructureEngine
    }

    /// Recognizes a table by trying the wired-grid/Apple/fallback chain.
    public func recognizeTable(
        in image: CGImage,
        options: TableRecognitionOptions
    ) async throws -> TableStructure {
        try Task.checkCancellation()
        if let preflight {
            return try await recognizeWithPreflight(
                in: image,
                options: options,
                configuration: preflight
            )
        }
        return try await recognizeLegacy(in: image, options: options)
    }

    // MARK: - Preflight/session path

    // swiftlint:disable cyclomatic_complexity function_body_length
    private func recognizeWithPreflight(
        in image: CGImage,
        options: TableRecognitionOptions,
        configuration: AutomaticPreflightConfiguration
    ) async throws -> TableStructure {
        try Task.checkCancellation()
        let session = TableRecognitionSession()
        guard let evidence = session.pixelEvidence(for: image) else {
            throw TableStructureEngineError.noTableFound
        }
        session.recordTrace("auto.evidence.ready")

        // Pixel-only pass: strong grids route straight to ruled without an
        // extra OCR request; blank images reject early.
        let quick = configuration.evaluate(evidence, [])
        if Task.isCancelled || quick.isCancelled { throw CancellationError() }
        if case .reject(let reason) = quick.decision {
            switch reason {
            case .emptyImage, .insufficientInk, .invalidInput:
                throw TableStructureEngineError.noTableFound
            case .cancelled:
                throw CancellationError()
            default:
                break
            }
        }
        if quick.decision == .strongGrid {
            session.recordTrace("auto.preflight.strongGrid")
            do {
                var structure = try await runRuled(
                    in: image,
                    options: options,
                    evidence: evidence,
                    session: session
                )
                Self.append([], to: &structure)
                return structure
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if Task.isCancelled { throw CancellationError() }
                do {
                    var structure = try await runBorderless(
                        in: image,
                        options: options,
                        session: session
                    )
                    Self.append([.borderlessFallback], to: &structure)
                    return structure
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    if Task.isCancelled { throw CancellationError() }
                    throw TableStructureEngineError.noTableFound
                }
            }
        }

        // Non-strong paths need OCR line evidence for preflight rejection and
        // candidate fallbacks. Cache it once on the session so the borderless
        // and ruled engines reuse the same lines.
        let upscaled = TableImageTools.upscaledForTableOCR(image)
        let lines = try await session.recognizeLines(
            upscaled,
            scope: .tableUpscaled,
            options: options,
            recognizer: configuration.recognizer
        )
        if Task.isCancelled {
            session.markCancelled()
            throw CancellationError()
        }
        let result = configuration.evaluate(evidence, lines)
        if Task.isCancelled || result.isCancelled { throw CancellationError() }
        if result.isRejected {
            session.recordTrace("auto.preflight.reject")
            throw TableStructureEngineError.noTableFound
        }
        session.recordTrace("auto.preflight.\(result.decision)")

        var warnings: [TableStructureWarning] = []
        var textFallbackAttempted = false
        let inferredGrid = try? BorderlessGridInference.infer(
            lines: lines,
            evidence: evidence,
            lineEvidence: result.lineEvidence
        )
        let scoringContext = TableScoringContext(
            evidence: evidence,
            lines: lines,
            preflight: result,
            inferredGrid: inferredGrid
        )
        for candidate in result.candidateOrder {
            try Task.checkCancellation()
            switch candidate {
            case .ruledGrid:
                do {
                    var structure = try await runRuled(
                        in: image,
                        options: options,
                        evidence: evidence,
                        session: session
                    )
                    Self.append(warnings, to: &structure)
                    return structure
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    if Task.isCancelled { throw CancellationError() }
                }
            case .macDocument:
                guard let primary else { continue }
                guard primary.isAvailable else {
                    if !warnings.contains(.documentAPIUnavailable) {
                        warnings.append(.documentAPIUnavailable)
                    }
                    continue
                }
                do {
                    let primaryStructure = try await runPrimary(
                        in: image,
                        options: options,
                        evidence: evidence,
                        lines: lines
                    )
                    guard primaryStructure.isValid else {
                        throw TableStructureEngineError.invalidStructure(
                            "primary structure invalid")
                    }
                    var selectedStructure = primaryStructure
                    if Self.isRealDocumentEngine(primary) {
                        if let borderlessStructure = try await tryBorderlessCandidate(
                            in: image,
                            options: options,
                            session: session
                        ), borderlessStructure.isValid {
                            let selection = TableCandidateScorer.select(
                                from: [
                                    TableCandidate(structure: primaryStructure),
                                    TableCandidate(structure: borderlessStructure),
                                ],
                                context: scoringContext,
                                minimumScore: 0.2
                            )
                            for entry in selection.trace {
                                session.recordTrace("auto.candidate.\(entry)")
                            }
                            if let chosen = selection.chosen?.structure {
                                selectedStructure = chosen
                                if chosen.engine.id
                                    == TableStructureEngineID.borderlessFallback.rawValue
                                {
                                    Self.append([.borderlessFallback], to: &selectedStructure)
                                }
                            }
                        }
                    }
                    Self.append(warnings, to: &selectedStructure)
                    return selectedStructure
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    if Task.isCancelled { throw CancellationError() }
                    if !warnings.contains(.documentAPIFallback) {
                        warnings.append(.documentAPIFallback)
                    }
                }
            case .horizontalWhitespace, .borderlessFallback:
                if textFallbackAttempted { continue }
                textFallbackAttempted = true
                do {
                    var structure = try await runBorderless(
                        in: image,
                        options: options,
                        session: session
                    )
                    let selection = TableCandidateScorer.select(
                        from: [TableCandidate(structure: structure)],
                        context: scoringContext,
                        minimumScore: 0.1
                    )
                    for entry in selection.trace {
                        session.recordTrace("auto.candidate.\(entry)")
                    }
                    guard let chosen = selection.chosen?.structure else {
                        if Task.isCancelled { throw CancellationError() }
                        continue
                    }
                    structure = chosen
                    if candidate == .horizontalWhitespace {
                        session.recordTrace("auto.horizontalWhitespace.usedBorderless")
                    }
                    if !warnings.contains(.borderlessFallback) {
                        warnings.append(.borderlessFallback)
                    }
                    Self.append(warnings, to: &structure)
                    return structure
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    if Task.isCancelled { throw CancellationError() }
                }
            }
        }
        throw TableStructureEngineError.noTableFound
    }
    // swiftlint:enable cyclomatic_complexity function_body_length

    private func runPrimary(
        in image: CGImage,
        options: TableRecognitionOptions,
        evidence: TablePixelEvidence,
        lines: [TableStructureLine]
    ) async throws -> TableStructure {
        guard let primary else {
            throw TableStructureEngineError.noTableFound
        }
        if let document = primary as? DocumentTableStructureEngine {
            return try await document.recognizeTable(
                in: image,
                options: options,
                evidence: evidence,
                lines: lines
            )
        }
        return try await primary.recognizeTable(in: image, options: options)
    }

    private func tryBorderlessCandidate(
        in image: CGImage,
        options: TableRecognitionOptions,
        session: TableRecognitionSession
    ) async throws -> TableStructure? {
        try Task.checkCancellation()
        do {
            let structure = try await runBorderless(
                in: image,
                options: options,
                session: session
            )
            if Task.isCancelled { throw CancellationError() }
            return structure
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if Task.isCancelled { throw CancellationError() }
            return nil
        }
    }

    private func runRuled(
        in image: CGImage,
        options: TableRecognitionOptions,
        evidence: TablePixelEvidence,
        session: TableRecognitionSession
    ) async throws -> TableStructure {
        let structure: TableStructure
        if let concrete = ruled as? RuledGridTableStructureEngine {
            structure = try await concrete.recognizeTable(
                in: image,
                options: options,
                evidence: evidence,
                session: session
            )
        } else {
            structure = try await ruled.recognizeTable(in: image, options: options)
        }
        guard structure.isValid else {
            throw TableStructureEngineError.invalidStructure("ruled structure invalid")
        }
        return structure
    }

    private func runBorderless(
        in image: CGImage,
        options: TableRecognitionOptions,
        session: TableRecognitionSession
    ) async throws -> TableStructure {
        let structure: TableStructure
        if let concrete = borderless as? BorderlessTableStructureEngine {
            structure = try await concrete.recognizeTable(
                in: image,
                options: options,
                session: session
            )
        } else {
            structure = try await borderless.recognizeTable(in: image, options: options)
        }
        guard structure.isValid else {
            throw TableStructureEngineError.invalidStructure("borderless structure invalid")
        }
        return structure
    }

    // MARK: - Legacy injected-engine path

    // swiftlint:disable cyclomatic_complexity
    private func recognizeLegacy(
        in image: CGImage,
        options: TableRecognitionOptions
    ) async throws -> TableStructure {
        try Task.checkCancellation()
        var warnings: [TableStructureWarning] = []
        let hasRuledGrid = gridPrecheck(image)

        if !hasRuledGrid, let primary, primary.isAvailable {
            do {
                let result = try await primary.recognizeTable(in: image, options: options)
                guard result.isValid else {
                    throw TableStructureEngineError.invalidStructure("primary structure invalid")
                }
                return result
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if Task.isCancelled { throw CancellationError() }
                warnings.append(.documentAPIFallback)
            }
        } else if !hasRuledGrid, primary != nil {
            warnings.append(.documentAPIUnavailable)
        }

        do {
            try Task.checkCancellation()
            var result = try await ruled.recognizeTable(in: image, options: options)
            guard result.isValid else {
                throw TableStructureEngineError.invalidStructure("ruled structure invalid")
            }
            Self.append(warnings, to: &result)
            return result
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if Task.isCancelled { throw CancellationError() }
            warnings.append(.borderlessFallback)
        }

        do {
            try Task.checkCancellation()
            var result = try await borderless.recognizeTable(in: image, options: options)
            guard result.isValid else {
                throw TableStructureEngineError.invalidStructure("borderless structure invalid")
            }
            Self.append(warnings, to: &result)
            return result
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw TableStructureEngineError.noTableFound
        }
    }

    // swiftlint:enable cyclomatic_complexity

    private static func append(_ warnings: [TableStructureWarning], to result: inout TableStructure) {
        for warning in warnings where !result.warnings.contains(warning) {
            result.warnings.append(warning)
        }
    }
}
