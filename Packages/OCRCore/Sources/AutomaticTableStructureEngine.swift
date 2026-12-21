import CoreGraphics
import Foundation

/// Automatic local engine chain: Apple document table API first, then the
/// deterministic ruled-grid engine, then the borderless text-layout fallback.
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
        }
    ) {
        self.primary = primary
        self.ruled = ruled
        self.borderless = borderless
        self.descriptor = descriptor
        self.gridPrecheck = gridPrecheck
    }

    // swiftlint:disable cyclomatic_complexity
    /// Recognizes a table by trying the wired-grid/Apple/fallback chain.
    public func recognizeTable(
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
