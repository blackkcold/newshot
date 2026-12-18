import AppKit
import SharedKit
import SwiftUI

/// Shared editor chrome: a calm command bar and a grouped vertical tool rail.
/// The canvas keeps all remaining width; the inspector only appears when it has
/// something useful to show.
struct EditorCommandBar: View {
    @ObservedObject var editorVM: EditorViewModel
    @ObservedObject var zoomController: CanvasZoomController
    @Binding var inspectorVisible: Bool
    @Binding var shareAppearance: Bool
    let title: String
    let onShareAppearanceToggle: (Bool) -> Void
    let onTrim: () -> Void
    let isVerticalTrimAvailable: Bool

    var body: some View {
        HStack(spacing: DS.Space.s8) {
            Button {
                editorVM.cancel()
            } label: {
                Image(systemName: "chevron.left")
                    .frame(width: DS.Hit.small, height: DS.Hit.small)
            }
            .buttonStyle(.plain)
            .help(Text("Cancel"))
            .accessibilityLabel(Text("Cancel"))

            Text(verbatim: title)
                .font(DS.Typography.bodyStrong)
                .lineLimit(1)

            Spacer(minLength: DS.Space.s8)

            Button {
                editorVM.undo()
            } label: {
                Image(systemName: "arrow.uturn.backward")
            }
            .disabled(!editorVM.canUndo || editorVM.isApplyingCrop)
            .buttonStyle(.plain)
            .help(Text("Undo (⌘Z)"))
            .accessibilityLabel(Text("Undo"))

            Button {
                editorVM.redo()
            } label: {
                Image(systemName: "arrow.uturn.forward")
            }
            .disabled(!editorVM.canRedo || editorVM.isApplyingCrop)
            .buttonStyle(.plain)
            .help(Text("Redo (⇧⌘Z)"))
            .accessibilityLabel(Text("Redo"))

            Divider().frame(height: DS.Control.dividerHeight)

            zoomControl

            Divider().frame(height: DS.Control.dividerHeight)

            Menu {
                Button("Run OCR again") { editorVM.startOCR() }
                    .disabled(editorVM.isOCRRunning)
                Button("Copy All Recognized Text") { editorVM.copyAllOCRText() }
                    .disabled(editorVM.ocrLines.isEmpty)
                Toggle("Show or hide recognized text regions", isOn: $editorVM.showsOCROverlay)
                Divider()
                Button("Scan Barcode") { editorVM.scanBarcodes() }
                    .disabled(editorVM.isBarcodeScanning)
            } label: {
                if editorVM.isOCRRunning || editorVM.isBarcodeScanning {
                    ProgressView().controlSize(.small)
                } else {
                    Label("Recognition", systemImage: "text.viewfinder")
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(Text("Recognize text or barcodes"))
            .accessibilityLabel(Text("Recognition"))

            Toggle(isOn: $shareAppearance) {
                Image(systemName: "sparkles")
            }
            .toggleStyle(.button)
            .help(Text("Share-ready look"))
            .accessibilityLabel(Text("Share-ready look"))
            .onChange(of: shareAppearance) { enabled in
                onShareAppearanceToggle(enabled)
            }

            Menu {
                if isVerticalTrimAvailable {
                    Button("Trim Ends") { onTrim() }
                    Divider()
                }
                Button("Save as New Record") {
                    Task { await editorVM.saveToHistory(mode: .newRecord) }
                }
                if editorVM.canOverwriteOriginal {
                    Button("Overwrite Original Record") {
                        Task { await editorVM.saveToHistory(mode: .overwriteOriginal) }
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(Text("More"))
            .accessibilityLabel(Text("More"))

            Button {
                inspectorVisible.toggle()
            } label: {
                Image(systemName: "sidebar.right")
                    .foregroundStyle(inspectorVisible ? DS.Semantic.orbitAccent : .secondary)
            }
            .buttonStyle(.plain)
            .help(Text("Inspector"))
            .accessibilityLabel(Text("Inspector"))
        }
        .padding(.horizontal, DS.Space.s12)
        .frame(minHeight: 42)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var zoomControl: some View {
        HStack(spacing: DS.Space.s2) {
            Button {
                zoomController.zoomOut()
            } label: {
                Image(systemName: "minus.magnifyingglass")
            }
            .buttonStyle(.plain)
            .disabled(zoomController.isFit)
            .accessibilityLabel(Text("Zoom out"))

            Menu {
                Button("Fit to Window") { zoomController.fit() }
                Button("Actual Size (100%)") { zoomController.actualSize() }
            } label: {
                if zoomController.isFit {
                    Text("Fit").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                } else {
                    Text(verbatim: "\(Int((zoomController.pixelScale * 100).rounded()))%")
                        .font(.caption.weight(.medium))
                        .monospacedDigit()
                }
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()

            Button {
                zoomController.zoomIn()
            } label: {
                Image(systemName: "plus.magnifyingglass")
            }
            .buttonStyle(.plain)
            .disabled(zoomController.scale >= CanvasZoomController.maximumScale - 0.001)
            .accessibilityLabel(Text("Zoom in"))
        }
    }
}

struct EditorToolRailView: View {
    @Binding var selectedTool: EditorTool
    let onSelect: (EditorTool) -> Void

    private let groups: [(title: LocalizedStringKey, tools: [EditorTool])] = [
        ("Selection", [.select]),
        ("Markup", [.arrow, .rect, .text, .pen, .highlight]),
        ("Privacy", [.blur]),
        ("Framing", [.crop, .picker]),
    ]

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: DS.Space.s4) {
                ForEach(Array(groups.enumerated()), id: \.offset) { index, group in
                    if index > 0 {
                        Divider().padding(.horizontal, DS.Space.s6).padding(.vertical, 2)
                    }
                    Text(group.title)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, DS.Space.s8)
                        .padding(.top, 2)
                    ForEach(group.tools) { tool in
                        toolButton(tool)
                    }
                }
            }
            .padding(.vertical, DS.Space.s8)
        }
        .frame(width: 66)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .trailing) { Divider() }
    }

    private func toolButton(_ tool: EditorTool) -> some View {
        let selected = selectedTool == tool
        return Button {
            selectedTool = tool
            onSelect(tool)
        } label: {
            VStack(spacing: 2) {
                Image(systemName: tool.iconName)
                    .font(.system(size: 14, weight: .medium))
                Text(tool.displayName)
                    .font(.system(size: 9, weight: .medium))
                    .lineLimit(1)
            }
            .frame(width: 50, height: 42)
            .foregroundStyle(selected ? DS.Semantic.orbitAccent : .primary)
            .background(
                RoundedRectangle(cornerRadius: DS.Corner.c8, style: .continuous)
                    .fill(selected ? DS.Semantic.orbitAccent.opacity(0.16) : .clear)
            )
            .overlay {
                RoundedRectangle(cornerRadius: DS.Corner.c8, style: .continuous)
                    .strokeBorder(selected ? DS.Semantic.orbitAccent.opacity(0.45) : .clear, lineWidth: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, DS.Space.s8)
        .help(tool.displayName)
        .accessibilityLabel(tool.displayName)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct EditorActionBar: View {
    @ObservedObject var editorVM: EditorViewModel
    let copyButtonTitle: LocalizedStringKey

    var body: some View {
        HStack(spacing: DS.Space.s10) {
            Button("Cancel") {
                editorVM.cancel()
            }
            .keyboardShortcut(.cancelAction)

            Spacer(minLength: DS.Space.s8)

            HStack(spacing: 0) {
                Button {
                    editorVM.copyContextually()
                } label: {
                    Text(copyButtonTitle)
                }
                .keyboardShortcut("c", modifiers: .command)
                .buttonStyle(.borderedProminent)
                .tint(DS.Semantic.orbitAccent)
                .help(
                    editorVM.isApplyingCrop
                        ? Text("Processing crop…")
                        : (editorVM.isShareAppearanceEnabled
                            ? Text("Copy Share Image")
                            : Text("Copy the annotated image to the clipboard (⌘C)")))

                Menu {
                    Button("Copy Share Image") { editorVM.copyToClipboard() }
                        .disabled(!editorVM.isShareAppearanceEnabled)
                    Button("Copy Original") { editorVM.copyOriginalToClipboard() }
                        .keyboardShortcut("c", modifiers: [.command, .option])
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .frame(width: 22, height: 24)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel(Text("More copy options"))
            }
            .disabled(editorVM.isApplyingCrop || editorVM.isWritingImage)

            Button("Save") {
                editorVM.save()
            }
            .keyboardShortcut("s", modifiers: .command)
            .help(
                editorVM.isApplyingCrop
                    ? Text("Processing crop…")
                    : Text("Save the annotated image (⌘S)")
            )
            .disabled(editorVM.isApplyingCrop || editorVM.isWritingImage)
            .buttonStyle(.bordered)
        }
        .padding(.horizontal, DS.Space.s14)
        .padding(.vertical, DS.Space.s9)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
