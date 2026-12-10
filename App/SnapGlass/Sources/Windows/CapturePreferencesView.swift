import CaptureCore
import CoreGraphics
import SharedKit
import SwiftUI

// The preferences page is one long form; its cards share a single @AppStorage surface, so
// splitting the struct would scatter the same keys across files.
struct CapturePreferencesView: View {
    @AppStorage(PreferenceKeys.captureOpenEditor)
    private var openEditor = PreferenceDefaults.captureOpenEditor
    @AppStorage(PreferenceKeys.captureCopyToClipboard)
    private var copyToClipboard = PreferenceDefaults.captureCopyToClipboard
    @AppStorage(PreferenceKeys.captureIncludeCursor)
    private var includeCursor = PreferenceDefaults.captureIncludeCursor
    @AppStorage(PreferenceKeys.captureAutoOCR)
    private var autoOCR = PreferenceDefaults.captureAutoOCR
    @AppStorage(PreferenceKeys.captureCopyOCRText)
    private var copyOCRText = PreferenceDefaults.captureCopyOCRText
    @AppStorage(PreferenceKeys.captureSelectionStyle)
    private var selectionStyle = PreferenceDefaults.captureSelectionStyle
    @AppStorage(PreferenceKeys.captureOverlayMode)
    private var overlayMode = PreferenceDefaults.captureOverlayMode
    @AppStorage(PreferenceKeys.captureHighResolution)
    private var highResolution = PreferenceDefaults.captureHighResolution
    @AppStorage(PreferenceKeys.captureWindowStyling)
    private var windowStyling = PreferenceDefaults.captureWindowStyling
    @AppStorage(PreferenceKeys.captureMockupEnabled)
    private var mockupEnabled = PreferenceDefaults.captureMockupEnabled
    @AppStorage(PreferenceKeys.captureMockupPreset)
    private var mockupPreset = PreferenceDefaults.captureMockupPreset
    @AppStorage(PreferenceKeys.displayCanvasMode)
    private var displayCanvasMode = PreferenceDefaults.displayCanvasMode
    @AppStorage(PreferenceKeys.displayCanvasGap)
    private var displayCanvasGap = PreferenceDefaults.displayCanvasGap
    @AppStorage(PreferenceKeys.displayCanvasAlignment)
    private var displayCanvasAlignment = PreferenceDefaults.displayCanvasAlignment
    @AppStorage(PreferenceKeys.captureImageFormat)
    private var imageFormat = PreferenceDefaults.captureImageFormat
    @AppStorage(PreferenceKeys.captureJPEGQuality)
    private var jpegQuality = PreferenceDefaults.captureJPEGQuality
    @AppStorage(PreferenceKeys.pickerDominantColorCount)
    private var pickerDominantColorCount = PreferenceDefaults.pickerDominantColorCount

    @EnvironmentObject private var router: PreferencesRouter
    @ObservedObject private var expansion = PreferencesExpansionState.shared

    /// The card a search result asked for, outlined until it fades.
    @State private var highlightedCard: String?
    @State private var lastHandledJumpID: UUID?
    @StateObject private var jumpScroll = PreferencesDeferredScroll()

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                PreferencesCardGrid {
                    afterCaptureCard
                        .id(Card.afterCapture)
                        .preferencesSearchHighlight(highlightedCard == Card.afterCapture)

                    selectionCard
                        .id(Card.selection)
                        .preferencesSearchHighlight(highlightedCard == Card.selection)

                    savedFileCard
                        .id(Card.savedFile)
                        .preferencesSearchHighlight(highlightedCard == Card.savedFile)

                    shareReadyCard
                        .id(Card.shareReady)
                        .preferencesSearchHighlight(highlightedCard == Card.shareReady)

                    PreferencesAdvancedSection(
                        title: Advanced.title,
                        isExpanded: expansion.binding(for: Advanced.key)
                    ) {
                        VStack(spacing: PreferencesSpacing.cardGap) {
                            imageCard
                                .id(Card.image)
                                .preferencesSearchHighlight(highlightedCard == Card.image)

                            textEntryCard
                                .id(Card.textEntry)
                                .preferencesSearchHighlight(highlightedCard == Card.textEntry)

                            savedFileQualityCard
                                .id(Card.quality)
                                .preferencesSearchHighlight(highlightedCard == Card.quality)

                            displaysCard
                                .id(Card.displays)
                                .preferencesSearchHighlight(highlightedCard == Card.displays)
                        }
                    }
                }
            }
            .onAppear { applyJumpIfNeeded(proxy: proxy) }
            .onChange(of: router.jumpRequest) { _ in applyJumpIfNeeded(proxy: proxy) }
            .task(id: highlightedCard) {
                guard highlightedCard != nil else { return }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.2)) {
                    highlightedCard = nil
                }
            }
        }
    }

    /// Card titles double as search anchors and as the highlight key.
    private enum Card {
        static let afterCapture = "After Capture"
        static let selection = "Selection"
        static let savedFile = "Saved file"
        static let shareReady = "Share-ready look"
        static let image = "Image"
        static let textEntry = "Text Entry"
        static let quality = "Quality"
        static let displays = "All displays"
    }

    private enum Advanced {
        static var title: LocalizedStringKey { "Image & Output Details" }
        static var key: String {
            PreferencesExpansionState.key(
                section: .capture,
                title: "Image & Output Details"
            )
        }
        /// Every card that only exists once the group is open.
        static let cardTitles: Set<String> = [
            Card.image, Card.textEntry, Card.quality, Card.displays,
        ]
    }

    private func applyJumpIfNeeded(proxy: ScrollViewProxy) {
        guard let request = router.jumpRequest,
            request.section == .capture,
            request.id != lastHandledJumpID
        else { return }

        lastHandledJumpID = request.id
        highlightedCard = request.cardTitle

        if Advanced.cardTitles.contains(request.cardTitle) {
            expansion.setExpanded(true, for: Advanced.key)
        }

        jumpScroll.schedule {
            withAnimation(.easeInOut(duration: 0.25)) {
                proxy.scrollTo(request.cardTitle, anchor: .center)
            }
            router.jumpRequest = nil
        }
    }

    private var afterCaptureCard: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "camera.viewfinder", title: "After Capture")

            PreferencesCardCaption(
                text: """
                    Area captures ask whether to copy or edit when you confirm the selection. \
                    These settings apply to window, fullscreen, and scrolling captures.
                    """
            )

            Toggle("Open annotation editor", isOn: $openEditor)
            Toggle("Copy image to clipboard", isOn: $copyToClipboard)
            Toggle("Run OCR automatically", isOn: $autoOCR)
            Toggle("Replace clipboard with recognized text", isOn: $copyOCRText)
                .disabled(!autoOCR)
                .help("When enabled, recognized text is copied automatically after capture.")
        }
    }

    /// Pointer and selection preview are what the user sees while dragging a
    /// selection, so they sit on the first screen instead of behind Advanced.
    private var selectionCard: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "cursorarrow.rays", title: "Selection")

            Toggle("Include pointer", isOn: $includeCursor)

            Picker("Overlay preview", selection: $overlayMode) {
                Text("Live screen").tag(CaptureOverlayMode.live.rawValue)
                Text("Static snapshot").tag(CaptureOverlayMode.snapshot.rawValue)
            }
            .pickerStyle(.segmented)

            PreferencesCardCaption(
                text: """
                    Static snapshot freezes the screen when selection starts; \
                    selection is canceled if a screen cannot be captured.
                    """
            )
        }
    }

    /// The Return-key choice is a text-editing detail, so it stays behind the
    /// page's advanced group together with the other second-tier rows.
    private var textEntryCard: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "text.cursor", title: "Text Entry")

            TextEntryPreferencesView()
        }
    }

    private var shareReadyCard: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "sparkles", title: "Share-ready look")

            Toggle("Add a background, padding, and shadow", isOn: $mockupEnabled)

            if mockupEnabled, let preset = MockupPreset(rawValue: mockupPreset) {
                MockupPreview(preset: preset)
            }

            // The template only applies while the share look is on, so it stays
            // in the same card and follows its switch instead of a second card.
            Picker("Template", selection: $mockupPreset) {
                ForEach(MockupPreset.allCases, id: \.self) { preset in
                    Text(LocalizedStringKey(preset.localizedKey)).tag(preset.rawValue)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .disabled(!mockupEnabled)

            PreferencesCardCaption(
                text: "Applies to area and fullscreen captures. Window captures keep the rounded-corner float look."
            )
        }
    }

    private var displaysCard: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "display.2", title: "All displays")

            Picker("Layout", selection: $displayCanvasMode) {
                Text("Horizontal").tag(DisplayCanvasMode.compactHorizontal.rawValue)
                Text("Vertical").tag(DisplayCanvasMode.compactVertical.rawValue)
                Text("Physical arrangement").tag(DisplayCanvasMode.physical.rawValue)
            }
            .pickerStyle(.segmented)

            VStack(alignment: .leading) {
                LabeledContent("Gap") {
                    Text("\(Int(displayCanvasGap)) pt")
                        .monospacedDigit()
                }
                Slider(value: $displayCanvasGap, in: 0...64, step: 1)
            }
            .disabled(displayCanvasMode == DisplayCanvasMode.physical.rawValue)

            Picker("Canvas alignment", selection: $displayCanvasAlignment) {
                Text("Start").tag(DisplayCanvasAlignment.start.rawValue)
                Text("Center").tag(DisplayCanvasAlignment.center.rawValue)
                Text("End").tag(DisplayCanvasAlignment.end.rawValue)
            }
            .pickerStyle(.segmented)
            .disabled(displayCanvasMode == DisplayCanvasMode.physical.rawValue)

            PreferencesCardCaption(
                text: "Use the menu bar All Displays Capture to apply this layout."
            )
        }
    }

    /// Corner and scaling details; the pointer and the selection preview moved
    /// to Selection on the first screen.
    private var imageCard: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "photo", title: "Image")

            Toggle("Native Retina resolution", isOn: $highResolution)
            Toggle("Add rounded corners and shadow", isOn: $windowStyling)

            Picker("Selection style", selection: $selectionStyle) {
                Text("Rectangle").tag(CaptureSelectionStyle.rectangle.rawValue)
                Text("Freeform").tag(CaptureSelectionStyle.freeform.rawValue)
            }
            .pickerStyle(.segmented)
        }
    }

    private var savedFileCard: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "doc", title: "Saved file")

            Picker("Saved image format", selection: $imageFormat) {
                Text("PNG (lossless)").tag(ImageFileFormat.png.rawValue)
                Text("JPEG (smaller)").tag(ImageFileFormat.jpeg.rawValue)
            }
            .pickerStyle(.menu)

            PreferencesCardCaption(text: "Freeform captures always use PNG to preserve transparency.")
        }
    }

    /// The color count and the JPEG slider only matter for some formats, so they
    /// sit behind the advanced group instead of stretching the first screen.
    private var savedFileQualityCard: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "slider.horizontal.3", title: "Quality")

            Picker("Number of dominant colors", selection: $pickerDominantColorCount) {
                ForEach(3...6, id: \.self) { count in
                    Text("\(count)").tag(count)
                }
            }
            .pickerStyle(.menu)

            if imageFormat == ImageFileFormat.jpeg.rawValue {
                VStack(alignment: .leading) {
                    LabeledContent("JPEG quality") {
                        Text(jpegQuality, format: .percent.precision(.fractionLength(0)))
                            .monospacedDigit()
                    }
                    Slider(value: $jpegQuality, in: 0.5...1, step: 0.05)
                }
            }
        }
    }
}

private struct MockupPreview: View {
    let preset: MockupPreset

    var body: some View {
        if let image = Self.render(preset) {
            Image(decorative: image, scale: 1)
                .resizable()
                .scaledToFit()
                .frame(maxHeight: 120)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityLabel(Text("Preview of the selected template"))
        }
    }

    private static func render(_ preset: MockupPreset) -> CGImage? {
        guard let sample = sampleImage() else { return nil }
        return MockupRenderer.render(sample, style: preset.style)
    }

    private static func sampleImage() -> CGImage? {
        let width = 360
        let height = 220
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else { return nil }

        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(gray: 0.95, alpha: 1))
        context.fill(CGRect(x: 0, y: height - 34, width: width, height: 34))

        let lights: [(CGFloat, CGColor)] = [
            (22, CGColor(red: 0.98, green: 0.37, blue: 0.34, alpha: 1)),
            (40, CGColor(red: 0.98, green: 0.74, blue: 0.25, alpha: 1)),
            (58, CGColor(red: 0.35, green: 0.79, blue: 0.35, alpha: 1)),
        ]
        for (offset, color) in lights {
            context.setFillColor(color)
            context.fillEllipse(
                in: CGRect(
                    x: offset,
                    y: CGFloat(height) - 24,
                    width: 9,
                    height: 9
                ))
        }

        context.setFillColor(CGColor(gray: 0.88, alpha: 1))
        context.fill(CGRect(x: 28, y: 122, width: 210, height: 14))
        context.setFillColor(CGColor(gray: 0.94, alpha: 1))
        context.fill(CGRect(x: 28, y: 96, width: 300, height: 10))
        context.fill(CGRect(x: 28, y: 76, width: 252, height: 10))
        context.setFillColor(CGColor(red: 0.24, green: 0.48, blue: 0.86, alpha: 1))
        context.fill(CGRect(x: 28, y: 42, width: 72, height: 18))
        return context.makeImage()
    }
}
