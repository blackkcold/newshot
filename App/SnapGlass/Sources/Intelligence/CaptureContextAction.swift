import BarcodeCore
import Foundation
import OCRCore

/// One action offered at capture time from the local recognition of the frozen
/// screenshot selection. The payload lives in memory only and is never logged or
/// persisted.
enum CaptureContextActionKind: Equatable, Hashable, Sendable {
    case reviewTable
    case openURL(URL)
    case composeEmail(String)
    case copyVerificationCode(String)
    case openBarcodeURL(URL)
    case copyBarcodePayload(String)
    case copyRecognizedText(String)

    var stableID: String {
        switch self {
        case .reviewTable: "table"
        case .openURL(let url): "link:\(url.absoluteString)"
        case .composeEmail(let address): "email:\(address)"
        case .copyVerificationCode(let code): "code:\(code)"
        case .openBarcodeURL(let url): "barcode-link:\(url.absoluteString)"
        case .copyBarcodePayload(let text): "barcode:\(text)"
        case .copyRecognizedText: "text"
        }
    }

    var titleKey: String {
        switch self {
        case .reviewTable: "Review Table"
        case .openURL, .openBarcodeURL: "Open Link"
        case .composeEmail: "Write Email"
        case .copyVerificationCode: "Copy Code"
        case .copyBarcodePayload: "Copy Content"
        case .copyRecognizedText: "Copy Text"
        }
    }

    var symbolName: String {
        switch self {
        case .reviewTable: "tablecells"
        case .openURL: "link"
        case .openBarcodeURL: "qrcode.viewfinder"
        case .composeEmail: "envelope"
        case .copyVerificationCode: "number.circle"
        case .copyBarcodePayload: "qrcode"
        case .copyRecognizedText: "doc.on.doc"
        }
    }
}

struct CaptureContextAction: Identifiable, Equatable, Sendable {
    let kind: CaptureContextActionKind
    let priority: Int
    /// Table automation actions stay visible when locked but mark the state in
    /// presentation and accessibility without importing the capability module.
    let isLocked: Bool

    init(kind: CaptureContextActionKind, priority: Int, isLocked: Bool = false) {
        self.kind = kind
        self.priority = priority
        self.isLocked = isLocked
    }

    var id: String { kind.stableID }
    var titleKey: String { kind.titleKey }
    var symbolName: String { kind.symbolName }
    /// Locked actions show a lock glyph instead of their normal icon.
    var displaySymbolName: String { isLocked ? "lock.fill" : symbolName }
}

/// Pure, deterministic ranking of local recognition results into capture-time
/// actions. No UI, network, file system or preference access lives here.
enum CaptureContextActionBuilder {
    static let maximumInlineActions = 3

    /// Builds ranked capture actions. `tableAvailable` defaults to locked so a
    /// missed call site fails closed; authorized callers pass `true`.
    static func build(
        hasTable: Bool,
        ocrText: String,
        barcodePayloads: [BarcodePayload],
        tableAvailable: Bool = false
    ) -> [CaptureContextAction] {
        var actions: [CaptureContextAction] = []
        var seen = Set<String>()

        func append(_ kind: CaptureContextActionKind, priority: Int, isLocked: Bool = false) {
            let action = CaptureContextAction(kind: kind, priority: priority, isLocked: isLocked)
            guard seen.insert(action.id).inserted else { return }
            actions.append(action)
        }

        if hasTable {
            append(.reviewTable, priority: 1_000, isLocked: !tableAvailable)
        }

        for payload in barcodePayloads {
            switch payload.kind {
            case .webLink(let url):
                append(.openBarcodeURL(url), priority: 900)
                append(.copyBarcodePayload(payload.text), priority: 840)
            case .text:
                append(.copyBarcodePayload(payload.text), priority: 850)
            }
            break
        }

        let barcodeURLs = Set(
            barcodePayloads.compactMap { $0.kind == .text ? nil : $0.webLink?.absoluteString }
        )

        let candidates = OCRTextActionDetector.candidates(in: ocrText)
        for candidate in candidates {
            switch candidate {
            case .copyCode(let code):
                append(.copyVerificationCode(code), priority: 880)
            case .openURL(let url):
                guard !barcodeURLs.contains(url.absoluteString) else { continue }
                append(.openURL(url), priority: 800)
            case .composeEmail(let address):
                append(.composeEmail(address), priority: 700)
            }
        }

        if let contextCode = verificationCodeFromContext(in: ocrText) {
            append(.copyVerificationCode(contextCode), priority: 880)
        }

        let trimmed = ocrText.trimmingCharacters(in: .whitespacesAndNewlines)
        let lockedTableOccupiesList = hasTable && !tableAvailable
        let shouldAddCopyText = actions.isEmpty || lockedTableOccupiesList
        if meaningfulTextLength(trimmed) >= 12, shouldAddCopyText {
            append(.copyRecognizedText(trimmed), priority: 100)
        }

        return actions.sorted { lhs, rhs in
            lhs.priority == rhs.priority ? lhs.id < rhs.id : lhs.priority > rhs.priority
        }
    }

    /// Updates table-action lock metadata to match the live capability state
    /// without re-running OCR or changing other capture actions.
    static func refreshedForTableAvailability(
        _ actions: [CaptureContextAction],
        tableAvailable: Bool
    ) -> [CaptureContextAction] {
        actions.map { action in
            guard action.kind == .reviewTable else { return action }
            let locked = !tableAvailable
            guard action.isLocked != locked else { return action }
            return CaptureContextAction(
                kind: action.kind,
                priority: action.priority,
                isLocked: locked
            )
        }
    }

    /// Also catches 4–8 digit codes next to an explicit verification-code word,
    /// which the general six-digit detector intentionally keeps conservative.
    private static func verificationCodeFromContext(in text: String) -> String? {
        guard !text.isEmpty else { return nil }
        let pattern =
            #"(?:验证码|校验码|verification\s*code|one[- ]?time\s*code|\bOTP\b)[^\d]{0,12}(\d{4,8})(?!\d)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
        else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: range),
            match.numberOfRanges > 1,
            let codeRange = Range(match.range(at: 1), in: text)
        else { return nil }
        return String(text[codeRange])
    }

    private static func meaningfulTextLength(_ text: String) -> Int {
        text.reduce(into: 0) { count, character in
            if !character.isWhitespace && !character.isNewline { count += 1 }
        }
    }
}
