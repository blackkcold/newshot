import Foundation

// MARK: - Candidate

/// One unit the title policy may quote.
struct DerivedTitleUnit: Sendable {
    /// Text the reader is allowed to use.
    let text: String
    /// Segment the text came from.
    let segmentID: UUID
    /// Track role, or `text` for a frame or a screenshot.
    let role: String
    /// Position inside the segment.
    let seconds: Double
}

/// A title the policy considered, with the evidence it kept.
struct DerivedTitleCandidate: Sendable {
    /// Sanitized visible title.
    let title: String
    /// Ranking score in `0...1`; a signal, not a confidence.
    let score: Double
    /// Distance to the next best candidate.
    let lead: Double
    /// Number of independent units that support it.
    let support: Int
    /// Where the words came from.
    let locators: [DerivedTitleLocator]

    /// Whether the title may be shown without the user asking.
    ///
    /// Two non-overlapping units, a score of at least
    /// ``DerivedTitlePolicy/automaticThreshold`` and a lead of at least
    /// ``DerivedTitlePolicy/leadThreshold`` are required; everything else stays a
    /// type-and-date fallback instead of a guess.
    var isConfident: Bool {
        support >= DerivedTitlePolicy.minimumSupport
            && score >= DerivedTitlePolicy.automaticThreshold
            && lead >= DerivedTitlePolicy.leadThreshold
    }
}

// MARK: - Policy

/// Turns authorised text into a short, safe title.
///
/// Three rules are absolute: a name the user wrote always wins, a candidate that
/// looks like a phone number, an account, a token or an address never becomes a
/// title, and a candidate that is not clearly supported falls back to the
/// type-and-date name instead of inventing a summary.
enum DerivedTitlePolicy {
    /// Score a candidate needs before it may be shown automatically.
    static let automaticThreshold = 0.85
    /// Lead over the next candidate that makes the choice unambiguous.
    static let leadThreshold = 0.15
    /// Units a candidate needs before it may be shown automatically.
    static let minimumSupport = 2
    /// Target length for CJK titles.
    static let targetCJKLength = 24
    /// Target length for Latin titles.
    static let targetLatinLength = 48
    /// Hard limit on visible characters.
    static let hardLimit = 60
    /// Shortest title worth showing.
    static let minimumLength = 2
    /// Units closer than this are the same evidence and never count twice.
    static let unitBucketSeconds: Double = 10

    private static let genericPhrases: Set<String> = [
        "录音", "录屏", "视频", "音频", "会议", "今天", "昨天", "刚才", "内容",
        "片段", "文件", "我们", "他们", "大家", "这个", "那个", "一下", "然后",
        "因为", "所以", "可以", "就是", "没有", "什么",
    ]

    private static let sensitiveWords: [String] = [
        "密码", "口令", "验证码", "身份证", "银行卡", "账号", "账户", "地址",
        "电话", "手机号", "邮箱", "password", "passwd", "secret", "token",
        "apikey", "api key", "credential", "ssn",
    ]

    // MARK: Sanitation

    /// Makes `raw` safe to show as a title.
    ///
    /// The value is NFC, has no control, bidi or zero-width characters, no path
    /// separator, and no leading or trailing space. It is capped at the target
    /// length for its script and never exceeds ``hardLimit`` characters.
    ///
    /// - Parameter raw: Candidate text.
    /// - Returns: A displayable title, or `nil` when nothing usable is left.
    static func sanitize(_ raw: String) -> String? {
        var text = raw.precomposedStringWithCanonicalMapping
        guard !text.isEmpty else { return nil }

        var cleaned = ""
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x0000...0x001F, 0x007F:
                continue
            case 0x200B...0x200F, 0x202A...0x202E, 0x2060...0x2069, 0xFEFF:
                continue
            case 0x002F, 0x005C, 0x003A:
                // A title is a name, never a path.
                cleaned.append(" ")
            default:
                cleaned.unicodeScalars.append(scalar)
            }
        }
        text = cleaned
        text = text.replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\t", with: " ")
        text = text.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: "-–—·,.;:!?，。；：！？、"))

        guard !text.isEmpty, text != ".", text != "..", !text.hasPrefix(".") else { return nil }
        guard text.count >= minimumLength else { return nil }

        let target = DerivedText.containsCJK(text) ? targetCJKLength : targetLatinLength
        if text.count > target {
            let end = text.index(text.startIndex, offsetBy: target)
            text = String(text[text.startIndex..<end])
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "-–—·,.;:!?，。；：！？、"))
        }
        guard text.count <= hardLimit, text.count >= minimumLength else { return nil }
        return text
    }

    /// Whether `text` looks like something that must never become a title.
    ///
    /// Numbers long enough to be a phone number or an identifier, contact
    /// details, links, tokens and secret-bearing words are all refused.
    ///
    /// - Parameter text: Candidate text.
    /// - Returns: `true` when the text must not be shown automatically.
    static func isSensitive(_ text: String) -> Bool {
        let lowered = text.lowercased()
        if sensitiveWords.contains(where: { lowered.contains($0) }) { return true }
        if lowered.contains("://") || lowered.contains("www.") { return true }
        if lowered.contains("@"), lowered.contains(".") { return true }

        var digitRun = 0
        var longestDigitRun = 0
        for character in text {
            if character.isNumber {
                digitRun += 1
                longestDigitRun = max(longestDigitRun, digitRun)
            } else {
                digitRun = 0
            }
        }
        if longestDigitRun >= 7 { return true }

        // A token: one long unbroken run mixing letters and digits.
        for run in text.split(whereSeparator: { $0 == " " || $0 == "-" || $0 == "_" }) {
            guard run.count >= 24 else { continue }
            let hasDigit = run.contains { $0.isNumber }
            let hasLetter = run.contains { $0.isLetter }
            if hasDigit && hasLetter { return true }
        }
        return false
    }

    // MARK: Selection

    /// Best candidate for a recording or a screenshot.
    ///
    /// - Parameter passages: Authorised units, in playback order.
    /// - Returns: The best candidate, or `nil` when nothing survives.
    static func candidate(from passages: [DerivedStoredPassage]) -> DerivedTitleCandidate? {
        let units = passages.map {
            DerivedTitleUnit(
                text: $0.text,
                segmentID: $0.segmentID,
                role: $0.role,
                seconds: $0.seconds
            )
        }
        return candidate(from: units)
    }

    /// Best candidate for a set of units.
    ///
    /// - Parameter units: Authorised units.
    /// - Returns: The best candidate, or `nil` when nothing survives.
    static func candidate(from units: [DerivedTitleUnit]) -> DerivedTitleCandidate? {
        let distinct = distinctUnits(units)
        guard !distinct.isEmpty else { return nil }

        var support: [String: [DerivedTitleUnit]] = [:]
        for unit in distinct {
            // Splitting on punctuation first would turn an address into safe-looking pieces.
            guard !isSensitive(unit.text) else { continue }
            var counted: Set<String> = []
            for phrase in phrases(in: unit.text) {
                guard let title = sanitize(phrase), !isSensitive(title),
                    !genericPhrases.contains(title), counted.insert(title).inserted
                else { continue }
                support[title, default: []].append(unit)
            }
        }
        guard !support.isEmpty else { return nil }

        let scored = support.map { element -> DerivedTitleCandidate in
            let title = element.key
            let unitList = element.value
            let coverage = min(1, Double(unitList.count) / Double(max(1, distinct.count)))
            let independence = min(1, Double(unitList.count) / 3)
            let specificity = min(
                1,
                Double(title.count) / Double(DerivedText.containsCJK(title) ? 12 : 24)
            )
            let score = 0.40 * coverage + 0.35 * independence + 0.25 * specificity
            let locators = unitList.map {
                DerivedTitleLocator(segmentID: $0.segmentID, role: $0.role, seconds: $0.seconds)
            }
            return DerivedTitleCandidate(
                title: title,
                score: score,
                lead: 0,
                support: unitList.count,
                locators: locators
            )
        }
        .sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.support != rhs.support { return lhs.support > rhs.support }
            return lhs.title.count > rhs.title.count
        }

        guard let first = scored.first else { return nil }
        let runnerUp = scored.dropFirst().first
        let lead = runnerUp.map { max(0, first.score - $0.score) } ?? first.score
        return DerivedTitleCandidate(
            title: first.title,
            score: first.score,
            lead: lead,
            support: first.support,
            locators: first.locators
        )
    }

    /// Units with repeated material removed.
    ///
    /// Two phrases ten seconds apart are different evidence; the same phrase in
    /// the same ten seconds is the same evidence and counts once.
    private static func distinctUnits(_ units: [DerivedTitleUnit]) -> [DerivedTitleUnit] {
        var previous: [UUID: Double] = [:]
        var lines: Set<String> = []
        var result: [DerivedTitleUnit] = []
        for unit in units {
            if unit.role == "text" {
                // Still images have no time axis. Distinct OCR lines, not synthetic
                // timestamps or repetitions of one line, supply the evidence.
                let line = unit.text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
                guard lines.insert(line).inserted else { continue }
            } else {
                guard unit.seconds.isFinite, unit.seconds >= 0 else { continue }
                if let last = previous[unit.segmentID], unit.seconds - last < unitBucketSeconds { continue }
                previous[unit.segmentID] = unit.seconds
            }
            result.append(unit)
        }
        return result
    }

    /// Short phrases inside one unit.
    private static func phrases(in text: String) -> [String] {
        let separators = CharacterSet(charactersIn: "。！？；，、,.!?;\n\r\t")
        return text.components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= minimumLength }
    }
}
