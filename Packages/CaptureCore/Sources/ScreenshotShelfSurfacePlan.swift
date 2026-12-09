import CoreGraphics
import SharedKit

/// The single decision record for the shelf's tongue surface.
///
/// The Settings page, the live shelf, and the preview all read this instead of re-deriving
/// "which renderer, which material, which blur" from separate switches. Keeping the decision in
/// one pure value is what lets the system Liquid Glass and the custom vibrancy glass coexist
/// without one of them silently ignoring a setting.
public struct ScreenshotShelfSurfacePlan: Equatable, Sendable {
    /// The renderer that actually draws the surface.
    public enum Engine: String, Sendable {
        /// The system Liquid Glass on macOS 26 and later.
        case system
        /// The custom vibrancy glass; the only engine with an adjustable blur and a dense board.
        case custom
        /// The wallpaper-only Menu Bar renderer.
        case menuBar
    }

    /// The configured surface family.
    public let style: ScreenshotShelfSurfaceStyle
    /// The user's engine choice.
    public let requestedEngine: ScreenshotShelfGlassEngine
    /// The engine that will actually draw the surface.
    public let engine: Engine
    /// The glass material.
    public let material: ScreenshotShelfMaterial
    /// The blur radius the custom engine uses.
    public let blurRadius: CGFloat
    /// The shadow the surface draws; Menu Bar always resolves to none.
    public let shadow: ScreenshotShelfShadow

    /// The neutral Frost value: the radius the shelf shipped with.
    public static let defaultBlurRadius = CGFloat(PreferenceDefaults.screenshotShelfBlurRadius)

    /// Whether this process can draw the system Liquid Glass.
    ///
    /// The compiler guard is as necessary as the availability check: an older SDK does not even
    /// have the symbol.
    public static var systemGlassAvailable: Bool {
        #if compiler(>=6.2)
            if #available(macOS 26.0, *) { return true }
        #endif
        return false
    }

    /// Creates a plan from its already-resolved parts.
    public init(
        style: ScreenshotShelfSurfaceStyle,
        requestedEngine: ScreenshotShelfGlassEngine,
        engine: Engine,
        material: ScreenshotShelfMaterial,
        blurRadius: CGFloat,
        shadow: ScreenshotShelfShadow
    ) {
        self.style = style
        self.requestedEngine = requestedEngine
        self.engine = engine
        self.material = material
        self.blurRadius = blurRadius
        self.shadow = shadow
    }

    /// Resolves which renderer can honor the current look.
    ///
    /// `auto` keeps the system material for the ordinary glass and falls back to the custom
    /// engine as soon as the request needs something the system cannot express: the dense solid
    /// board or a non-neutral Frost radius. `.liquidGlass` is the legacy name for the same glass,
    /// so it follows the same rule; that keeps its Frost slider honest after the merge.
    public static func resolveEngine(
        style: ScreenshotShelfSurfaceStyle,
        material: ScreenshotShelfMaterial,
        blurRadius: CGFloat,
        requestedEngine: ScreenshotShelfGlassEngine,
        systemGlassAvailable: Bool = ScreenshotShelfSurfacePlan.systemGlassAvailable
    ) -> Engine {
        switch style {
        case .menuBar:
            return .menuBar
        case .glass, .liquidGlass:
            switch requestedEngine {
            case .custom:
                return .custom
            case .auto:
                guard systemGlassAvailable, material != .solid else { return .custom }
                return abs(blurRadius - defaultBlurRadius) < 0.001 ? .system : .custom
            }
        }
    }

    /// Builds the complete plan the Settings page, live shelf, and preview share.
    public static func make(
        style: ScreenshotShelfSurfaceStyle,
        material: ScreenshotShelfMaterial,
        blurRadius: CGFloat,
        shadow: ScreenshotShelfShadow,
        requestedEngine: ScreenshotShelfGlassEngine,
        systemGlassAvailable: Bool = ScreenshotShelfSurfacePlan.systemGlassAvailable
    ) -> Self {
        let engine = resolveEngine(
            style: style,
            material: material,
            blurRadius: blurRadius,
            requestedEngine: requestedEngine,
            systemGlassAvailable: systemGlassAvailable
        )
        return Self(
            style: style,
            requestedEngine: requestedEngine,
            engine: engine,
            material: material,
            blurRadius: blurRadius,
            shadow: style == .menuBar ? .none : shadow
        )
    }
}
