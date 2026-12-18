import AppKit
import PlusAPI
import SharedKit
import SwiftUI

private struct TableCellIndex: Hashable {
    let row: Int
    let column: Int
}

/// Editable table used both for the in-place capture card and the full table
/// editor. The model is the same ReviewBoardModel used by the existing table
/// pipeline; this view only adds direct cell editing and rich copy behavior.
struct InlineTableEditorView: View {
    @ObservedObject var model: ReviewBoardModel
    let image: CGImage
    let isInline: Bool
    let onOpenFullEditor: (() -> Void)?
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drafts: [UUID: String] = [:]
    @State private var selectionAnchor: TableCellIndex?
    @State private var selectionFocus: TableCellIndex?
    @State private var copyNotice: String?
    @State private var copyNoticeTask: Task<Void, Never>?
    @State private var showTable = false
    @State private var isMorphing = false
    @State private var morphProgress: Double = 0
    @State private var morphTask: Task<Void, Never>?
    @ObservedObject private var plusCompare = PlusCompareRegistry.shared
    @State private var showingColumnManager = false
    @State private var showingComparison = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .task {
            model.start()
        }
        .task(id: model.status) {
            if case .ready = model.status {
                await runTableMorph()
            }
        }
        .onDisappear {
            copyNoticeTask?.cancel()
            morphTask?.cancel()
        }
        .frame(minWidth: isInline ? 500 : 680, minHeight: isInline ? 310 : 480)
        .sheet(isPresented: $showingColumnManager) {
            ReviewColumnManager(model: model, isPresented: $showingColumnManager)
                .frame(minWidth: 420, idealWidth: 480, minHeight: 320, idealHeight: 380)
        }
        .sheet(isPresented: $showingComparison) {
            comparisonSheet
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: DS.Space.s8) {
            Label("Table", systemImage: "tablecells")
                .font(.headline)
            Text(verbatim: summaryLine)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if let copyNotice {
                Text(verbatim: copyNotice)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(DS.Semantic.orbitAccent)
                    .lineLimit(1)
                    .transition(.opacity)
            }
            Spacer(minLength: DS.Space.s8)
            Button {
                copyTable()
            } label: {
                Label("Copy table", systemImage: "tablecells")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .tint(DS.Semantic.orbitAccent)
            .disabled(model.status != .ready || model.template == nil)
            .help(
                Text(
                    "Copy the whole table by default; select cells or text to copy that selection. Includes HTML table + TSV for Excel, Google Sheets, Numbers and HTML apps"
                ))
            if isInline, let onOpenFullEditor {
                Button("Open table editor") {
                    onOpenFullEditor()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            if !isInline {
                Menu {
                    Toggle("Only checked", isOn: $model.isStrict)
                    Toggle("Include source", isOn: $model.includeSource)
                    Divider()
                    Button("Undo last correction") { model.undoLastCorrection() }
                        .disabled(!model.canUndo)
                    Button("Export file…") { model.saveFile() }
                        .disabled(model.rows.isEmpty)
                    Button("Manage columns…") { showingColumnManager = true }
                        .disabled(model.template == nil)
                    if plusCompare.entry?.isAvailable() == true {
                        Button("Compare evidence…") { showingComparison = true }
                            .disabled(model.rows.isEmpty)
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help(Text("More"))
                .accessibilityLabel(Text("More"))
            }
            Button {
                onClose()
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
            .help(Text("Close"))
            .accessibilityLabel(Text("Close"))
        }
        .padding(.horizontal, DS.Space.s12)
        .padding(.vertical, DS.Space.s9)
        .background(.regularMaterial)
    }

    private var summaryLine: String {
        switch model.status {
        case .scanning(let done, let total):
            return AppLocalization.string("Reading %d of %d…", done, total)
        case .failed(let failure):
            return failure.localizedText()
        case .ready:
            return AppLocalization.string(
                "%d rows × %d columns",
                model.rows.count,
                model.template?.columns.count ?? 0
            )
        }
    }

    // MARK: - Content / morph

    @ViewBuilder private var content: some View {
        switch model.status {
        case .scanning:
            screenshotBackdrop
                .overlay {
                    HStack(spacing: 7) {
                        ProgressView().controlSize(.small)
                        Text("Reading table…")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.black.opacity(0.62), in: Capsule())
                }
        case .failed(let failure):
            VStack(spacing: DS.Space.s10) {
                Image(systemName: "tablecells.badge.ellipsis")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(.secondary)
                Text(verbatim: failure.localizedText())
                    .font(DS.Typography.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                HStack(spacing: DS.Space.s8) {
                    Button("Copy text") {
                        copyRecognizedTextFallback()
                    }
                    .buttonStyle(.bordered)
                    Button("Close") { onClose() }
                        .buttonStyle(.borderedProminent)
                        .tint(DS.Semantic.orbitAccent)
                }
            }
            .padding(DS.Space.s20)
        case .ready:
            ZStack {
                if showTable {
                    tableContent
                        .transition(.opacity)
                } else {
                    screenshotBackdrop
                }
                if isMorphing && !reduceMotion {
                    TableParticleMorphView(progress: morphProgress)
                        .allowsHitTesting(false)
                }
            }
        }
    }

    private var screenshotBackdrop: some View {
        ZStack {
            Color.black
            Image(decorative: image, scale: 1)
                .resizable()
                .scaledToFit()
                .opacity(0.92)
        }
    }

    private func runTableMorph() async {
        guard !showTable else { return }
        if reduceMotion {
            showTable = true
            isMorphing = false
            return
        }
        isMorphing = true
        morphProgress = 0
        for step in 1...18 {
            guard !Task.isCancelled else { return }
            morphProgress = Double(step) / 18.0
            try? await Task.sleep(for: .milliseconds(18))
        }
        withAnimation(.easeOut(duration: 0.12)) {
            showTable = true
            isMorphing = false
        }
    }

    // MARK: - Table grid

    @ViewBuilder private var tableContent: some View {
        if let template = model.template {
            ScrollView([.horizontal, .vertical], showsIndicators: true) {
                Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                    GridRow {
                        Text("#")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 28, alignment: .center)
                        ForEach(Array(template.columns.enumerated()), id: \.element.id) { index, column in
                            headerCell(column, index: index)
                        }
                    }
                    .background(Color.primary.opacity(0.055))
                    ForEach(Array(model.rows.enumerated()), id: \.element.id) { rowIndex, row in
                        GridRow {
                            Text(verbatim: "\(rowIndex + 1)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 28, alignment: .center)
                            ForEach(Array(row.cells.enumerated()), id: \.element.id) { colIndex, cell in
                                editableCell(cell, row: rowIndex, column: colIndex)
                            }
                        }
                    }
                }
                .padding(DS.Space.s6)
            }
            .background(Color(nsColor: .textBackgroundColor).opacity(0.35))
            .overlay(alignment: .bottom) {
                if let hint = selectionHint {
                    Text(verbatim: hint)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.regularMaterial, in: Capsule())
                        .padding(.bottom, 7)
                }
            }
        }
    }

    private func headerCell(_ column: TableColumn, index: Int) -> some View {
        HStack(spacing: 4) {
            Text(verbatim: column.name)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
            if let unit = column.kind.unitSymbol {
                Text(verbatim: "· \(unit)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 8)
        .frame(minWidth: 88, maxWidth: 180, minHeight: 30, alignment: .leading)
        .overlay(alignment: .trailing) { Divider() }
    }

    private func editableCell(_ cell: TableCellEvidence, row: Int, column: Int) -> some View {
        let selected = isSelected(row: row, column: column)
        return TextField("", text: draftBinding(for: cell))
            .textFieldStyle(.plain)
            .font(DS.Typography.body)
            .padding(.horizontal, 8)
            .frame(minWidth: 88, maxWidth: 180, minHeight: 30, alignment: .leading)
            .background(
                selected ? DS.Semantic.orbitAccent.opacity(0.13) : Color.clear,
                in: RoundedRectangle(cornerRadius: 4, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(selected ? DS.Semantic.orbitAccent : Color.clear, lineWidth: 1.5)
            }
            .overlay(alignment: .trailing) {
                if cell.issue != nil {
                    Circle()
                        .fill(Color.orange)
                        .frame(width: 5, height: 5)
                        .padding(.trailing, 5)
                        .help(Text("Needs review · edit to confirm"))
                }
            }
            .simultaneousGesture(
                TapGesture().onEnded {
                    selectCell(row: row, column: column)
                }
            )
            .onSubmit {
                commitDraft(for: cell)
            }
    }

    private func draftBinding(for cell: TableCellEvidence) -> Binding<String> {
        Binding(
            get: { drafts[cell.id] ?? model.cell(for: cell.id)?.effectiveText ?? cell.effectiveText },
            set: { drafts[cell.id] = $0 }
        )
    }

    private func commitDraft(for cell: TableCellEvidence) {
        guard let draft = drafts[cell.id] else { return }
        drafts.removeValue(forKey: cell.id)
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed != (model.cell(for: cell.id)?.effectiveText ?? cell.effectiveText) {
            model.correct(cellID: cell.id, text: trimmed)
        }
    }

    // MARK: - Selection

    private func selectCell(row: Int, column: Int) {
        commitAllDrafts()
        let next = TableCellIndex(row: row, column: column)
        if NSEvent.modifierFlags.contains(.shift), selectionAnchor != nil {
            selectionFocus = next
        } else {
            selectionAnchor = next
            selectionFocus = next
        }
        selectionHint = nil
    }

    @State private var selectionHint: String?

    private func isSelected(row: Int, column: Int) -> Bool {
        guard let range = selectedRange else { return false }
        return range.rows.contains(row) && range.columns.contains(column)
    }

    private var selectedRange: (rows: ClosedRange<Int>, columns: ClosedRange<Int>)? {
        guard let anchor = selectionAnchor, let focus = selectionFocus,
            let template = model.template, !model.rows.isEmpty,
            !template.columns.isEmpty
        else { return nil }
        let minRow = min(anchor.row, focus.row)
        let maxRow = max(anchor.row, focus.row)
        let minCol = min(anchor.column, focus.column)
        let maxCol = max(anchor.column, focus.column)
        let clampedRows = max(0, minRow)...max(0, min(maxRow, model.rows.count - 1))
        let clampedColumns = max(0, minCol)...max(0, min(maxCol, template.columns.count - 1))
        return (clampedRows, clampedColumns)
    }

    /// Commits every draft before leaving/opening the full editor so no typed
    /// value is lost.
    private func commitAllDrafts() {
        guard model.template != nil else { return }
        let cells = Array(drafts.keys)
        for id in cells {
            guard let cell = model.cell(for: id), let draft = drafts[id] else { continue }
            drafts.removeValue(forKey: id)
            let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed != cell.effectiveText {
                model.correct(cellID: id, text: trimmed)
            }
        }
    }

    // MARK: - Copy

    private func copyTable() {
        // If the user is editing a cell and has selected part of its text, copy
        // that text first; otherwise fall back to selected cells / the whole table.
        if let fieldEditor = NSApp.keyWindow?.firstResponder as? NSTextView,
            fieldEditor.selectedRange().length > 0
        {
            let selected = (fieldEditor.string as NSString).substring(
                with: fieldEditor.selectedRange()
            )
            if !selected.isEmpty {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(selected, forType: .string)
                showCopyNotice(AppLocalization.string("Copied selected text"))
                return
            }
        }
        commitAllDrafts()
        guard let template = model.template else { return }
        let range = selectedRange
        let columns: [TableColumn]
        let rows: [[TableCellEvidence]]
        if let range {
            columns = Array(template.columns[range.columns])
            rows = range.rows.compactMap { rowIndex in
                guard model.rows.indices.contains(rowIndex) else { return nil }
                return Array(model.rows[rowIndex].cells[range.columns])
            }
        } else {
            columns = template.columns
            rows = model.rows.map(\.cells)
        }
        let strict = isInline ? false : model.isStrict
        let includeSource = isInline ? false : model.includeSource
        let tsv = TableTransfer.tsv(
            columns: columns,
            rows: rows,
            strict: strict,
            includeSource: includeSource
        )
        let html = TableTransfer.html(
            columns: columns,
            rows: rows,
            strict: strict,
            includeSource: includeSource
        )
        guard TableTransfer.copy(tsv, html: html) else {
            showCopyNotice(AppLocalization.string("Nothing to copy yet"))
            return
        }
        if range != nil {
            showCopyNotice(
                "\(AppLocalization.string("Copied selected cells")) (\(rows.count) × \(columns.count))"
            )
        } else {
            showCopyNotice(
                "\(AppLocalization.string("Copied the whole table")) (\(rows.count) × \(columns.count))"
            )
        }
    }

    private func showCopyNotice(_ text: String) {
        copyNoticeTask?.cancel()
        withAnimation(.easeOut(duration: 0.15)) { copyNotice = text }
        copyNoticeTask = Task {
            try? await Task.sleep(for: .seconds(2.6))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.15)) { copyNotice = nil }
        }
    }

    private var comparisonSheet: some View {
        VStack(spacing: 0) {
            HStack(spacing: DS.Space.s8) {
                Text("Compare evidence")
                    .font(DS.Typography.title)
                Spacer(minLength: DS.Space.s8)
                Button("Close") { showingComparison = false }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, DS.Space.s16)
            .padding(.vertical, DS.Space.s10)
            Divider()
            ScrollView {
                if let entry = plusCompare.entry {
                    entry.makeSheet(model.images, model.verifiedSummary())
                        .padding(DS.Space.s16)
                } else {
                    Text("Cloud comparison is not available in this build.")
                        .font(DS.Typography.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            Divider()
            Text("Cloud comparison only runs when you choose evidence and confirm the quote.")
                .font(DS.Typography.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, DS.Space.s16)
                .padding(.vertical, DS.Space.s8)
        }
        .frame(minWidth: 480, idealWidth: 540, minHeight: 420, idealHeight: 520)
    }

    private func copyRecognizedTextFallback() {
        let text = model.rows.map { row in
            row.cells.map(\.effectiveText).joined(separator: "\t")
        }.joined(separator: "\n")
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        showCopyNotice(AppLocalization.string("Copied selected cells"))
    }
}

/// Deterministic lightweight particle refresh. Only 36 CSS-like points are
/// drawn for ~320 ms; Reduce Motion bypasses it entirely.
private struct TableParticleMorphView: View {
    let progress: Double

    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            let cols = 6
            let rows = 5
            for index in 0..<36 {
                let seed = Double(index) * 12.9898
                let scatterX = abs(sin(seed)) * size.width
                let scatterY = abs(cos(seed * 1.31)) * size.height
                let targetCol = index % cols
                let targetRow = index / cols
                let targetX = rect.minX + rect.width * (CGFloat(targetCol) + 0.5) / CGFloat(cols)
                let targetY = rect.minY + rect.height * (CGFloat(targetRow) + 0.5) / CGFloat(rows)
                let eased = min(max(progress * 1.25 - Double(index % 7) * 0.025, 0), 1)
                let x = scatterX + (Double(targetX) - scatterX) * eased
                let y = scatterY + (Double(targetY) - scatterY) * eased
                let radius = max(0.7, 2.4 * (1 - progress))
                let pointRect = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
                let color =
                    index % 4 == 0
                    ? Color(red: 0.67, green: 0.63, blue: 1.0)
                    : Color.white
                context.fill(Path(ellipseIn: pointRect), with: .color(color.opacity(0.7 * (1 - progress * 0.55))))
            }
        }
        .blendMode(.plusLighter)
        .background(Color.black.opacity(0.08 * (1 - progress)))
    }
}
