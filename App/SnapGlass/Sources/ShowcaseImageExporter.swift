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

        // MARK: - Demo cards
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

        // MARK: - Artwork

        static func demoThumbnail(index: Int) -> CGImage? {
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

        static func write(_ image: NSImage?, name: String, to directory: URL) {
            guard let image, let data = pngData(from: image) else { return }
            try? data.write(to: directory.appendingPathComponent(name))
        }

        static func write(_ image: CGImage?, name: String, to directory: URL) {
            guard let image, let data = pngData(from: image) else { return }
            try? data.write(to: directory.appendingPathComponent(name))
        }

        private static func pngData(from image: NSImage) -> Data? {
            guard let tiff = image.tiffRepresentation,
                let representation = NSBitmapImageRep(data: tiff)
            else { return nil }
            return representation.representation(using: .png, properties: [:])
        }

        static func pngData(from image: CGImage) -> Data? {
            NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        }

        static func demoEditorImage() -> CGImage? {
            guard let image = render(DemoEditorView(), scale: 1) else { return nil }
            return image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        }

        static func nsImage(from image: CGImage) -> NSImage {
            NSImage(cgImage: image, size: CGSize(width: image.width, height: image.height))
        }

        static func restore(_ value: Any?, forKey key: String) {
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

#endif
