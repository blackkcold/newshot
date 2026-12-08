#if DEBUG
    import AppKit
    import CaptureCore
    import SharedKit
    import SwiftUI

    extension ShowcaseImageExporter {
        // MARK: - OCR toast

        static func ocrToastView() -> some View {
            let message = ToastMessage(
                message: "文本中发现验证码",
                type: .info,
                actionLabel: "复制验证码",
                action: {}
            )
            return ToastView(message: message)
                .environment(\.colorScheme, .light)
                .environment(\.locale, Locale(identifier: "zh-Hans"))
                .padding(32)
        }

        // MARK: - Action bar mock

        private struct ActionBarItem: Identifiable {
            let id = UUID()
            let title: String
            let symbol: String
            let shortcut: String
        }

        static func actionBarView() -> some View {
            let items = [
                ActionBarItem(title: "复制图片", symbol: "doc.on.doc", shortcut: "↵"),
                ActionBarItem(title: "识别条码", symbol: "qrcode.viewfinder", shortcut: "S"),
                ActionBarItem(title: "编辑截图", symbol: "pencil.and.outline", shortcut: "E"),
                ActionBarItem(title: "置顶图片", symbol: "pin", shortcut: "⌘P"),
            ]

            return HStack(spacing: 16) {
                ForEach(items) { item in
                    HStack(spacing: 6) {
                        Image(systemName: item.symbol)
                            .font(.system(size: 13, weight: .medium))
                        Text(item.title)
                            .font(.system(size: 13, weight: .medium))
                        Text(item.shortcut)
                            .font(.system(size: 10, weight: .semibold))
                            .opacity(0.5)
                    }
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(white: 0.16))
            )
            .shadow(color: .black.opacity(0.28), radius: 14, y: 7)
            .environment(\.locale, Locale(identifier: "zh-Hans"))
            .padding(36)
        }

        // MARK: - Share appearance

        static func shareAppearanceImage() -> NSImage? {
            guard let image = demoEditorImage() else { return nil }
            let context = EditorCaptureContext.capture(
                image: image,
                captureMode: "window",
                mockupStyle: MockupPreset.ocean.style
            )
            let viewModel = EditorViewModel(image: image, context: context)
            viewModel.inspectorTab = .share
            viewModel.setShareAppearanceEnabled(true)
            if let style = viewModel.mockupStyle,
                let preview = MockupRenderer.render(image, style: style)
            {
                viewModel.sharePreview = preview
                viewModel.sharePreviewState = .ready
            }

            let defaults = UserDefaults.standard
            let oldInspector = defaults.object(forKey: PreferenceKeys.editorInspectorVisible)
            let oldPreview = defaults.object(forKey: PreferenceKeys.editorShareCanvasPreview)
            defaults.set(true, forKey: PreferenceKeys.editorInspectorVisible)
            defaults.set(true, forKey: PreferenceKeys.editorShareCanvasPreview)
            defer {
                restore(oldInspector, forKey: PreferenceKeys.editorInspectorVisible)
                restore(oldPreview, forKey: PreferenceKeys.editorShareCanvasPreview)
            }

            let view = EditorView(viewModel: viewModel, context: context)
                .environment(\.locale, Locale(identifier: "zh-Hans"))
            return hostedImage(
                view,
                size: CGSize(width: 1280, height: 800),
                background: .windowBackgroundColor,
                settle: 0.8
            )
        }

        // MARK: - Recording HUD

        static func recordingStageImage() -> NSImage? {
            guard let image = demoEditorImage() else { return nil }
            let model = RecordingControlPanelModel(
                state: .recording(startedAt: Date().addingTimeInterval(-12)),
                surfaceOpacity: 1,
                hoverRestore: false
            )
            let actions = RecordingControlPanelActions(
                onCancel: {},
                onStop: {},
                onRetry: {},
                onReveal: { _ in },
                onDismiss: {},
                onHideWhileSaving: {},
                onCornerChange: { _ in },
                onToggleAudioDetails: {},
                onPreview: {},
                onStopPreview: {},
                onOpenLatest: { _ in },
                onOpenRecordings: {},
                onJoinExport: {}
            )
            let view = RecordingStageView(
                windowImage: nsImage(from: image),
                model: model,
                actions: actions
            )
            return hostedImage(
                view,
                size: CGSize(width: 1200, height: 760),
                background: .black,
                settle: 0.2
            )
        }
    }

#endif
