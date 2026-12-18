import AnnotationCore
import AppKit
import SharedKit
import SwiftUI

struct EditorView: View {
    @ObservedObject var editorVM: EditorViewModel
    private let context: EditorCaptureContext
    private let title: String

    @State private var inspectorPinned = false
    @AppStorage(PreferenceKeys.editorShareCanvasPreview)
    private var shareCanvasPreviewEnabled = PreferenceDefaults.editorShareCanvasPreview

    init(
        viewModel: EditorViewModel,
        context: EditorCaptureContext = .standard,
        title: String = ""
    ) {
        self.editorVM = viewModel
        self.context = context
        self.title = title
    }

    private var shouldShowInspector: Bool {
        EditorInspectorRule.shouldShow(
            isPinned: inspectorPinned,
            hasSelectedNode: editorVM.selectedNode != nil,
            isSelectTool: editorVM.selectedTool == .select,
            isEnteringText: editorVM.isEnteringText
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            EditorCommandBar(
                editorVM: editorVM,
                zoomController: editorVM.canvasZoom,
                inspectorVisible: Binding(
                    get: { shouldShowInspector },
                    set: { inspectorPinned = $0 }
                ),
                shareAppearance: shareAppearanceBinding,
                title: title.isEmpty ? AppLocalization.string("Screenshot") : title,
                onShareAppearanceToggle: { enabled in
                    if enabled {
                        inspectorPinned = true
                        editorVM.inspectorTab = .share
                    }
                },
                onTrim: editorVM.activateVerticalTrim,
                isVerticalTrimAvailable: editorVM.supportsVerticalTrim
            )
            Divider()

            HStack(spacing: 0) {
                EditorToolRailView(
                    selectedTool: Binding(
                        get: { editorVM.selectedTool },
                        set: { tool in
                            editorVM.activateTool(tool)
                        }
                    ),
                    onSelect: { tool in
                        editorVM.activateTool(tool)
                        if tool == .select, !inspectorPinned, editorVM.selectedNode == nil {
                            editorVM.inspectorTab = .annotation
                        }
                    }
                )

                editorCanvas
                    .frame(minWidth: 500, minHeight: 400)

                if shouldShowInspector {
                    AnnotationInspectorView(viewModel: editorVM)
                }
            }

            Divider()
            EditorActionBar(
                editorVM: editorVM,
                copyButtonTitle: copyButtonTitle
            )
            .disabled(editorVM.isEnteringText)
        }
        .overlay(alignment: .topTrailing) {
            if editorVM.isApplyingCrop {
                HStack(spacing: DS.Space.s6) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Processing…")
                        .font(DS.Typography.caption)
                }
                .padding(.horizontal, DS.Space.s10)
                .padding(.vertical, DS.Space.s6)
                .background(.regularMaterial, in: Capsule())
                .padding(DS.Space.s12)
                .accessibilityElement(children: .combine)
            }
        }
        .frame(minWidth: 800, minHeight: 520)
        .background(Color(nsColor: .windowBackgroundColor))
        .task(id: context.sourceEntryID) {
            if let entryID = context.sourceEntryID {
                editorVM.attachSourceEntry(entryID)
            }
        }
        .toast(message: $editorVM.toastMessage)
        .onDisappear { editorVM.cancelTextEntry() }
    }

    private var editorCanvas: some View {
        Group {
            if let doc = editorVM.document {
                EditableAnnotationCanvasView(
                    image: doc.baseImage,
                    nodes: doc.nodes,
                    shareStyle: shareCanvasPreviewEnabled ? editorVM.mockupStyle : nil,
                    tool: editorVM.selectedTool,
                    color: editorVM.cgColor,
                    lineWidth: editorVM.strokeWidth,
                    opacity: editorVM.annotationOpacity,
                    fillColor: editorVM.fillEnabled ? NSColor(editorVM.fillColor).cgColor : nil,
                    strokeStyle: editorVM.strokeStyle,
                    cornerRadius: editorVM.cornerRadius,
                    arrowStyle: editorVM.arrowStyle,
                    fontName: editorVM.fontName,
                    fontSize: editorVM.fontSize,
                    textAlignment: editorVM.textAlignment,
                    blurMode: editorVM.blurMode,
                    blurIntensity: editorVM.blurIntensity,
                    selectedNodeID: editorVM.selectedNodeID,
                    isAdjustingStyle: editorVM.isAdjustingStyle,
                    ocrLines: editorVM.ocrLines,
                    showsOCROverlay: editorVM.showsOCROverlay,
                    verticalCropOnly: editorVM.isVerticalTrimEnabled,
                    dominantColorCount: editorVM.dominantColorCount,
                    zoomController: editorVM.canvasZoom,
                    onToolShortcut: { tool in
                        editorVM.activateTool(tool)
                    },
                    onNodeCreated: { node in
                        editorVM.addNode(node)
                    },
                    onNodeUpdated: editorVM.updateNode,
                    onSelectionChanged: editorVM.selectNode,
                    onDeleteSelection: editorVM.removeSelectedNode,
                    onTextRequested: { point in
                        editorVM.beginTextEntry(at: point)
                    },
                    onTextEditRequested: editorVM.beginTextEditing,
                    textEntryID: editorVM.textEntryID,
                    textEntryNode: editorVM.pendingTextNode,
                    onTextCommit: { text in
                        editorVM.textDraft = text
                        editorVM.commitTextEntry()
                    },
                    onTextCancel: editorVM.cancelTextEntry,
                    onTextDraftChanged: { text in
                        editorVM.textDraft = text
                    },
                    onOCRLinesCopied: editorVM.copyOCRLines,
                    onOCRTextCopied: editorVM.copyOCRSelection,
                    onOCRLineAsAnnotation: editorVM.addOCRLineAsAnnotation,
                    onColorPicked: editorVM.handleColorPicked,
                    onRegionColorsPicked: editorVM.handleRegionColorsPicked
                )
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "rectangle.on.rectangle")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(.tertiary)
                    Text("No open screenshots")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var copyButtonTitle: LocalizedStringKey {
        editorVM.isShareAppearanceEnabled ? "Copy Share Image" : "Copy"
    }

    private var shareAppearanceBinding: Binding<Bool> {
        Binding(
            get: { editorVM.isShareAppearanceEnabled },
            set: { enabled in
                if enabled {
                    inspectorPinned = true
                    editorVM.inspectorTab = .share
                }
                editorVM.setShareAppearanceEnabled(enabled)
            }
        )
    }
}
