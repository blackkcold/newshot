import CoreGraphics
import Foundation

/// Kind of OCR work counted by `TableRecognitionSession`.
enum OCRRequestKind: String, Sendable, Hashable, CaseIterable {
    case text
    case document
    case cellCrop
    case prefetch
}

/// Cache scope for table OCR lines within one recognition session.
enum OCRCacheScope: Hashable, Sendable {
    case fullImage
    case tableUpscaled
    case cell(row: Int, column: Int)
    case named(String)

    var requestKind: OCRRequestKind {
        switch self {
        case .cell: return .cellCrop
        case .fullImage, .tableUpscaled, .named: return .text
        }
    }
}

struct OCRCacheKey: Hashable, Sendable {
    let scope: OCRCacheScope
    let width: Int
    let height: Int
    let languages: [String]
    let preserveLayout: Bool

    init(scope: OCRCacheScope, image: CGImage, options: TableRecognitionOptions) {
        self.scope = scope
        self.width = image.width
        self.height = image.height
        self.languages = options.languages
        self.preserveLayout = options.preserveLayout
    }
}

/// Per-recognition lifecycle context: one-time pixel evidence, shared OCR line
/// cache, request counting, elapsed time/budget and an internal trace log.
///
/// The session is safe to share across structured-concurrency tasks; locks are
/// never held across `await` points and cancellation is always rethrown.
final class TableRecognitionSession: @unchecked Sendable {
    struct Budget: Sendable, Equatable {
        var requestBudget: Int
        var softTimeLimitMs: Double

        static let standard = Budget(requestBudget: 64, softTimeLimitMs: 10_000)
    }

    struct Snapshot: Sendable, Equatable {
        let requestCount: Int
        let cacheHitCount: Int
        let requestsByKind: [OCRRequestKind: Int]
        let elapsedMs: Double
        let budgetTruncated: Bool
        let trace: [String]
        let hasEvidence: Bool
    }

    private let lock = NSLock()

    private func withLock<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }
    private let startedAt = Date()
    private let budget: Budget
    private var cachedEvidence: TablePixelEvidence?
    private var lineCache: [OCRCacheKey: [TableStructureLine]] = [:]
    private var requestsByKind: [OCRRequestKind: Int] = [:]
    private var requestCountValue = 0
    private var cacheHitCount = 0
    private var traceEntries: [String] = []
    private var cancelled = false

    init(evidence: TablePixelEvidence? = nil, budget: Budget = .standard) {
        self.cachedEvidence = evidence
        self.budget = budget
    }

    /// Builds the pixel evidence once and reuses it for every engine/step in
    /// this recognition. Thread-safe: concurrent callers wait for one build.
    func pixelEvidence(for image: CGImage) -> TablePixelEvidence? {
        lock.lock()
        defer { lock.unlock() }
        if let cachedEvidence { return cachedEvidence }
        guard let built = TablePixelEvidence.make(image) else { return nil }
        cachedEvidence = built
        return built
    }

    var evidence: TablePixelEvidence? {
        withLock { cachedEvidence }
    }

    var requestCount: Int {
        withLock { requestCountValue }
    }

    var elapsedMs: Double {
        Date().timeIntervalSince(startedAt) * 1000.0
    }

    var budgetTruncated: Bool {
        withLock {
            requestCountValue > budget.requestBudget || elapsedMs > budget.softTimeLimitMs
                || cancelled
        }
    }

    var trace: [String] {
        withLock { traceEntries }
    }

    func recordTrace(_ entry: String) {
        withLock {
            traceEntries.append(entry)
        }
    }

    func recordRequest(kind: OCRRequestKind = .text) {
        withLock {
            requestCountValue += 1
            requestsByKind[kind, default: 0] += 1
        }
    }

    func markCancelled() {
        withLock {
            cancelled = true
            traceEntries.append("cancelled")
        }
    }

    func snapshot() -> Snapshot {
        withLock {
            Snapshot(
                requestCount: requestCountValue,
                cacheHitCount: cacheHitCount,
                requestsByKind: requestsByKind,
                elapsedMs: Date().timeIntervalSince(startedAt) * 1000.0,
                budgetTruncated: requestCountValue > budget.requestBudget
                    || Date().timeIntervalSince(startedAt) * 1000.0 > budget.softTimeLimitMs
                    || cancelled,
                trace: traceEntries,
                hasEvidence: cachedEvidence != nil
            )
        }
    }

    func cachedLines(for key: OCRCacheKey) -> [TableStructureLine]? {
        withLock { lineCache[key] }
    }

    func storeLines(_ lines: [TableStructureLine], for key: OCRCacheKey) {
        withLock {
            lineCache[key] = lines
        }
    }

    /// Runs (or returns cached) OCR lines with cancellation propagation and
    /// full request accounting. Failed/cancelled requests are not cached.
    func recognizeLines(
        _ image: CGImage,
        scope: OCRCacheScope,
        options: TableRecognitionOptions,
        recognizer: any TableOCRRecognizing
    ) async throws -> [TableStructureLine] {
        try Task.checkCancellation()
        let key = OCRCacheKey(scope: scope, image: image, options: options)
        if let cached = cachedLines(for: key) {
            withLock { cacheHitCount += 1 }
            recordTrace("ocr.cacheHit.\(scope.traceName)")
            return cached
        }
        recordRequest(kind: scope.requestKind)
        recordTrace("ocr.request.\(scope.traceName)")
        let lines: [TableStructureLine]
        do {
            lines = try await recognizer.recognize(image, options: options)
        } catch is CancellationError {
            markCancelled()
            throw CancellationError()
        } catch {
            if Task.isCancelled {
                markCancelled()
                throw CancellationError()
            }
            throw error
        }
        if Task.isCancelled {
            markCancelled()
            throw CancellationError()
        }
        storeLines(lines, for: key)
        return lines
    }

    /// Runs a non-caching OCR request (for example per-cell crop fallback)
    /// while still counting it and propagating cancellation.
    func recognizeUncached(
        _ image: CGImage,
        kind: OCRRequestKind,
        traceName: String,
        options: TableRecognitionOptions,
        recognizer: any TableOCRRecognizing
    ) async throws -> [TableStructureLine] {
        try Task.checkCancellation()
        recordRequest(kind: kind)
        recordTrace("ocr.request.\(traceName)")
        let lines: [TableStructureLine]
        do {
            lines = try await recognizer.recognize(image, options: options)
        } catch is CancellationError {
            markCancelled()
            throw CancellationError()
        } catch {
            if Task.isCancelled {
                markCancelled()
                throw CancellationError()
            }
            throw error
        }
        if Task.isCancelled {
            markCancelled()
            throw CancellationError()
        }
        return lines
    }
}

extension OCRCacheScope {
    fileprivate var traceName: String {
        switch self {
        case .fullImage: return "full"
        case .tableUpscaled: return "tableUpscaled"
        case .cell(let row, let column): return "cell.\(row).\(column)"
        case .named(let name): return name
        }
    }
}
