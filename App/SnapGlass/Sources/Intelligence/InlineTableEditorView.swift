// swiftlint:disable type_body_length
import AppKit
import SharedKit
import SwiftUI

private struct TableCellIndex: Hashable {
    let row: Int
    let column: Int
}

/// Compact in-place table card shown after capture-time table recognition.
/// It edits the shared `ReviewBoardModel` directly and expands into the full
/// ReviewBoard for source inspection, warnings and column management.
struct InlineTableEditorView: View {
    private static let copyTableHelp =
        // swiftlint:disable:next line_length
        "Copy the whole table by default; select cells or text to copy that selection. Includes HTML table + TSV for Excel, Google Sheets, Numbers and HTML apps"

    @ObservedObject var model: ReviewBoardModel
    let image: CGImage
    let onOpenFullEditor: () -> Void
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drafts: [UUID: String] = [:]
    @FocusState private var focusedCell: UUID?
    @State private var previousFocusedCell: UUID?
    @State private var selectionAnchor: TableCellIndex?
    @State private var selectionFocus: TableCellIndex?
    @State private var copyNotice: String?
    @State private var copyNoticeTask: Task<Void, Never>?
    @State private var showTable = false
    @State private var isMorphing = false
    @State private var morphProgress: Double = 0
    @State private var morphTask: Task<Void, Never>?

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
        .onChange(of: focusedCell) { newValue in
            if let previousFocusedCell, previousFocusedCell != newValue {
                commitDraft(for: previousFocusedCell)
            }
            previousFocusedCell = newValue
            if let newValue { updateSelectionForFocus(newValue) }
        }
        .onDisappear {
            copyNoticeTask?.cancel()
            morphTask?.cancel()
        }
        .frame(minWidth: 500, minHeight: 310)
    }

    private var snapshot: TableEditorSnapshot? {
        TableEditorProjection.snapshot(model: model)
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
            if let snapshot, snapshot.unresolvedCount > 0 {
                Button {
                    openFullEditor()
                } label: {
                    Label(
                        AppLocalization.string("%d to check", snapshot.unresolvedCount),
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.orange)
                }
                .buttonStyle(.plain)
                .help(Text("Open the full table editor to review every flagged cell"))
            }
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
            .help(Text(Self.copyTableHelp))
            Button("Open table editor") {
                openFullEditor()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            Menu {
                Toggle("Only checked", isOn: $model.isStrict)
                Toggle("Include source", isOn: $model.includeSource)
                Divider()
                Button("Undo last correction") { model.undoLastCorrection() }
                    .disabled(!model.canUndo)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(Text("More"))
            .accessibilityLabel(Text("More"))
            Button {
                closeCard()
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
                    Button("Close") { closeCard() }
                        .buttonStyle(.borderedProminent)
                        .tint(DS.Semantic.orbitAccent)
                }
            }
            .padding(DS.Space.s20)
        case .ready:
            ZStack {
                if showTable, let snapshot {
                    tableContent(snapshot)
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

    private func tableContent(_ snapshot: TableEditorSnapshot) -> some View {
        let totalWidth =
            TableGridLayout.sourceColumnWidth
            + snapshot.columns.reduce(0) { $0 + $1.width }
        return GeometryReader { proxy in
            ScrollView(.horizontal, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 0) {
                    headerRow(snapshot)
                        .frame(width: totalWidth, alignment: .leading)
                    Rectangle()
                        .fill(Color.primary.opacity(0.12))
                        .frame(width: totalWidth, height: 1)
                    ScrollView(.vertical, showsIndicators: true) {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(snapshot.rows.enumerated()), id: \.element.id) { rowIndex, row in
                                dataRow(row, rowIndex: rowIndex, snapshot: snapshot)
                                    .frame(width: totalWidth, alignment: .leading)
                            }
                        }
                    }
                    .frame(
                        width: totalWidth,
                        height: max(0, proxy.size.height - TableGridLayout.headerHeight - 1)
                    )
                }
            }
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

    private func headerRow(_ snapshot: TableEditorSnapshot) -> some View {
        HStack(spacing: 0) {
            Text(verbatim: AppLocalization.string("Source"))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: TableGridLayout.sourceColumnWidth, height: TableGridLayout.headerHeight)
                .overlay(alignment: .trailing) { columnDivider }
            ForEach(snapshot.columns) { column in
                HStack(spacing: 4) {
                    Text(verbatim: column.name)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    if let unit = column.unitSymbol {
                        Text(verbatim: "· \(unit)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 8)
                .frame(width: column.width, height: TableGridLayout.headerHeight, alignment: .leading)
                .overlay(alignment: .trailing) { columnDivider }
            }
        }
        .background(Color.primary.opacity(0.055))
    }

    private var columnDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.12))
            .frame(width: 1)
            .frame(maxHeight: .infinity)
    }

    private func dataRow(
        _ row: TableEditorRow,
        rowIndex: Int,
        snapshot: TableEditorSnapshot
    ) -> some View {
        HStack(spacing: 0) {
            Text(verbatim: "\(row.sourceNumber)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: TableGridLayout.sourceColumnWidth, height: TableGridLayout.rowHeight)
                .overlay(alignment: .trailing) { columnDivider }
            ForEach(Array(row.cells.enumerated()), id: \.offset) { columnIndex, cell in
                editableCell(
                    cell,
                    row: rowIndex,
                    column: columnIndex,
                    width: snapshot.columns.indices.contains(columnIndex)
                        ? snapshot.columns[columnIndex].width
                        : TableGridLayout.minimumColumnWidth
                )
            }
        }
        .background(rowIndex.isMultiple(of: 2) ? Color.clear : Color.primary.opacity(0.025))
    }

    private func editableCell(
        _ cell: TableEditorCell,
        row: Int,
        column: Int,
        width: CGFloat
    ) -> some View {
        let selected = isSelected(row: row, column: column)
        return TextField("", text: draftBinding(for: cell))
            .textFieldStyle(.plain)
            .font(DS.Typography.body)
            .padding(.horizontal, 8)
            .frame(width: width, height: TableGridLayout.rowHeight, alignment: .leading)
            .focused($focusedCell, equals: cell.id)
            .background(
                selected ? DS.Semantic.orbitAccent.opacity(0.13) : Color.clear
            )
            .overlay {
                Rectangle()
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
            .overlay(alignment: .trailing) { columnDivider }
            .simultaneousGesture(
                TapGesture().onEnded {
                    selectCell(row: row, column: column)
                }
            )
            .onSubmit {
                commitDraft(for: cell.id)
            }
    }

    private func draftBinding(for cell: TableEditorCell) -> Binding<String> {
        Binding(
            get: {
                if let draft = drafts[cell.id] { return draft }
                if focusedCell == cell.id { return cell.editText }
                return cell.displayText
            },
            set: { drafts[cell.id] = $0 }
        )
    }

    private func commitDraft(for id: UUID) {
        guard let draft = drafts.removeValue(forKey: id) else { return }
        guard let cell = model.cell(for: id) else { return }
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed != cell.effectiveText {
            model.correct(cellID: id, text: trimmed)
        }
    }

    private func commitAllDrafts() {
        let ids = Array(drafts.keys)
        for id in ids { commitDraft(for: id) }
        focusedCell = nil
    }

    // MARK: - Selection

    @State private var selectionHint: String?

    private func selectCell(row: Int, column: Int) {
        let next = TableCellIndex(row: row, column: column)
        if NSEvent.modifierFlags.contains(.shift), selectionAnchor != nil {
            selectionFocus = next
        } else {
            selectionAnchor = next
            selectionFocus = next
        }
        selectionHint = nil
    }

    private func updateSelectionForFocus(_ id: UUID) {
        guard let snap = snapshot else { return }
        for (rowIndex, row) in snap.rows.enumerated() {
            if let columnIndex = row.cells.firstIndex(where: { $0.id == id }) {
                let next = TableCellIndex(row: rowIndex, column: columnIndex)
                if NSEvent.modifierFlags.contains(.shift), selectionAnchor != nil {
                    selectionFocus = next
                } else {
                    selectionAnchor = next
                    selectionFocus = next
                }
                selectionHint = nil
                return
            }
        }
    }

    private var selectedRange: (rows: ClosedRange<Int>, columns: ClosedRange<Int>)? {
        guard let anchor = selectionAnchor, let focus = selectionFocus, let snap = snapshot
        else { return nil }
        return TableEditorSelection.clampedRange(
            anchorRow: anchor.row,
            anchorColumn: anchor.column,
            focusRow: focus.row,
            focusColumn: focus.column,
            rowCount: snap.rowCount,
            columnCount: snap.columnCount
        )
    }

    private func isSelected(row: Int, column: Int) -> Bool {
        guard let range = selectedRange else { return false }
        return range.rows.contains(row) && range.columns.contains(column)
    }

    // MARK: - Handoff

    private func closeCard() {
        commitAllDrafts()
        onClose()
    }

    private func openFullEditor() {
        commitAllDrafts()
        onOpenFullEditor()
    }

    // MARK: - Copy

    private func copyTable() {
        // If the user selected part of the text inside a cell field, copy that
        // text first; otherwise copy selected cells or the whole table.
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
        let allRows = model.rows.map(\.cells)
        let columns: [TableColumn]
        let rows: [[TableCellEvidence]]
        let range = selectedRange
        if let range {
            let sliced = TableEditorSelection.slice(
                columns: template.columns,
                rows: allRows,
                rowRange: range.rows,
                columnRange: range.columns
            )
            columns = sliced.columns
            rows = sliced.rows
        } else {
            columns = template.columns
            rows = allRows
        }
        let payload = TableTransfer.payload(
            columns: columns,
            rows: rows,
            strict: model.isStrict,
            includeSource: model.includeSource
        )
        guard TableTransfer.copy(payload) else {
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
// swiftlint:enable type_body_length
