import SharedKit

/// Where a surface gets its pixels from.
public enum SurfaceBackdrop: String, CaseIterable, Sendable {
    /// The desktop behind the window, sampled live by the window server.
    case desktop
    /// The content inside the same window, sampled live by the window server.
    case window
    /// A wallpaper-only snapshot supplied by the caller.
    case wallpaperSnapshot
    /// A solid or material fill with no live backdrop.
    case solid
}

/// One reusable macOS surface recipe.
///
/// The catalog is the project's quick-reference for "which surface belongs on which layer".
/// It carries capability flags and notes so a new feature can choose a recipe without reading
/// four different view implementations.
public struct SurfacePreset: Identifiable, Sendable {
    /// The stable identifier used in the catalog.
    public let id: String
    /// The human-readable recipe name.
    public let title: String
    /// Where the surface samples its pixels.
    public let backdrop: SurfaceBackdrop
    /// What the recipe can do live and offscreen.
    public let capabilities: SurfaceCapabilities
    /// The shelf styles this recipe serves.
    public let styles: [ScreenshotShelfSurfaceStyle]
    /// A short note on usage and limits.
    public let notes: String

    /// Creates a recipe.
    public init(
        id: String,
        title: String,
        backdrop: SurfaceBackdrop,
        capabilities: SurfaceCapabilities,
        styles: [ScreenshotShelfSurfaceStyle],
        notes: String
    ) {
        self.id = id
        self.title = title
        self.backdrop = backdrop
        self.capabilities = capabilities
        self.styles = styles
        self.notes = notes
    }
}

/// The project's surface recipes.
///
/// The first implementation consumes `wallpaperBlur` for `.menuBar`; the other recipes reserve
/// the interface for the glass and Liquid Glass migration. The catalog is intentionally small:
/// a recipe is added only when a real consumer exists.
public enum SurfaceCatalog {
    /// Sharp wallpaper plus a cached Gaussian blur and a seam-to-inner-edge mask.
    public static let wallpaperBlur = SurfacePreset(
        id: "wallpaperBlur",
        title: "Wallpaper blur",
        backdrop: .wallpaperSnapshot,
        capabilities: [.live, .offscreen, .requiresWallpaperSnapshot],
        styles: [.menuBar],
        notes: "No window sampling. Live, preview, and export share the same Core Image output."
    )

    /// The clear glass that samples the desktop behind the panel.
    public static let desktopGlass = SurfacePreset(
        id: "desktopGlass",
        title: "Desktop glass",
        backdrop: .desktop,
        capabilities: [.live, .requiresWindow],
        styles: [.glass],
        notes: "Live only. The window server supplies the desktop backdrop; offscreen export is approximate."
    )

    /// The clear glass that samples the window's own content.
    public static let windowGlass = SurfacePreset(
        id: "windowGlass",
        title: "Window glass",
        backdrop: .window,
        capabilities: [.live, .offscreen, .requiresWindow],
        styles: [.glass],
        notes: "The showcase uses an in-window stand-in; the live shelf uses the window server."
    )

    /// The system Liquid Glass on macOS 26 and later.
    public static let liquidGlass = SurfacePreset(
        id: "liquidGlass",
        title: "Liquid Glass",
        backdrop: .desktop,
        capabilities: [.live, .requiresWindow, .supportsLiquidGlass],
        styles: [.liquidGlass],
        notes: "Live only. The system owns the rim, specular highlight, and shadow."
    )

    /// A dense, readable board for HUDs and result panels.
    public static let solidHUD = SurfacePreset(
        id: "solidHUD",
        title: "Solid HUD",
        backdrop: .solid,
        capabilities: [.live, .offscreen, .supportsReducedTransparency],
        styles: [],
        notes: "Reserved for HUDs and result panels; no screenshot-shelf style uses it yet."
    )

    /// The transparent interactive chrome used by the rail.
    public static let rail = SurfacePreset(
        id: "rail",
        title: "Rail chrome",
        backdrop: .window,
        capabilities: [.live, .offscreen],
        styles: [],
        notes: "Reserved for the rail and other transparent chrome; it owns no glass backdrop."
    )

    /// Every recipe in the catalog.
    public static let presets: [SurfacePreset] = [
        wallpaperBlur,
        desktopGlass,
        windowGlass,
        liquidGlass,
        solidHUD,
        rail,
    ]

    /// The recipes that can draw a given shelf style.
    public static func presets(for style: ScreenshotShelfSurfaceStyle) -> [SurfacePreset] {
        presets.filter { $0.styles.contains(style) }
    }
}
