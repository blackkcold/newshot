import CoreGraphics
import SharedKit

/// The drop shadow the shelf's tongue surface casts.
///
/// The shadow is a value rather than three literals on the view because three things decide it:
/// the surface style, the user's shadow switch, and whether the shelf is idle or open. Keeping the
/// combination in one place lets the geometry tests assert it and lets the window reserve the right
/// amount of transparent room for it.
public struct ScreenshotShelfShadow: Equatable, Sendable {
    /// Opacity of the shadow colour, 0...1.
    public var opacity: Double
    /// Blur radius in points.
    public var radius: CGFloat
    /// Downward offset in points.
    public var offsetY: CGFloat

    /// Creates a shadow in points.
    public init(opacity: Double, radius: CGFloat, offsetY: CGFloat) {
        self.opacity = opacity
        self.radius = radius
        self.offsetY = offsetY
    }

    /// No shadow at all.
    public static let none = ScreenshotShelfShadow(opacity: 0, radius: 0, offsetY: 0)

    /// The idle slab's contact shadow.
    ///
    /// The collapsed window reserves 2.8 pt below the glass, which fits this shadow's blur and
    /// its 0.8 pt offset. The previous 6 % / 1 pt value was invisible on a desktop and read as
    /// "the shadow setting does nothing".
    public static let collapsed = ScreenshotShelfShadow(opacity: 0.16, radius: 1, offsetY: 0.8)

    /// The expanded panel's wide, lifted shadow.
    public static let expanded = ScreenshotShelfShadow(opacity: 0.12, radius: 10, offsetY: 6)

    /// Resolves the shadow for the current surface style, preference, strength, and mode.
    ///
    /// Liquid Glass draws its own rim and specular highlight, so adding a drop shadow under it
    /// double-counts the edge and reads as a sticker; it therefore never casts one. The Menu Bar
    /// surface is a continuation of the bar, not a lifted panel: a shadow under its top edge would
    /// draw the exact seam it exists to remove, so it never casts one either. Only the clear glass
    /// keeps the shadow switch.
    ///
    /// Strength is a multiplier on the preset's opacity, not on its shape: radius and offset stay
    /// exactly as designed so dragging the slider dims the shadow instead of making it jump. The
    /// value is clamped here as well as at the preference layer, because `.none` and `.expanded`
    /// must be reachable from any caller.
    ///
    /// - Parameters:
    ///   - surfaceStyle: The configured tongue surface treatment.
    ///   - shadowEnabled: The user's shadow preference.
    ///   - mode: Whether the shelf is idle or expanded.
    ///   - strength: Opacity multiplier from 0 to 1; `1` is the unmodified preset.
    /// - Returns: The shadow to draw, or `.none`.
    public static func resolve(
        surfaceStyle: ScreenshotShelfSurfaceStyle,
        shadowEnabled: Bool,
        mode: ScreenshotShelfMode,
        strength: Double = 1
    ) -> Self {
        guard shadowEnabled, surfaceStyle == .glass else {
            return .none
        }
        let clamped = strength.isNaN ? 1 : min(max(strength, 0), 1)
        guard clamped > 0 else { return .none }
        let base: Self = mode == .collapsed ? .collapsed : .expanded
        guard clamped < 1 else { return base }
        return Self(opacity: base.opacity * clamped, radius: base.radius, offsetY: base.offsetY)
    }
}
