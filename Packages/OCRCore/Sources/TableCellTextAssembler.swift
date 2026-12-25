import CoreGraphics
import Foundation

/// Converts visual OCR lines inside one logical cell into logical cell text.
///
/// Legacy mode joins soft-wrapped visual lines and keeps explicit list/section
/// markers and URL rules. Preserve-line-breaks mode keeps each non-URL visual
/// line separated by `\n` for Excel/format-layer fidelity. URLs drop
/// OCR-inserted whitespace; the result is one string inside one cell, never
/// additional rows.
public enum TableCellTextAssembler {
    /// Assembles visual lines from one cell into logical text.
    /// - Parameters:
    ///   - lines: Visual OCR lines, in any order.
    ///   - preserveLineBreaks: When true, preserve each non-URL visual line as
    ///     its own logical line (`\n`). Default false keeps legacy soft-wrap
    ///     joining for existing callers.
    /// - Returns: Logical cell text.
    public static func assemble(
        _ lines: [TableStructureLine],
        preserveLineBreaks: Bool = false
    ) -> String {
        let visualLines = mergeVisualLines(lines)
        var logical: [String] = []
        for visual in visualLines {
            let text = visual.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            guard !logical.isEmpty else {
                logical.append(text)
                continue
            }
            let previous = logical[logical.count - 1]
            let previousHasURL = containsURL(previous)
            // A new URL always starts its own logical line, even when the
            // preceding line is also a URL.
            if startsURL(text) {
                logical.append(text)
                continue
            }
            if previousHasURL {
                if !startsMarker(text) && isURLContinuation(text) {
                    logical[logical.count - 1] = previous + stripWhitespace(text)
                    continue
                }
                // Prose/remark after a URL must not be glued into the URL.
                if !startsMarker(text) {
                    logical.append(text)
                    continue
                }
            }
            if startsMarker(text) {
                logical.append(text)
                continue
            }
            if preserveLineBreaks {
                logical.append(text)
            } else {
                logical[logical.count - 1] = joinLanguageAware(previous, text)
            }
        }
        return logical.map(normalizeURLWhitespace).joined(separator: "\n")
    }

    // MARK: - Visual lines

    private struct VisualLine {
        var rect: CGRect
        var parts: [(line: TableStructureLine, text: String)]
    }

    private static func mergeVisualLines(_ input: [TableStructureLine]) -> [(text: String, y: CGFloat)] {
        let sorted = input.sorted { left, right in
            if abs(left.rect.minY - right.rect.minY) > 0.004 {
                return left.rect.minY < right.rect.minY
            }
            return left.rect.minX < right.rect.minX
        }
        var groups: [VisualLine] = []
        for line in sorted {
            let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            if let index = groups.firstIndex(where: { verticalOverlap($0.rect, line.rect) >= 0.5 }) {
                groups[index].rect = groups[index].rect.union(line.rect)
                groups[index].parts.append((line, text))
            } else {
                groups.append(VisualLine(rect: line.rect, parts: [(line, text)]))
            }
        }
        return groups.map { group in
            let ordered = group.parts.sorted { left, right in
                left.line.rect.minX < right.line.rect.minX
            }
            var text = ""
            for part in ordered {
                text = joinLanguageAware(text, part.text)
            }
            return (text, group.rect.minY)
        }.sorted { $0.y < $1.y }
    }

    private static func verticalOverlap(_ lhs: CGRect, _ rhs: CGRect) -> CGFloat {
        let overlap = min(lhs.maxY, rhs.maxY) - max(lhs.minY, rhs.minY)
        guard overlap > 0 else { return 0 }
        let shorter = max(0.0001, min(lhs.height, rhs.height))
        return overlap / shorter
    }

    // MARK: - Logical line rules

    private static func startsURL(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower.hasPrefix("http://") || lower.hasPrefix("https://")
    }

    private static func containsURL(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower.contains("http://") || lower.contains("https://")
    }

    private static func normalizeURLWhitespace(_ text: String) -> String {
        guard let range = urlRange(in: text) else { return text }
        let prefix = String(text[..<range.lowerBound])
        let suffix = String(text[range.lowerBound...])
        return prefix + normalizeURLToken(suffix)
    }

    private static func urlRange(in text: String) -> Range<String.Index>? {
        let https = text.range(of: "https://", options: .caseInsensitive)
        let http = text.range(of: "http://", options: .caseInsensitive)
        switch (https, http) {
        case (let left?, let right?):
            return left.lowerBound <= right.lowerBound ? left : right
        case (let left?, nil):
            return left
        case (nil, let right?):
            return right
        case (nil, nil):
            return nil
        }
    }

    /// Removes only OCR-inserted whitespace inside the URL token; trailing
    /// remarks separated by whitespace remain intact.
    private static func normalizeURLToken(_ raw: String) -> String {
        let scalars = Array(raw.unicodeScalars)
        var normalized = String.UnicodeScalarView()
        var index = 0
        while index < scalars.count {
            let scalar = scalars[index]
            if isURLTokenScalar(scalar) {
                normalized.append(scalar)
                index += 1
                continue
            }
            if isWhitespace(scalar) {
                var next = index
                while next < scalars.count, isWhitespace(scalars[next]) { next += 1 }
                guard next < scalars.count else { break }
                let remainderIsURLOnly = scalars[next...].allSatisfy {
                    isURLTokenScalar($0) || isWhitespace($0)
                }
                if remainderIsURLOnly {
                    index = next
                    continue
                }
                break
            }
            break
        }
        let prefix = String(normalized)
        let suffix = String(String.UnicodeScalarView(scalars[index...]))
        return prefix + suffix
    }

    private static func isWhitespace(_ scalar: UnicodeScalar) -> Bool {
        CharacterSet.whitespacesAndNewlines.contains(scalar)
    }

    private static func isURLTokenScalar(_ scalar: UnicodeScalar) -> Bool {
        guard scalar.isASCII else { return false }
        if CharacterSet.alphanumerics.contains(scalar) { return true }
        return "%._~:/?#[]@!$&'()*+,;=|\\-".unicodeScalars.contains(scalar)
    }

    private static func stripWhitespace(_ text: String) -> String {
        String(
            String.UnicodeScalarView(
                text.unicodeScalars.filter {
                    !CharacterSet.whitespacesAndNewlines.contains($0)
                }))
    }

    private static func startsMarker(_ raw: String) -> Bool {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = text.first else { return false }
        if "•·".contains(first) { return true }
        if first == "-" || first == "*" {
            if text.dropFirst().first?.isWhitespace == true { return true }
        }
        if first == "(" || first == "（" {
            var index = text.index(after: text.startIndex)
            var digits = ""
            while index < text.endIndex, text[index].isNumber {
                digits.append(text[index])
                index = text.index(after: index)
            }
            guard !digits.isEmpty, index < text.endIndex else { return false }
            return text[index] == ")" || text[index] == "）"
        }
        var index = text.startIndex
        var digits = ""
        while index < text.endIndex, text[index].isNumber, digits.count < 3 {
            digits.append(text[index])
            index = text.index(after: index)
        }
        guard !digits.isEmpty, index < text.endIndex else { return false }
        // A four-digit year/filename fragment such as 0330.docx is not a list marker.
        guard digits.count <= 2, digits.first != "0" else { return false }
        return ".．、)）：:".contains(text[index])
    }

    private static func isURLContinuation(_ raw: String) -> Bool {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = text.unicodeScalars.first else { return false }
        guard isASCIIURLStart(first) else { return false }
        for scalar in text.unicodeScalars {
            guard scalar.isASCII else { return false }
            if CharacterSet.whitespacesAndNewlines.contains(scalar) { continue }
            if CharacterSet.alphanumerics.contains(scalar) { continue }
            guard "%._~:/?#[]@!$&'()*+,;=|-\\".unicodeScalars.contains(scalar) else { return false }
        }
        return true
    }

    private static func isASCIIURLStart(_ scalar: UnicodeScalar) -> Bool {
        CharacterSet.alphanumerics.contains(scalar) || scalar == "%"
    }

    private static func joinLanguageAware(_ left: String, _ right: String) -> String {
        guard !left.isEmpty else { return right }
        guard !right.isEmpty else { return left }
        let leftScalar = left.unicodeScalars.last ?? " "
        let rightScalar = right.unicodeScalars.first ?? " "
        if isCJKOrFullwidth(leftScalar) || isCJKOrFullwidth(rightScalar) {
            return left + right
        }
        return left + " " + right
    }

    private static func isCJKOrFullwidth(_ scalar: UnicodeScalar) -> Bool {
        switch scalar.value {
        case 0x2E80...0x9FFF, 0xF900...0xFAFF, 0xFE30...0xFE4F, 0xFF00...0xFFEF:
            return true
        default:
            return false
        }
    }
}
