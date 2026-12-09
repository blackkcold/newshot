import CaptureCore
import CoreGraphics
import SharedKit
import SwiftUI

// The preferences page is one long form; its cards share a single @AppStorage surface, so
// splitting the struct would scatter the same keys across files. The shelf Appearance card is
// the only large block and is deliberately kept next to the other shelf cards.
// swiftlint:disable:next type_body_length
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
    @AppStorage(PreferenceKeys.screenshotShelfEnabled)
    private var screenshotShelfEnabled = PreferenceDefaults.screenshotShelfEnabled
    @AppStorage(PreferenceKeys.screenshotShelfCount)
    private var screenshotShelfCount = PreferenceDefaults.screenshotShelfCount
    @AppStorage(PreferenceKeys.screenshotShelfCardHeight)
    private var screenshotShelfCardHeight = PreferenceDefaults.screenshotShelfCardHeight
    @AppStorage(PreferenceKeys.screenshotShelfImageOpacity)
    private var screenshotShelfImageOpacity = PreferenceDefaults.screenshotShelfImageOpacity
    @AppStorage(PreferenceKeys.screenshotShelfAnchor)
    private var screenshotShelfAnchorRaw = PreferenceDefaults.screenshotShelfAnchor
    @AppStorage(PreferenceKeys.screenshotShelfCollapseToRail)
    private var screenshotShelfCollapseToRail = PreferenceDefaults.screenshotShelfCollapseToRail
    @AppStorage(PreferenceKeys.screenshotShelfShowsCountBadge)
    private var screenshotShelfShowsCountBadge = PreferenceDefaults.screenshotShelfShowsCountBadge
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(PreferenceKeys.screenshotShelfIdleAppearance)
    private var screenshotShelfIdleAppearanceRaw = PreferenceDefaults.screenshotShelfIdleAppearance
    @AppStorage(PreferenceKeys.screenshotShelfShadow)
    private var screenshotShelfShadow = PreferenceDefaults.screenshotShelfShadow
    @AppStorage(PreferenceKeys.screenshotShelfBlurRadius)
    private var screenshotShelfBlurRadius = PreferenceDefaults.screenshotShelfBlurRadius
    @AppStorage(PreferenceKeys.screenshotShelfShadowStrength)
    private var screenshotShelfShadowStrength = PreferenceDefaults.screenshotShelfShadowStrength
    @AppStorage(PreferenceKeys.screenshotShelfMaterial)
    private var screenshotShelfMaterialRaw = PreferenceDefaults.screenshotShelfMaterial
    @AppStorage(PreferenceKeys.screenshotShelfSurfaceStyle)
    private var screenshotShelfSurfaceStyleRaw = PreferenceDefaults.screenshotShelfSurfaceStyle
    @AppStorage(PreferenceKeys.screenshotShelfGlassEngine)
    private var screenshotShelfGlassEngineRaw = PreferenceDefaults.screenshotShelfGlassEngine

    /// Preview-only state: the settings page opens on the idle tongue, and the user can inspect
    /// the expanded silhouette without changing any shelf preference.
    @State private var shelfPreviewExpanded = false

    private var screenshotShelfAnchor: Binding<ScreenshotShelfAnchor> {
        Binding(
            get: { ScreenshotShelfAnchor(rawValue: screenshotShelfAnchorRaw) ?? .top },
            set: { screenshotShelfAnchorRaw = $0.rawValue }
        )
    }

    private var screenshotShelfIdleAppearance: Binding<ScreenshotShelfIdleAppearance> {
        Binding(
            get: { ScreenshotShelfIdleAppearance(rawValue: screenshotShelfIdleAppearanceRaw) ?? .rail },
            set: { screenshotShelfIdleAppearanceRaw = $0.rawValue }
        )
    }

    private var screenshotShelfMaterial: Binding<ScreenshotShelfMaterial> {
        Binding(
            get: { ScreenshotShelfMaterial(rawValue: screenshotShelfMaterialRaw) ?? .auto },
            set: { screenshotShelfMaterialRaw = $0.rawValue }
        )
    }

    private var screenshotShelfSurfaceStyle: Binding<ScreenshotShelfSurfaceStyle> {
        Binding(
            // `.liquidGlass` is a legacy raw value now served by the glass engine. Show it as
            // Glass so the picker always has a selected tag; writing Glass keeps the raw value
            // stable until the user actually changes the surface.
            get: {
                let style = ScreenshotShelfPreferences.surfaceStyle(in: .standard)
                return style == .liquidGlass ? .glass : style
            },
            set: { screenshotShelfSurfaceStyleRaw = $0.rawValue }
        )
    }

    private var screenshotShelfGlassEngine: Binding<ScreenshotShelfGlassEngine> {
        Binding(
            get: {
                ScreenshotShelfGlassEngine(rawValue: screenshotShelfGlassEngineRaw) ?? .auto
            },
            set: { screenshotShelfGlassEngineRaw = $0.rawValue }
        )
    }

    /// The plan the preview and the engine status read.
    ///
    /// It deliberately uses the stored style instead of the picker's display value: a legacy
    /// Liquid Glass preference keeps its system engine until the user changes the surface.
    private var previewSurfacePlan: ScreenshotShelfSurfacePlan {
        let style = ScreenshotShelfPreferences.surfaceStyle(in: .standard)
        let shadow = ScreenshotShelfShadow.resolve(
            surfaceStyle: style,
            shadowEnabled: screenshotShelfShadow,
            mode: shelfPreviewExpanded ? .expanded : .collapsed,
            strength: screenshotShelfShadowStrength
        )
        return ScreenshotShelfSurfacePlan.make(
            style: style,
            material: screenshotShelfMaterial.wrappedValue,
            blurRadius: CGFloat(screenshotShelfBlurRadius),
            shadow: shadow,
            requestedEngine: screenshotShelfGlassEngine.wrappedValue
        )
    }

    @ViewBuilder
    private var glassEngineStatus: some View {
        if previewSurfacePlan.engine == .system {
            PreferencesCardCaption(
                text: "Current: system Liquid Glass. Adjusting Frost switches to the custom glass."
            )
        } else if ScreenshotShelfSurfacePlan.systemGlassAvailable {
            PreferencesCardCaption(
                text: "Current: custom glass. Material, Frost, and shadow are adjustable."
            )
        } else {
            PreferencesCardCaption(
                text: "Current: custom glass. System Liquid Glass requires macOS 26."
            )
        }
    }

    /// Whether the shelf draws the tongue/glass surface. A side-attached shelf always does.
    private var usesTongueSurface: Bool {
        ScreenshotShelfSettingsPolicy.usesTongueSurface(
            anchor: screenshotShelfAnchor.wrappedValue,
            idleAppearance: screenshotShelfIdleAppearance.wrappedValue
        )
    }

    /// The rail idle appearance has no glass, so the appearance controls have nothing to apply
    /// to until the tongue is selected.
    private var usesRailIdleAppearance: Bool {
        !usesTongueSurface
    }

    var body: some View {
        ScrollView {
            PreferencesCardGrid {
                afterCaptureCard
                shelfBehaviorCard
                shelfPositionCard
                savedFileCard
                shareReadyCard

                PreferencesAdvancedSection(count: advancedControlCount) {
                    VStack(spacing: PreferencesSpacing.cardGap) {
                        shelfAppearanceCard
                        imageCard
                        textEntryCard
                        savedFileQualityCard
                        shareTemplateCard
                        displaysCard
                    }
                }
            }
        }
    }

    /// Shelf appearance (9), image (5), the text-entry key (1), saved-file
    /// quality (2), the share template (1), and all displays (3).
    private var advancedControlCount: Int { 19 }

    /// The shelf's on/off switches stay on the first screen; the look of the
    /// shelf is a second-tier choice and lives in the Advanced section.
    private var shelfBehaviorCard: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "rectangle.stack", title: "Screenshot Shelf")

            Toggle("Enable screenshot shelf", isOn: $screenshotShelfEnabled)

            Stepper(
                "Number of screenshots: \(screenshotShelfCount)",
                value: $screenshotShelfCount,
                in: 1...6
            )
            .disabled(!screenshotShelfEnabled)

            VStack(alignment: .leading, spacing: DS.Space.s8) {
                Toggle("Collapse to rail when idle", isOn: $screenshotShelfCollapseToRail)
                    .disabled(!screenshotShelfEnabled)

                if screenshotShelfCollapseToRail {
                    Toggle("Show count when collapsed", isOn: $screenshotShelfShowsCountBadge)
                        .disabled(!screenshotShelfEnabled)
                        .padding(.leading, DS.Space.s16)
                        .transition(.opacity)
                }
            }
            .animation(
                reduceMotion ? nil : .easeInOut(duration: DS.Motion.fast),
                value: screenshotShelfCollapseToRail
            )

            PreferencesCardCaption(
                text: "The rail stays visible; rest the pointer on it for a moment to expand the shelf."
            )
            PreferencesCardCaption(
                text: "When off, the shelf stays open and hides when you click outside it."
            )
        }
    }

    private var shelfPositionCard: some View {
        PreferencesCard {
            PreferencesCardHeader(
                systemImage: "arrow.up.and.down.and.arrow.left.and.right",
                title: "Position"
            )

            ShelfPositionPicker(
                selection: screenshotShelfAnchor,
                appearance: screenshotShelfIdleAppearance
            )
            .disabled(!screenshotShelfEnabled)

            PreferencesCardCaption(text: "The side positions always use the tongue shape.")
        }
    }

    private var shelfAppearanceCard: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "paintbrush", title: "Appearance")

            PreferencesPreviewCard(
                controls: {
                    VStack(alignment: .leading, spacing: PreferencesSpacing.rowGap) {
                        VStack(alignment: .leading) {
                            LabeledContent("Card height") {
                                Text(screenshotShelfCardHeight, format: .number.precision(.fractionLength(0)))
                                    .monospacedDigit()
                            }
                            Slider(value: $screenshotShelfCardHeight, in: 64...160, step: 4)
                        }
                        .disabled(!screenshotShelfEnabled)

                        VStack(alignment: .leading) {
                            LabeledContent("Image opacity") {
                                Text(screenshotShelfImageOpacity, format: .percent.precision(.fractionLength(0)))
                                    .monospacedDigit()
                            }
                            Slider(value: $screenshotShelfImageOpacity, in: 0.2...1, step: 0.05)
                        }
                        .disabled(!screenshotShelfEnabled)

                        Picker("Idle appearance", selection: screenshotShelfIdleAppearance) {
                            ForEach(ScreenshotShelfIdleAppearance.allCases, id: \.self) { appearance in
                                Text(LocalizedStringKey(appearance.localizationKey)).tag(appearance)
                            }
                        }
                        .pickerStyle(.segmented)
                        .disabled(!screenshotShelfEnabled || screenshotShelfAnchor.wrappedValue.isVertical)

                        if ScreenshotShelfSettingsPolicy.showsMaterial(
                            style: screenshotShelfSurfaceStyle.wrappedValue,
                            usesTongueSurface: usesTongueSurface
                        ) {
                            Picker("Shelf material", selection: screenshotShelfMaterial) {
                                ForEach(ScreenshotShelfMaterial.allCases, id: \.self) { material in
                                    Text(LocalizedStringKey(material.localizationKey)).tag(material)
                                }
                            }
                            .pickerStyle(.segmented)
                            .disabled(
                                !ScreenshotShelfSettingsPolicy.isMaterialEnabled(
                                    shelfEnabled: screenshotShelfEnabled,
                                    style: screenshotShelfSurfaceStyle.wrappedValue,
                                    usesTongueSurface: usesTongueSurface
                                )
                            )
                        }

                        Picker("Surface", selection: screenshotShelfSurfaceStyle) {
                            ForEach(ScreenshotShelfSurfaceStyle.selectableCases, id: \.self) { style in
                                Text(LocalizedStringKey(style.localizationKey)).tag(style)
                            }
                        }
                        .pickerStyle(.segmented)
                        .disabled(
                            !ScreenshotShelfSettingsPolicy.isSurfaceEnabled(
                                shelfEnabled: screenshotShelfEnabled,
                                usesTongueSurface: usesTongueSurface
                            )
                        )

                        if ScreenshotShelfSettingsPolicy.showsMaterial(
                            style: screenshotShelfSurfaceStyle.wrappedValue,
                            usesTongueSurface: usesTongueSurface
                        ) {
                            Picker("Glass engine", selection: screenshotShelfGlassEngine) {
                                ForEach(ScreenshotShelfGlassEngine.allCases, id: \.self) { engine in
                                    Text(LocalizedStringKey(engine.localizationKey)).tag(engine)
                                }
                            }
                            .pickerStyle(.segmented)
                            .disabled(!screenshotShelfEnabled)

                            glassEngineStatus
                        }

                        if ScreenshotShelfSettingsPolicy.showsShadow(
                            style: screenshotShelfSurfaceStyle.wrappedValue,
                            usesTongueSurface: usesTongueSurface
                        ) {
                            Toggle("Shelf shadow", isOn: $screenshotShelfShadow)
                                .disabled(
                                    !ScreenshotShelfSettingsPolicy.isShadowEnabled(
                                        shelfEnabled: screenshotShelfEnabled,
                                        style: screenshotShelfSurfaceStyle.wrappedValue,
                                        usesTongueSurface: usesTongueSurface
                                    )
                                )
                        }

                        if ScreenshotShelfSettingsPolicy.showsFrost(
                            style: screenshotShelfSurfaceStyle.wrappedValue,
                            material: screenshotShelfMaterial.wrappedValue,
                            usesTongueSurface: usesTongueSurface
                        ) {
                            VStack(alignment: .leading) {
                                LabeledContent("Frost") {
                                    Text(
                                        screenshotShelfBlurRadius,
                                        format: .number.precision(.fractionLength(0))
                                    )
                                    .monospacedDigit()
                                }
                                Slider(value: $screenshotShelfBlurRadius, in: 0...32, step: 1)
                            }
                            .disabled(
                                !ScreenshotShelfSettingsPolicy.isFrostEnabled(
                                    shelfEnabled: screenshotShelfEnabled,
                                    style: screenshotShelfSurfaceStyle.wrappedValue,
                                    material: screenshotShelfMaterial.wrappedValue,
                                    usesTongueSurface: usesTongueSurface
                                )
                            )
                        }

                        if ScreenshotShelfSettingsPolicy.showsShadowStrength(
                            style: screenshotShelfSurfaceStyle.wrappedValue,
                            shadowEnabled: screenshotShelfShadow,
                            usesTongueSurface: usesTongueSurface
                        ) {
                            VStack(alignment: .leading) {
                                LabeledContent("Shadow strength") {
                                    Text(
                                        screenshotShelfShadowStrength,
                                        format: .percent.precision(.fractionLength(0))
                                    )
                                    .monospacedDigit()
                                }
                                Slider(value: $screenshotShelfShadowStrength, in: 0...1, step: 0.05)
                            }
                            .disabled(
                                !ScreenshotShelfSettingsPolicy.isShadowStrengthEnabled(
                                    shelfEnabled: screenshotShelfEnabled,
                                    style: screenshotShelfSurfaceStyle.wrappedValue,
                                    shadowEnabled: screenshotShelfShadow,
                                    usesTongueSurface: usesTongueSurface
                                )
                            )
                        }
                    }
                },
                preview: {
                    VStack(spacing: 6) {
                        ShelfLivePreview(
                            idleAppearance: screenshotShelfIdleAppearance.wrappedValue,
                            material: screenshotShelfMaterial.wrappedValue,
                            engine: previewSurfacePlan.engine,
                            blurRadius: screenshotShelfBlurRadius,
                            shadow: previewSurfacePlan.shadow,
                            cardHeight: screenshotShelfCardHeight,
                            imageOpacity: screenshotShelfImageOpacity,
                            isExpanded: $shelfPreviewExpanded
                        )

                        Picker("Preview", selection: $shelfPreviewExpanded) {
                            Text("Idle").tag(false)
                            Text("Expanded").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .controlSize(.small)
                    }
                }
            )

            if usesRailIdleAppearance {
                PreferencesCardCaption(
                    text: "Surface, material, frost, and shadow apply to the tongue appearance."
                )
            } else if screenshotShelfSurfaceStyle.wrappedValue == .menuBar {
                PreferencesCardCaption(
                    text: "Menu Bar blurs only the wallpaper; windows behind the shelf are ignored."
                )
                PreferencesCardCaption(text: "Menu Bar requires Screen Recording.")
                PreferencesCardCaption(text: "Menu Bar uses a fixed blur and no shadow.")
            } else if screenshotShelfSurfaceStyle.wrappedValue == .liquidGlass {
                PreferencesCardCaption(
                    text: "Liquid Glass uses the system's material; frost and shadow do not apply."
                )
                PreferencesCardCaption(text: "Liquid Glass requires macOS 26.")
                PreferencesCardCaption(
                    text: "Liquid Glass uses its rim and edge highlight instead of a drop shadow."
                )
            } else {
                PreferencesCardCaption(
                    text: screenshotShelfMaterial.wrappedValue == .solid
                        ? "Solid uses the system HUD material."
                        : "Frost controls how much the glass blurs the desktop."
                )
            }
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

    /// The Return-key choice is a text-editing detail, so it moved off the first
    /// screen together with the other second-tier rows.
    private var textEntryCard: some View {
        PreferencesCard {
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

            PreferencesCardCaption(
                text: "Applies to area and fullscreen captures. Window captures keep the rounded-corner float look."
            )
        }
    }

    private var shareTemplateCard: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "square.on.square", title: "Template")

            Picker("Template", selection: $mockupPreset) {
                ForEach(MockupPreset.allCases, id: \.self) { preset in
                    Text(LocalizedStringKey(preset.localizedKey)).tag(preset.rawValue)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .disabled(!mockupEnabled)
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

    private var imageCard: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "photo", title: "Image")

            Toggle("Include pointer", isOn: $includeCursor)
            Toggle("Native Retina resolution", isOn: $highResolution)
            Toggle("Add rounded corners and shadow", isOn: $windowStyling)

            Picker("Selection style", selection: $selectionStyle) {
                Text("Rectangle").tag(CaptureSelectionStyle.rectangle.rawValue)
                Text("Freeform").tag(CaptureSelectionStyle.freeform.rawValue)
            }
            .pickerStyle(.segmented)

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
    /// sit behind Advanced instead of stretching the first screen.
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
