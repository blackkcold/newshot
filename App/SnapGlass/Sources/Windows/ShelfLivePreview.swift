import CaptureCore
import SharedKit
import SwiftUI

/// A faithful miniature of the shipping shelf.
///
/// This is still a drawing, not an `NSViewRepresentable`: a real vibrancy view would sample the
/// Settings window that contains it. But the drawing now uses the shipping proportions — the
/// 209 × 19.2 tongue, the 343.2 × 122 open glass, the real 8.4 / 10 pt fillets, the real card
/// row, and the real `ScreenshotShelfShadow` values — so switching between Idle and Expanded
/// shows the same silhouette the user sees on screen.
///
/// The preview never auto-plays. The caller owns an explicit Idle/Expanded control; the drawing
/// is deterministic and does not change while the user reads the card.
///
/// The Menu Bar branch delegates to `ShelfPreviewSurfaceRenderer`, which uses the same
/// `SurfaceKit` Core Image renderer as the live shelf. The preview is still drawn from a synthetic
/// snapshot, so it cannot sample the Settings window.
struct ShelfLivePreview: View {
    /// The idle surface: the rail or the tongue.
    let idleAppearance: ScreenshotShelfIdleAppearance
    /// The glass treatment, drawn as a fill rather than a real material.
    let material: ScreenshotShelfMaterial
    /// The surface family: clear glass, or the Liquid Glass stand-in.
    let surfaceStyle: ScreenshotShelfSurfaceStyle
    /// Whether the shelf casts its drop shadow.
    let castsShadow: Bool
    /// Frost preference: the glass blur radius in points (0...32).
    let blurRadius: Double
    /// Shadow strength preference (0...1).
    let shadowStrength: Double
    /// Card height preference in points (64...160).
    let cardHeight: Double
    /// Card image opacity preference (0.2...1).
    let imageOpacity: Double
    /// The preview state owned by the settings page.
    @Binding var isExpanded: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    static let canvasWidth: CGFloat = 260
    static let canvasHeight: CGFloat = 104
    static let scale: CGFloat = 0.6
    static let menuBarHeight: CGFloat = 30 * scale
    static let collapsedWidth: CGFloat = 209 * scale
    static let collapsedHeight: CGFloat = 19.2 * scale
    static let expandedWidth: CGFloat = 343.2 * scale
    static let expandedHeight: CGFloat = 122 * scale
    private static let cardSidePad: CGFloat = 6 * scale
    private static let cardTop: CGFloat = 16 * scale
    private static let cardSpacing: CGFloat = 4 * scale

    var body: some View {
        ZStack(alignment: .top) {
            PreferencesPreviewBackdrop(menuBarHeight: Self.menuBarHeight)

            shelf
                .padding(.top, Self.menuBarHeight)
        }
        .frame(width: Self.canvasWidth, height: Self.canvasHeight, alignment: .top)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: isExpanded)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var shelf: some View {
        if idleAppearance == .rail {
            if isExpanded {
                railExpandedPanel
            } else {
                railGlyph
            }
        } else {
            tonguePanel
        }
    }

    // MARK: - Tongue

    private var tongueGeometry: ScreenshotShelfTongue {
        ShelfPreviewSurfaceRenderer.previewTongue(expanded: isExpanded)
    }

    @ViewBuilder
    private var tonguePanel: some View {
        if surfaceStyle == .menuBar {
            menuBarTonguePanel
        } else {
            glassTonguePanel
        }
    }

    private var glassTonguePanel: some View {
        ZStack(alignment: .top) {
            TongueShape(tongue: tongueGeometry)
                .fill(glassFill)

            TongueShape(tongue: tongueGeometry)
                .strokeBorder(highlightStroke, lineWidth: 1)

            if isExpanded {
                cardRow
                    .padding(.top, Self.cardTop)
                    .opacity(imageOpacity)
            }
        }
        .frame(
            width: tongueGeometry.width,
            height: tongueGeometry.height,
            alignment: .top
        )
        .clipShape(TongueShape(tongue: tongueGeometry))
        .compositingGroup()
        .shadow(
            color: shadowColor,
            radius: resolvedShadow.radius * Self.scale,
            x: 0,
            y: resolvedShadow.offsetY * Self.scale
        )
    }

    /// The Menu Bar preview uses the same Core Image renderer as the live shelf.
    ///
    /// The backdrop is painted once, the surface is rendered from the same scene at the preview's
    /// 0.6 display scale, and Idle/Expanded crossfades between the two cached renders. There is no
    /// second blur or fade implementation here, so disabling Frost/Shadow for Menu Bar cannot
    /// leave the preview showing a different material.
    private var menuBarTonguePanel: some View {
        let idleTongue = ShelfPreviewSurfaceRenderer.previewTongue(expanded: false)
        let expandedTongue = ShelfPreviewSurfaceRenderer.previewTongue(expanded: true)
        let dark = colorScheme == .dark
        let idleImage = ShelfPreviewSurfaceRenderer.surfaceImage(dark: dark, expanded: false)
        let expandedImage = ShelfPreviewSurfaceRenderer.surfaceImage(dark: dark, expanded: true)
        // `.top` keeps both fixed-size images horizontally centred in the current tongue frame.
        // With `.topLeading`, the hidden expanded image's 205.92 pt width made the idle ZStack
        // 205.92 pt wide and clipped about a third of the 125.4 pt idle tongue.
        return ZStack(alignment: .top) {
            if let idleImage {
                Image(decorative: idleImage, scale: 2)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: idleTongue.width, height: idleTongue.height)
                    .opacity(isExpanded ? 0 : 1)
            }
            if let expandedImage {
                Image(decorative: expandedImage, scale: 2)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: expandedTongue.width, height: expandedTongue.height)
                    .opacity(isExpanded ? 1 : 0)
            }
            if isExpanded {
                cardRow
                    .padding(.top, Self.cardTop)
                    .frame(width: expandedTongue.width, alignment: .center)
            }
        }
        .frame(width: tongueGeometry.width, height: tongueGeometry.height, alignment: .top)
        .clipShape(TongueShape(tongue: tongueGeometry))
        .compositingGroup()
        .shadow(
            color: shadowColor,
            radius: resolvedShadow.radius * Self.scale,
            x: 0,
            y: resolvedShadow.offsetY * Self.scale
        )
    }

    // MARK: - Rail

    /// The idle rail: a short hanger, the rail itself, and three thumbnails
    /// hanging under it, scaled from the 56 × 14 pt footprint.
    private var railGlyph: some View {
        VStack(spacing: 1.5 * Self.scale) {
            Capsule()
                .fill(railFill)
                .frame(width: 14 * Self.scale, height: 3 * Self.scale)

            Capsule()
                .fill(railFill)
                .frame(width: 40 * Self.scale, height: 2.5 * Self.scale)

            HStack(spacing: 3 * Self.scale) {
                ForEach(0..<3, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 1.5 * Self.scale, style: .continuous)
                        .fill(railFill.opacity(0.7))
                        .frame(width: 8 * Self.scale, height: 6.5 * Self.scale)
                }
            }
        }
        .frame(width: 56 * Self.scale, height: 14 * Self.scale, alignment: .top)
        .padding(.top, 3 * Self.scale)
        .shadow(
            color: railShadowColor,
            radius: resolvedShadow.radius * Self.scale,
            x: 0,
            y: resolvedShadow.offsetY * Self.scale
        )
    }

    /// The rail's open panel is a plain rounded board, not the tongue silhouette.
    private var railExpandedPanel: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 6 * Self.scale, style: .continuous)
                .fill(glassFill)

            RoundedRectangle(cornerRadius: 6 * Self.scale, style: .continuous)
                .strokeBorder(highlightStroke, lineWidth: 1)

            cardRow
                .padding(.top, Self.cardTop)
                .opacity(imageOpacity)
        }
        .frame(width: Self.expandedWidth, height: Self.expandedHeight, alignment: .top)
        .compositingGroup()
        .shadow(
            color: shadowColor,
            radius: resolvedShadow.radius * Self.scale,
            x: 0,
            y: resolvedShadow.offsetY * Self.scale
        )
    }

    // MARK: - Cards

    private var cardWidth: CGFloat {
        let available =
            Self.expandedWidth - Self.cardSidePad * 2 - Self.cardSpacing * 2
        return max(8, available / 3)
    }

    private var previewCardHeight: CGFloat {
        let preferred = CGFloat(min(max(cardHeight, 64), 160)) * Self.scale
        let available = Self.expandedHeight - Self.cardTop - 2
        return min(available, max(8, preferred))
    }

    private var cardRow: some View {
        HStack(spacing: Self.cardSpacing) {
            ForEach(0..<3, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 3 * Self.scale, style: .continuous)
                    .fill(cardFill)
                    .frame(width: cardWidth, height: previewCardHeight)
                    .overlay(alignment: .bottomLeading) {
                        Capsule()
                            .fill(cardLineFill)
                            .frame(width: 10 * Self.scale, height: 1.2 * Self.scale)
                            .padding(4 * Self.scale)
                    }
            }
        }
    }

    // MARK: - Material

    /// Frost, as a fraction of the 32 pt ceiling. There is no real blur here (that would sample
    /// the Settings window), so frost is drawn as a denser pane: 16 pt is the neutral 1.0 point.
    private var frost: Double {
        min(max(blurRadius, 0), 32) / 32
    }

    private var frostScale: Double {
        1 + 0.45 * (frost - 0.5)
    }

    private var glassFill: Color {
        if isLiquidGlass {
            return colorScheme == .dark ? Color.white.opacity(0.22) : Color.white.opacity(0.72)
        }
        if material == .solid { return materialFill }
        return materialFill.opacity(min(1, frostScale))
    }

    private var materialFill: Color {
        let isDark = colorScheme == .dark
        switch material {
        case .auto:
            return isDark ? Color.white.opacity(0.16) : Color.white.opacity(0.66)
        case .clear:
            return isDark ? Color.white.opacity(0.08) : Color.white.opacity(0.38)
        case .solid:
            return isDark ? Color(white: 0.16).opacity(0.96) : Color(white: 0.13).opacity(0.94)
        }
    }

    private var highlightStroke: Color {
        if isLiquidGlass {
            return Color.white.opacity(0.45)
        }
        let isDark = colorScheme == .dark
        switch material {
        case .auto:
            return Color.white.opacity(isDark ? 0.30 : 0.75)
        case .clear:
            return Color.white.opacity(isDark ? 0.20 : 0.55)
        case .solid:
            return Color.white.opacity(0.18)
        }
    }

    private var isLiquidGlass: Bool {
        surfaceStyle == .liquidGlass
    }

    private var resolvedShadow: ScreenshotShelfShadow {
        ScreenshotShelfShadow.resolve(
            // The rail has no glass, so a stored Menu Bar style must not strip the preview's
            // shadow: the real rail never reads that style's shadow either.
            surfaceStyle: idleAppearance == .rail ? .glass : surfaceStyle,
            shadowEnabled: castsShadow,
            mode: isExpanded ? .expanded : .collapsed,
            strength: shadowStrength
        )
    }

    private var railFill: Color {
        colorScheme == .dark ? Color.white.opacity(0.72) : Color.black.opacity(0.52)
    }

    private var cardFill: Color {
        colorScheme == .dark ? Color.white.opacity(0.80) : Color.white.opacity(0.94)
    }

    private var cardLineFill: Color {
        Color.black.opacity(0.18)
    }

    private var shadowColor: Color {
        Color.black.opacity(resolvedShadow.opacity)
    }

    private var railShadowColor: Color {
        Color.black.opacity(resolvedShadow.opacity)
    }
}
