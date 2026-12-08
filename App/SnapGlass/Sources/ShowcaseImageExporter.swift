#if DEBUG
    import AppKit
    import CaptureCore
    import CoreImage
    import HistoryCore
    import SharedKit
    import SurfaceKit
    import SwiftUI

    /// Renders the app's real views offscreen into documentation PNGs.
    ///
    /// Runs only in debug builds launched with `SNAPGLASS_SHOWCASE=1` and
    /// `SNAPGLASS_SHOWCASE_OUT=<directory>`; it renders, writes the files, then
    /// quits. Nothing here is reachable from a release build.
    @MainActor
    enum ShowcaseImageExporter {
        static func runIfConfigured() {
            guard ShowcaseMode.isEnabled,
                let output = ProcessInfo.processInfo.environment["SNAPGLASS_SHOWCASE_OUT"]
            else { return }

            let directory = URL(fileURLWithPath: output, isDirectory: true)
            try? FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )

            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                export(to: directory)
                NSApp.terminate(nil)
            }
        }

        private static func export(to directory: URL) {
            let cards = demoCards()
            let layout = shelfLayout(cards: cards)
            let shelfSize = layout.panelSize

            write(
                hostedImage(
                    shelfView(
                        cards: cards, layout: layout,
                        configure: { model in
                            model.setPointerForShowcase(inside: true, location: CGPoint(x: 8, y: 6))
                        }),
                    size: shelfSize
                ),
                name: "shelf-default.png",
                to: directory
            )

            write(
                hostedImage(
                    shelfView(
                        cards: cards, layout: layout,
                        configure: { model in
                            model.setFocusedCapture(cards[1].captureID)
                            model.setPointerForShowcase(inside: true, location: CGPoint(x: 8, y: 6))
                        }),
                    size: shelfSize
                ),
                name: "shelf-keyboard.png",
                to: directory
            )

            write(dragComposite(cards: cards, layout: layout), name: "shelf-drag.png", to: directory)
            writeShelfSurfaceVariants(cards: cards, to: directory)
            writeShelfMaterialVariants(cards: cards, to: directory)
            writeShelfThinVariants(cards: cards, to: directory)
            write(render(ocrToastView()), name: "ocr-actions.png", to: directory)
            write(render(actionBarView()), name: "action-bar.png", to: directory)
            write(shareAppearanceImage(), name: "share-appearance.png", to: directory)
            write(recordingStageImage(), name: "recording-hud.png", to: directory)
            write(quickMenuImage(localeIdentifier: "zh-Hans"), name: "quick-menu.png", to: directory)
            write(quickMenuImage(localeIdentifier: "en"), name: "quick-menu.en.png", to: directory)
            write(libraryImage(), name: "library.png", to: directory)

            let window = demoEditorImage()
            if let window {
                write(window, name: "window-before.png", to: directory)
                if let styled = WindowScreenshotStyling.apply(window, style: .standard(scale: 2)) {
                    write(styled, name: "window-styled.png", to: directory)
                }
            }
        }

        // MARK: - Shelf

        private static func shelfView(
            cards: [ScreenshotShelfCard],
            layout: ScreenshotShelfLayout,
            configure: (ScreenshotShelfViewModel) -> Void
        ) -> some View {
            let model = ScreenshotShelfViewModel(layout: layout)
            configure(model)
            return ScreenshotShelfView(model: model)
        }

        private static func dragComposite(
            cards: [ScreenshotShelfCard],
            layout: ScreenshotShelfLayout
        ) -> CGImage? {
            let dragged = cards[1]
            let origin = layout.cardOrigin(1)
            let translation = CGSize(width: 22, height: -18)
            let preview = ScreenshotShelfDragPreview(
                cardID: dragged.captureID,
                startIndex: 1,
                startX: origin.x,
                startY: origin.y,
                width: layout.cardWidths[1],
                translation: translation
            )

            let shelfModel = ScreenshotShelfViewModel(layout: layout)
            shelfModel.setDragPreviewForShowcase(preview)
            shelfModel.setPointerForShowcase(inside: true, location: CGPoint(x: 240, y: 70))
            guard
                let shelf = hostedImage(
                    ScreenshotShelfView(model: shelfModel),
                    size: layout.panelSize
                )
            else { return nil }

            // The documentation scene is a rail layout, so its preview keeps the hanger. It
            // uses the same baked ghost the shipping drag shows, not a second live-card path.
            let content = ScreenshotShelfDragOverlayContent(
                card: dragged,
                cardWidth: layout.cardWidths[1],
                cardHeight: layout.cardHeight,
                imageOpacity: layout.imageOpacity,
                locale: layout.locale,
                showsHanger: ScreenshotShelfDragOverlayChrome.showsHanger(
                    usesTongueSurface: false
                ),
                hangerHeight: ScreenshotShelfDragOverlayChrome.hangerHeight(
                    usesTongueSurface: false
                )
            )
            guard
                let ghost = ScreenshotShelfDragGhostRenderer.makeGhost(
                    content: content,
                    scale: 2,
                    colorScheme: .light
                )
            else { return nil }

            let cardTopLeft = CGPoint(
                x: origin.x + translation.width,
                y: origin.y + translation.height
            )
            return composite(
                shelf: shelf,
                ghost: ghost,
                overlayCardTopLeft: cardTopLeft,
                scale: 2
            )
        }

        private static func composite(
            shelf: NSImage,
            ghost: ScreenshotShelfDragGhost,
            overlayCardTopLeft: CGPoint,
            scale: CGFloat
        ) -> CGImage? {
            let topMargin: CGFloat = 96
            let canvasWidth = shelf.size.width
            let canvasHeight = shelf.size.height + topMargin
            let pixelWidth = Int(canvasWidth * scale)
            let pixelHeight = Int(canvasHeight * scale)

            guard
                let context = CGContext(
                    data: nil,
                    width: pixelWidth,
                    height: pixelHeight,
                    bitsPerComponent: 8,
                    bytesPerRow: 0,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ),
                let shelfImage = shelf.cgImage(forProposedRect: nil, context: nil, hints: nil),
                let overlayImage = ghost.image.cgImage(
                    forProposedRect: nil,
                    context: nil,
                    hints: nil
                )
            else { return nil }

            let shelfRect = CGRect(
                x: 0,
                y: CGFloat(pixelHeight) - (topMargin + shelf.size.height) * scale,
                width: shelf.size.width * scale,
                height: shelf.size.height * scale
            )
            context.draw(shelfImage, in: shelfRect)

            let overlayTopLeft = CGPoint(
                x: overlayCardTopLeft.x - ghost.cardOrigin.x,
                y: topMargin + overlayCardTopLeft.y - ghost.cardOrigin.y
            )
            let overlayRect = CGRect(
                x: overlayTopLeft.x * scale,
                y: CGFloat(pixelHeight) - (overlayTopLeft.y + ghost.size.height) * scale,
                width: ghost.size.width * scale,
                height: ghost.size.height * scale
            )
            context.draw(overlayImage, in: overlayRect)

            return context.makeImage()
        }

        private static func shelfLayout(cards: [ScreenshotShelfCard]) -> ScreenshotShelfLayout {
            let metrics = ScreenshotShelfMetrics.rail
            let cardWidth: CGFloat = 168
            let cardHeight: CGFloat = 108
            let widths = Array(repeating: cardWidth, count: cards.count)
            let size = CGSize(
                width: metrics.panelWidth(cardWidths: widths),
                height: metrics.panelHeight(cardHeight: cardHeight)
            )
            return ScreenshotShelfLayout(
                cards: cards,
                cardWidths: widths,
                panelFrame: CGRect(origin: .zero, size: size),
                cardHeight: cardHeight,
                imageOpacity: PreferenceDefaults.screenshotShelfImageOpacity,
                locale: Locale(identifier: "zh-Hans"),
                metrics: metrics,
                anchor: .top,
                idleAppearance: .rail
            )
        }

        /// Renders the rail handle and the tongue glass in idle and grown states.
        ///
        /// The production panel is excluded from screen capture, so an exported image is the only
        /// pixel evidence for the material. The synthetic backdrop exists because Liquid Glass
        /// samples what is behind it; a clear window would make every material look like an empty
        /// PNG. Nothing here creates an on-screen window: `hostedImage` hosts the view at
        /// (-20000, -20000).
        private static func writeShelfSurfaceVariants(
            cards: [ScreenshotShelfCard],
            to directory: URL
        ) {
            write(
                shelfPreview(
                    layout: railIdleLayout(cards: cards),
                    cards: cards,
                    pointerInside: true
                ),
                name: "shelf-rail-idle.png",
                to: directory
            )
            write(
                shelfPreview(
                    layout: tongueIdleLayout(cards: cards),
                    cards: cards,
                    pointerInside: false
                ),
                name: "shelf-tongue-idle.png",
                to: directory
            )
            write(
                shelfPreview(
                    layout: tongueIdleLayout(cards: cards),
                    cards: cards,
                    pointerInside: true
                ),
                name: "shelf-tongue-idle-hover.png",
                to: directory
            )
            write(
                shelfPreview(
                    layout: tongueExpandedLayout(cards: cards),
                    cards: cards,
                    pointerInside: true,
                    hoveredCard: 1
                ),
                name: "shelf-tongue-expanded.png",
                to: directory
            )
            // The same idle tongue, the same dark stand-in desktop, two surface treatments: the
            // clear glass with its contact shadow and the system Liquid Glass without one. The
            // settle time outlasts the effect view's 10×50 ms blur ladder.
            for style in [ScreenshotShelfSurfaceStyle.glass, .liquidGlass] {
                write(
                    shelfPreview(
                        layout: tongueIdleLayout(cards: cards, surfaceStyle: style),
                        cards: cards,
                        pointerInside: false,
                        darkBackdrop: true,
                        settle: 0.9
                    ),
                    name: style == .glass
                        ? "shelf-surface-glass.png"
                        : "shelf-surface-liquid.png",
                    to: directory
                )
            }
            // The Menu Bar surface is documented through the same Settings preview and the same
            // SurfaceKit renderer the live shelf uses; scaling 1/0.6 restores the real tongue
            // dimensions. Unlike the system-material variants, this path needs no effect-view
            // settle.
            write(
                menuBarSurfacePreview(expanded: true),
                name: "shelf-surface-menu-bar.png",
                to: directory
            )
            write(
                menuBarSurfacePreview(expanded: false),
                name: "shelf-surface-menu-bar-idle.png",
                to: directory
            )
            // A dark pair proves the preview's synthetic snapshot and seam tint are not reused
            // across appearances after the light renders.
            write(
                menuBarSurfacePreview(expanded: true, dark: true),
                name: "shelf-surface-menu-bar-dark.png",
                to: directory
            )
            write(
                menuBarSurfacePreview(expanded: false, dark: true),
                name: "shelf-surface-menu-bar-dark-idle.png",
                to: directory
            )
        }

        /// Renders the expanded tongue's glass over a dark desktop.
        ///
        /// Four states are the ones users ask about: clear (`auto`) or the old light board
        /// (`solid`), each with and without the drop shadow. Over a dark gradient the clear glass
        /// must read as something the desktop is seen through, not as a grey block; with the shadow
        /// off, the 0.5 pt seam line must still be there.
        private static func writeShelfMaterialVariants(
            cards: [ScreenshotShelfCard],
            to directory: URL
        ) {
            for material in [ScreenshotShelfMaterial.auto, .solid] {
                for castsShadow in [true, false] {
                    var layout = tongueExpandedLayout(cards: cards)
                    layout.material = material
                    layout.castsShadow = castsShadow
                    layout.shadow = castsShadow ? .expanded : .none
                    write(
                        shelfPreview(
                            layout: layout,
                            cards: cards,
                            pointerInside: false,
                            darkBackdrop: true
                        ),
                        name: "shelf-dark-\(material.rawValue)-"
                            + (castsShadow ? "shadow" : "noshadow") + ".png",
                        to: directory
                    )
                }
            }
        }

        /// Renders the thin `auto` glass over a dark and a light stand-in desktop.
        ///
        /// This pair is the visual evidence for the material fix: the same shelf must show the
        /// desktop's structure through the glass instead of sitting on it as a uniform grey board.
        /// The desktop is injected rather than read from the machine, so the result never depends
        /// on the wallpaper, the system appearance, or the time of day.
        private static func writeShelfThinVariants(
            cards: [ScreenshotShelfCard],
            to directory: URL
        ) {
            for (name, dark) in [("dark", true), ("light", false)] {
                var layout = tongueExpandedLayout(cards: cards)
                layout.material = .auto
                write(
                    shelfPreview(
                        layout: layout,
                        cards: cards,
                        pointerInside: false,
                        darkBackdrop: dark,
                        // Outlast the effect view's 10×50 ms blur ladder so the captured pane is
                        // the settled material, not a half-tried one.
                        settle: 0.9
                    ),
                    name: "shelf-thin-\(name).png",
                    to: directory
                )
            }
        }

        /// Composites the shelf over a stand-in menu bar and desktop.
        ///
        /// - Parameters:
        ///   - layout: The shelf layout to render.
        ///   - cards: The cards the layout presents.
        ///   - pointerInside: Whether the pointer rests on the shelf.
        ///   - hoveredCard: Index of the card to hover, when one should be lifted.
        ///   - darkBackdrop: Whether the injected stand-in desktop is dark. The shelf's own glass
        ///     material is never overridden; only the desktop behind it is.
        ///   - settle: Seconds the host run loop runs before the snapshot.
        /// - Returns: The composited image, or `nil` when hosting fails.
        private static func shelfPreview(
            layout: ScreenshotShelfLayout,
            cards: [ScreenshotShelfCard],
            pointerInside: Bool,
            hoveredCard: Int? = nil,
            darkBackdrop: Bool = false,
            settle: TimeInterval = 0.4
        ) -> NSImage? {
            let dark = darkBackdrop
            let panelSize = layout.panelSize
            let menuBarHeight: CGFloat = 30
            let model = ScreenshotShelfViewModel(layout: layout)
            var pointer = CGPoint(x: panelSize.width / 2, y: 8)
            if let hoveredCard, hoveredCard < layout.cardWidths.count {
                let origin = layout.cardOrigin(hoveredCard)
                pointer = CGPoint(
                    x: origin.x + layout.cardWidths[hoveredCard] / 2,
                    y: origin.y + layout.cardHeight / 2
                )
            }
            model.setPointerForShowcase(inside: pointerInside, location: pointerInside ? pointer : nil)

            let content = ZStack(alignment: .top) {
                ShelfPreviewBackdrop(
                    menuBarHeight: menuBarHeight,
                    dark: dark,
                    showsSeparator: !dark
                )
                ScreenshotShelfView(model: model)
                    .frame(width: panelSize.width, height: panelSize.height)
                    .offset(y: menuBarHeight - ScreenshotShelfMetrics.tongueSeamCap)
            }
            .frame(
                width: panelSize.width,
                height: panelSize.height + menuBarHeight
                    - ScreenshotShelfMetrics.tongueSeamCap
            )
            .environment(\.locale, Locale(identifier: "zh-Hans"))
            .environment(\.colorScheme, dark ? .dark : .light)

            let image = hostedImage(
                content,
                size: CGSize(
                    width: panelSize.width,
                    height: panelSize.height + menuBarHeight
                        - ScreenshotShelfMetrics.tongueSeamCap
                ),
                appearance: dark ? NSAppearance(named: .darkAqua) : nil,
                settle: settle
            )
            // The blur radius behind the glass is in points, but the offscreen host can rasterise
            // at a different backing scale. Printing both sizes makes a too-soft (or too-sharp)
            // preview diagnosable from the run log instead of by guessing from the PNG.
            if let image, let rep = image.representations.first {
                let scale = Double(rep.pixelsWide) / Double(max(1, image.size.width))
                let line =
                    "showcase shelf \(Int(image.size.width))x\(Int(image.size.height))pt"
                    + " → \(rep.pixelsWide)x\(rep.pixelsHigh)px"
                    + " (scale \(String(format: "%.2f", scale)))\n"
                FileHandle.standardError.write(Data(line.utf8))
            }
            return image
        }

        private static func railIdleLayout(cards: [ScreenshotShelfCard]) -> ScreenshotShelfLayout {
            let metrics = ScreenshotShelfMetrics.rail
            let cardWidth: CGFloat = 168
            let cardHeight: CGFloat = 108
            let widths = Array(repeating: cardWidth, count: cards.count)
            let expanded = CGRect(
                origin: .zero,
                size: CGSize(
                    width: metrics.panelWidth(cardWidths: widths),
                    height: metrics.panelHeight(cardHeight: cardHeight)
                )
            )
            return ScreenshotShelfLayout(
                cards: cards,
                cardWidths: widths,
                panelFrame: ScreenshotShelfGeometry.collapsedFrame(
                    expandedFrame: expanded,
                    metrics: metrics,
                    shadowAllowance: 2
                ),
                cardHeight: cardHeight,
                imageOpacity: PreferenceDefaults.screenshotShelfImageOpacity,
                locale: Locale(identifier: "zh-Hans"),
                metrics: metrics,
                anchor: .top,
                idleAppearance: .rail,
                mode: .collapsed
            )
        }

        private static func tongueIdleLayout(
            cards: [ScreenshotShelfCard],
            surfaceStyle: ScreenshotShelfSurfaceStyle = .glass
        ) -> ScreenshotShelfLayout {
            let metrics = ScreenshotShelfMetrics.tongue
            let expanded = tongueExpandedLayout(cards: cards)
            let widths = expanded.cardWidths
            return ScreenshotShelfLayout(
                cards: cards,
                cardWidths: widths,
                panelFrame: ScreenshotShelfGeometry.collapsedFrame(
                    expandedFrame: expanded.panelFrame,
                    metrics: metrics,
                    shadowAllowance: 2
                ),
                cardHeight: expanded.cardHeight,
                imageOpacity: PreferenceDefaults.screenshotShelfImageOpacity,
                locale: Locale(identifier: "zh-Hans"),
                metrics: metrics,
                anchor: .top,
                idleAppearance: .tongue,
                mode: .collapsed,
                surfaceStyle: surfaceStyle,
                shadow: .resolve(
                    surfaceStyle: surfaceStyle,
                    shadowEnabled: true,
                    mode: .collapsed
                )
            )
        }

        private static func tongueExpandedLayout(cards: [ScreenshotShelfCard]) -> ScreenshotShelfLayout {
            let metrics = ScreenshotShelfMetrics.tongue
            let cardWidth: CGFloat = 100
            let cardHeight: CGFloat = 90
            let widths = Array(repeating: cardWidth, count: cards.count)
            return ScreenshotShelfLayout(
                cards: cards,
                cardWidths: widths,
                panelFrame: CGRect(
                    origin: .zero,
                    size: CGSize(
                        width: metrics.panelWidth(cardWidths: widths),
                        height: metrics.panelHeight(cardHeight: cardHeight)
                    )
                ),
                cardHeight: cardHeight,
                imageOpacity: PreferenceDefaults.screenshotShelfImageOpacity,
                locale: Locale(identifier: "zh-Hans"),
                metrics: metrics,
                anchor: .top,
                idleAppearance: .tongue,
                mode: .expanded
            )
        }

        private struct ShelfPreviewBackdrop: View {
            let menuBarHeight: CGFloat
            var dark: Bool = false
            /// Draws the menu bar's own hairline. The dark material previews turn this off so the
            /// only line at the seam is the tongue's own, which is what they exist to inspect.
            var showsSeparator: Bool = true

            var body: some View {
                VStack(spacing: 0) {
                    ZStack(alignment: .bottom) {
                        LinearGradient(
                            // A dark menu bar is itself a vibrancy surface: over a dark wallpaper it
                            // settles around 45/255, not the 33 a flat 0.13 grey would give. Drawing
                            // the band at that luminance is what makes comparing it with the tongue
                            // meaningful instead of a contest between two arbitrary greys.
                            colors: dark
                                ? [Color(white: 0.19), Color(white: 0.16)]
                                : [Color(white: 0.94), Color(white: 0.89)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        if showsSeparator {
                            Rectangle()
                                .fill(Color(nsColor: .separatorColor))
                                .frame(height: 0.5)
                        }
                    }
                    .frame(height: menuBarHeight)

                    if dark {
                        // A dark desktop gradient with a little colour, so a clear surface has
                        // something to pick up instead of a flat black it could never reflect.
                        LinearGradient(
                            stops: [
                                .init(color: Color(red: 0.05, green: 0.07, blue: 0.12), location: 0),
                                .init(color: Color(red: 0.10, green: 0.09, blue: 0.15), location: 0.55),
                                .init(color: Color(red: 0.22, green: 0.11, blue: 0.10), location: 1),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    } else {
                        LinearGradient(
                            stops: [
                                .init(
                                    color: Color(red: 0.10, green: 0.38, blue: 0.46),
                                    location: 0
                                ),
                                .init(
                                    color: Color(red: 0.32, green: 0.22, blue: 0.48),
                                    location: 0.52
                                ),
                                .init(
                                    color: Color(red: 0.88, green: 0.49, blue: 0.34),
                                    location: 1
                                ),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    }
                }
            }
        }

        private static func demoCards() -> [ScreenshotShelfCard] {
            (0..<3).map { index in
                ScreenshotShelfCard(
                    captureID: UUID(),
                    historyID: nil,
                    imagePixelSize: CGSize(width: 960, height: 600),
                    displayScale: 2,
                    scaleSourcePixelWidth: 960,
                    thumbnailData: nil,
                    decodedThumbnail: demoThumbnail(index: index),
                    errorMessage: nil,
                    feedbackMessage: nil
                )
            }
        }

        // MARK: - OCR toast

        private static func ocrToastView() -> some View {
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

        private static func actionBarView() -> some View {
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

        private static func shareAppearanceImage() -> NSImage? {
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

        private static func recordingStageImage() -> NSImage? {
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

        // MARK: - Artwork

        private static func demoThumbnail(index: Int) -> CGImage? {
            guard let image = render(DemoThumbnailView(index: index), scale: 1) else { return nil }
            return image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        }

        private static func mockWindowImage() -> CGImage? {
            let width = 760
            let height = 480
            guard
                let context = CGContext(
                    data: nil,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: 0,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                )
            else { return nil }

            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.setFillColor(CGColor(gray: 0.95, alpha: 1))
            context.fill(CGRect(x: 0, y: height - 46, width: width, height: 46))

            let lights: [(CGFloat, CGColor)] = [
                (28, CGColor(red: 0.98, green: 0.37, blue: 0.34, alpha: 1)),
                (52, CGColor(red: 0.98, green: 0.74, blue: 0.25, alpha: 1)),
                (76, CGColor(red: 0.35, green: 0.79, blue: 0.35, alpha: 1)),
            ]
            for (offsetX, color) in lights {
                context.setFillColor(color)
                context.fillEllipse(
                    in: CGRect(x: offsetX, y: CGFloat(height) - 29, width: 12, height: 12)
                )
            }

            context.setFillColor(CGColor(gray: 0.86, alpha: 1))
            context.fill(CGRect(x: 40, y: 300, width: 300, height: 22))
            context.setFillColor(CGColor(gray: 0.92, alpha: 1))
            context.fill(CGRect(x: 40, y: 250, width: 680, height: 14))
            context.fill(CGRect(x: 40, y: 222, width: 560, height: 14))
            context.fill(CGRect(x: 40, y: 120, width: 680, height: 70))

            return context.makeImage()
        }

        // MARK: - Output

        static func hostedImage<V: View>(
            _ view: V,
            size: CGSize,
            background: NSColor = .clear,
            appearance: NSAppearance? = nil,
            settle: TimeInterval = 0
        ) -> NSImage? {
            let host = NSHostingView(rootView: view)
            host.frame = CGRect(origin: .zero, size: size)
            host.wantsLayer = true
            host.layer?.backgroundColor = background.cgColor

            let window = NSWindow(
                contentRect: CGRect(origin: CGPoint(x: -20_000, y: -20_000), size: size),
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            // A vibrancy view resolves its material against the window's appearance, not against
            // SwiftUI's `colorScheme`; without this the dark previews would render the light
            // material and the comparison they exist for would be meaningless.
            if let appearance {
                window.appearance = appearance
            }
            window.isOpaque = background.alphaComponent >= 1
            window.backgroundColor = background
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            if settle > 0 {
                RunLoop.current.run(until: Date().addingTimeInterval(settle))
            }
            host.displayIfNeeded()

            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
                return nil
            }
            host.cacheDisplay(in: host.bounds, to: rep)
            let image = NSImage(size: size)
            image.addRepresentation(rep)
            window.orderOut(nil)
            return image
        }

        private static func render<V: View>(_ view: V, scale: CGFloat = 2) -> NSImage? {
            let renderer = ImageRenderer(content: view)
            renderer.scale = scale
            renderer.isOpaque = false
            return renderer.nsImage
        }

        private static func write(_ image: NSImage?, name: String, to directory: URL) {
            guard let image, let data = pngData(from: image) else { return }
            try? data.write(to: directory.appendingPathComponent(name))
        }

        private static func write(_ image: CGImage?, name: String, to directory: URL) {
            guard let image, let data = pngData(from: image) else { return }
            try? data.write(to: directory.appendingPathComponent(name))
        }

        private static func pngData(from image: NSImage) -> Data? {
            guard let tiff = image.tiffRepresentation,
                let representation = NSBitmapImageRep(data: tiff)
            else { return nil }
            return representation.representation(using: .png, properties: [:])
        }

        private static func pngData(from image: CGImage) -> Data? {
            NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        }

        private static func demoEditorImage() -> CGImage? {
            guard let image = render(DemoEditorView(), scale: 1) else { return nil }
            return image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        }

        private static func nsImage(from image: CGImage) -> NSImage {
            NSImage(cgImage: image, size: CGSize(width: image.width, height: image.height))
        }

        private static func restore(_ value: Any?, forKey key: String) {
            if let value {
                UserDefaults.standard.set(value, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
    }

    /// Offscreen rendering for the quick menu. Kept in an extension so the
    /// exporter's main body stays under the type-length limit.
    extension ShowcaseImageExporter {

        // MARK: - Fog quick menu

        /// Builds the quick menu exactly as it is laid out at runtime, then draws
        /// it over a blurred desktop stand-in.
        ///
        /// The live surface is a private `CABackdropLayer` at the panel root, so
        /// an offscreen render cannot reproduce it. The stand-in is a synthetic
        /// desktop put through a real Gaussian blur plus a radial darkening veil,
        /// which is why the README and the site call the result an illustration
        /// rather than a screenshot. Geometry, icons, focus ring, and the centre
        /// label all come from `FogMenuView` itself, not a redrawn mock.
        private static func quickMenuImage(localeIdentifier: String) -> NSImage? {
            let size = CGSize(width: 660, height: 460)
            let style = FogMenuVisualStyle.standard
            let effects = FogMenuResolvedEffects(
                openDuration: 0,
                closeDuration: 0,
                hoverDuration: 0,
                highlightScale: 1,
                usesTranslucentSurface: true,
                isHighContrast: false,
                settleDelay: 0.05
            )
            let items = FogMenuActionID.defaultOrder.map {
                FogMenuItem(action: $0, isAvailable: true, unavailableReason: nil)
            }
            let model = FogMenuModel(
                items: items,
                style: style,
                effects: effects,
                locale: Locale(identifier: localeIdentifier),
                material: .hudWindow,
                blurRadius: FogMenuPreferences.defaultBlurRadius,
                usesLiveBlur: true
            )
            model.isPresented = true
            // Resting state on purpose: the dimmed state does not survive the
            // offscreen `cacheDisplay` capture (its layer opacity comes back
            // nearly black), and a screenshot that misrepresents the dimming
            // would be worse than one without a highlight. The caption says so.
            model.highlightedIndex = nil

            let veil = Circle()
                .fill(
                    RadialGradient(
                        gradient: Gradient(stops: [
                            .init(color: .black.opacity(0.62), location: 0),
                            .init(color: .black.opacity(0.52), location: 0.74),
                            .init(color: .black.opacity(0.28), location: 0.92),
                            .init(color: .clear, location: 1),
                        ]),
                        center: .center,
                        startRadius: 0,
                        endRadius: style.panelDiameter / 2 + 10
                    )
                )
                .frame(width: (style.panelDiameter + 20) * 1.08, height: (style.panelDiameter + 20) * 1.08)
                .allowsHitTesting(false)

            let view = ZStack {
                if let desktop = blurredDesktopImage(size: size) {
                    Image(nsImage: desktop)
                        .resizable()
                        .frame(width: size.width, height: size.height)
                }

                veil

                FogMenuView(model: model, onSelect: { _ in }, onDismiss: {})
                    .allowsHitTesting(false)
            }
            .frame(width: size.width, height: size.height)

            return hostedImage(
                view,
                size: size,
                background: NSColor(srgbRed: 0.03, green: 0.04, blue: 0.07, alpha: 1),
                settle: 0.3
            )
        }

        /// A synthetic desktop (gradient plus two window cards) passed through
        /// `CIGaussianBlur`. Nothing here reads the screen.
        private static func blurredDesktopImage(size: CGSize) -> NSImage? {
            let base = NSImage(size: size)
            base.lockFocus()

            let gradient = NSGradient(colors: [
                NSColor(srgbRed: 0.13, green: 0.15, blue: 0.26, alpha: 1),
                NSColor(srgbRed: 0.03, green: 0.04, blue: 0.07, alpha: 1),
            ])
            gradient?.draw(in: NSRect(origin: .zero, size: size), angle: -72)

            let windowOne = NSRect(x: 40, y: 226, width: 316, height: 186)
            let windowTwo = NSRect(x: 330, y: 92, width: 292, height: 172)
            for (rect, tint) in [
                (windowOne, NSColor(srgbRed: 0.52, green: 0.58, blue: 0.80, alpha: 0.42)),
                (windowTwo, NSColor(srgbRed: 0.42, green: 0.48, blue: 0.72, alpha: 0.34)),
            ] {
                let path = NSBezierPath(roundedRect: rect, xRadius: 14, yRadius: 14)
                tint.setFill()
                path.fill()

                let titleBar = NSRect(x: rect.minX, y: rect.maxY - 26, width: rect.width, height: 26)
                NSColor(srgbRed: 0.34, green: 0.38, blue: 0.56, alpha: 0.45).setFill()
                NSBezierPath(roundedRect: titleBar, xRadius: 8, yRadius: 8).fill()

                NSColor(srgbRed: 0.26, green: 0.30, blue: 0.46, alpha: 0.42).setFill()
                for line in 0..<5 {
                    let lineY = rect.maxY - 56 - CGFloat(line) * 22
                    NSBezierPath(
                        roundedRect: NSRect(
                            x: rect.minX + 20,
                            y: lineY,
                            width: rect.width - 40 - CGFloat(line % 3) * 34,
                            height: 8
                        ),
                        xRadius: 4,
                        yRadius: 4
                    ).fill()
                }
            }

            base.unlockFocus()

            guard
                let tiff = base.tiffRepresentation,
                let source = CIImage(data: tiff),
                let blur = CIFilter(name: "CIGaussianBlur")
            else { return nil }

            blur.setValue(source, forKey: kCIInputImageKey)
            blur.setValue(16, forKey: kCIInputRadiusKey)

            guard
                let output = blur.outputImage,
                let cgImage = CIContext().createCGImage(output, from: source.extent)
            else { return nil }

            return NSImage(cgImage: cgImage, size: size)
        }
    }

    extension ShowcaseImageExporter {
        /// Demo entry for the library showcase.
        private struct LibrarySeed {
            let app: String
            let title: String
            let mode: String
            let minutesAgo: Double
            let favourite: Bool
            let text: String
        }

        /// Renders the unified library with demo entries in the app's real views.
        private static func libraryImage() -> NSImage? {
            let model = LibraryViewModel()
            model.isLoading = false
            model.isRefreshing = false
            model.section = .all
            model.viewMode = .list
            model.isInspectorPresented = true

            let entries = seedLibrary(model)
            model.screenshots = entries
            if let first = entries.first {
                model.selectedItemID = "shot:\(first.id.uuidString)"
            }

            let capture = CaptureViewModel()
            let size = CGSize(width: 1440, height: 900)
            let content = HStack(alignment: .top, spacing: DS.Space.s10) {
                LibrarySidebar(viewModel: model)
                VStack(spacing: 0) {
                    LibraryHeader(viewModel: model, isWide: true, openInspector: {})
                    Divider().opacity(0.55)
                    LibraryContent(
                        viewModel: model,
                        captureViewModel: capture,
                        isInspectorSheetPresented: false
                    )
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if model.isInspectorPresented, let item = model.selectedItem {
                    LibraryInspector(viewModel: model, item: item, captureViewModel: capture)
                        .frame(width: 300)
                }
            }
            .padding(DS.Space.s12)
            .frame(width: size.width, height: size.height)
            .background(Rectangle().fill(.ultraThinMaterial))

            return hostedImage(
                content,
                size: size,
                background: NSColor.windowBackgroundColor,
                settle: 0.8
            )
        }

        /// Seeds the showcase library and returns the demo entries in display order.
        private static func seedLibrary(_ model: LibraryViewModel) -> [HistoryEntry] {
            let now = Date()
            var entries: [HistoryEntry] = []
            for (index, seed) in librarySeeds.enumerated() {
                guard let thumbnail = demoThumbnail(index: index) else { continue }
                let fileURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("snapglass-showcase-library-\(index).png")
                if let data = pngData(from: thumbnail) {
                    try? data.write(to: fileURL, options: .atomic)
                }
                let entry = HistoryEntry(
                    timestamp: now.addingTimeInterval(-seed.minutesAgo * 60),
                    textContent: seed.text,
                    ocrConfidence: seed.text.isEmpty ? 0 : 0.96,
                    captureMode: seed.mode,
                    sourceAppName: seed.app,
                    sourceWindowTitle: seed.title,
                    imagePath: fileURL,
                    thumbnailPath: fileURL,
                    isFavourite: seed.favourite,
                    isProtected: seed.favourite
                )
                entries.append(entry)
                model.thumbnails["shot:\(entry.id.uuidString)"] = nsImage(from: thumbnail)
            }
            return entries
        }

        /// Demo entries shown in the library screenshot.
        private static var librarySeeds: [LibrarySeed] {
            [
                LibrarySeed(
                    app: "Safari",
                    title: "NewShot — macOS 截图、滚动截图、OCR 与录屏",
                    mode: "window",
                    minutesAgo: 18,
                    favourite: true,
                    text: "NewShot — macOS 截图、滚动截图、OCR 与录屏"
                ),
                LibrarySeed(
                    app: "Xcode",
                    title: "CapturePipeline.swift",
                    mode: "area",
                    minutesAgo: 96,
                    favourite: false,
                    text: ""
                ),
                LibrarySeed(
                    app: "Finder",
                    title: "release",
                    mode: "window",
                    minutesAgo: 245,
                    favourite: false,
                    text: ""
                ),
                LibrarySeed(
                    app: "Figma",
                    title: "官网首页",
                    mode: "area",
                    minutesAgo: 1_560,
                    favourite: false,
                    text: ""
                ),
            ]
        }
    }

#endif
