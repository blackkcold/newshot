import CoreGraphics
import Foundation

/// Stable identifier for a table structure recognition engine.
public enum TableStructureEngineID: String, CaseIterable, Sendable, Hashable {
    /// Chooses the best available local engine for the current Mac.
    case automatic
    /// Apple Vision document table recognition (macOS 26 and later).
    case macDocument
    /// Local ruled-grid geometry plus deterministic OCR assignment.
    case ruledGrid
    /// Borderless whitespace/text layout fallback.
    case borderlessFallback
    /// A user-installed offline table model pack.
    case offlineModel
}

/// Metadata describing where a table structure came from.
///
/// The app shows this metadata as diagnostics and never relabels a fallback
/// result as an Apple Vision or offline model result.
public struct TableStructureEngineDescriptor: Sendable, Equatable {
    /// Stable engine identifier.
    public let id: String
    /// Human-readable engine name for diagnostics; UI may localize its own copy.
    public let displayName: String
    /// Whether the engine runs entirely on this Mac without network access.
    public let isOffline: Bool
    /// Whether the same input and options yield a deterministic structure.
    public let isDeterministic: Bool
    /// Optional engine revision or model version.
    public let version: String?

    /// Creates an engine descriptor.
    public init(
        id: String,
        displayName: String,
        isOffline: Bool = true,
        isDeterministic: Bool = true,
        version: String? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.isOffline = isOffline
        self.isDeterministic = isDeterministic
        self.version = version
    }

    /// Descriptor for the automatic local engine chain.
    public static let automatic = TableStructureEngineDescriptor(
        id: TableStructureEngineID.automatic.rawValue,
        displayName: "Automatic",
        isDeterministic: false
    )

    /// Descriptor for Apple Vision's document table request.
    public static let macDocument = TableStructureEngineDescriptor(
        id: TableStructureEngineID.macDocument.rawValue,
        displayName: "macOS Document API",
        isDeterministic: false,
        version: "revision1"
    )

    /// Descriptor for the deterministic ruled-grid engine.
    public static let ruledGrid = TableStructureEngineDescriptor(
        id: TableStructureEngineID.ruledGrid.rawValue,
        displayName: "Line Grid",
        version: "1"
    )

    /// Descriptor for the borderless text-layout fallback.
    public static let borderlessFallback = TableStructureEngineDescriptor(
        id: TableStructureEngineID.borderlessFallback.rawValue,
        displayName: "Text Layout",
        version: "1"
    )
}

/// Non-fatal observations attached to a table structure result.
public enum TableStructureWarning: String, Sendable, Hashable, CaseIterable {
    /// The macOS document API is not available on this system.
    case documentAPIUnavailable
    /// The macOS document API failed or returned an unusable table.
    case documentAPIFallback
    /// No ruled grid was found, so the borderless fallback was used.
    case borderlessFallback
    /// The table continues past a cropped image edge.
    case truncatedBottom
    /// Some non-empty cells could not be read confidently.
    case lowConfidence
    /// An offline model was requested but no verified pack is installed.
    case offlineModelUnavailable
}

/// One visual text line inside a detected table cell.
///
/// `rect` uses normalized image coordinates with a top-left origin, matching
/// `TableStructureCell` and the app's table editor. Vision's bottom-left
/// coordinates are converted at the engine boundary.
public struct TableStructureLine: Sendable, Equatable {
    /// Text of this visual line.
    public let text: String
    /// Normalized bounding box with a top-left origin.
    public let rect: CGRect
    /// Integer confidence in 0...100.
    public let confidence: Int

    /// Creates a visual table line.
    public init(text: String, rect: CGRect, confidence: Int) {
        self.text = text
        self.rect = rect
        self.confidence = confidence
    }
}

/// One logical table cell. A merged cell is emitted once at its anchor slot.
public struct TableStructureCell: Sendable, Equatable {
    /// Zero-based anchor row.
    public let row: Int
    /// Zero-based anchor column.
    public let column: Int
    /// Number of grid rows covered by this cell (at least 1).
    public let rowSpan: Int
    /// Number of grid columns covered by this cell (at least 1).
    public let colSpan: Int
    /// Normalized union rectangle of the logical cell, top-left origin.
    public let rect: CGRect
    /// Logical cell text; intentional line breaks are preserved with `\n`.
    public let text: String
    /// Visual OCR lines used to build `text`.
    public let lines: [TableStructureLine]
    /// Integer confidence in 0...100.
    public let confidence: Int
    /// True only when the grid cell exists and contains no readable text, not
    /// when OCR failed on an inked cell.
    public let isExplicitlyEmpty: Bool

    /// Creates a logical table cell.
    public init(
        row: Int,
        column: Int,
        rowSpan: Int = 1,
        colSpan: Int = 1,
        rect: CGRect,
        text: String,
        lines: [TableStructureLine] = [],
        confidence: Int,
        isExplicitlyEmpty: Bool = false
    ) {
        self.row = row
        self.column = column
        self.rowSpan = rowSpan
        self.colSpan = colSpan
        self.rect = rect
        self.text = text
        self.lines = lines
        self.confidence = confidence
        self.isExplicitlyEmpty = isExplicitlyEmpty
    }

    /// Returns whether this cell covers the given zero-based grid slot.
    public func covers(row gridRow: Int, column gridColumn: Int) -> Bool {
        gridRow >= row && gridRow < row + rowSpan
            && gridColumn >= column && gridColumn < column + colSpan
    }
}

/// A complete logical table structure produced by one engine.
///
/// Every grid slot is covered by exactly one logical cell. Merged cells are
/// represented once by `rowSpan`/`colSpan`; covered slots are not repeated.
/// `headerRowIndex` is optional because many real screenshots (including
/// spreadsheet sections) have no header row.
public struct TableStructure: Sendable, Equatable {
    /// Number of grid rows.
    public let rowCount: Int
    /// Number of grid columns.
    public let columnCount: Int
    /// Logical cells; merged cells appear once at their anchor.
    public let cells: [TableStructureCell]
    /// Optional zero-based header row; `nil` means all rows are data.
    public var headerRowIndex: Int?
    /// Optional normalized column boundaries (count `columnCount + 1`).
    public var columnEdges: [Double]?
    /// Optional normalized row boundaries (count `rowCount + 1`).
    public var rowEdges: [Double]?
    /// The engine that actually produced this structure.
    public var engine: TableStructureEngineDescriptor
    /// Non-fatal warnings or fallback notes.
    public var warnings: [TableStructureWarning]
    /// Optional normalized table bounding box, top-left origin.
    public var tableRect: CGRect?

    /// Creates a table structure result.
    public init(
        rowCount: Int,
        columnCount: Int,
        cells: [TableStructureCell],
        headerRowIndex: Int? = nil,
        columnEdges: [Double]? = nil,
        rowEdges: [Double]? = nil,
        engine: TableStructureEngineDescriptor,
        warnings: [TableStructureWarning] = [],
        tableRect: CGRect? = nil
    ) {
        self.rowCount = rowCount
        self.columnCount = columnCount
        self.cells = cells
        self.headerRowIndex = headerRowIndex
        self.columnEdges = columnEdges
        self.rowEdges = rowEdges
        self.engine = engine
        self.warnings = warnings
        self.tableRect = tableRect
    }

    /// Returns the logical cell covering a zero-based grid slot.
    public func cell(coveringRow row: Int, column: Int) -> TableStructureCell? {
        cells.first { $0.covers(row: row, column: column) }
    }

    /// Structural validation: bounds, spans, no overlap, complete coverage.
    public var isValid: Bool {
        guard rowCount > 0, columnCount > 0 else { return false }
        if let headerRowIndex, !(0..<rowCount).contains(headerRowIndex) { return false }
        var occupied = Set<Int>()
        for cell in cells {
            guard cell.row >= 0, cell.column >= 0, cell.rowSpan > 0, cell.colSpan > 0 else {
                return false
            }
            guard cell.row + cell.rowSpan <= rowCount, cell.column + cell.colSpan <= columnCount else {
                return false
            }
            for row in cell.row..<(cell.row + cell.rowSpan) {
                for column in cell.column..<(cell.column + cell.colSpan) {
                    let slot = row * columnCount + column
                    guard occupied.insert(slot).inserted else { return false }
                }
            }
        }
        return occupied.count == rowCount * columnCount
    }
}

/// Pure heuristics shared across table structure engines.
public enum TableStructureHeuristics {
    /// Infers a real header row when the first row is a complete, single-line
    /// label row with no merged cells. Content tables with merged or multi-line
    /// first rows stay headerless instead of promoting data to column names.
    public static func inferHeaderRowIndex(in structure: TableStructure) -> Int? {
        guard structure.rowCount >= 2, structure.columnCount >= 2 else { return nil }
        var headerCells: [Int: TableStructureCell] = [:]
        for cell in structure.cells where cell.row == 0 {
            guard cell.rowSpan == 1, cell.colSpan == 1 else { return nil }
            guard cell.column >= 0, cell.column < structure.columnCount else { return nil }
            let text = cell.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cell.isExplicitlyEmpty, !text.isEmpty, !text.contains("\n") else { return nil }
            headerCells[cell.column] = cell
        }
        guard headerCells.count == structure.columnCount else { return nil }
        guard headerCells.values.contains(where: { containsLetter($0.text) }) else { return nil }
        return 0
    }

    private static func containsLetter(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            CharacterSet.letters.contains(scalar) || scalar.value >= 0x2E80
        }
    }
}
