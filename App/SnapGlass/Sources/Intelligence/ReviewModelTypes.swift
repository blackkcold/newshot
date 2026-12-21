import CoreGraphics
import Foundation
import OCRCore

/// 核对板的一行：来源序号、整行矩形和按列排好的格子。
struct TableReviewRow: Identifiable, Sendable, Equatable {
    let id: UUID
    let memberIndex: Int
    /// 整行在原图里的归一化矩形，点格子时用它描出原行。
    let rowRect: CGRect
    var cells: [TableCellEvidence]
}

/// 一个来源的状态。告警只说明「哪里不对」，不替用户补值。
struct TableReviewMember: Identifiable, Sendable, Equatable {
    /// 与 `images` 同序的序号（0 起）。
    let id: Int
    let warnings: [TableMemberWarning]
    let headerFound: Bool
    let fit: ColumnTemplateFit
    let rowCount: Int
}

/// 回查状态：右栏换成原图并描出所选格；不新开窗口。
struct TableReviewInspection: Sendable, Equatable {
    let memberIndex: Int
    let rowID: UUID?
    let cellID: UUID?
    /// 主单元格矩形（合并格为整个合并区域）。
    let rect: CGRect
    /// 多行单元格的各文本行框；无行框时退化为 `[rect]`。
    let rects: [CGRect]

    init(
        memberIndex: Int,
        rowID: UUID?,
        cellID: UUID?,
        rect: CGRect,
        rects: [CGRect]? = nil
    ) {
        self.memberIndex = memberIndex
        self.rowID = rowID
        self.cellID = cellID
        self.rect = rect
        self.rects = rects ?? [rect]
    }
}

/// 核对板的一行提示。
enum TableReviewNotice: Equatable {
    case copied(rows: Int, empty: Int)
    case saved
    case saveFailed
    case nothingToExport
    case corrected
    case undone
    case converted
    case cannotConvert
    case columnUpdated
    case columnAdded
    case columnRemoved
    case columnRestored
    case lastColumn
    case columnInMergedSpan
    /// A table action or delivery was attempted while the capability is locked.
    case locked
}

/// 扫描失败的原因。
enum TableReviewFailure: Equatable {
    case recognitionFailed(index: Int)
    case noColumns
    case noRows
}

extension TableReviewFailure {
    /// 一行说明；四语共用同一键。
    func localizedText() -> String {
        switch self {
        case .recognitionFailed(let index):
            return AppLocalization.string("Couldn't read source %d", index + 1)
        case .noColumns:
            return AppLocalization.string("No table columns found · use the original images")
        case .noRows:
            return AppLocalization.string("No rows found in these images")
        }
    }
}

/// 需要用户先看的疑点。
struct TableReviewDoubt: Identifiable, Equatable {
    let id: UUID
    let memberIndex: Int
    let rowID: UUID
    let columnName: String
    let issue: TableCellIssue?
    let isMissing: Bool
}
