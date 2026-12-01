#if DEBUG
    import AppKit
    import SharedKit
    import SwiftUI
    import UniformTypeIdentifiers

    /// Opens the developer-only fog menu preview.
    ///
    /// The preview hosts the real `FogMenuView` on a synthetic background so visual
    /// tokens can be tuned without a live desktop, permissions, or any screen
    /// capture. It is compiled only into Debug builds.
    @MainActor
    enum FogMenuPreviewPresenter {
        private static var panel: NSPanel?
        private static var windowDelegate: FogMenuPreviewWindowDelegate?

        /// Shows the single preview window, creating it on first use.
        static func show() {
            if let panel {
                panel.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
                return
            }

            let hosting = NSHostingView(rootView: FogMenuPreviewView())
            let window = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 1060, height: 720),
                styleMask: [.titled, .closable, .resizable],
                backing: .buffered,
                defer: false
            )
            window.title = AppLocalization.string("Quick Menu Preview")
            window.contentView = hosting
            window.isReleasedWhenClosed = false
            window.minSize = NSSize(width: 900, height: 620)

            let delegate = FogMenuPreviewWindowDelegate()
            window.delegate = delegate
            window.center()

            self.windowDelegate = delegate
            self.panel = window
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }

        /// Clears the retained window after the user closes it.
        fileprivate static func didClose() {
            panel = nil
            windowDelegate = nil
        }
    }

    /// Window delegate that releases the preview window reference on close.
    @MainActor
    private final class FogMenuPreviewWindowDelegate: NSObject, NSWindowDelegate {
        func windowWillClose(_ notification: Notification) {
            FogMenuPreviewPresenter.didClose()
        }
    }

    /// Synthetic stand-in for the panel's root-level material.
    ///
    /// The product draws its blur at the panel root, outside the SwiftUI tree
    /// the preview can render, so `FogMenuView` no longer carries a background.
    /// Without this layer the preview would show bare icons over the synthetic
    /// desktop and silently stop representing the real contrast.
    private struct FogMenuPreviewSurface: View {
        /// Style supplying the diameter and fade geometry.
        let style: FogMenuVisualStyle
        /// Material being previewed; only used to approximate its darkness.
        let material: FogMenuMaterial
        /// Whether the translucent material or the opaque fallback is in use.
        let isTranslucent: Bool

        var body: some View {
            let fade = FogMenuFadeGeometry.resolved(
                fadeStart: style.surfaceFadeStart,
                fadeEnd: style.surfaceFadeEnd
            )
            Group {
                if isTranslucent {
                    Rectangle()
                        .fill(.ultraThinMaterial)
                        .overlay(Color.black.opacity(material == .hudWindow ? 0.18 : 0.02))
                } else {
                    Rectangle()
                        .fill(Color(nsColor: .windowBackgroundColor))
                }
            }
            .frame(width: style.panelDiameter, height: style.panelDiameter)
            .mask(
                RadialGradient(
                    gradient: Gradient(stops: [
                        .init(color: .black, location: 0),
                        .init(
                            color: .black,
                            location: FogMenuFadeGeometry.startLocation(fade: fade)
                        ),
                        .init(color: .clear, location: 1),
                    ]),
                    center: .center,
                    startRadius: 0,
                    endRadius: FogMenuFadeGeometry.endRadius(
                        diameter: style.panelDiameter,
                        fade: fade
                    )
                )
            )
            .allowsHitTesting(false)
        }
    }

    /// Debug-only inspector around the real menu view.
    struct FogMenuPreviewView: View {
        /// Editable copy of the product style, starting at the user's preset.
        @State private var style = FogMenuVisualStyle.standard
            .scaled(by: FogMenuPreferences.size().scale)
        /// Visible action count, 4...8.
        @State private var itemCount = PreferenceDefaults.fogMenuItemCount
        /// Simulated reduced-motion preference.
        @State private var reduceMotion = false
        /// Simulated reduced-transparency preference.
        @State private var reduceTransparency = false
        /// Surface material candidate, starting from the persisted choice.
        @State private var material = FogMenuPreferences.material()
        /// Locale used to render in-view literals.
        @State private var language: AppLanguage = .english
        /// Action forced to look unavailable, or `nil`.
        @State private var unavailableAction: FogMenuActionID?
        /// Last diagnostics/export status, shown under the buttons.
        @State private var statusText: String?

        var body: some View {
            HStack(spacing: 0) {
                stage
                Divider()
                inspector
                    .frame(width: 340)
            }
        }

        // MARK: - Stage

        /// Synthetic desktop plus the real menu view, centered.
        private var stage: some View {
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.12, green: 0.15, blue: 0.24),
                        Color(red: 0.30, green: 0.20, blue: 0.32),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                RoundedRectangle(cornerRadius: 18)
                    .fill(Color.white.opacity(0.10))
                    .frame(width: 280, height: 160)
                    .offset(x: -190, y: -200)

                RoundedRectangle(cornerRadius: 14)
                    .fill(Color.accentColor.opacity(0.28))
                    .frame(width: 320, height: 110)
                    .offset(x: 200, y: 220)

                FogMenuPreviewSurface(
                    style: previewStyle,
                    material: material,
                    isTranslucent: previewEffects.usesTranslucentSurface
                )

                FogMenuView(model: previewModel, onSelect: { _ in }, onDismiss: {})
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
        }

        // MARK: - Inspector

        /// Right-hand controls bound to the style copy and simulations.
        private var inspector: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Quick Menu Preview")
                        .font(.headline)

                    Stepper(
                        "\(itemCount)",
                        value: $itemCount,
                        in: FogMenuConfiguration.minimumItemCount...FogMenuConfiguration.maximumItemCount
                    )

                    sliderRow("Diameter", value: $style.panelDiameter, in: 300...560)
                    sliderRow("Ring radius", value: $style.ringRadius, in: 80...200)
                    sliderRow("Fade start", value: $style.surfaceFadeStart, in: 0.4...0.98)
                    sliderRow("Fade end", value: $style.surfaceFadeEnd, in: 0.7...1.0)
                    sliderRow("Dead zone", value: $style.deadZoneRadius, in: 30...110)
                    sliderRow("Rest opacity", value: cgFloat($style.restOpacity), in: 0...1)
                    sliderRow("Dimmed opacity", value: cgFloat($style.dimOpacity), in: 0...1)
                    sliderRow("Unavailable opacity", value: cgFloat($style.unavailableOpacity), in: 0...1)

                    Divider()

                    Toggle("Simulate reduced motion", isOn: $reduceMotion)
                    Toggle("Simulate reduced transparency", isOn: $reduceTransparency)

                    Picker("Material", selection: $material) {
                        ForEach(FogMenuMaterial.allCases, id: \.self) { option in
                            Text(LocalizedStringKey(option.localizationKey)).tag(option)
                        }
                    }

                    Picker("Language", selection: $language) {
                        ForEach(AppLanguage.allCases.filter { $0 != .system }) { option in
                            Text(verbatim: option.locale.identifier).tag(option)
                        }
                    }

                    Picker("Simulate unavailable", selection: $unavailableAction) {
                        Text("None").tag(FogMenuActionID?.none)
                        ForEach(FogMenuActionID.allCases, id: \.self) { action in
                            Text(LocalizedStringKey(action.localizationKey))
                                .tag(FogMenuActionID?.some(action))
                        }
                    }

                    Divider()

                    Button("Copy Diagnostics") {
                        copyDiagnostics()
                    }
                    .buttonStyle(.bordered)

                    Button("Export PNG…") {
                        exportPNG()
                    }
                    .buttonStyle(.bordered)

                    Text(verbatim: statusText ?? " ")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
            }
        }

        /// One labeled slider row showing the current numeric value.
        ///
        /// - Parameters:
        ///   - title: Localized row title.
        ///   - value: Value to edit.
        ///   - range: Allowed range.
        /// - Returns: The row view.
        private func sliderRow(
            _ title: LocalizedStringKey,
            value: Binding<CGFloat>,
            in range: ClosedRange<CGFloat>
        ) -> some View {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Text(verbatim: String(format: "%.2f", Double(value.wrappedValue)))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(value: value, in: range)
            }
        }

        /// Bridges a `Double` style token to a `CGFloat` slider binding.
        ///
        /// - Parameter binding: The stored opacity binding.
        /// - Returns: A `CGFloat` binding over the same value.
        private func cgFloat(_ binding: Binding<Double>) -> Binding<CGFloat> {
            Binding(
                get: { CGFloat(binding.wrappedValue) },
                set: { binding.wrappedValue = Double($0) }
            )
        }

        // MARK: - Model

        /// The style with invariants applied, exactly as production validates it.
        private var previewStyle: FogMenuVisualStyle {
            style.validated()
        }

        /// Effects resolved from the simulated accessibility switches.
        private var previewEffects: FogMenuResolvedEffects {
            FogMenuEffectPolicy.resolve(
                style: previewStyle,
                reduceMotion: reduceMotion,
                reduceTransparency: reduceTransparency
            )
        }

        /// Items in the user's saved order, with one optional forced-unavailable slot.
        private var previewItems: [FogMenuItem] {
            let configuration = FogMenuConfiguration(
                isEnabled: true,
                itemCount: itemCount,
                order: FogMenuPreferences.load().order
            ).sanitized()

            return configuration.visibleActions.map { action in
                guard action == unavailableAction else {
                    return FogMenuItem(action: action, isAvailable: true, unavailableReason: nil)
                }
                return FogMenuItem(
                    action: action,
                    isAvailable: false,
                    unavailableReason: simulatedReason(for: action)
                )
            }
        }

        /// A plausible unavailable reason for the chosen action.
        ///
        /// - Parameter action: The action being simulated as unavailable.
        /// - Returns: A reason the center label can show.
        private func simulatedReason(for action: FogMenuActionID) -> FogMenuUnavailableReason {
            switch action {
            case .area, .window, .fullscreen:
                return .captureInProgress
            case .screenRecording, .audioRecording:
                return .recordingBusy
            case .screenshotShelf:
                return .editorOpen
            case .clipboardOCR, .history:
                return .shelfUnavailable
            }
        }

        /// A fresh presented model for the current state.
        private var previewModel: FogMenuModel {
            let model = FogMenuModel(
                items: previewItems,
                style: previewStyle,
                effects: previewEffects,
                locale: language.locale,
                material: material
            )
            model.isPresented = true
            return model
        }

        // MARK: - Diagnostics

        /// Copies the current style, effects, and items as JSON.
        private func copyDiagnostics() {
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            let didWrite = pasteboard.setString(diagnosticsJSON(), forType: .string)
            statusText =
                didWrite
                ? AppLocalization.string("Diagnostics copied.")
                : AppLocalization.string("Export failed.")
        }

        /// Serializes everything the preview exposes, for a bug report.
        ///
        /// - Returns: Pretty-printed JSON, or `{}` when serialization fails.
        private func diagnosticsJSON() -> String {
            let payload: [String: Any] = [
                "itemCount": itemCount,
                "reduceMotion": reduceMotion,
                "reduceTransparency": reduceTransparency,
                "language": language.rawValue,
                "material": material.rawValue,
                "style": [
                    "panelDiameter": Double(previewStyle.panelDiameter),
                    "ringRadius": Double(previewStyle.ringRadius),
                    "itemSize": Double(previewStyle.itemSize),
                    "hitSize": Double(previewStyle.hitSize),
                    "iconPointSize": Double(previewStyle.iconPointSize),
                    "deadZoneRadius": Double(previewStyle.deadZoneRadius),
                    "outerActivationRadius": Double(previewStyle.outerActivationRadius),
                    "surfaceFadeStart": Double(previewStyle.surfaceFadeStart),
                    "surfaceFadeEnd": Double(previewStyle.surfaceFadeEnd),
                    "restOpacity": previewStyle.restOpacity,
                    "dimOpacity": previewStyle.dimOpacity,
                    "unavailableOpacity": previewStyle.unavailableOpacity,
                    "highlightScale": Double(previewStyle.highlightScale),
                    "labelMaxWidth": Double(previewStyle.labelMaxWidth),
                    "labelFontSize": Double(previewStyle.labelFontSize),
                    "openDuration": previewStyle.openDuration,
                    "closeDuration": previewStyle.closeDuration,
                    "hoverDuration": previewStyle.hoverDuration,
                    "settleDelay": previewStyle.settleDelay,
                ],
                "effects": [
                    "openDuration": previewEffects.openDuration,
                    "closeDuration": previewEffects.closeDuration,
                    "hoverDuration": previewEffects.hoverDuration,
                    "highlightScale": Double(previewEffects.highlightScale),
                    "usesTranslucentSurface": previewEffects.usesTranslucentSurface,
                    "settleDelay": previewEffects.settleDelay,
                ],
                "items": previewItems.map { item in
                    [
                        "action": item.action.rawValue,
                        "isAvailable": item.isAvailable,
                        "reason": item.unavailableReason?.rawValue ?? "",
                    ]
                },
            ]

            guard
                let data = try? JSONSerialization.data(
                    withJSONObject: payload,
                    options: [.prettyPrinted, .sortedKeys]
                )
            else { return "{}" }
            return String(bytes: data, encoding: .utf8) ?? "{}"
        }

        // MARK: - Export

        /// Renders the preview stage to PNG without capturing the screen.
        ///
        /// `ImageRenderer` draws the SwiftUI tree offscreen. The blur material inside
        /// `NSVisualEffectView` is an AppKit view and may export flat; the export is a
        /// diagnostics tool, not a pixel-perfect reference.
        private func exportPNG() {
            let renderer = ImageRenderer(content: exportContent)
            renderer.scale = 2
            renderer.isOpaque = false

            guard let image = renderer.nsImage,
                let tiff = image.tiffRepresentation,
                let representation = NSBitmapImageRep(data: tiff),
                let data = representation.representation(using: .png, properties: [:])
            else {
                statusText = AppLocalization.string("Export failed.")
                return
            }

            let savePanel = NSSavePanel()
            savePanel.allowedContentTypes = [.png]
            savePanel.nameFieldStringValue = "fog-menu-preview.png"
            guard savePanel.runModal() == .OK, let url = savePanel.url else { return }
            do {
                try data.write(to: url)
                statusText = url.lastPathComponent
            } catch {
                statusText = AppLocalization.string("Export failed.")
            }
        }

        /// The exact composition written to PNG: synthetic background plus menu.
        private var exportContent: some View {
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.12, green: 0.15, blue: 0.24),
                        Color(red: 0.30, green: 0.20, blue: 0.32),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                FogMenuPreviewSurface(
                    style: previewStyle,
                    material: material,
                    isTranslucent: previewEffects.usesTranslucentSurface
                )
                FogMenuView(model: previewModel, onSelect: { _ in }, onDismiss: {})
            }
            .frame(width: 700, height: 700)
        }
    }
#endif
