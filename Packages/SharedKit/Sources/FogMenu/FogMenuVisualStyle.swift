import CoreGraphics
import Foundation

/// Every visual number the fog quick menu uses.
///
/// This type is the single source of truth for the menu's geometry, surface
/// fade, icon opacities, and durations. Production uses ``standard``; the DEBUG
/// preview edits a copy. Lengths scale with ``fitted(in:margin:)`` on small
/// screens, durations never do.
public struct FogMenuVisualStyle: Equatable, Sendable {
    /// Side length of the square panel.
    public var panelDiameter: CGFloat
    /// Radius of the circle the icon centers sit on.
    public var ringRadius: CGFloat
    /// Visual side length of one icon.
    public var itemSize: CGFloat
    /// Hit-area side length, larger than ``itemSize``.
    public var hitSize: CGFloat
    /// SF Symbol point size.
    public var iconPointSize: CGFloat
    /// Radius around the center where nothing is highlighted.
    public var deadZoneRadius: CGFloat
    /// Distance after which the pointer stops highlighting anything.
    public var outerActivationRadius: CGFloat
    /// Fraction of the panel radius where the surface starts fading out.
    public var surfaceFadeStart: CGFloat
    /// Fraction of the panel radius where the surface is fully transparent.
    public var surfaceFadeEnd: CGFloat
    /// Icon opacity when nothing is highlighted.
    public var restOpacity: Double
    /// Icon opacity for the non-highlighted icons while one is highlighted.
    public var dimOpacity: Double
    /// Icon opacity for an unavailable action.
    public var unavailableOpacity: Double
    /// Scale applied to the highlighted icon.
    public var highlightScale: CGFloat
    /// Maximum width of the center label.
    public var labelMaxWidth: CGFloat
    /// Center label point size.
    public var labelFontSize: CGFloat
    /// Open animation duration; zero when motion is reduced.
    public var openDuration: TimeInterval
    /// Close animation duration; zero when motion is reduced.
    public var closeDuration: TimeInterval
    /// Highlight transition duration; zero when motion is reduced.
    public var hoverDuration: TimeInterval
    /// Delay after `orderOut` before an action may run; never zero.
    public var settleDelay: TimeInterval

    /// Creates a style; every parameter defaults to ``standard``'s value.
    ///
    /// Defaults let the DEBUG preview start from the product style and change
    /// only the tokens it exposes, without a second set of literals.
    ///
    /// - Parameters:
    ///   - panelDiameter: Side length of the square panel.
    ///   - ringRadius: Radius of the icon circle.
    ///   - itemSize: Visual icon side length.
    ///   - hitSize: Hit-area side length.
    ///   - iconPointSize: SF Symbol point size.
    ///   - deadZoneRadius: Center radius with no highlight.
    ///   - outerActivationRadius: Distance after which no item highlights.
    ///   - surfaceFadeStart: Fade-out start as a fraction of the radius.
    ///   - surfaceFadeEnd: Fully transparent as a fraction of the radius.
    ///   - restOpacity: Icon opacity with no highlight.
    ///   - dimOpacity: Icon opacity while another item is highlighted.
    ///   - unavailableOpacity: Icon opacity for unavailable actions.
    ///   - highlightScale: Scale of the highlighted icon.
    ///   - labelMaxWidth: Center label maximum width.
    ///   - labelFontSize: Center label point size.
    ///   - openDuration: Open animation duration.
    ///   - closeDuration: Close animation duration.
    ///   - hoverDuration: Highlight transition duration.
    ///   - settleDelay: Delay after `orderOut` before dispatch.
    public init(
        panelDiameter: CGFloat = 420,
        ringRadius: CGFloat = 112,
        itemSize: CGFloat = 48,
        hitSize: CGFloat = 64,
        iconPointSize: CGFloat = 20,
        deadZoneRadius: CGFloat = 54,
        outerActivationRadius: CGFloat = 150,
        surfaceFadeStart: CGFloat = 0.74,
        surfaceFadeEnd: CGFloat = 1.0,
        restOpacity: Double = 0.86,
        dimOpacity: Double = 0.38,
        unavailableOpacity: Double = 0.26,
        highlightScale: CGFloat = 1.10,
        labelMaxWidth: CGFloat = 160,
        labelFontSize: CGFloat = 13,
        openDuration: TimeInterval = 0.16,
        closeDuration: TimeInterval = 0.10,
        hoverDuration: TimeInterval = 0.10,
        settleDelay: TimeInterval = 0.05
    ) {
        self.panelDiameter = panelDiameter
        self.ringRadius = ringRadius
        self.itemSize = itemSize
        self.hitSize = hitSize
        self.iconPointSize = iconPointSize
        self.deadZoneRadius = deadZoneRadius
        self.outerActivationRadius = outerActivationRadius
        self.surfaceFadeStart = surfaceFadeStart
        self.surfaceFadeEnd = surfaceFadeEnd
        self.restOpacity = restOpacity
        self.dimOpacity = dimOpacity
        self.unavailableOpacity = unavailableOpacity
        self.highlightScale = highlightScale
        self.labelMaxWidth = labelMaxWidth
        self.labelFontSize = labelFontSize
        self.openDuration = openDuration
        self.closeDuration = closeDuration
        self.hoverDuration = hoverDuration
        self.settleDelay = settleDelay
    }

    /// The product style: the values in the design spec, and the only literal set.
    public static let standard = FogMenuVisualStyle()

    /// Returns a copy scaled for the user's size choice.
    ///
    /// Geometry tokens — panel, ring, dead zone, hit area, icon, and label
    /// width — are multiplied by the same factor, so the layout invariants hold
    /// at every preset. The center label keeps the product font size: scaling
    /// the type with the compact preset would push it below the documented
    /// 11 pt floor, and the label is the only text in the menu. Durations, fade
    /// fractions, and opacities are perceptual and stay unchanged. A non-finite
    /// or non-positive factor returns the receiver so a damaged preference can
    /// never produce NaN geometry.
    ///
    /// - Parameter scale: A positive length multiplier, normally
    ///   ``FogMenuSize/scale``.
    /// - Returns: A geometry-scaled copy, or the receiver for invalid input.
    public func scaled(by scale: CGFloat) -> Self {
        guard scale.isFinite, scale > 0 else { return self }

        var result = self
        result.panelDiameter *= scale
        result.ringRadius *= scale
        result.itemSize *= scale
        result.hitSize *= scale
        result.iconPointSize *= scale
        result.deadZoneRadius *= scale
        result.outerActivationRadius *= scale
        result.labelMaxWidth *= scale
        return result
    }

    /// Returns a copy scaled down to fit a small screen.
    ///
    /// Lengths and font sizes scale together, with a floor of `0.72` so icons
    /// never collapse into dots. Three dimensions keep their own hard floor after
    /// scaling — the hit area stays at least `44` points, the icon at `14`, and
    /// the label at `11` — so a small display can shrink the ring without making
    /// text or targets unusably small. Durations, fade fractions, and opacities
    /// are unchanged: they are perceptual, not dimensional.
    ///
    /// - Parameters:
    ///   - visibleFrame: The usable area on the pointer's display.
    ///   - margin: Space kept free between the panel and the usable area.
    /// - Returns: A scaled copy, or the receiver for invalid or roomy input.
    public func fitted(in visibleFrame: CGRect, margin: CGFloat) -> Self {
        guard panelDiameter.isFinite, panelDiameter > 0,
            margin.isFinite, margin >= 0,
            visibleFrame.width.isFinite, visibleFrame.height.isFinite,
            visibleFrame.width > 0, visibleFrame.height > 0
        else { return self }

        let usable = min(visibleFrame.width, visibleFrame.height) - 2 * margin
        guard usable.isFinite, usable > 0 else { return self }

        let scale = min(1, max(0.72, usable / panelDiameter))
        guard scale < 1, scale.isFinite else { return self }

        var result = self
        result.panelDiameter *= scale
        result.ringRadius *= scale
        result.itemSize *= scale
        result.hitSize = max(result.hitSize * scale, Self.minimumHitSize)
        result.iconPointSize = max(result.iconPointSize * scale, Self.minimumIconPointSize)
        result.deadZoneRadius *= scale
        result.outerActivationRadius *= scale
        result.labelMaxWidth *= scale
        result.labelFontSize = max(result.labelFontSize * scale, Self.minimumLabelFontSize)
        return result
    }

    /// Smallest hit area a scaled-down menu may use, in points.
    static let minimumHitSize: CGFloat = 44
    /// Smallest SF Symbol size a scaled-down menu may use, in points.
    static let minimumIconPointSize: CGFloat = 14
    /// Smallest center-label size a scaled-down menu may use, in points.
    static let minimumLabelFontSize: CGFloat = 11

    /// Returns a copy that satisfies the layout invariants.
    ///
    /// Applies the spec's three guarantees: opacities inside `0...1`, a fade
    /// start strictly before the fade end, and an outer activation radius beyond
    /// the icon ring so every icon is reachable. Invalid numbers fall back to
    /// the standard value instead of producing NaN in hit testing.
    ///
    /// - Returns: A normalized copy of this style.
    public func validated() -> Self {
        var result = self
        result.restOpacity = Self.opacity(result.restOpacity, fallback: Self.standard.restOpacity)
        result.dimOpacity = Self.opacity(result.dimOpacity, fallback: Self.standard.dimOpacity)
        result.unavailableOpacity = Self.opacity(result.unavailableOpacity, fallback: Self.standard.unavailableOpacity)

        result.surfaceFadeStart = Self.clamped(result.surfaceFadeStart, to: 0...0.99, fallback: 0)
        result.surfaceFadeEnd = Self.clamped(result.surfaceFadeEnd, to: 0.01...1, fallback: 1)
        if result.surfaceFadeStart >= result.surfaceFadeEnd {
            result.surfaceFadeEnd = min(1, result.surfaceFadeStart + 0.01)
        }

        result.highlightScale = Self.positive(result.highlightScale, fallback: Self.standard.highlightScale)

        let reach = result.ringRadius + result.itemSize / 2
        if !result.outerActivationRadius.isFinite || result.outerActivationRadius <= reach {
            result.outerActivationRadius = reach + 1
        }
        return result
    }

    private static func opacity(_ value: Double, fallback: Double) -> Double {
        guard value.isFinite else { return fallback }
        return min(max(value, 0), 1)
    }

    private static func clamped(_ value: CGFloat, to range: ClosedRange<CGFloat>, fallback: CGFloat) -> CGFloat {
        guard value.isFinite else { return fallback }
        return min(max(value, range.lowerBound), range.upperBound)
    }

    private static func positive(_ value: CGFloat, fallback: CGFloat) -> CGFloat {
        guard value.isFinite, value > 0 else { return fallback }
        return value
    }
}

/// The animation and surface decisions resolved once per presentation.
///
/// Views read only this value; they never consult accessibility environments
/// themselves, so the controller is the single place that can make the menu
/// reduced-motion, reduced-transparency, and high-contrast compliant.
public struct FogMenuResolvedEffects: Equatable, Sendable {
    /// Open animation duration in seconds; `0` for an instant appearance.
    public let openDuration: TimeInterval
    /// Close animation duration in seconds; `0` for an instant disappearance.
    public let closeDuration: TimeInterval
    /// Highlight transition duration in seconds; `0` for an instant switch.
    public let hoverDuration: TimeInterval
    /// Scale of the highlighted icon; `1` when motion is reduced.
    public let highlightScale: CGFloat
    /// Whether the surface may use the system blur material.
    public let usesTranslucentSurface: Bool
    /// Whether the system asks for stronger contrast.
    ///
    /// High contrast deepens the center scrim and lifts icon opacity and
    /// saturation. It never changes animation timing or hit geometry.
    public let isHighContrast: Bool
    /// Delay after `orderOut` before an action runs; never `0`.
    public let settleDelay: TimeInterval

    /// Creates resolved effects.
    ///
    /// - Parameters:
    ///   - openDuration: Open animation duration.
    ///   - closeDuration: Close animation duration.
    ///   - hoverDuration: Highlight transition duration.
    ///   - highlightScale: Scale of the highlighted icon.
    ///   - usesTranslucentSurface: Whether the blur material is allowed.
    ///   - isHighContrast: Whether stronger contrast was requested.
    ///   - settleDelay: Delay after `orderOut` before dispatch.
    public init(
        openDuration: TimeInterval,
        closeDuration: TimeInterval,
        hoverDuration: TimeInterval,
        highlightScale: CGFloat,
        usesTranslucentSurface: Bool,
        isHighContrast: Bool,
        settleDelay: TimeInterval
    ) {
        self.openDuration = openDuration
        self.closeDuration = closeDuration
        self.hoverDuration = hoverDuration
        self.highlightScale = highlightScale
        self.usesTranslucentSurface = usesTranslucentSurface
        self.isHighContrast = isHighContrast
        self.settleDelay = settleDelay
    }
}

/// Resolves user accessibility preferences into concrete effects.
public enum FogMenuEffectPolicy {
    /// Combines the visual style with the accessibility switches.
    ///
    /// Reduced motion removes every animation duration and the highlight scale;
    /// reduced transparency replaces the blur material with an opaque fill;
    /// increased contrast only marks the presentation, and the views deepen the
    /// scrim and lift icon opacity in response. ``FogMenuVisualStyle/settleDelay``
    /// is a capture-safety delay, not a decoration, so it survives every switch
    /// unchanged.
    ///
    /// - Parameters:
    ///   - style: The style in use.
    ///   - reduceMotion: Whether the system asks for reduced motion.
    ///   - reduceTransparency: Whether the system asks for reduced transparency.
    ///   - increaseContrast: Whether the system asks for stronger contrast.
    /// - Returns: The effects the views and controller must obey.
    public static func resolve(
        style: FogMenuVisualStyle,
        reduceMotion: Bool,
        reduceTransparency: Bool,
        increaseContrast: Bool = false
    ) -> FogMenuResolvedEffects {
        FogMenuResolvedEffects(
            openDuration: reduceMotion ? 0 : style.openDuration,
            closeDuration: reduceMotion ? 0 : style.closeDuration,
            hoverDuration: reduceMotion ? 0 : style.hoverDuration,
            highlightScale: reduceMotion ? 1 : style.highlightScale,
            usesTranslucentSurface: !reduceTransparency,
            isHighContrast: increaseContrast,
            settleDelay: style.settleDelay
        )
    }
}
