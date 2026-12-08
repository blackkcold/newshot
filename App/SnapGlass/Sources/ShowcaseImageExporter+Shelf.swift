#if DEBUG
    import AppKit
    import CaptureCore
    import SharedKit
    import SurfaceKit
    import SwiftUI

    extension ShowcaseImageExporter {
        // MARK: - Shelf

        static func shelfView(
            cards: [ScreenshotShelfCard],
            layout: ScreenshotShelfLayout,
            configure: (ScreenshotShelfViewModel) -> Void
        ) -> some View {
            let model = ScreenshotShelfViewModel(layout: layout)
            configure(model)
            return ScreenshotShelfView(model: model)
        }

        static func dragComposite(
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

        static func shelfLayout(cards: [ScreenshotShelfCard]) -> ScreenshotShelfLayout {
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
                showsCountBadge: PreferenceDefaults.screenshotShelfShowsCountBadge,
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
        static func writeShelfSurfaceVariants(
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
        static func writeShelfMaterialVariants(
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
        static func writeShelfThinVariants(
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
    }

#endif
