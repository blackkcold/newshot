import CaptureCore
import SharedKit
import SwiftUI

// The shelf page is one form with a single @AppStorage surface per control; the
// appearance card is the only large block, so splitting the struct would scatter
// the same keys across files.
struct ShelfPreferencesView: View {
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

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var router: PreferencesRouter
    /// Whether the one-time shelf explanation has been dismissed.
    @AppStorage(PreferenceKeys.preferencesShelfIntroSeen)
    private var hasSeenShelfIntro = PreferenceDefaults.preferencesShelfIntroSeen

    /// Preview-only state: the settings page opens on the idle tongue, and the user can inspect
    /// the expanded silhouette without changing any shelf preference.
    @State private var shelfPreviewExpanded = false
    /// The card a search result asked for, outlined until it fades.
    @State private var highlightedCard: String?
    @State private var lastHandledJumpID: UUID?
    @StateObject private var jumpScroll = PreferencesDeferredScroll()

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
            // Read the raw value here, in the body: `ScreenshotShelfPreferences.surfaceStyle`
            // goes to UserDefaults directly, so routing the getter through it left the page
            // without an @AppStorage dependency and a Surface change never re-ran `body`.
            // `.liquidGlass` and unknown values show as Glass; the raw value is left untouched.
            get: {
                ScreenshotShelfSurfaceStyle.displayStyle(forRawValue: screenshotShelfSurfaceStyleRaw)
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
    /// It reads the same binding the picker uses, so a Surface change updates the preview in the
    /// same pass as the rows below it. `resolveEngine` treats `.glass` and the legacy
    /// `.liquidGlass` alike, so the picker's display mapping cannot change the resolved engine.
    private var previewSurfacePlan: ScreenshotShelfSurfacePlan {
        let style = screenshotShelfSurfaceStyle.wrappedValue
        // The rail has no glass, so a stored Menu Bar style must not strip its preview shadow:
        // the live rail never reads that style's shadow either.
        let shadowStyle: ScreenshotShelfSurfaceStyle =
            screenshotShelfIdleAppearance.wrappedValue == .rail ? .glass : style
        let shadow = ScreenshotShelfShadow.resolve(
            surfaceStyle: shadowStyle,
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
        ScrollViewReader { proxy in
            ScrollView {
                PreferencesCardGrid {
                    shelfBehaviorCard
                        .id(Card.behavior)
                        .preferencesSearchHighlight(highlightedCard == Card.behavior)

                    shelfPositionCard
                        .id(Card.position)
                        .preferencesSearchHighlight(highlightedCard == Card.position)

                    shelfAppearanceCard
                        .id(Card.appearance)
                        .preferencesSearchHighlight(highlightedCard == Card.appearance)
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
        static let behavior = "Screenshot Shelf"
        static let position = "Position"
        static let appearance = "Appearance"
    }

    private func applyJumpIfNeeded(proxy: ScrollViewProxy) {
        guard let request = router.jumpRequest,
            request.section == .shelf,
            request.id != lastHandledJumpID
        else { return }

        lastHandledJumpID = request.id
        highlightedCard = request.cardTitle
        jumpScroll.schedule {
            withAnimation(.easeInOut(duration: 0.25)) {
                proxy.scrollTo(request.cardTitle, anchor: .center)
            }
            router.jumpRequest = nil
        }
    }

    /// The shelf's on/off switches stay on the first screen; the look of the
    /// shelf follows them on the same page.
    private var shelfBehaviorCard: some View {
        PreferencesCard {
            PreferencesCardHeader(systemImage: "rectangle.stack", title: "Screenshot Shelf")

            Toggle("Enable screenshot shelf", isOn: $screenshotShelfEnabled)

            if screenshotShelfEnabled, !hasSeenShelfIntro {
                FeatureIntroCard(
                    title: "How the screenshot shelf works",
                    message: LocalizedStringKey(
                        "After a capture the screenshot lands in the shelf. Drag it into any "
                            + "app, or click it to edit."
                    ),
                    content: {
                        CaptureFlowDiagram(width: 300)
                    },
                    onDismiss: { hasSeenShelfIntro = true }
                )
            }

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
                        .background {
                            // Keep the picker still while the rows it reveals change the card's
                            // height; the AppKit anchor measures this view, not the page.
                            PreferencesScrollAnchor(token: screenshotShelfSurfaceStyleRaw)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }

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
            } else {
                PreferencesCardCaption(
                    text: "The glass preview is approximate; the live shelf samples the desktop behind it."
                )
                PreferencesCardCaption(
                    text: screenshotShelfMaterial.wrappedValue == .solid
                        ? "Solid uses the system HUD material."
                        : "Frost controls how much the glass blurs the desktop."
                )
            }
        }
    }
}
