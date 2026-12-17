import Foundation

// MARK: - Normalization

/// A string folded for matching, with a map back to the characters the user saw.
///
/// Folding is NFC, case, width and diacritic insensitive. Punctuation becomes a
/// space so tokens have boundaries, except a decimal point or a minus sign that
/// sits between digits: `12.5` and `-3` keep their meaning, and a quoted phrase
/// keeps its words. Every folded character remembers the original character it
/// came from, so an excerpt can be cut from the real text instead of the folded
/// copy.
struct DerivedNormalizedText: Sendable {
    /// The text exactly as it was stored.
    let original: String
    /// The folded text used for matching.
    let value: String
    /// Folded character offset to original character offset.
    let offsets: [Int]

    /// Converts a range in `value` to the same range in `original`.
    ///
    /// - Parameter range: Range of folded characters.
    /// - Returns: Range covering the original characters that produced it.
    func originalRange(for range: Range<String.Index>) -> Range<String.Index> {
        let start = value.distance(from: value.startIndex, to: range.lowerBound)
        let end = value.distance(from: value.startIndex, to: range.upperBound)
        guard !offsets.isEmpty else { return original.startIndex..<original.startIndex }
        let startOffset = offsets[min(max(start, 0), offsets.count - 1)]
        let endOffset = offsets[min(max(end - 1, 0), offsets.count - 1)]
        let lower = original.index(original.startIndex, offsetBy: startOffset)
        let upper = original.index(original.startIndex, offsetBy: min(endOffset + 1, original.count))
        return lower..<upper
    }

    /// Whether the folded text contains nothing but spaces.
    var isBlank: Bool {
        value.allSatisfy { $0 == " " }
    }
}

/// Folding, tokenizing and range finding for the local index.
enum DerivedText {
    /// Folds `text` for matching while keeping the original characters.
    ///
    /// - Parameter text: Text to fold.
    /// - Returns: Folded text and its offset map.
    static func normalize(_ text: String) -> DerivedNormalizedText {
        let characters = Array(text)
        var value = ""
        var offsets: [Int] = []
        var previousWasDigit = false

        for (offset, character) in characters.enumerated() {
            let folded = String(character).folding(
                options: [.caseInsensitive, .widthInsensitive, .diacriticInsensitive],
                locale: nil
            )
            let next = offset + 1 < characters.count ? characters[offset + 1] : nil
            for scalar in folded.unicodeScalars {
                let isWord = CharacterSet.alphanumerics.contains(scalar)
                let isDigit = CharacterSet.decimalDigits.contains(scalar)
                let isDecimalPoint = scalar == "." && previousWasDigit && next?.isNumber == true
                let isSign = scalar == "-" && next?.isNumber == true
                if isWord || isDecimalPoint || isSign {
                    value.unicodeScalars.append(scalar)
                    offsets.append(offset)
                    previousWasDigit = isDigit
                } else {
                    if value.last != " " {
                        value.append(" ")
                        offsets.append(offset)
                    }
                    previousWasDigit = false
                }
            }
        }
        if value.last == " ", !offsets.isEmpty {
            value.removeLast()
            offsets.removeLast()
        }
        return DerivedNormalizedText(original: text, value: value, offsets: offsets)
    }

    /// Splits a folded string into match groups.
    ///
    /// Latin and number runs stay whole, so `A12` never becomes `A` and `12`.
    /// CJK runs become overlapping two-character grams, which is what makes a
    /// substring such as `续航` find a sentence that writes `续航表现`.
    ///
    /// - Parameter value: Folded text.
    /// - Returns: Match groups, each holding synonyms for one token.
    static func tokenGroups(of value: String) -> [[String]] {
        var groups: [[String]] = []
        for run in value.split(separator: " ", omittingEmptySubsequences: true) {
            let tokens = tokens(of: String(run))
            for token in tokens where !groups.contains(where: { $0.first == token }) {
                groups.append([token] + DerivedSynonymTable.alternatives(for: token))
            }
        }
        return groups
    }

    /// Tokens of one folded run.
    ///
    /// - Parameter run: A space-free run of folded characters.
    /// - Returns: Latin words or CJK grams.
    static func tokens(of run: String) -> [String] {
        guard !run.isEmpty else { return [] }
        if containsCJK(run) {
            let characters = Array(run)
            guard characters.count > 1 else { return [run] }
            return (0..<(characters.count - 1)).map { String(characters[$0...($0 + 1)]) }
        }
        return [run]
    }

    /// Whether a string contains a CJK or kana character.
    ///
    /// - Parameter value: Text to inspect.
    /// - Returns: `true` when two-character grams are the useful unit.
    static func containsCJK(_ value: String) -> Bool {
        value.unicodeScalars.contains { scalar in
            switch scalar.value {
            case 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF:
                return true
            default:
                return false
            }
        }
    }

    /// Whether a token carries a digit and therefore needs word boundaries.
    ///
    /// - Parameter token: Folded token.
    /// - Returns: `true` when `A12` must not match inside `A120`.
    static func requiresBoundary(_ token: String) -> Bool {
        token.contains { $0.isNumber }
    }
}

// MARK: - Synonyms

/// Small, explicit synonym groups for library queries.
///
/// The table is a fixed list a person can read and correct; nothing expands a
/// query with a model, and an unknown word stays exactly what the user typed.
enum DerivedSynonymTable {
    private static let groups: [[String]] = [
        ["续航", "电量", "电池"],
        ["价格", "价钱", "报价"],
        ["参数", "规格", "配置"],
        ["评审", "开会", "会议"],
        ["发布", "发售", "上线"],
        ["对比", "对照", "比较"],
        ["演示", "展示", "演示页"],
    ]

    /// Every word in the same group as `token`, excluding `token` itself.
    ///
    /// - Parameter token: Folded token.
    /// - Returns: Alternative words, longest first.
    static func alternatives(for token: String) -> [String] {
        guard !DerivedText.containsCJK(token) else {
            return groups.first { $0.contains(token) }?.filter { $0 != token } ?? []
        }
        return []
    }
}

// MARK: - Query

/// A planned local query.
struct DerivedQuery: Sendable {
    /// The words as the user typed them.
    let raw: String
    /// Folded phrase, used for an exact-phrase bonus.
    let phrase: String
    /// Required match groups; every group must match once.
    let groups: [[String]]

    /// A query that cannot match anything.
    static let empty = DerivedQuery(raw: "", phrase: "", groups: [])

    /// Whether the query has nothing to look for.
    var isEmpty: Bool { phrase.isEmpty || groups.isEmpty }
}

/// Turns typed words into a deterministic local query.
enum DerivedQueryPlanner {
    /// Plans one query.
    ///
    /// A query is deliberately small: at most twelve groups, so a pasted
    /// paragraph cannot make the index do unbounded work. Input that folds to
    /// nothing (only punctuation) plans to ``DerivedQuery/empty`` and searches
    /// nothing.
    ///
    /// - Parameter raw: Query as typed.
    /// - Returns: The planned query.
    static func plan(_ raw: String) -> DerivedQuery {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }
        let normalized = DerivedText.normalize(trimmed)
        guard !normalized.isBlank else { return .empty }
        let groups = Array(DerivedText.tokenGroups(of: normalized.value).prefix(12))
        guard !groups.isEmpty else { return .empty }
        let phrase = normalized.value.trimmingCharacters(in: .whitespaces)
        return DerivedQuery(raw: trimmed, phrase: phrase, groups: groups)
    }
}

// MARK: - Matching

/// Finds tokens and phrases in folded text.
enum DerivedMatcher {
    /// Every range where `needle` occurs in `haystack`.
    ///
    /// A token that contains a digit must sit on a word boundary, so `A12` is
    /// never found inside `A120`.
    ///
    /// - Parameters:
    ///   - needle: Folded token or phrase.
    ///   - haystack: Folded text.
    /// - Returns: Ranges in the folded text, left to right.
    static func ranges(of needle: String, in haystack: DerivedNormalizedText) -> [Range<String.Index>] {
        guard !needle.isEmpty else { return [] }
        let requiresBoundary = DerivedText.requiresBoundary(needle)
        var results: [Range<String.Index>] = []
        var searchStart = haystack.value.startIndex
        while searchStart < haystack.value.endIndex,
            let found = haystack.value.range(of: needle, range: searchStart..<haystack.value.endIndex)
        {
            if !requiresBoundary || hasBoundaries(found, in: haystack.value) {
                results.append(found)
            }
            searchStart =
                found.upperBound > found.lowerBound ? found.upperBound : haystack.value.index(after: found.lowerBound)
            if results.count >= 32 { break }
        }
        return results
    }

    /// Whether a found range sits on word boundaries.
    private static func hasBoundaries(_ range: Range<String.Index>, in value: String) -> Bool {
        if range.lowerBound > value.startIndex {
            let previous = value[value.index(before: range.lowerBound)]
            if previous.isLetter || previous.isNumber { return false }
        }
        if range.upperBound < value.endIndex {
            let next = value[range.upperBound]
            if next.isLetter || next.isNumber { return false }
        }
        return true
    }
}

// MARK: - Excerpt

/// Cuts a readable excerpt out of the original text.
enum DerivedExcerpt {
    /// Builds an excerpt around one match.
    ///
    /// The excerpt is cut from the original characters, so the reader sees the
    /// text that was stored rather than the folded form. Newlines become spaces
    /// and the cut is moved outward to the nearest space so a word is not split.
    ///
    /// - Parameters:
    ///   - original: Text the match was found in.
    ///   - range: Range of the match in `original`.
    ///   - radius: Characters of context on each side.
    /// - Returns: A single-line excerpt, possibly shortened with an ellipsis.
    static func make(from original: String, around range: Range<String.Index>, radius: Int) -> String {
        let characters = Array(original)
        guard !characters.isEmpty else { return "" }
        var start = original.distance(from: original.startIndex, to: range.lowerBound)
        var end = original.distance(from: original.startIndex, to: range.upperBound)
        start = max(0, start - radius)
        end = min(characters.count, end + radius)
        // Move both edges to a natural break without growing past the radius much.
        var left = start
        while left > 0, characters[left - 1] != " ", characters[left - 1] != "\n",
            start - left < 24
        {
            left -= 1
        }
        var right = end
        while right < characters.count, characters[right] != " ", characters[right] != "\n",
            right - end < 24
        {
            right += 1
        }
        let slice = String(characters[left..<right])
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\t", with: " ")
        let collapsed = slice.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        let prefix = left > 0 ? "…" : ""
        let suffix = right < characters.count ? "…" : ""
        return prefix + collapsed + suffix
    }
}

// MARK: - Ranking

/// Scores one candidate text against a query.
enum DerivedRanker {
    /// Scores `haystack`, or returns `nil` when any group is missing.
    ///
    /// The score is a ranking signal, never a confidence claim: an exact phrase
    /// wins, and otherwise each matched group contributes `1 / (60 + position)`
    /// so an earlier match ranks higher. This is deliberately a lexical score;
    /// no embedding and no cross-modal comparison is mixed into it, and there is
    /// no version to compare against.
    ///
    /// - Parameters:
    ///   - query: Planned query.
    ///   - haystack: Candidate text.
    /// - Returns: A positive score, or `nil`.
    static func score(_ query: DerivedQuery, in haystack: DerivedNormalizedText) -> Double? {
        guard !query.isEmpty, !haystack.value.isEmpty else { return nil }
        var total: Double = 0
        var phraseRange: Range<String.Index>?
        if query.phrase.count >= 2 {
            phraseRange = DerivedMatcher.ranges(of: query.phrase, in: haystack).first
            if phraseRange != nil { total += 3 }
        }
        for group in query.groups {
            guard let best = earliestMatch(of: group, in: haystack) else { return nil }
            let position = haystack.value.distance(from: haystack.value.startIndex, to: best.lowerBound)
            total += 1 / (60 + Double(position))
        }
        return total
    }

    /// Range the excerpt should be cut around.
    ///
    /// - Parameters:
    ///   - query: Planned query.
    ///   - haystack: Candidate text.
    /// - Returns: The first phrase or token match, in folded coordinates.
    static func anchor(_ query: DerivedQuery, in haystack: DerivedNormalizedText) -> Range<String.Index>? {
        if query.phrase.count >= 2, let phrase = DerivedMatcher.ranges(of: query.phrase, in: haystack).first {
            return phrase
        }
        var best: Range<String.Index>?
        for group in query.groups {
            guard let range = earliestMatch(of: group, in: haystack) else { continue }
            if let current = best {
                if range.lowerBound < current.lowerBound { best = range }
            } else {
                best = range
            }
        }
        return best
    }

    /// Earliest occurrence of any word in one group.
    private static func earliestMatch(
        of group: [String],
        in haystack: DerivedNormalizedText
    ) -> Range<String.Index>? {
        var best: Range<String.Index>?
        for alternative in group {
            guard let range = DerivedMatcher.ranges(of: alternative, in: haystack).first else { continue }
            if let current = best {
                if range.lowerBound < current.lowerBound { best = range }
            } else {
                best = range
            }
        }
        return best
    }
}
