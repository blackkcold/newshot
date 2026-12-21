import CoreGraphics
import Foundation

/// 一列要取什么、在哪儿、怎么判类型。
enum TableColumnKind: Sendable, Hashable {
    case text
    case number(unit: String?)

    var unitSymbol: String? {
        if case .number(let unit) = self { return unit }
        return nil
    }

    var isNumeric: Bool {
        if case .number = self { return true }
        return false
    }
}

/// 列在图片里的范围，归一化 0…1，左上角原点。
///
/// 横向用 `TableColumnBand` 表示列位；纵向范围只给表头，数据行各自携带自己的矩形。
struct TableColumnBand: Sendable, Equatable {
    var start: Double
    var end: Double

    var width: Double { max(0, end - start) }

    func contains(_ position: Double) -> Bool { position >= start && position <= end }

    func overlaps(_ other: TableColumnBand) -> Bool {
        start < other.end && other.start < end
    }

    /// 两个区间的交集占较窄者的比例，用来判断一个 OCR 单元格属于哪一列。
    static func overlapRatio(_ lhs: TableColumnBand, _ rhs: TableColumnBand) -> Double {
        let lower = max(lhs.start, rhs.start)
        let upper = min(lhs.end, rhs.end)
        let overlap = max(0, upper - lower)
        let narrower = min(lhs.width, rhs.width)
        guard narrower > 0 else { return 0 }
        return overlap / narrower
    }
}

/// 一列：名字、类型、列位。名字来自用户确认过的表头，不靠猜。
struct TableColumn: Identifiable, Sendable, Equatable {
    let id: UUID
    var name: String
    var kind: TableColumnKind
    var band: TableColumnBand
    /// 表头里出现同名同义项时置真，该列所有值都要人工确认。
    var isDuplicate: Bool

    init(
        id: UUID = UUID(),
        name: String,
        kind: TableColumnKind,
        band: TableColumnBand,
        isDuplicate: Bool = false
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.band = band
        self.isDuplicate = isDuplicate
    }
}

/// 列布局本身的问题。出现这些就不能自动复用。
enum ColumnLayoutIssue: Sendable, Equatable {
    case emptyColumn(index: Int)
    case nonMonotonic(index: Int)
    case overlapping(first: Int, second: Int)
}

/// 模板与当前这张表头的匹配结果。
enum ColumnTemplateFit: Sendable, Equatable {
    case exact
    /// 表头一致、位置整体偏移但在 3% 以内，仍可自动复用。
    case shifted(Double)
    /// 表头名字对不上：不套用，交给用户看。
    case headerMismatch([String])
    /// 这张图没找到表头：只能按位置取，并明确标出。
    case headerMissing
    case offsetTooLarge(Double)
    case invalidLayout(ColumnLayoutIssue)
}

/// 一张确认过的列定义。只复用「取哪几列、什么单位、怎么核对」，
/// 不保存这一批的值、窗口标题、截图或屏幕位置。
struct ColumnTemplate: Sendable, Equatable {
    var id: UUID
    var columns: [TableColumn]
    /// 表头行在图里的纵向范围，用来区分表头和数据行。
    var headerBand: TableColumnBand?
    /// 建立模板时的图尺寸，只作记录；列位是归一化的，不随尺寸拉伸。
    var originSize: CGSize
    var revision: UInt64

    init(
        id: UUID = UUID(),
        columns: [TableColumn],
        headerBand: TableColumnBand? = nil,
        originSize: CGSize,
        revision: UInt64 = 0
    ) {
        self.id = id
        self.columns = columns
        self.headerBand = headerBand
        self.originSize = originSize
        self.revision = revision
    }

    var headerNames: [String] { columns.map(\.name) }

    var hasDuplicateNames: Bool {
        columns.contains { $0.isDuplicate }
    }

    /// 列的先后必须单调且互不重叠；否则同一块像素会被两列同时取走。
    var layoutIssue: ColumnLayoutIssue? {
        for index in columns.indices {
            if columns[index].band.width <= 0.005 { return .emptyColumn(index: index) }
            guard index > 0 else { continue }
            if columns[index].band.start < columns[index - 1].band.start {
                return .nonMonotonic(index: index)
            }
            if columns[index].band.overlaps(columns[index - 1].band) {
                return .overlapping(first: index - 1, second: index)
            }
        }
        return nil
    }

    /// 自动复用前的三道门：布局有效、表头一致、位置偏移不超过 3%。
    func fit(headerNames found: [String], offset: Double) -> ColumnTemplateFit {
        if let issue = layoutIssue { return .invalidLayout(issue) }
        guard !found.isEmpty else { return .headerMissing }
        let expected = columns.map { TableText.normalizeHeader($0.name) }
        let actual = found.map { TableText.normalizeHeader($0) }
        if expected != actual {
            let mismatches = zip(expected, actual)
                .filter { $0 != $1 }
                .map { $1.isEmpty ? $0 : $1 }
            return .headerMismatch(mismatches.isEmpty ? actual : mismatches)
        }
        if offset > 0.03 { return .offsetTooLarge(offset) }
        return offset > 0.01 ? .shifted(offset) : .exact
    }

    /// 手工加一列：优先放在末尾的空隙里；没有空隙就把现有列等分后补最后一列。
    ///
    /// 只改列定义，不动已有格子的证据：已填的值和更正都留在原位。
    mutating func appendColumn(named name: String, kind: TableColumnKind) {
        var updated = columns
        let gapStart = updated.last?.band.end ?? 0
        if 1.0 - gapStart >= 0.08 {
            updated.append(
                TableColumn(
                    name: name,
                    kind: kind,
                    band: TableColumnBand(start: gapStart, end: 1.0)
                )
            )
        } else {
            let count = updated.count + 1
            let width = 1.0 / Double(count)
            for index in updated.indices {
                let start = width * Double(index)
                updated[index].band = TableColumnBand(start: start, end: start + width)
            }
            updated.append(
                TableColumn(
                    name: name,
                    kind: kind,
                    band: TableColumnBand(start: width * Double(count - 1), end: 1.0)
                )
            )
        }
        columns = updated
        // `markDuplicateNames` owns the revision bump, so one edit is one revision.
        markDuplicateNames()
    }

    /// 用户改名。编辑中允许暂时为空（否则清空重打会被弹回旧值）；
    /// 关闭列管理时再补通用名。
    @discardableResult
    mutating func renameColumn(id: UUID, name: String) -> Bool {
        guard let index = columns.firstIndex(where: { $0.id == id }) else { return false }
        guard columns[index].name != name else { return false }
        columns[index].name = name
        markDuplicateNames()
        return true
    }

    /// 删一列，返回被删列原来的位置，供界面原位撤销。
    mutating func removeColumn(id: UUID) -> Int? {
        guard columns.count > 1 else { return nil }
        guard let index = columns.firstIndex(where: { $0.id == id }) else { return nil }
        columns.remove(at: index)
        markDuplicateNames()
        return index
    }

    /// 在原位置插回一列，用于撤销删除。
    mutating func insertColumn(_ column: TableColumn, at index: Int) {
        let target = min(max(0, index), columns.count)
        columns.insert(column, at: target)
        markDuplicateNames()
    }

    func columnIndex(id: UUID) -> Int? {
        columns.firstIndex { $0.id == id }
    }

    /// 表头同名（含空白差异）即视为重复列，需要人工确认。
    mutating func markDuplicateNames() {
        var seen: [String: Int] = [:]
        for column in columns {
            let key = TableText.normalizeHeader(column.name)
            seen[key, default: 0] += 1
        }
        columns = columns.map { column in
            var updated = column
            updated.isDuplicate = (seen[TableText.normalizeHeader(column.name)] ?? 0) > 1
            return updated
        }
        revision += 1
    }
}

/// 格子的问题类别。界面按键取文案，模型层不带本地化字符串。
enum TableCellIssue: Sendable, Equatable {
    /// 看起来像数字但夹了字母，例如 `1O`。
    case looksNumericButHasLetters(String)
    /// 千分位、地区小数点或全角形式，无法从原文安全判断。
    case ambiguousNumberFormat
    /// 单位与列的期望不一致（`found` 为空即单位缺失）。
    case unitConflict(expected: String?, found: String)
    /// 表头重复，这一列不能自动判断。
    case duplicateColumn
    /// 疑为合并单元格：同一行里有两个片段落在同一列。
    case mergedCell
    /// 置信度偏低。
    case lowConfidence(Int)
    /// 表头与模板不一致。
    case headerMismatch
    /// 含控制符或不可见前缀。
    case invisibleCharacters
    /// 以公式字符开头的外来文本。
    case formulaLike
    /// 认不出是数字。
    case unrecognizedNumber

    var isBlocking: Bool {
        switch self {
        case .lowConfidence:
            return false
        default:
            return true
        }
    }
}

/// 一个格子的状态。原文永远保留在 `original`，清洗后的值不反写来源。
enum TableCellState: Sendable, Equatable {
    case value(Decimal)
    case text
    case needsReview(TableCellIssue)
    case missing
    case converted(
        value: Decimal,
        from: Decimal,
        operand: Decimal,
        fromUnit: String,
        toUnit: String,
        operation: TableConversionOperation
    )
}

/// 带出处的单元格：来源序号、修订、原图矩形、原文、单位、状态、更正。
struct TableCellEvidence: Identifiable, Sendable, Equatable {
    let id: UUID
    let memberIndex: Int
    let memberRevision: UInt64
    /// 单元格在原图里的归一化矩形；合并格为整个合并区域，左上原点。
    let rect: CGRect
    let original: String
    var correction: String?
    var state: TableCellState
    /// OCR 置信度百分比。
    let confidence: Int
    /// 逻辑合并跨度：锚点格声明自身覆盖的行/列数；被覆盖占位格保持 1。
    let rowSpan: Int
    let colSpan: Int
    /// 被前一行/列的合并格覆盖，只用于保持按列对齐的平铺数组，不渲染。
    let isCoveredByMerge: Bool
    /// 被覆盖占位格指向的锚点格 ID。
    let anchorCellID: UUID?
    /// 网格中确实为空、不是 OCR 失败的单元格；不进入疑点。
    var isExplicitlyEmpty: Bool
    /// 多行单元格内每条视觉文本行的原图矩形，供回查高亮。
    let lineRects: [CGRect]

    init(
        id: UUID = UUID(),
        memberIndex: Int,
        memberRevision: UInt64,
        rect: CGRect,
        original: String,
        correction: String? = nil,
        state: TableCellState,
        confidence: Int,
        rowSpan: Int = 1,
        colSpan: Int = 1,
        isCoveredByMerge: Bool = false,
        anchorCellID: UUID? = nil,
        isExplicitlyEmpty: Bool = false,
        lineRects: [CGRect] = []
    ) {
        self.id = id
        self.memberIndex = memberIndex
        self.memberRevision = memberRevision
        self.rect = rect
        self.original = original
        self.correction = correction
        self.state = state
        self.confidence = confidence
        self.rowSpan = rowSpan
        self.colSpan = colSpan
        self.isCoveredByMerge = isCoveredByMerge
        self.anchorCellID = anchorCellID
        self.isExplicitlyEmpty = isExplicitlyEmpty
        self.lineRects = lineRects
    }

    /// 用户看到并会交付的文本：更正优先，其次是原文。
    var effectiveText: String {
        if isCoveredByMerge || isExplicitlyEmpty { return "" }
        return correction ?? original
    }

    var isVerified: Bool {
        if isCoveredByMerge || isExplicitlyEmpty { return false }
        switch state {
        case .value, .text, .converted:
            return true
        case .needsReview, .missing:
            return false
        }
    }

    var isMissing: Bool {
        if isCoveredByMerge || isExplicitlyEmpty { return false }
        if case .missing = state { return true }
        return false
    }

    var issue: TableCellIssue? {
        if isCoveredByMerge || isExplicitlyEmpty { return nil }
        if case .needsReview(let issue) = state { return issue }
        return nil
    }

    /// 导出用数值：已核实的值或换算结果。
    var isConverted: Bool {
        if case .converted = state { return true }
        return false
    }

    var exportedNumber: Decimal? {
        if isCoveredByMerge || isExplicitlyEmpty { return nil }
        switch state {
        case .value(let value):
            return value
        case .converted(let value, _, _, _, _, _):
            return value
        case .text, .needsReview, .missing:
            return nil
        }
    }

    /// 表格里显示的值。缺数据显示破折号，真实空白保持空白，不补数字。
    var displayText: String {
        if isCoveredByMerge || isExplicitlyEmpty { return "" }
        switch state {
        case .value(let value):
            return TableText.format(value)
        case .converted(let value, let source, let operand, let fromUnit, let toUnit, let operation):
            let symbol = operation == .divide ? "÷" : "×"
            return "\(TableText.format(source)) \(fromUnit) \(symbol) \(TableText.format(operand))"
                + " = \(TableText.format(value)) \(toUnit)"
        case .text:
            return effectiveText
        case .needsReview:
            return effectiveText.isEmpty ? "—" : effectiveText
        case .missing:
            return "—"
        }
    }

    /// 用户更正后重新分类；更正过的值不再当作自动猜测。
    func reclassified(text: String, column: TableColumn) -> TableCellEvidence {
        var updated = self
        let trimmed = text
        updated.correction = trimmed
        updated.isExplicitlyEmpty = false
        updated.state = ColumnTemplate.classify(
            text: trimmed,
            column: column,
            confidence: confidence,
            isUserEdit: true
        )
        return updated
    }

    /// 用户确认换算：只换算这一项，原值留在 `from`，不覆盖来源。
    func convertedToColumnUnit() -> TableCellEvidence? {
        guard case .needsReview(let issue) = state else { return nil }
        guard case .unitConflict(let expected, _) = issue, let expected else { return nil }
        guard case .number(let value, let unit?) = ColumnTemplate.readNumber(effectiveText) else {
            return nil
        }
        guard let conversion = TableUnit.convert(value, from: unit, into: expected) else {
            return nil
        }
        var updated = self
        updated.state = .converted(
            value: conversion.value,
            from: conversion.from,
            operand: conversion.operand,
            fromUnit: conversion.fromUnit,
            toUnit: conversion.toUnit,
            operation: conversion.operation
        )
        return updated
    }
}

extension ColumnTemplate {
    /// 按列类型判断一个格子的状态。`isUserEdit` 为真时更正值视为已确认。
    static func classify(
        text: String,
        column: TableColumn,
        confidence: Int,
        isUserEdit: Bool
    ) -> TableCellState {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .missing }
        if column.isDuplicate { return .needsReview(.duplicateColumn) }
        if TableText.hasInvisibleCharacters(trimmed) {
            return isUserEdit ? .text : .needsReview(.invisibleCharacters)
        }
        switch column.kind {
        case .text:
            return .text
        case .number(let expectedUnit):
            return classifyNumber(
                trimmed,
                expectedUnit: expectedUnit,
                isUserEdit: isUserEdit
            )
        }
    }

    /// 数字列的分支：先严格读数，再按单位是否一致决定是值还是待核对。
    private static func classifyNumber(
        _ text: String,
        expectedUnit: String?,
        isUserEdit: Bool
    ) -> TableCellState {
        switch readNumber(text) {
        case .ambiguous(let issue):
            return .needsReview(issue)
        case .notNumeric:
            // `=1+2` 这类以公式字符开头的内容单独标出，其余认不出的按非数字处理。
            return .needsReview(
                TableText.looksLikeFormula(text) ? .formulaLike : .unrecognizedNumber
            )
        case .number(let value, let unit):
            if isUserEdit && unit == nil { return .value(value) }
            guard let expectedUnit else {
                if let unit, !unit.isEmpty {
                    return .needsReview(.unitConflict(expected: nil, found: unit))
                }
                return .value(value)
            }
            guard let unit else {
                return .needsReview(.unitConflict(expected: expectedUnit, found: ""))
            }
            if TableUnit.compatible(unit, expectedUnit) { return .value(value) }
            return .needsReview(.unitConflict(expected: expectedUnit, found: unit))
        }
    }

    /// 严格读数。只接受 ASCII 数字、可选正负号、单个小数点；
    /// 千分位、地区小数点和全角形式都标为歧义，原文保留给用户判断。
    static func readNumber(_ raw: String) -> TableNumberReading {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .notNumeric }
        if TableText.hasInvisibleCharacters(trimmed) {
            return .ambiguous(.invisibleCharacters)
        }
        switch scanToken(trimmed) {
        case .ambiguous(let issue):
            return .ambiguous(issue)
        case .notNumeric:
            return .notNumeric
        case .number(let value, let rest):
            return readUnit(value: value, rest: rest, original: trimmed)
        }
    }

    /// 扫描开头的数字部分；千分位、全角数字和减号变体在这里就被判为歧义。
    private static func scanToken(_ text: String) -> TableNumberScan {
        let scalars = Array(text.unicodeScalars)
        var index = 0
        var sign = ""
        if let first = scalars.first, first == "-" || first == "+" {
            sign = first == "-" ? "-" : ""
            index = 1
        }
        var token = ""
        var dotCount = 0
        var digitCount = 0
        while index < scalars.count {
            let scalar = scalars[index]
            if scalar.isASCIIDigit {
                token.unicodeScalars.append(scalar)
                digitCount += 1
                index += 1
                continue
            }
            if scalar == "." {
                dotCount += 1
                token.unicodeScalars.append(scalar)
                index += 1
                continue
            }
            break
        }
        if let stop = scalars.dropFirst(index).first, isAmbiguousSeparator(stop) {
            return .ambiguous(.ambiguousNumberFormat)
        }
        if digitCount == 0 {
            guard let first = scalars.first, isAmbiguousSeparator(first) else {
                return .notNumeric
            }
            return .ambiguous(.ambiguousNumberFormat)
        }
        guard dotCount <= 1 else { return .ambiguous(.unrecognizedNumber) }
        guard let value = Decimal(string: sign + token, locale: Locale(identifier: "en_US_POSIX"))
        else { return .notNumeric }
        return .number(value, rest: String(String.UnicodeScalarView(scalars[index...])))
    }

    /// 数字后面的部分：紧贴的英文字母说明这不是一个干净的数字，其余当成单位。
    private static func readUnit(value: Decimal, rest: String, original: String) -> TableNumberReading {
        if let first = rest.unicodeScalars.first,
            first.isASCII, CharacterSet.letters.contains(first)
        {
            // `1O`、`12h`：数字与字母紧贴，不能把 `O` 当成单位静默接受。
            return .ambiguous(.looksNumericButHasLetters(original))
        }
        let unit = rest.trimmingCharacters(in: .whitespacesAndNewlines)
        if unit.contains(where: { $0.isNumber }) || unit.count > 12 {
            return .ambiguous(.unrecognizedNumber)
        }
        return .number(value, unit: unit.isEmpty ? nil : unit)
    }

    private static func isAmbiguousSeparator(_ scalar: UnicodeScalar) -> Bool {
        if scalar == "," || scalar == "，" || scalar == "。" || scalar == "．" { return true }
        if scalar == "−" || scalar == "－" || scalar == "＋" { return true }
        return CharacterSet.decimalDigits.contains(scalar) && !scalar.isASCII
    }
}

/// 数字扫描的中间结果：拿到值和剩余文本，或直接给出歧义原因。
private enum TableNumberScan {
    case number(Decimal, rest: String)
    case ambiguous(TableCellIssue)
    case notNumeric
}

extension UnicodeScalar {
    /// 只有 ASCII 数字才算能安全读成十进制；全角数字单独按歧义处理。
    var isASCIIDigit: Bool {
        self >= "0" && self <= "9"
    }
}

/// 严格读数的结果。
enum TableNumberReading: Sendable, Equatable {
    case number(Decimal, unit: String?)
    case ambiguous(TableCellIssue)
    case notNumeric
}

/// 单位：只做同一族内的换算，跨族一律拒绝。
enum TableUnit {
    enum Family: String, Sendable, Equatable {
        case duration
        case percent
    }

    /// 归一化单位写法：小写、去空白、统一常见别名。
    static func normalize(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return trimmed.isEmpty ? nil : trimmed
    }

    static func family(of unit: String) -> Family? {
        let normalized = normalize(unit) ?? ""
        if durationFactors[normalized] != nil { return .duration }
        if normalized == "%" || normalized == "％" || normalized == "percent" { return .percent }
        return nil
    }

    /// 到基准单位的系数（时间以秒为基准）。
    static func factor(of unit: String) -> Decimal? {
        let normalized = normalize(unit) ?? ""
        if let factor = durationFactors[normalized] { return factor }
        if normalized == "%" || normalized == "％" || normalized == "percent" { return 1 }
        return nil
    }

    static func compatible(_ lhs: String, _ rhs: String) -> Bool {
        guard let left = family(of: lhs), let right = family(of: rhs) else { return false }
        guard left == right else { return false }
        return factor(of: lhs) == factor(of: rhs)
    }

    /// 同族换算；跨族、缺系数或结果除不尽都返回 `nil`。
    static func convert(_ value: Decimal, from: String, into: String) -> TableUnitConversion? {
        guard let fromFactor = factor(of: from), let toFactor = factor(of: into),
            family(of: from) == family(of: into), fromFactor != toFactor
        else { return nil }
        if toFactor > fromFactor {
            let operand = toFactor / fromFactor
            var result = Decimal()
            var lhs = value
            var rhs = operand
            guard NSDecimalDivide(&result, &lhs, &rhs, .plain) == .noError,
                result * operand == value
            else { return nil }
            return TableUnitConversion(
                value: result,
                from: value,
                operand: operand,
                fromUnit: from,
                toUnit: into,
                operation: .divide
            )
        }
        let operand = fromFactor / toFactor
        return TableUnitConversion(
            value: value * operand,
            from: value,
            operand: operand,
            fromUnit: from,
            toUnit: into,
            operation: .multiply
        )
    }

    /// 只收无歧义的常见写法；`m` 这类既可能是分钟也可能是米的缩写不收。
    private static let durationFactors: [String: Decimal] = [
        "s": 1, "sec": 1, "secs": 1, "second": 1, "seconds": 1, "秒": 1,
        "min": 60, "mins": 60, "minute": 60, "minutes": 60, "分": 60, "分钟": 60,
        "h": 3600, "hr": 3600, "hrs": 3600, "hour": 3600, "hours": 3600,
        "小时": 3600, "时": 3600, "時": 3600, "時間": 3600, "时间": 3600,
        "day": 86400, "days": 86400, "天": 86400, "日": 86400,
    ]
}

/// 换算方向：显示成 `720 min ÷ 60 = 12 h` 或 `12 h × 60 = 720 min`。
enum TableConversionOperation: Sendable, Equatable {
    case divide
    case multiply
}

/// 一次同族换算，带可展示的算式。
struct TableUnitConversion: Sendable, Equatable {
    let value: Decimal
    let from: Decimal
    let operand: Decimal
    let fromUnit: String
    let toUnit: String
    let operation: TableConversionOperation
}

/// 文本工具：表头归一、值格式化、不可见字符判断。
enum TableText {
    static func normalizeHeader(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .lowercased()
    }

    /// 十进制定点格式：无千分位、最多 6 位小数、去掉多余零。
    static func format(_ value: Decimal) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.maximumFractionDigits = 6
        formatter.minimumFractionDigits = 0
        formatter.minusSign = "-"
        return formatter.string(from: NSDecimalNumber(decimal: value)) ?? "\(value)"
    }

    /// 控制符、零宽字符、BOM 与方向控制符：原文里出现就说明复制来源不干净。
    /// 单元格内的换行是有意的多行文本（例如编号列表/自动换行 URL），不算不可见字符。
    static func hasInvisibleCharacters(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            if scalar == "\n" || scalar == "\r" { return false }
            if scalar == "\u{200B}" || scalar == "\u{200C}" || scalar == "\u{200D}"
                || scalar == "\u{FEFF}" || scalar == "\u{202A}" || scalar == "\u{202B}"
                || scalar == "\u{202C}" || scalar == "\u{202D}" || scalar == "\u{202E}"
                || scalar == "\u{2066}" || scalar == "\u{2067}" || scalar == "\u{2068}"
                || scalar == "\u{2069}"
            {
                return true
            }
            return CharacterSet.controlCharacters.contains(scalar)
        }
    }

    /// 以公式字符开头：`= + - @` 与全角形式。
    static func looksLikeFormula(_ text: String) -> Bool {
        guard let first = text.trimmingCharacters(in: .whitespaces).unicodeScalars.first else {
            return false
        }
        return ["=", "+", "-", "@", "＝", "＋", "－", "＠"].contains(String(first))
    }

    /// 同一行里相邻的 OCR 片段合并；CJK 之间不插空格。
    static func join(_ left: String, _ right: String) -> String {
        guard let last = left.last, let first = right.first else { return left + right }
        if isCJK(last) && isCJK(first) { return left + right }
        return left + " " + right
    }

    private static func isCJK(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first else { return false }
        return (0x2E80...0x9FFF).contains(scalar.value) || (0xF900...0xFAFF).contains(scalar.value)
            || (0x3040...0x30FF).contains(scalar.value) || (0xAC00...0xD7AF).contains(scalar.value)
    }
}
