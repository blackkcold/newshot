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
            if model.status == .readOnlyLocked {
                readOnlyBanner
                Divider()
            }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .task(id: model.authorizationRevision) {
            model.start()
        }
        .task(id: model.status) {
            if case .ready = model.status {
                await runTableMorph()
            } else if case .readOnlyLocked = model.status {
                showTable = true
                isMorphing = false
            }
        }
        .onChange(of: focusedCell) { newValue in
            if let previousFocusedCell, previousFocusedCell != newValue {
                commitDraft(for: previousFocusedCell)
            }
            previousFocusedCell = newValue
            if let newValue { updateSelectionForFocus(newValue) }
        }
        .onChange(of: model.capabilityStatus) { newStatus in
            if newStatus.state != .authorized {
                clearFocusedTextSelection()
            }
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

    private var readOnlyBanner: some View {
        HStack(spacing: DS.Space.s8) {
            Image(systemName: "lock.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("Table automation is locked. Existing results stay visible and read-only.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: DS.Space.s8)
        }
        .padding(.horizontal, DS.Space.s12)
        .padding(.vertical, DS.Space.s6)
        .background(Color.primary.opacity(0.04))
    }

    private var header: some View {
        HStack(spacing: DS.Space.s8) {
            Label("Table", systemImage: model.isLocked ? "lock.fill" : "tablecells")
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
                .disabled(model.isLocked)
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
            .disabled(model.status != .ready || model.template == nil || model.isLocked)
            .help(Text(Self.copyTableHelp))
            Button("Open table editor") {
                openFullEditor()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(model.isLocked)
            Menu {
                Toggle("Only checked", isOn: $model.isStrict)
                    .disabled(model.isLocked)
                Toggle("Include source", isOn: $model.includeSource)
                    .disabled(model.isLocked)
                Divider()
                Button("Undo last correction") { model.undoLastCorrection() }
                    .disabled(!model.canUndo || model.isLocked)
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
        case .locked:
            return AppLocalization.string("Locked")
        case .readOnlyLocked:
            return AppLocalization.string(
                "%d rows × %d columns · Read-only",
                model.rows.count,
                model.template?.columns.count ?? 0
            )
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
        case .locked:
            TableAutomationLockedView(onClose: closeCard)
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
                    .disabled(model.isLocked)
                    Button("Close") { closeCard() }
                        .buttonStyle(.borderedProminent)
                        .tint(DS.Semantic.orbitAccent)
                }
            }
            .padding(DS.Space.s20)
        case .ready, .readOnlyLocked:
            ZStack {
                if showTable || model.status == .readOnlyLocked, let snapshot {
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
        guard !showTable, !model.isLocked else { return }
        if reduceMotion {
            showTable = true
            isMorphing = false
            return
        }
        isMorphing = true
        morphProgress = 0
        for step in 1...18 {
            guard !Task.isCancelled, !model.isLocked else {
                isMorphing = false
                return
            }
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
        let frame = TableGridLayoutEngine.frame(for: snapshot)
        let totalWidth = frame.totalWidth
        let headerHeight = TableGridLayout.headerHeight
        return GeometryReader { proxy in
            ScrollView(.horizontal, showsIndicators: true) {
                VStack(spacing: 0) {
                    inlineHeaderRow(snapshot, frame: frame)
                        .frame(width: totalWidth, height: headerHeight, alignment: .leading)
                    Rectangle()
                        .fill(Color.primary.opacity(0.12))
                        .frame(width: totalWidth, height: 1)
                    ScrollView(.vertical, showsIndicators: true) {
                        inlineDataGrid(snapshot, frame: frame)
                            .frame(
                                width: totalWidth,
                                height: max(frame.dataHeight, 1),
                                alignment: .topLeading
                            )
                    }
                    .frame(
                        width: totalWidth,
                        height: max(0, proxy.size.height - headerHeight - 1)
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

    private func inlineHeaderRow(_ snapshot: TableEditorSnapshot, frame: TableGridFrame) -> some View {
        ZStack(alignment: .topLeading) {
            Color.primary.opacity(0.055)
                .frame(width: frame.totalWidth, height: TableGridLayout.headerHeight)
            Text(verbatim: AppLocalization.string("Source"))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, DS.Space.s4)
                .frame(
                    width: frame.sourceColumnWidth,
                    height: TableGridLayout.headerHeight,
                    alignment: .leading
                )
                .overlay(alignment: .trailing) { columnDivider }
            ForEach(Array(snapshot.columns.enumerated()), id: \.element.id) { index, column in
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
                .frame(
                    width: frame.columnWidths[index],
                    height: TableGridLayout.headerHeight,
                    alignment: .leading
                )
                .overlay(alignment: .trailing) { columnDivider }
                .offset(x: frame.columnOffsets[index])
            }
        }
    }

    private var columnDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.12))
            .frame(width: 1)
            .frame(maxHeight: .infinity)
    }

    private func inlineDataGrid(_ snapshot: TableEditorSnapshot, frame: TableGridFrame) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(snapshot.rows.indices, id: \.self) { rowIndex in
                if !rowIndex.isMultiple(of: 2) {
                    Color.primary.opacity(0.025)
                        .frame(width: frame.totalWidth, height: frame.rowHeights[rowIndex])
                        .offset(y: frame.rowOffsets[rowIndex])
                }
            }
            ForEach(snapshot.rows.indices, id: \.self) { rowIndex in
                Text(verbatim: "\(snapshot.rows[rowIndex].sourceNumber)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.leading, DS.Space.s4)
                    .padding(.top, DS.Space.s4)
                    .frame(
                        width: frame.sourceColumnWidth,
                        height: frame.rowHeights[rowIndex],
                        alignment: .topLeading
                    )
                    .overlay(alignment: .trailing) { columnDivider }
                    .offset(y: frame.rowOffsets[rowIndex])
            }
            ForEach(frame.cells) { cellFrame in
                if let cell = snapshot.cell(atRow: cellFrame.row, column: cellFrame.column) {
                    editableCell(
                        cell,
                        row: cellFrame.row,
                        column: cellFrame.column,
                        width: cellFrame.width,
                        height: cellFrame.height
                    )
                    .offset(x: cellFrame.x, y: cellFrame.y)
                }
            }
        }
        .frame(width: frame.totalWidth, height: max(frame.dataHeight, 1), alignment: .topLeading)
    }

    @ViewBuilder private func editableCell(
        _ cell: TableEditorCell,
        row: Int,
        column: Int,
        width: CGFloat,
        height: CGFloat
    ) -> some View {
        let selected = isSelected(row: row, column: column)
        let decorated =
            cellFrame(width: width, height: height, selected: selected, cell: cell)
        if model.isLocked {
            Text(verbatim: cell.displayText)
                .font(DS.Typography.body)
                .lineLimit(TableGridLayout.maximumVisibleLines)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .frame(width: width, height: height, alignment: .topLeading)
                .modifier(decorated)
                .accessibilityLabel(Text(verbatim: cell.displayText))
                .help(Text(verbatim: cell.editText))
        } else {
            TextField("", text: draftBinding(for: cell), axis: .vertical)
                .textFieldStyle(.plain)
                .font(DS.Typography.body)
                .lineLimit(TableGridLayout.maximumVisibleLines)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .frame(width: width, height: height, alignment: .topLeading)
                .focused($focusedCell, equals: cell.id)
                .modifier(decorated)
                .simultaneousGesture(
                    TapGesture().onEnded {
                        selectCell(row: row, column: column)
                    }
                )
                .onSubmit {
                    commitDraft(for: cell.id)
                }
        }
    }

    private struct CellDecoration: ViewModifier {
        let selected: Bool
        let issue: TableCellIssue?

        func body(content: Content) -> some View {
            content
                .background(selected ? DS.Semantic.orbitAccent.opacity(0.13) : Color.clear)
                .overlay {
                    Rectangle()
                        .strokeBorder(
                            selected ? DS.Semantic.orbitAccent : Color.primary.opacity(0.08),
                            lineWidth: selected ? 1.5 : 0.5
                        )
                }
                .overlay(alignment: .topTrailing) {
                    if issue != nil {
                        Circle()
                            .fill(Color.orange)
                            .frame(width: 5, height: 5)
                            .padding(5)
                            .help(Text("Needs review · edit to confirm"))
                    }
                }
        }
    }

    private func cellFrame(
        width: CGFloat,
        height: CGFloat,
        selected: Bool,
        cell: TableEditorCell
    ) -> CellDecoration {
        CellDecoration(selected: selected, issue: cell.issue)
    }

    private func draftBinding(for cell: TableEditorCell) -> Binding<String> {
        Binding(
            get: {
                if let draft = drafts[cell.id] { return draft }
                if focusedCell == cell.id { return cell.editText }
                return cell.displayText
            },
            set: { newValue in
                guard !model.isLocked else { return }
                drafts[cell.id] = newValue
            }
        )
    }

    private func commitDraft(for id: UUID) {
        model.syncAuthorization()
        guard model.isAuthorized else { return }
        guard let draft = drafts.removeValue(forKey: id) else { return }
        guard let cell = model.cell(for: id) else { return }
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed != cell.effectiveText {
            model.correct(cellID: id, text: trimmed)
        }
    }

    private func commitAllDrafts() {
        model.syncAuthorization()
        guard model.isAuthorized else {
            focusedCell = nil
            return
        }
        let ids = Array(drafts.keys)
        for id in ids { commitDraft(for: id) }
        focusedCell = nil
    }

    // MARK: - Selection

    @State private var selectionHint: String?

    private func selectCell(row: Int, column: Int) {
        guard !model.isLocked else { return }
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
        guard !model.isLocked else { return }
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
        return TableEditorSelection.expandedRange(
            anchorRow: anchor.row,
            anchorColumn: anchor.column,
            focusRow: focus.row,
            focusColumn: focus.column,
            snapshot: snap
        )
    }

    private func isSelected(row: Int, column: Int) -> Bool {
        guard let range = selectedRange else { return false }
        return range.rows.contains(row) && range.columns.contains(column)
    }

    // MARK: - Handoff

    private func closeCard() {
        if !model.isLocked {
            commitAllDrafts()
        }
        onClose()
    }

    private func openFullEditor() {
        model.syncAuthorization()
        guard model.isAuthorized else { return }
        commitAllDrafts()
        onOpenFullEditor()
    }

    // MARK: - Copy

    private func copyTable() {
        model.syncAuthorization()
        guard model.isAuthorized else { return }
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
        guard model.template != nil else { return }
        let range = selectedRange
        let payload: TableClipboardPayload?
        if let range {
            payload = model.makeSelectionPayload(
                rowRange: range.rows,
                columnRange: range.columns
            )
        } else {
            payload = model.makePayload()
        }
        guard let payload, TableTransfer.copy(payload) else {
            showCopyNotice(AppLocalization.string("Nothing to copy yet"))
            return
        }
        if range != nil {
            showCopyNotice(
                "\(AppLocalization.string("Copied selected cells")) "
                    + "(\(payload.tsv.rowCount) × \(payload.tsv.columnCount))"
            )
        } else {
            showCopyNotice(
                "\(AppLocalization.string("Copied the whole table")) "
                    + "(\(payload.tsv.rowCount) × \(payload.tsv.columnCount))"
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

    private func clearFocusedTextSelection() {
        focusedCell = nil
        guard let editor = NSApp.keyWindow?.firstResponder as? NSTextView else { return }
        editor.setSelectedRange(NSRange(location: 0, length: 0))
    }

    private func copyRecognizedTextFallback() {
        model.syncAuthorization()
        guard model.isAuthorized else { return }
        let text = model.rows.map { row in
            row.cells.filter { !$0.isCoveredByMerge }
                .map(\.effectiveText)
                .joined(separator: "\t")
        }.joined(separator: "\n")
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        showCopyNotice(AppLocalization.string("Copied selected cells"))
    }
}
// swiftlint:enable type_body_length
